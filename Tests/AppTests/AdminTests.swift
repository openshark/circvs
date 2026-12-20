@testable import App
import Fluent
import RaceEngine
import Testing
import VaporTesting

@Suite struct AdminTests {
    private func withApp(clock: (any TurnClock)? = nil, _ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        if let clock { app.turnClock = clock }
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func id(_ me: MeResponse) throws -> UUID { try #require(UUID(uuidString: me.id)) }

    private func me(_ client: Client) async throws -> MeResponse {
        try #require(try await client.call(.GET, "api/me", as: MeResponse.self))
    }

    private func set(_ client: Client, _ changes: [String: SettingValue?], status: HTTPStatus = .ok) async throws -> [SettingView]? {
        try await client.call(.PUT, "api/admin/settings", SettingsChange(changes: changes), as: [SettingView].self, status: status)
    }

    // MARK: Roles

    @Test func theRoleMakesAnAdminButNeverAGuest() async throws {
        try await withApp { app in
            let guest = Client(app), member = try await Client(app).signedUp(), key = Client(app), staff = try await Client(app).admin()
            try await guest.saved()
            try await key.saved()
            #expect(try await me(staff).admin)
            for client in [guest, member, key] {
                let who = try await me(client)
                #expect(!who.admin)
                try await Player.query(on: app.db).filter(\.$id == id(who)).set(\.$role, to: .admin).update()
            }
            #expect(try await me(member).admin)
            for client in [guest, key] {
                #expect(try await !me(client).admin)
                try await client.call(.GET, "api/admin/races", as: String.self, status: .forbidden)
            }
            try await Passkey(id: "k", playerID: id(me(key)), publicKey: [1], signCount: 0).create(on: app.db)
            #expect(try await me(key).admin)
            try await key.call(.GET, "api/admin/races", as: [AdminRace].self)
        }
    }

    @Test func everyAdminRouteRefusesOthersAndSavesNoPlayer() async throws {
        try await withApp { app in
            let member = try await Client(app).signedUp()
            let before = try await Player.query(on: app.db).count()
            let routes = app.routes.all.filter { $0.path.map(\.description).starts(with: ["api", "admin"]) }
            #expect(routes.count >= 17)
            for route in routes {
                let path = route.path.map { $0.description.hasPrefix(":") ? UUID().uuidString : $0.description }.joined(separator: "/")
                try await member.call(route.method, path, as: String.self, status: .forbidden)
                try await Client(app).call(route.method, path, as: String.self, status: .forbidden)
            }
            #expect(try await Player.query(on: app.db).count() == before)
            // The page itself is for anyone: it asks a stranger to sign in.
            try await Client(app).call(.GET, "admin", as: String.self)
        }
    }

    @Test func anAdminChangesAnotherPlayersRole() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp(), guest = Client(app)
            let staffID = try await me(staff).id, boID = try await me(bo).id, guestID = try await guest.saved("Gus").id
            func role(_ client: Client, _ id: String, _ role: Player.Role, _ status: HTTPStatus = .ok) async throws -> AdminUser? {
                try await client.call(.PUT, "api/admin/users/\(id)/role", RoleRequest(role: role), as: AdminUserDetails.self, status: status)?.user
            }
            #expect(try await role(staff, boID, .admin)?.role == .admin)
            #expect(try await me(bo).admin)
            // Not your own, not a guest's.
            _ = try await role(bo, boID, .regular, .conflict)
            _ = try await role(bo, guestID, .admin, .conflict)
            _ = try await role(bo, UUID().uuidString, .admin, .notFound)

            let list = try #require(try await staff.call(.GET, "api/admin/users", as: AdminUsers.self))
            #expect(list.total == 2 && Set(list.users.map(\.id.uuidString)) == [staffID, boID], "no guests")
            let own = try #require(list.users.first { $0.you })
            #expect(own.logins == ["Google"] && own.role == .admin)
            let name = try await me(bo).name.lowercased()
            #expect(try await staff.call(.GET, "api/admin/users?name=\(name)", as: AdminUsers.self)?.users.map(\.id.uuidString) == [boID])

            #expect(try await role(staff, boID, .regular)?.role == .regular)
            #expect(try await !me(bo).admin)
        }
    }

    @Test func aDeletedAccountLosesItsRole() async throws {
        try await withApp { app in
            let bo = try await Client(app).signedUp(), boID = try await id(me(bo))
            _ = try await Client(app).admin()
            try await Player.query(on: app.db).filter(\.$id == boID).set(\.$role, to: .admin).update()
            try await bo.call(.DELETE, "api/me", as: String.self, status: .noContent)
            #expect(try await Player.find(boID, on: app.db)?.role == .regular)
        }
    }

