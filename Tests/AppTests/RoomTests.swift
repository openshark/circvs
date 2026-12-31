@testable import App
import Fluent
@testable import RaceEngine
import Testing
import VaporTesting

/// A browser: keeps the guest cookie the server issues.
final class Client: @unchecked Sendable {
    let app: Application
    var cookie: String?

    init(_ app: Application) { self.app = app }

    @discardableResult
    func call<T: Decodable>(_ method: HTTPMethod, _ path: String, _ body: (some Encodable)? = Optional<String>.none,
                            as: T.Type = RoomView.self, status: HTTPStatus? = .ok) async throws -> T? {
        var result: T?
        try await app.testing().test(method, path, beforeRequest: { req in
            if let cookie { req.headers.replaceOrAdd(name: .cookie, value: cookie) }
            if let body { try req.content.encode(body, as: .json) }
        }, afterResponse: { res async throws in
            if let set = res.headers.setCookie?[GuestMiddleware.cookie] { self.cookie = "\(GuestMiddleware.cookie)=\(set.string)" }
            if let status { #expect(res.status == status, "\(method) \(path): \(res.body.string)") }
            if res.status == .ok, T.self != String.self { result = try res.content.decode(T.self) }
        })
        return result
    }
}

extension Client {
    /// Looking doesn't make a player; the first write does.
    @discardableResult
    func saved(_ name: String = "P" + UUID().uuidString.prefix(12)) async throws -> MeResponse {
        try #require(try await call(.PATCH, "api/me", RenameRequest(name: name), as: MeResponse.self))
    }

    func withPlayer() async throws -> Client {
        try await saved()
        return self
    }

    /// A guest with a Google login attached, as seasons and stables require.
    func signedUp() async throws -> Client {
        let me = try await saved()
        try await Identity(playerID: try #require(UUID(uuidString: me.id)), kind: .google, secretHash: UUID().uuidString).create(on: app.db)
        return self
    }

    /// Signed up, with the admin role.
    @discardableResult
    func admin() async throws -> Client {
        _ = try await signedUp()
        let me = try #require(try await call(.GET, "api/me", as: MeResponse.self)), id = try #require(UUID(uuidString: me.id))
        try await Player.query(on: app.db).filter(\.$id == id).set(\.$role, to: .admin).update()
        return self
    }
}

struct Empty: Encodable {}

@Suite struct RoomTests {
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

    @Test func guestCookieKeepsThePlayer() async throws {
        try await withApp { app in
            let ann = Client(app)
            let first = try await ann.saved()
            let again = try await ann.call(.GET, "api/me", as: MeResponse.self)
            #expect(first.id == again?.id)
            let renamed = try await ann.call(.PATCH, "api/me", RenameRequest(name: "Ann"), as: MeResponse.self)
            #expect(renamed?.name == "Ann" && renamed?.id == first.id)
            #expect(try await Client(app).call(.GET, "api/me", as: MeResponse.self)?.id != first.id)
        }
    }

    @Test func twoPlayersRaceOnline() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            let base = "api/rooms/\(room.code)"
            #expect(room.phase == .lobby && room.members.count == 1)

            try await bo.call(.POST, "\(base)/start", Empty(), status: .forbidden)
            try await ann.call(.POST, "\(base)/start", Empty(), status: .conflict)
            let joined = try #require(try await bo.call(.POST, "\(base)/join", Empty()))
            #expect(joined.members.count == 2)
            try await Client(app).call(.POST, "\(base)/join", Empty(), status: .conflict)

            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            #expect(setup.entrants.count == 8)
            let annID = room.host, boID = joined.you
            let annFactions = setup.entrants.filter { $0.owner == annID }.map(\.faction)
            let boFactions = setup.entrants.filter { $0.owner == boID }.map(\.faction)
            #expect(annFactions.count == 4 && boFactions.count == 4)

            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            try await ann.call(.POST, "\(base)/prepare", PrepareRequest(faction: boFactions[0], preparation: prep), status: .unprocessableEntity)
            for f in annFactions { try await ann.call(.POST, "\(base)/prepare", PrepareRequest(faction: f, preparation: prep)) }
            let own = try #require(try await ann.call(.GET, base)?.setup)
            #expect(Set(own.yours.keys) == Set(annFactions.map(\.rawValue)))
            let hidden = try #require(try await bo.call(.GET, base)?.setup)
            #expect(hidden.yours.isEmpty)
            #expect(Set(hidden.waitingFor) == Set(boFactions))
            for f in boFactions { try await bo.call(.POST, "\(base)/prepare", PrepareRequest(faction: f, preparation: prep)) }

