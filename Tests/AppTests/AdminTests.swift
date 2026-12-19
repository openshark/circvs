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

    @Test func aRoleOrTheDomainMakesAnAdminButNeverAGuest() async throws {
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
            // No admin domain, no domain admins.
            app.adminDomain = ""
            #expect(try await !me(staff).admin)
            #expect(try await me(member).admin)
        }
    }

    @Test func everyAdminRouteRefusesOthersAndSavesNoPlayer() async throws {
        try await withApp { app in
            let member = try await Client(app).signedUp()
            let before = try await Player.query(on: app.db).count()
            let routes = app.routes.all.filter { $0.path.map(\.description).starts(with: ["api", "admin"]) }
            #expect(routes.count >= 9)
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
                try await client.call(.PUT, "api/admin/users/\(id)/role", RoleRequest(role: role), as: AdminUser.self, status: status)
            }
            #expect(try await role(staff, boID, .admin)?.admin == .role)
            #expect(try await me(bo).admin)
            // Not your own, not a domain admin's, not a guest's.
            _ = try await role(bo, boID, .regular, .conflict)
            _ = try await role(bo, staffID, .regular, .conflict)
            _ = try await role(bo, guestID, .admin, .conflict)
            _ = try await role(bo, UUID().uuidString, .admin, .notFound)

            let list = try #require(try await staff.call(.GET, "api/admin/users", as: AdminUsers.self))
            #expect(list.total == 2 && Set(list.users.map(\.id.uuidString)) == [staffID, boID], "no guests")
            let own = try #require(list.users.first { $0.you })
            #expect(own.admin == .domain && own.emailDomain == app.adminDomain && own.logins == ["Google"] && own.role == .regular)
            let name = try await me(bo).name.lowercased()
            #expect(try await staff.call(.GET, "api/admin/users?name=\(name)", as: AdminUsers.self)?.users.map(\.id.uuidString) == [boID])

            #expect(try await role(staff, boID, .regular)?.admin == nil)
            #expect(try await !me(bo).admin)
        }
    }

    @Test func aDeletedAccountLosesItsRole() async throws {
        try await withApp { app in
            let bo = try await Client(app).signedUp(), boID = try await id(me(bo))
            try await Player.query(on: app.db).filter(\.$id == boID).set(\.$role, to: .admin).update()
            try await bo.call(.DELETE, "api/me", as: String.self, status: .noContent)
            #expect(try await Player.find(boID, on: app.db)?.role == .regular)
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