    @Test func theLastAdminStays() async throws {
        try await withApp { app in
            let ann = try await Client(app).admin(), bo = try await Client(app).admin(), annID = try await id(me(ann)), boID = try await id(me(bo))
            // A guest with the role is no admin.
            try await Client(app).saved()
            try await Player.query(on: app.db).filter(\.$id !~ [annID, boID]).set(\.$role, to: .admin).update()
            // Each takes the other's role at once: one must fail.
            async let first = try? ann.call(.PUT, "api/admin/users/\(boID)/role", RoleRequest(role: .regular), as: String.self, status: nil)
            async let second = try? bo.call(.PUT, "api/admin/users/\(annID)/role", RoleRequest(role: .regular), as: String.self, status: nil)
            _ = await (first, second)
            let left = try await [me(ann), me(bo)].filter(\.admin)
            #expect(left.count == 1)
            let last = left.first?.id == annID.uuidString ? ann : bo, lastID = try await id(me(last))
            try await last.call(.DELETE, "api/me", as: String.self, status: .conflict)
            #expect(try await me(last).admin)
            try await Client(app).admin()
            try await last.call(.DELETE, "api/me", as: String.self, status: .noContent)
            #expect(try await Player.find(lastID, on: app.db)?.role == .regular)
        }
    }

    @Test func theMigrationKeepsTheDomainsAdmins() async throws {
        try await withApp { app in
            var ids: [UUID] = []
            for (i, domain) in ["openshark.com", "example.com", nil].enumerated() {
                let player = Player(name: "P\(i)")
                try await player.create(on: app.db)
                let login = Identity(playerID: try player.requireID(), kind: .google, secretHash: "\(i)")
                login.verifiedDomain = domain
                try await login.create(on: app.db)
                ids.append(try player.requireID())
            }
            try await SeedDomainAdmins(domain: "").prepare(on: app.db)
            #expect(try await Player.query(on: app.db).filter(\.$role == .admin).count() == 0)
            try await SeedDomainAdmins(domain: "openshark.com").prepare(on: app.db)
            #expect(try await Player.query(on: app.db).filter(\.$role == .admin).all().map(\.id) == [ids[0]])
        }
    }

    // MARK: Users

    @Test func theListFiltersSearchesAndPages() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp()
            try await bo.saved("Bo_100%")
            for i in 1...Admins.pageSize + 1 {
                let guest = Player(name: "Guest \(i)")
                try await guest.create(on: app.db)
                try await Identity(playerID: guest.requireID(), kind: .guest, secretHash: "g\(i)").create(on: app.db)
            }
            let bot = Player(name: "Bot")
            bot.bot = .steady
            try await bot.create(on: app.db)
            try await Player(name: AccountDeletion.name).create(on: app.db)