            let racing = try #require(try await ann.call(.GET, base))
            #expect(racing.phase == .racing)
            let annSpeeds = Dictionary(uniqueKeysWithValues: annFactions.map { ($0.rawValue, 0) })
            try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: [boFactions[0].rawValue: 0]), as: RaceView.self,
                               status: .unprocessableEntity)
            try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: annSpeeds), as: RaceView.self)
            let boSpeeds = Dictionary(uniqueKeysWithValues: boFactions.map { ($0.rawValue, 0) })
            let view = try #require(try await bo.call(.POST, "\(base)/orders", OrdersRequest(speeds: boSpeeds), as: RaceView.self))
            let mover = try #require(view.stage.faction)
            #expect(view.order == [mover])
            #expect(view.events.allSatisfy { if case .turnStarted(_, let order) = $0 { order.isEmpty } else { true } })
            let (owner, other) = annFactions.contains(mover) ? (ann, bo) : (bo, ann)
            try await other.call(.POST, "\(base)/begin", BeginRequest(strain: false), as: RaceView.self, status: .forbidden)
            try await owner.call(.POST, "\(base)/begin", BeginRequest(strain: false), as: RaceView.self)
        }
    }

    @Test func theHostFillsSeatsWithBotsThatPlayThemselves() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 3, teams: .oneEach)))
            let base = "api/rooms/\(room.code)"
            try await bo.call(.POST, "\(base)/bots", BotRequest(kind: .brawler), status: .forbidden)
            try await ann.call(.POST, "\(base)/bots", BotRequest(kind: .holding), status: .badRequest)
            try await ann.call(.POST, "\(base)/bots", BotRequest(kind: .steady))
            let full = try #require(try await ann.call(.POST, "\(base)/bots", BotRequest(kind: .steady)))
            #expect(full.members.dropFirst().allSatisfy { $0.bot == .steady && $0.theme != nil && $0.name.hasPrefix("*") })
            try await ann.call(.POST, "\(base)/bots", BotRequest(kind: .veteran), status: .conflict)
            let one = try #require(try await ann.call(.POST, "\(base)/bots/remove", BotRequest(id: full.members[2].id)))
            #expect(one.members.count == 2)

            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let annFaction = try #require(setup.entrants.first { $0.owner == room.host }).faction
            #expect(setup.waitingFor == [annFaction])
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            try await ann.call(.POST, "\(base)/prepare", PrepareRequest(faction: annFaction, preparation: prep))
            let view = try #require(try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: [annFaction.rawValue: 4]), as: RaceView.self))
            #expect(view.stage.faction == annFaction)
            #expect(view.stage.kind == "awaitingStart")
        }
    }

    @Test func timedOutDecisionsAreTakenForThePlayerWhoGoesAway() async throws {
        let clock = ManualClock()
        try await withApp(clock: clock) { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach, turnTimer: 1)))
            let base = "api/rooms/\(room.code)"
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in setup.entrants {
                try await (e.owner == boID ? bo : ann).call(.POST, "\(base)/prepare", PrepareRequest(faction: e.faction, preparation: prep))
            }
            try await bo.call(.POST, "\(base)/timeout", BotRequest(kind: .veteran))
            try await bo.call(.POST, "\(base)/timeout", BotRequest(kind: .holding), status: .badRequest)
            let annFaction = try #require(setup.entrants.first { $0.owner == room.host }).faction
            let ordered = try #require(try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: [annFaction.rawValue: 4]), as: RaceView.self))
            #expect(ordered.stage.kind == "orders")
            #expect(try await ann.call(.GET, base)?.timerLeft ?? 0 > 0)

            await clock.advance(by: 1.3)
            let late = try #require(try await ann.call(.GET, base))
            #expect(late.race?.stage.kind != "orders")
            #expect(late.members.first { $0.id == boID }?.timeouts == 1)

            await clock.advance(by: 3.5)
            let away = try #require(try await ann.call(.GET, base))
            #expect(away.members.first { $0.id == boID }?.away == true)
            #expect(away.race?.auto.isEmpty == false, "auto-decided moves are marked so the owner's screen plays them")
            let back = try #require(try await bo.call(.POST, "\(base)/back", Empty()))
            #expect(back.members.first { $0.id == boID }?.away == nil)
        }
    }

    /// Every action gives a fresh timer: an undo or a plotted step restarts it, and a wait left from an
    /// earlier start of the same decision does not cut the new one short.
    @Test func undoAndPlottingRestartTheTimer() async throws {
        let clock = ManualClock()
        try await withApp(clock: clock) { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, undo: true, teams: .oneEach, turnTimer: 2)))
            let base = "api/rooms/\(room.code)"
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in setup.entrants {
                try await (e.owner == boID ? bo : ann).call(.POST, "\(base)/prepare", PrepareRequest(faction: e.faction, preparation: prep))
            }
            for e in setup.entrants {
                try await (e.owner == boID ? bo : ann).call(.POST, "\(base)/orders", OrdersRequest(speeds: [e.faction.rawValue: 12]), as: RaceView.self)
            }
            let mover = try #require(try await ann.call(.GET, base)?.race?.stage.faction)
            let ownerID = setup.entrants.first { $0.faction == mover }!.owner
            let owner = ownerID == boID ? bo : ann
            let moving = { (v: RoomView) in v.race?.stage.kind == "moving" && v.race?.stage.faction == mover }
            let timeouts = { (v: RoomView) in v.members.first { $0.id == ownerID }?.timeouts }

            try await owner.call(.POST, "\(base)/begin", BeginRequest(strain: false), as: RaceView.self)
            try await owner.call(.POST, "\(base)/commit", PathRequest(path: [.forward]), as: RaceView.self)
            await clock.advance(by: 1.2)
            // Back to the decision the first timer ran on; that timer's wait ends at 2s and must not count.
            try await owner.call(.POST, "\(base)/undo", Empty(), as: RaceView.self)
            await clock.advance(by: 1.3)
            let undone = try #require(try await ann.call(.GET, base))
            #expect(moving(undone) && timeouts(undone) == nil)

            // Plotting a step is activity: the timer starts over.
            try await owner.call(.POST, "\(base)/preview", PathRequest(path: [.forward]), as: RaceView.self)
            #expect(try #require(try await ann.call(.GET, base)?.timerLeft) > 1.5)
            await clock.advance(by: 1.2)
            let plotted = try #require(try await ann.call(.GET, base))
            #expect(moving(plotted) && timeouts(plotted) == nil)

            await clock.advance(by: 1.3)
            let late = try #require(try await ann.call(.GET, base))
            #expect(!moving(late) && timeouts(late) == 1)
        }
    }

    /// "I'm back" starts the decision's timer afresh, without the old one firing early.
    @Test func comingBackGivesAFullTimer() async throws {
        let ann = Member(id: "p1", name: "P1"), clock = ManualClock()
        let room = Room(code: "BACK01", track: Tracks.oval, host: ann, seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 2), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        #expect(await room.view(for: "p1", since: nil).race?.stage.kind == "orders")
        await clock.advance(by: 1.2)
        try await room.back("p1")
        await clock.advance(by: 1.3)
        let view = await room.view(for: "p1", since: nil)
        #expect(view.race?.stage.kind == "orders")
        #expect(view.members.allSatisfy { $0.timeouts == nil })
    }

    @Test func aRematchStartsWithNobodyAway() async throws {
        let away = Member(id: "p1", name: "P1", onTimeout: .steady, timeouts: 2, away: true)
        let room = Room(code: "AWAY01", track: Tracks.oval, host: away, seats: 2, rules: RaceRules(), seed: 1, store: nil)
        try await room.join(Member(id: "p2", name: "P2", timeouts: 3, away: true))
        for m in await room.members {
            #expect(m.away == nil && m.timeouts == nil)
        }
        #expect(await room.members.first?.onTimeout == .steady)
    }

    @Test func emptyLanesFillWithRandomBots() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach, fillLanes: true)))
            let base = "api/rooms/\(room.code)"
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            let started = try #require(try await ann.call(.POST, "\(base)/start", Empty()))
            let setup = try #require(started.setup)
            #expect(setup.entrants.count == 8)
            #expect(Set(setup.entrants.map(\.lane)).count == 8)
            let fillers = started.members.filter { $0.filler == true }
            #expect(fillers.count == 6 && fillers.allSatisfy { $0.bot.map(BotKind.presets.contains) == true })
            #expect(Set(fillers.map(\.name)).count == 6)
            let humans = setup.entrants.filter { [room.host, boID].contains($0.owner) }.map(\.faction)
            #expect(Set(setup.waitingFor) == Set(humans))
        }
    }

    @Test func quickRaceStartsWithAnyNumberOfPlayersAndBotsTakeTheRest() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let asked = CreateRoomRequest(seats: 2, teams: .equal, fillLanes: false, quick: true)
            let room = try #require(try await ann.call(.POST, "api/rooms", asked))
            #expect(room.seats == 8 && room.rules.quick && room.rules.teams == .oneEach && room.rules.fillLanes)
            let base = "api/rooms/\(room.code)"
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            try await bo.call(.POST, "\(base)/leave", Empty(), as: String.self, status: .noContent)
            let started = try #require(try await ann.call(.POST, "\(base)/start", Empty()))
            let setup = try #require(started.setup)
            #expect(setup.entrants.count == 8 && setup.entrants.filter { $0.owner == room.host }.count == 1)
            #expect(!setup.entrants.contains { $0.owner == boID })
            #expect(started.members.filter { $0.filler == true }.count == 7)
        }
    }

    @Test func firstRaceStartsAtOnceWithTheNewcomerInAnInnerLane() async throws {
        try await withApp { app in
            let ann = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(ruleset: .advanced, turnTimer: 30, firstRace: true)))
            #expect(room.phase == .setup && room.rules == .guided && room.rules.ruleset == .standard && room.rules.turnTimer == nil)
            #expect(room.members.compactMap(\.bot) == RaceRules.firstRaceBots)
            let setup = try #require(room.setup)
            #expect(setup.entrants.first { $0.owner == room.host }?.lane == 3)
            #expect(Set(setup.entrants.map(\.lane)) == [2, 3, 4, 5])
            let starts = Set(Tracks.oval.startPositions.map { [$0.lane, $0.car, $0.team] })
            #expect(setup.entrants.allSatisfy { starts.contains([$0.lane, $0.car, $0.team]) })
            #expect(setup.waitingFor.count == 1)
        }
    }

    @Test func withoutBotsFillingLanesTheHostCannotStartAlone() async throws {
        try await withApp { app in
            let ann = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach)))
            try await ann.call(.POST, "api/rooms/\(room.code)/start", Empty(), status: .conflict)
        }
    }

    @Test(arguments: [WalkAway.bot, .retire])
    func aPlayerWhoLeavesMidRaceIsHandledByTheHostsChoice(walkAway: WalkAway) async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach, walkAway: walkAway)))
            let base = "api/rooms/\(room.code)"
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            let annFaction = try #require(setup.entrants.first { $0.owner == room.host }).faction
            let boFaction = try #require(setup.entrants.first { $0.owner == boID }).faction
            try await ann.call(.POST, "\(base)/prepare", PrepareRequest(faction: annFaction, preparation: prep))
            try await bo.call(.POST, "\(base)/leave", Empty(), as: String.self, status: .noContent)
            let left = try #require(try await ann.call(.GET, base))
            #expect(left.phase == .racing)
            #expect(left.members.first { $0.id == boID }?.left == true)
            let view = try #require(try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: [annFaction.rawValue: 4]), as: RaceView.self))
            let boChariot = try #require(view.chariots.first { $0.faction == boFaction })
            #expect((boChariot.status == .flipped) == (walkAway == .retire))
            #expect(view.stage.faction == annFaction)
        }
    }

    @Test func aSpectatorWatchesWithoutSeeingSecretsOrActing() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app), cy = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 3)))
            let base = "api/rooms/\(room.code)"
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            try await cy.call(.POST, "\(base)/join", Empty(), status: .conflict)

            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            let annFactions = setup.entrants.filter { $0.owner == room.host }.map(\.faction)
            let boFactions = setup.entrants.filter { $0.owner == boID }.map(\.faction)
            for f in annFactions { try await ann.call(.POST, "\(base)/prepare", PrepareRequest(faction: f, preparation: prep)) }
            let watching = try #require(try await cy.call(.GET, base))
            #expect(!watching.members.contains { $0.id == watching.you })
            #expect(watching.setup?.yours.isEmpty == true)
            try await cy.call(.POST, "\(base)/prepare", PrepareRequest(faction: boFactions[0], preparation: prep), status: .unprocessableEntity)
            for f in boFactions { try await bo.call(.POST, "\(base)/prepare", PrepareRequest(faction: f, preparation: prep)) }

            try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: Dictionary(uniqueKeysWithValues: annFactions.map { ($0.rawValue, 3) })),
                               as: RaceView.self)
            let orders = try #require(try await cy.call(.GET, base)?.race)
            #expect(orders.stage.kind == "orders" && orders.written.isEmpty)
            try await cy.call(.POST, "\(base)/orders", OrdersRequest(speeds: [boFactions[0].rawValue: 0]), as: RaceView.self,
                              status: .unprocessableEntity)

            try await bo.call(.POST, "\(base)/orders", OrdersRequest(speeds: Dictionary(uniqueKeysWithValues: boFactions.map { ($0.rawValue, 0) })),
                              as: RaceView.self)
            let racing = try #require(try await cy.call(.GET, base)?.race)
            let mover = try #require(racing.stage.faction)
            #expect(Set(racing.written.keys) == [mover.rawValue])
            try await cy.call(.POST, "\(base)/begin", BeginRequest(strain: false), as: RaceView.self, status: .forbidden)
        }
    }

    @Test(arguments: [true, false])
    func plainStepsCanBeUndoneUntilSomethingElseHappens(allowed: Bool) async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, undo: allowed)))
            #expect(room.rules.undo == allowed)
            let base = "api/rooms/\(room.code)"
            try await bo.call(.POST, "\(base)/join", Empty())
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in setup.entrants {
                try await (e.owner == room.host ? ann : bo).call(.POST, "\(base)/prepare", PrepareRequest(faction: e.faction, preparation: prep))
            }
            for client in [ann, bo] {
                let mine = setup.entrants.filter { ($0.owner == room.host) == (client === ann) }
                try await client.call(.POST, "\(base)/orders", OrdersRequest(speeds: Dictionary(uniqueKeysWithValues: mine.map { ($0.faction.rawValue, 12) })), as: RaceView.self)
            }
            let start = try #require(try await ann.call(.GET, base)?.race)
            let mover = try #require(start.stage.faction)
            let owner = setup.entrants.first { $0.faction == mover }!.owner == room.host ? ann : bo
            let begun = try #require(try await owner.call(.POST, "\(base)/begin", BeginRequest(strain: false), as: RaceView.self))
            #expect(!begun.canUndo)
            let map = try await owner.call(.POST, "\(base)/reach", PathRequest(path: []), as: ReachResponse.self, status: allowed ? .ok : .forbidden)
            #expect(allowed == (map?.squares.isEmpty == false))
            let square = { (v: RaceView) in v.chariots.first { $0.faction == mover }!.team }
            let one = try #require(try await owner.call(.POST, "\(base)/commit", PathRequest(path: [.forward]), as: RaceView.self))
            guard allowed else {
                #expect(!one.canUndo)
                try await owner.call(.POST, "\(base)/undo", Empty(), as: RaceView.self, status: .forbidden)
                return
            }
            let two = try #require(try await owner.call(.POST, "\(base)/commit", PathRequest(path: [.forward]), as: RaceView.self))
            #expect(one.canUndo && two.canUndo)
            #expect(begun.finalSpends == nil && one.finalSpends == 0 && two.finalSpends == 0)
            let back = try #require(try await owner.call(.POST, "\(base)/undo", Empty(), as: RaceView.self))
            #expect(square(back) == square(one) && back.canUndo)
            let first = try #require(try await owner.call(.POST, "\(base)/undo", Empty(), as: RaceView.self))
            #expect(square(first) == square(begun) && !first.canUndo)
            try await owner.call(.POST, "\(base)/undo", Empty(), as: RaceView.self, status: .conflict)
        }
    }

    @Test func byTheBookFixesTheHouseOptionsAndAllowsNoPlotting() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let asked = CreateRoomRequest(seats: 2, undo: true, teams: .oneEach, walkAway: .bot, fillLanes: true, turnTimer: 45, byTheBook: true)
            let room = try #require(try await ann.call(.POST, "api/rooms", asked))
            #expect(room.rules == RaceRules(undo: false, teams: .byTheBook, walkAway: .book, turnTimer: 45, byTheBook: true))
            let paced = try #require(try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2, byTheBook: true)))
            #expect(paced.rules.turnTimer == 5)
            let base = "api/rooms/\(room.code)"
            try await bo.call(.POST, "\(base)/join", Empty())
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in setup.entrants {
                try await (e.owner == room.host ? ann : bo).call(.POST, "\(base)/prepare", PrepareRequest(faction: e.faction, preparation: prep))
            }
            for client in [ann, bo] {
                let mine = setup.entrants.filter { ($0.owner == room.host) == (client === ann) }
                try await client.call(.POST, "\(base)/orders", OrdersRequest(speeds: Dictionary(uniqueKeysWithValues: mine.map { ($0.faction.rawValue, 12) })), as: RaceView.self)
            }
            let start = try #require(try await ann.call(.GET, base)?.race)
            let mover = try #require(start.stage.faction)
            let owner = setup.entrants.first { $0.faction == mover }!.owner == room.host ? ann : bo
            try await owner.call(.POST, "\(base)/begin", BeginRequest(strain: false), as: RaceView.self)
            try await owner.call(.POST, "\(base)/preview", PathRequest(path: [.forward]), as: RaceView.self, status: .forbidden)
            try await owner.call(.POST, "\(base)/reach", PathRequest(path: []), as: ReachResponse.self, status: .forbidden)
            try await owner.call(.POST, "\(base)/commit", PathRequest(path: [.forward, .forward]), as: RaceView.self, status: .forbidden)
            let one = try #require(try await owner.call(.POST, "\(base)/commit", PathRequest(path: [.forward]), as: RaceView.self))
            #expect(!one.canUndo)
        }
    }

    @Test func clientErrorsAreLoggedWithinABudget() async throws {
        try await withApp { app in
            let ann = Client(app)
            let report = ClientErrorReport(message: "boom", kind: "uncaught", stack: "at x", page: "/r/ABC", race: "ABC", version: 3)
            for _ in 0..<20 { try await ann.call(.POST, "api/client-errors", report, as: String.self, status: .noContent) }
            try await ann.call(.POST, "api/client-errors", report, as: String.self, status: .tooManyRequests)
            try await Client(app).withPlayer().call(.POST, "api/client-errors", report, as: String.self, status: .noContent)
        }
    }

    @Test func anAdminListsPausesAndEndsRaces() async throws {
        try await withApp { app in
            let ann = Client(app), cy = try await Client(app).admin()
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            let list = try #require(try await cy.call(.GET, "api/admin/races", as: [AdminRace].self))
            let race = try #require(list.first { $0.summary.code == room.code })
            #expect(race.waitingOn.contains("host to start"))
            try await cy.call(.POST, "api/admin/races/\(room.code)/pause", as: String.self, status: .conflict)
            try await cy.call(.POST, "api/admin/races/\(room.code)/stop", as: String.self, status: .noContent)
            try await ann.call(.GET, "api/rooms/\(room.code)", status: .notFound)
        }
    }

    @Test func requestsForWhatIsntThereAreRefused() async throws {
        try await withApp { app in
            let ann = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach)))
            let base = "api/rooms/\(room.code)"
            try await ann.call(.POST, "\(base)/bots", BotRequest(kind: .steady))
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let mine = try #require(setup.entrants.first { $0.owner == room.you }).faction
            let race = try #require(try await ann.call(.POST, "\(base)/prepare", PrepareRequest(
                faction: mine, preparation: Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)))?.race)
            let absent = try #require(Faction.allCases.first { f in !race.chariots.contains { $0.faction == f } })
            try await ann.call(.POST, "\(base)/orders", OrdersRequest(speeds: [absent.rawValue: 1]), as: RaceView.self, status: .unprocessableEntity)
            #expect(try await ann.call(.GET, "\(base)?since=-1")?.race?.events.count == race.eventCount)
            #expect(try await ann.call(.GET, "\(base)?since=\(Int.max)")?.race?.events.isEmpty == true)
        }
    }

    @Test func aNameIsShortInBytesToo() async throws {
        try await withApp { app in
            let stacked = "A" + String(repeating: "\u{301}", count: 2_000)
            #expect(stacked.count == 1)
            try await Client(app).call(.PATCH, "api/me", RenameRequest(name: stacked), as: MeResponse.self, status: .badRequest)
            try await Client(app).call(.PATCH, "api/me", RenameRequest(name: "Gaius Appuleius Diocles"), as: MeResponse.self)
            #expect(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1, name: stacked).name == nil)
        }
    }

    @Test func theHostOrAnAdminHandsOverAChariotWhichItsPlayerTakesBack() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app), cy = try await Client(app).admin()
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, teams: .oneEach, walkAway: .retire)))
            let base = "api/rooms/\(room.code)", annID = room.you
            let boID = try #require(try await bo.call(.POST, "\(base)/join", Empty())).you
            try await ann.call(.POST, "\(base)/handover", HandOverRequest(player: boID), status: .conflict)
            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            for e in setup.entrants {
                try await (e.owner == annID ? ann : bo).call(.POST, "\(base)/prepare", PrepareRequest(
                    faction: e.faction, preparation: Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)))
            }
            try await bo.call(.POST, "\(base)/handover", HandOverRequest(player: annID), status: .forbidden)
            try await ann.call(.POST, "\(base)/handover", HandOverRequest(player: annID), status: .badRequest)
            // An active player's chariot gets a bot even where a leaver's retires.
            let handed = try #require(try await ann.call(.POST, "\(base)/handover", HandOverRequest(player: boID)))
            #expect(handed.members.first { $0.id == boID }?.bot == .steady)
            #expect(handed.race?.chariots.first { $0.owner == boID }?.status == .racing)
            let back = try #require(try await bo.call(.POST, "\(base)/join", Empty())?.members.first { $0.id == boID })
            #expect(back.bot == nil && back.left == nil)
            // An admin needn't be in the race, and may hand over its host's too.
            #expect(try await cy.call(.POST, "\(base)/handover", HandOverRequest(player: annID))?.members.first { $0.id == annID }?.bot == .steady)
            try await cy.call(.POST, "\(base)/stop", Empty(), as: String.self, status: .noContent)
            try await cy.call(.POST, "api/rooms/NOSUCH/stop", Empty(), as: String.self, status: .notFound)
        }
    }

    @Test func byTheBookOnlyAnAbsentPlayersChariotIsHandedOver() async throws {
        let host = Member(id: "ann", name: "Ann"), clock = ManualClock()
        let room = Room(code: "BOOK", track: Tracks.oval, host: host, seats: 2, rules: RaceRules(turnTimer: 20, byTheBook: true), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "bo", name: "Bo"))
        try await room.start(by: "ann")
        for e in try #require(await room.view(for: "ann", since: nil).setup).entrants {
            try await room.prepare(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: e.faction, by: e.owner)
        }
        await #expect(throws: Abort.self) { try await room.handOver("bo", by: "ann") }
        await #expect(throws: Abort.self) { try await room.handOver("bo", by: "cy", admin: true) }
        for _ in 0..<40 where await room.members[1].away != true { await clock.advance(by: 20) }
        #expect(await room.members[1].away == true)
        try await room.handOver("bo", by: "ann")
        #expect(await room.members[1].bot == .book)
    }

    @Test func theHostPicksTheRuleset() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, ruleset: .advanced)))
            #expect(room.rules.ruleset == .advanced)
            let base = "api/rooms/\(room.code)"
            try await bo.call(.POST, "\(base)/join", Empty())
            try await ann.call(.POST, "\(base)/start", Empty())
            #expect(try await ann.call(.GET, base)?.rules.ruleset == .advanced)
            #expect(try #require(try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2))).rules.ruleset == .standard)
        }
    }

    @Test func optionalRulesOnlyComeWithTheAdvancedGame() async throws {
        try await withApp { app in
            let advanced = try #require(try await Client(app).call(.POST, "api/rooms",
                CreateRoomRequest(seats: 2, ruleset: .advanced, optionals: [.criticalHorseHits])))
            #expect(advanced.rules.optionals == [.criticalHorseHits])
            let standard = try #require(try await Client(app).call(.POST, "api/rooms",
                CreateRoomRequest(seats: 2, optionals: [.criticalHorseHits])))
            #expect(standard.rules.optionals.isEmpty)
        }
    }

    @Test func unknownRoomIsNotFound() async throws {
        try await withApp { app in
            try await Client(app).call(.GET, "api/rooms/NOPE00", status: .notFound)
        }
    }
}