            func list(_ query: String) async throws -> AdminUsers {
                try #require(try await staff.call(.GET, "api/admin/users?\(query)", as: AdminUsers.self))
            }
            #expect(try await list("").total == 2)
            #expect(try await list("kind=all").total == Admins.pageSize + 3, "no bots or deleted players")
            let first = try await list("kind=guests"), second = try await list("kind=guests&page=2")
            #expect(first.total == Admins.pageSize + 1 && first.pages == 2 && first.users.count == Admins.pageSize && second.users.count == 1)
            #expect(Set((first.users + second.users).map(\.id)).count == first.total && first.users.allSatisfy { $0.logins.isEmpty })
            #expect(try await list("kind=all").users.first?.role == .admin, "admins first")
            #expect(try await list("name=bo_1").total == 1)
            #expect(try await list("name=b_1").total == 0, "_ is only an underscore")
            #expect(try await list("name=%25").total == 1)
            #expect(try await list("name=guest%2051&kind=all").total == 1)
        }
    }

    @Test func detailsShowLoginsRacesAndStables() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp(), boID = try await id(me(bo))
            try await Passkey(id: "k", playerID: boID, publicKey: [1], signCount: 0).create(on: app.db)
            let room = try #require(try await bo.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await Stable(player: boID, season: nil, name: "Reds").create(on: app.db)
            let season = Season(host: boID, name: "Spring", racesPlanned: 3)
            try await season.create(on: app.db)
            try await SeasonEntrant(season: season.requireID(), player: boID).create(on: app.db)
            let seen = try #require(try await staff.call(.GET, "api/admin/users/\(boID)", as: AdminUserDetails.self))
            #expect(seen.user.id == boID && seen.user.created != nil && seen.logins.map(\.kind) == ["Google", "Passkey"])
            #expect(seen.devices == 1 && seen.lastSignIn != nil && seen.races == [room.code] && seen.seasons == ["Spring"] && seen.stables == 1)
            try await staff.call(.GET, "api/admin/users/\(UUID())", as: String.self, status: .notFound)
        }
    }

    @Test func signingOutEverywhereEndsEverySessionAndKeepsTheAccount() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp(), guest = Client(app)
            let boID = try await id(me(bo)), guestID = try await guest.saved().id
            try await Identity(playerID: boID, kind: .guest, secretHash: GuestMiddleware.hash("phone")).create(on: app.db)
            let phone = Client(app)
            phone.cookie = "\(GuestMiddleware.cookie)=phone"
            #expect(try await id(me(phone)) == boID)

            let after = try #require(try await staff.call(.POST, "api/admin/users/\(boID)/signout", Empty(), as: AdminUserDetails.self))
            #expect(after.devices == 0 && after.logins.count == 1)
            for client in [bo, phone] { #expect(try await id(me(client)) == Player.visitorID) }
            #expect(try await Player.find(boID, on: app.db) != nil)
            // They could never come back.
            try await staff.call(.POST, "api/admin/users/\(guestID)/signout", Empty(), as: String.self, status: .conflict)
            #expect(try await me(guest).id == guestID)
        }
    }

    @Test func signingOutClosesThatPlayersLiveSockets() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp(), ann = try await Client(app).signedUp()
            try await app.server.start(address: .hostname("127.0.0.1", port: 0))
            let port = try #require(app.http.server.shared.localAddress?.port)
            func open(_ client: Client) async throws -> EventLoopFuture<Void> {
                let closed = app.eventLoopGroup.next().makePromise(of: Void.self)
                try await WebSocket.connect(to: "ws://127.0.0.1:\(port)/api/lobby/live", headers: ["Cookie": try #require(client.cookie)],
                                            on: app.eventLoopGroup) { ws in ws.onClose.cascade(to: closed) }.get()
                return closed.futureResult
            }
            let boClosed = try await open(bo), annClosed = try await open(ann)
            while app.liveSockets.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
            try await staff.call(.POST, "api/admin/users/\(id(me(bo)))/signout", Empty(), as: AdminUserDetails.self)
            try await boClosed.get()
            while app.liveSockets.count > 1 { try await Task.sleep(for: .milliseconds(5)) }
            #expect(app.liveSockets.count == 1, "another player's stays open")
            await app.liveSockets.closeAll()
            try await annClosed.get()
            await app.server.shutdown()
        }
    }

    @Test func anAdminDeletesAPlayer() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), boss = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), guest = Client(app)
            let staffMe = try await me(staff), bossMe = try await me(boss), boMe = try await me(bo), guestMe = try await guest.saved()
            try await Player.query(on: app.db).filter(\.$id == id(bossMe)).set(\.$role, to: .admin).update()
            func delete(_ target: MeResponse, as client: Client, typed: String? = nil, _ status: HTTPStatus) async throws {
                try await client.call(.DELETE, "api/admin/users/\(target.id)", RenameRequest(name: typed ?? target.name), as: String.self, status: status)
            }
            try await delete(bossMe, as: boss, .conflict)
            try await delete(boMe, as: boss, typed: "Someone else", .badRequest)
            let room = try #require(try await bo.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await delete(boMe, as: boss, .conflict)
            #expect(try await Player.find(id(boMe), on: app.db)?.name == boMe.name)

            try await boss.call(.POST, "api/admin/races/\(room.code)/stop", Empty(), as: String.self, status: .noContent)
            try await delete(boMe, as: boss, .noContent)
            try await delete(guestMe, as: boss, .noContent)
            try await delete(staffMe, as: boss, .noContent)
            for target in [boMe, guestMe, staffMe] {
                #expect(try await Player.find(id(target), on: app.db)?.name == AccountDeletion.name)
                try await delete(target, as: boss, .notFound)
            }
            #expect(try await id(me(bo)) == Player.visitorID)
            let log = try #require(try await boss.call(.GET, "api/admin/actions", as: AdminLogPage.self)).actions
            #expect(log.map(\.kind) == [.deletePlayer, .deletePlayer, .deletePlayer, .endRace])
            #expect(log.allSatisfy { !$0.did.contains(boMe.name) && !$0.did.contains(staffMe.name) }, "a deleted player's name isn't kept")
        }
    }

    @Test func anAdminRenamesByTheUsualRules() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp(), boID = try await me(bo).id
            func rename(_ name: String, _ status: HTTPStatus = .ok) async throws -> String? {
                try await staff.call(.PUT, "api/admin/users/\(boID)/name", RenameRequest(name: name), as: AdminUserDetails.self, status: status)?.user.name
            }
            for bad in ["", "   ", String(repeating: "x", count: 25)] { _ = try await rename(bad, .badRequest) }
            #expect(try await rename("  Bo Better ") == "Bo Better")
            #expect(try await me(bo).name == "Bo Better")
            let log = try #require(try await staff.call(.GET, "api/admin/actions", as: AdminLogPage.self)).actions
            #expect(log.count == 1 && log[0].did.hasSuffix(" to Bo Better") && log[0].targetID == boID)
        }
    }

    @Test func aLoginIsRemovedButNeverTheLast() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp()
            let boID = try await id(me(bo))
            func logins(_ player: UUID) async throws -> [AdminUserDetails.Login] {
                try #require(try await staff.call(.GET, "api/admin/users/\(player)", as: AdminUserDetails.self)).logins
            }
            func remove(_ login: String, of player: UUID, _ status: HTTPStatus = .ok) async throws -> [String]? {
                try await staff.call(.DELETE, "api/admin/users/\(player)/logins/\(login)", as: AdminUserDetails.self, status: status)?.logins.map(\.kind)
            }
            let google = try #require(try await logins(boID).first)
            _ = try await remove(google.id, of: boID, .conflict)
            let staffID = try await id(me(staff))
            for (key, player) in [("a", boID), ("b", boID), ("s", staffID)] {
                try await Passkey(id: key, playerID: player, publicKey: [1], signCount: 0).create(on: app.db)
            }
            _ = try await remove("s", of: boID, .notFound)
            #expect(try await remove("a", of: boID) == ["Google", "Passkey"])
            #expect(try await remove(google.id, of: boID) == ["Passkey"])
            _ = try await remove("b", of: boID, .conflict)
        }
    }

    // MARK: Settings

    @Test func theTableCoversEveryKeyWithADefaultInRange() {
        #expect(Setting.all.count == SettingKey.allCases.count && Set(Setting.all.map(\.key)).count == SettingKey.allCases.count)
        for setting in Setting.all { #expect(setting.problem(with: setting.standard) == nil, "\(setting.key)") }
    }

    /// The browser's fallbacks, for when it can't reach the server.
    @Test func theBrowsersFallbacksMatchTheDefaults() async throws {
        let app = try await Application.make(.testing)
        let script = try String(contentsOfFile: app.directory.publicDirectory + "js/site.js", encoding: .utf8)
        try await app.asyncShutdown()
        let block = try #require(script.firstMatch(of: /const FALLBACK = (\{[^}]*\});/)?.1)
        let fallback = try JSONDecoder().decode([String: SettingValue].self, from: Data(block.utf8))
        #expect(fallback == SiteSettings().values)
    }

    @Test func settingsAreCheckedSavedAndReset() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), name = try await me(staff).name
            let bad: [[String: SettingValue?]] = [
                ["abandonAfter": .number(0)], ["abandonAfter": .number(121)], ["abandonAfter": .number(1.5)], ["abandonAfter": .choice("5")],
                ["playback": .choice("slow")], ["playback": .number(1)], ["nothing": .number(1)],
                ["turnTimer": .number(700)], ["turnTimerMax": .number(10)], ["roundPause": .number(61)],
                // One bad change refuses the good one with it.
                ["holdLimit": .number(30), "weatherBanner": .number(0)],
            ]
            for changes in bad { _ = try await set(staff, changes, status: .badRequest) }
            #expect(try await SavedSetting.query(on: app.db).count() == 0)
            #expect(app.siteSettings.values == SiteSettings().values)

            let rows = try #require(try await set(staff, ["turnTimer": .number(45), "runawayPause": .number(0.4), "playback": .choice("steps")]))
            let timer = try #require(rows.first { $0.key == .turnTimer })
            #expect(timer.value == .number(45) && timer.standard == .number(20) && timer.changedBy == name && timer.changedAt != nil)
            #expect(rows.first { $0.key == .holdLimit }?.changedBy == nil)

            // Everyone's browser reads them, and a restart loads them.
            let open = try #require(try await Client(app).call(.GET, "api/settings", as: [String: SettingValue].self))
            #expect(open["turnTimer"] == .number(45) && open["runawayPause"] == .number(0.4) && open["playback"] == .choice("steps") && open["bookTimer"] == .number(5))
            try await SavedSetting(key: .holdLimit, value: "9999", by: nil).create(on: app.db)
            let restarted = SiteSettings()
            try await restarted.load(on: app.db, logger: app.logger)
            #expect(restarted.values == app.siteSettings.values, "a saved value out of range is ignored")

            let reset = try #require(try await set(staff, ["turnTimer": nil]))
            #expect(reset.first { $0.key == .turnTimer }?.value == .number(20) && reset.first { $0.key == .turnTimer }?.changedBy == nil)
            #expect(try await SavedSetting.find("turnTimer", on: app.db) == nil)
        }
    }

    @Test func hostsRacesUseTheSettings() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), ann = Client(app)
            _ = try await set(staff, ["turnTimerMax": .number(60), "bookTimer": .number(8), "roundPause": .number(20), "roundPauseMax": .number(20)])
            try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, turnTimer: 61), status: .badRequest)
            try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, roundPause: 21), status: .badRequest)
            let rules = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, byTheBook: true))).rules
            #expect(rules.turnTimer == 8 && rules.roundPause == 20)
        }
    }

    @Test func aRaceUnderWayFollowsAServerSettingChange() async throws {
        let clock = ManualClock()
        try await withApp(clock: clock) { app in
            let staff = try await Client(app).admin(), ann = Client(app), bo = Client(app)
            _ = try await set(staff, ["abandonAfter": .number(2), "pausesPerPlayer": .number(1), "pauseLength": .number(3)])
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach, turnTimer: 600)))
            let base = "api/rooms/\(room.code)"
            try await bo.call(.POST, "\(base)/join", Empty())
            try await ann.call(.POST, "\(base)/start", Empty())

            #expect(try await ann.call(.POST, "\(base)/pause", Empty())?.pausesLeft == 0)
            await clock.advance(by: 3 * 60 - 1)
            #expect(try await ann.call(.GET, base)?.pause != nil)
            await clock.advance(by: 2)
            #expect(try await ann.call(.GET, base)?.pause == nil)
            try await ann.call(.POST, "\(base)/pause", Empty(), status: .conflict)

            // Raised while the old time was already running.
            _ = try await set(staff, ["abandonAfter": .number(4)])
            await clock.advance(by: 4 * 60 - 10)
            #expect(try await ann.call(.GET, base)?.members.allSatisfy { $0.left != true } == true)
            await clock.advance(by: 20)
            #expect(try await ann.call(.GET, base)?.members.allSatisfy { $0.left == true } == true)
        }
    }

    @Test func aNewRoomHoldsForTheSettingsTime() async throws {
        let clock = ManualClock(), prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
        let room = Room(code: "HOLD09", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 2, roundPause: 0), seed: 1, store: nil, clock: clock,
                        settings: SiteSettings([.holdLimit: .number(7)]))
        try await room.join(Member(id: "p2", name: "P2"))
        for p: PlayerID in ["p1", "p2"] { await room.listen(UUID(), player: p) { _ in } }
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants { try await room.prepare(prep, for: e.faction, by: e.owner) }
        await clock.advance(by: 6.9)
        #expect(await room.view(for: "p1", since: nil).timerLeft == nil)
        await clock.advance(by: 0.2)
        #expect(await room.view(for: "p1", since: nil).timerLeft != nil)
    }
}