@Suite struct DemoTests {
    @Test func eachGuestHasTheirOwnDemoRace() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let ann = Client(app), bo = Client(app)
            let a = try #require(try await ann.call(.POST, "api/demo/race?seed=7", Empty(), as: RaceView.self))
            try await ann.call(.POST, "api/demo/race/orders",
                               OrdersRequest(speeds: Dictionary(uniqueKeysWithValues: a.awaitingOrders.map { ($0.rawValue, 0) })),
                               as: RaceView.self)
            try await bo.call(.GET, "api/demo/race", as: RaceView.self, status: .notFound)
            try await bo.saved()
            let b = try #require(try await bo.call(.GET, "api/demo/race", as: RaceView.self))
            #expect(b.stage.kind == "orders" && b.awaitingOrders.count == 8)
            let started = try #require(try await ann.call(.GET, "api/demo/race", as: RaceView.self))
            #expect(started.stage.kind != "orders")
            // Only drawn counters reveal their written speed.
            #expect(started.written == [started.stage.faction!.rawValue: 0])
            #expect(started.lineUp.count == 8)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}

@Suite struct RestoreTests {
    @Test func anEndedRaceKeepsItsSaveButIsNotReloaded() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let players = [Player(name: "Ann"), Player(name: "Bo")]
            for p in players { try await p.create(on: app.db) }
            let ann = players[0].id!.uuidString, bo = players[1].id!.uuidString
            let registry = RoomRegistry(store: store, directory: directory)
            let room = try await registry.create(track: Tracks.oval, host: Member(id: ann, name: "Ann"), seats: 2)
            try await registry.join(room, Member(id: bo, name: "Bo"))
            try await room.start(by: ann)
            await #expect(throws: Abort.self) { try await registry.stop(room.code, by: bo) }
            try await registry.stop(room.code, by: ann)
            await #expect(throws: Abort.self) { try await registry.stop(room.code, by: ann) }
            await store.flush()

            #expect(try await directory.current(ann) == nil)
            #expect(try await directory.current(bo) == nil)
            #expect(try await RaceRecord.find(room.code, on: app.db)?.status == "stopped")
            #expect(try await store.load(.room).map(\.0) == [room.code])
            #expect(try await RoomRegistry(store: store, directory: directory).restore() == 0)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @Test func aPlayerRacesInSeveralRacesAndTheLobbyListsWhatEachWaitsOn() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let players = [Player(name: "Ann"), Player(name: "Bo"), Player(name: "Cy")]
            for p in players { try await p.create(on: app.db) }
            let ann = players[0].id!.uuidString, bo = players[1].id!.uuidString, cy = players[2].id!.uuidString
            let registry = RoomRegistry(store: store, directory: directory)
            let first = try await registry.create(track: Tracks.oval, host: Member(id: ann, name: "Ann"), seats: 2)
            try await registry.join(first, Member(id: bo, name: "Bo"))
            let second = try await registry.create(track: Tracks.oval, host: Member(id: cy, name: "Cy"), seats: 2)
            try await registry.join(second, Member(id: ann, name: "Ann"))
            try await registry.join(second, Member(id: ann, name: "Ann"))
            try await first.start(by: ann)
            let firstCode = await first.code, secondCode = await second.code