@Suite struct AdminLogTests {
    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func log(_ client: Client, _ query: String = "") async throws -> AdminLogPage {
        try #require(try await client.call(.GET, "api/admin/actions\(query.isEmpty ? "" : "?" + query)", as: AdminLogPage.self))
    }

    @Test func eachAdminActionIsKeptInTheDatabaseWithWhoAndWhat() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp()
            let staffMe = try #require(try await staff.call(.GET, "api/me", as: MeResponse.self))
            let boMe = try #require(try await bo.call(.GET, "api/me", as: MeResponse.self)), boID = boMe.id
            try await staff.call(.PUT, "api/admin/users/\(boID)/role", RoleRequest(role: .admin), as: AdminUserDetails.self)
            try await staff.call(.PUT, "api/admin/users/\(boID)/name", RenameRequest(name: "Bo Better"), as: AdminUserDetails.self)
            try await staff.call(.POST, "api/admin/users/\(boID)/signout", Empty(), as: AdminUserDetails.self)
            try await staff.call(.POST, "api/admin/users/\(boID)/recovery", NewRecoveryLink(removePasskeys: true), as: MadeRecoveryLink.self)
            try await staff.call(.DELETE, "api/admin/users/\(boID)/recovery", as: AdminUserDetails.self)
            try await staff.call(.PUT, "api/admin/settings", SettingsChange(changes: ["turnTimer": .number(30)]), as: [SettingView].self)
            let room = try #require(try await Client(app).withPlayer().call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await staff.call(.POST, "api/admin/races/\(room.code)/stop", Empty(), as: String.self, status: .noContent)