            #expect(try await directory.races(of: ann) == [firstCode, secondCode])
            var yours = try await registry.lobby(for: ann).yours
            #expect(yours.map(\.code) == [firstCode, secondCode])
            #expect(yours.map(\.need) == [.build, nil])
            #expect(yours.map(\.status) == [.setup, .open])

            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in try #require(await first.view(for: ann, since: nil).setup).entrants where e.owner == ann {
                try await first.prepare(prep, for: e.faction, by: ann)
            }
            yours = try await registry.lobby(for: ann).yours
            #expect(yours.first?.need == nil)

            try await registry.stop(firstCode, by: ann)
            #expect(try await directory.races(of: ann) == [secondCode])
            #expect(try await registry.lobby(for: bo).yours.isEmpty)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @Test func theHostStartsOneRematchWithTheSamePlayersAndRules() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let players = [Player(name: "Ann"), Player(name: "Bo")]
            for p in players { try await p.create(on: app.db) }
            let ann = players[0].id!.uuidString, bo = players[1].id!.uuidString
            let rules = RaceRules(undo: false, teams: .oneEach)
            let registry = RoomRegistry(store: store, directory: directory)
            let room = try await registry.create(track: Tracks.oval, host: Member(id: ann, name: "Ann"), seats: 3, rules: rules)
            try await registry.join(room, Member(id: bo, name: "Bo"))
            try await room.start(by: ann)
            await #expect(throws: Abort.self) { try await registry.rematch(room, by: ann) }

            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in try #require(await room.view(for: ann, since: nil).setup).entrants {
                try await room.prepare(prep, for: e.faction, by: e.owner)
            }
            await store.flush()
            var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(.room).first).1)
            guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            race.stage = .over
            race.chariots[0].status = .finished
            race.chariots[0].finishRemaining = 1
            saved.phase = .racing(race)
            let finished = try Room(saved, store: nil)
            let results = try #require(await finished.summary.results)
            #expect(results.map(\.faction) == race.chariots.map(\.faction) && results.map(\.player) == race.chariots.map(\.owner))
            #expect(results.map(\.place) == race.chariots.indices.map { $0 == 0 ? 1 : nil })

            await #expect(throws: Abort.self) { try await registry.rematch(finished, by: bo) }
            let next = try await registry.rematch(finished, by: ann)
            let view = await next.view(for: ann, since: nil)
            #expect(view.phase == .lobby && view.host == ann && view.seats == 3 && view.rules == rules)
            #expect(view.members.map(\.id) == [ann, bo])
            #expect(await finished.view(for: bo, since: nil).rematch == next.code)
            #expect(try await registry.rematch(finished, by: ann).code == next.code)
            #expect(try await directory.current(bo) == next.code)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @Test func roomsAndDemosSurviveARestart() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db)
            let registry = RoomRegistry(store: store)
            let room = try await registry.create(track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 2)
            try await room.join(Member(id: "bo", name: "Bo"))
            try await room.start(by: "ann")
            let before = await room.view(for: "ann", since: nil)

            let demos = DemoRaces(store: store)
            let demo = try await demos.race(for: "ann")
            let speeds = Dictionary(uniqueKeysWithValues: Faction.allCases.map { ($0.rawValue, 0) })
            let demoBefore = try await demo.orders(speeds)
            await store.flush()

            let restored = RoomRegistry(store: store)
            #expect(try await restored.restore() == 1)
            let after = try await restored.room(before.code).view(for: "ann", since: nil)
            #expect(after.phase == .setup && after.version == before.version && after.members == before.members)
            #expect(after.setup?.entrants.map(\.faction) == before.setup?.entrants.map(\.faction))

            let restoredDemos = DemoRaces(store: store)
            #expect(try await restoredDemos.restore() == 1)
            let demoAfter = try await restoredDemos.race(for: "ann").view
            #expect(demoAfter.stage.kind == demoBefore.stage.kind && demoAfter.eventCount == demoBefore.eventCount)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}

@Suite struct LobbyTests {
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

    /// ttt, 2026-12-23: every race list says what kind of race it is.
    @Test func everyListCarriesTheKindOfRace() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            var body = CreateRoomRequest(seats: 2)
            body.track = "figure8"
            body.ruleset = .advanced
            body.optionals = [.weather, .horseCarcasses]
            let room = try #require(try await ann.call(.POST, "api/rooms", body))
            let base = "api/rooms/\(room.code)"
            let expected: Set<OptionalRule> = [.weather, .horseCarcasses]

            try await bo.call(.POST, "\(base)/join", Empty())
            let open = try #require(try await ann.call(.GET, "api/lobby", as: LobbyView.self))
            let listed = try #require(open.open.first { $0.code == room.code })
            #expect(listed.track == "Figure 8" && listed.rules.ruleset == .advanced && listed.rules.optionals == expected)
            let mine = try #require(open.yours.first)
            #expect(mine.track == "Figure 8" && mine.rules.ruleset == .advanced && mine.rules.optionals == expected)

            try await ann.call(.POST, "\(base)/start", Empty())
            let started = try #require(try await ann.call(.GET, "api/lobby", as: LobbyView.self))
            let running = try #require(started.running.first { $0.code == room.code })
            #expect(running.track == "Figure 8" && running.rules.optionals == expected)