            let page = try await log(staff)
            #expect(page.actions.map(\.kind) == [.endRace, .setting, .cancelRecoveryLink, .recoveryLink, .signOut, .rename, .role])
            #expect(page.actions.allSatisfy { $0.by == staffMe.name && $0.byID == staffMe.id })
            #expect(page.actions.map(\.did) == [
                "ended race \(room.code)", "changed Turn timer from 20 seconds to 30 seconds", "cancelled the recovery link for Bo Better",
                "made a recovery link for Bo Better, which removes their old passkeys", "signed Bo Better out everywhere",
                "renamed \(boMe.name) to Bo Better", "changed Bo Better's role from regular to admin",
            ])
            #expect(page.actions[0].race == room.code && page.actions[2].targetID == boID && page.next == nil)
            #expect(try await log(staff, "group=settings").actions.map(\.kind) == [.setting])
            #expect(try await log(staff, "group=races").actions.map(\.kind) == [.endRace])
            #expect(try await log(staff, "player=\(boID)").actions.count == 5)
            #expect(try await AdminAction.query(on: app.db).count() == 7, "in the database, so a restart keeps it")
        }
    }

    @Test func theLogPagesNewestFirst() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin()
            let me = try #require(try await staff.call(.GET, "api/me", as: MeResponse.self))
            let id = try #require(UUID(uuidString: me.id))
            for i in 0..<5 {
                let action = AdminAction(admin: id, kind: .endRace, race: "R\(i)")
                try await action.create(on: app.db)
                // Finer than the microseconds SQLite reads back, as clocks on Linux are.
                action.at = Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(i) + 0.000_000_7)
                try await action.update(on: app.db)
            }
            let first = try await log(staff, "limit=2")
            #expect(first.actions.count == 2)
            let next = try #require(first.next)
            let second = try await log(staff, "limit=2&before=\(next)")
            let last = try #require(second.next)
            let third = try await log(staff, "limit=2&before=\(last)")
            let all = (first.actions + second.actions + third.actions).map(\.race)
            #expect(third.next == nil && Set(all) == Set((0..<5).map { "R\($0)" }) && all.count == 5)
        }
    }

    @Test func anAdminsHandOverIsLoggedButAHostsIsNot() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app), cy = try await Client(app).admin()
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach)))
            let base = "api/rooms/\(room.code)", annID = room.you
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            for e in setup.entrants {
                try await (e.owner == annID ? ann : bo).call(.POST, "\(base)/prepare", PrepareRequest(
                    faction: e.faction, preparation: Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)))
            }
            try await ann.call(.POST, "\(base)/handover", HandOverRequest(player: boID))
            #expect(try await log(cy).actions.isEmpty)
            try await cy.call(.POST, "\(base)/handover", HandOverRequest(player: annID))
            let entry = try #require(try await log(cy).actions.first)
            #expect(entry.kind == .handOver && entry.race == room.code && entry.targetID == annID)
            #expect(entry.did.hasPrefix("handed ") && entry.did.hasSuffix("'s chariots to a bot in race \(room.code)"))
        }
    }

    @Test func deletingAPlayerTakesTheirNamesOutOfTheLog() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), bo = try await Client(app).signedUp()
            let boID = try #require(try await bo.call(.GET, "api/me", as: MeResponse.self)).id
            try await staff.call(.PUT, "api/admin/users/\(boID)/name", RenameRequest(name: "Bo Better"), as: AdminUserDetails.self)
            try await staff.call(.PUT, "api/admin/users/\(boID)/name", RenameRequest(name: "Bo Best"), as: AdminUserDetails.self)
            try await bo.call(.DELETE, "api/me", as: String.self, status: .noContent)
            let dids = try await log(staff).actions.map(\.did)
            #expect(dids == ["renamed \(AccountDeletion.name)", "renamed \(AccountDeletion.name)"])
        }
    }
}