            try await ann.call(.POST, "\(base)/stop", Empty(), as: String.self, status: .noContent)
            let ended = try #require(try await bo.call(.GET, "api/lobby", as: LobbyView.self))
            let past = try #require(ended.recent.first { $0.code == room.code })
            #expect(past.track == "Figure 8" && past.ruleset == .advanced && past.byTheBook == false)
            #expect(past.optionals == ["horseCarcasses", "weather"])
        }
    }

    @Test func lobbyListsRacesAndLetsAPlayerJoinSeveral() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app), cy = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 3)))
            let base = "api/rooms/\(room.code)"

            let lobby = try #require(try await bo.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(lobby.open.map(\.code) == [room.code] && lobby.running.isEmpty && lobby.yours.isEmpty)

            try await bo.call(.POST, "\(base)/join", Empty())
            #expect(try await bo.call(.GET, "api/me", as: MeResponse.self)?.race == room.code)
            #expect(try await bo.call(.GET, "api/lobby", as: LobbyView.self)?.yours.map(\.code) == [room.code])

            let other = try #require(try await cy.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await bo.call(.POST, "api/rooms/\(other.code)/join", Empty())
            #expect(try await bo.call(.GET, "api/me", as: MeResponse.self)?.races == [room.code, other.code])
            try await bo.call(.POST, "\(base)/leave", Empty(), as: String.self, status: .noContent)
            #expect(try await bo.call(.GET, "api/me", as: MeResponse.self)?.races == [other.code])

            try await ann.call(.POST, "\(base)/cancel", Empty(), as: String.self, status: .noContent)
            #expect(try await ann.call(.GET, "api/me", as: MeResponse.self)?.race == nil)
            try await ann.call(.GET, base, status: .notFound)

            try await cy.call(.POST, "api/rooms/\(other.code)/start", Empty())
            let after = try #require(try await ann.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(after.open.isEmpty && after.running.map(\.code) == [other.code])
            #expect(after.running.first?.players.count == 2 && after.running.first?.status == .setup)

            try await ann.call(.POST, "api/rooms/\(other.code)/stop", Empty(), as: String.self, status: .forbidden)
            try await bo.call(.POST, "api/rooms/\(other.code)/stop", Empty(), as: String.self, status: .forbidden)
            #expect(try await cy.call(.GET, "api/lobby", as: LobbyView.self)?.yours.first?.hosting == true)
            #expect(try await bo.call(.GET, "api/lobby", as: LobbyView.self)?.yours.first?.hosting == false)
            try await cy.call(.POST, "api/rooms/\(other.code)/stop", Empty(), as: String.self, status: .noContent)
            #expect(try await cy.call(.GET, "api/me", as: MeResponse.self)?.race == nil)
            let ended = try #require(try await ann.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(ended.running.isEmpty)
            #expect(ended.recent.first?.code == other.code && ended.recent.first?.status == .stopped)
            #expect(ended.recent.first?.players.count == 2)
        }
    }
}
