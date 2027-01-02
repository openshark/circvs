@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

/// ttt (2026-12-24, issue 349): alone against bots, undo goes on past a final event, one at a time, and the race then doesn't count.
@Suite struct MulliganTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    private func racing(rules: RaceRules = RaceRules(teams: .oneEach), guest: Bool = false) async throws -> Room {
        let room = Room(code: "MULL01", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 4,
                        rules: rules, seed: 1, store: nil, clock: ManualClock())
        for _ in 0..<2 { try await room.addBot(.steady, by: "p1") }
        if guest { try await room.join(Member(id: "p2", name: "P2")) }
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants where e.owner.hasPrefix("p") {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        return room
    }

    private func race(_ room: Room) async throws -> Race {
        guard case .racing(let race) = await room.snapshot.phase else { throw Abort(.conflict) }
        return race
    }

    private func mine(_ race: Race) -> RaceChariot { race.chariots.first { $0.owner == "p1" }! }

    /// Locks in a slow Turn Speed, answers whatever comes up and drives straight on until the next turn opens.
    private func playTurn(_ room: Room) async throws {
        let turn = try await race(room).turn
        _ = try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        for _ in 0..<200 {
            let now = try await race(room)
            if now.turn != turn || now.stage == .over { return }
            if case .awaitingStart = now.stage {
                _ = try await room.begin(strain: false, boost: false, by: "p1")
            } else if case .moving(let p) = now.stage, let attack = p.pendingAttack, attack.defender == mine(now).faction {
                _ = try await room.defend(DefendRequest(defence: .hold), by: "p1")
            } else if case .moving(let p) = now.stage {
                _ = try await room.commit(p.remaining > 0 ? [.forward] : [], by: "p1")
            }
        }
        Issue.record("the turn never ended")
    }

    private func offered(_ room: Room, _ player: PlayerID = "p1") async -> MulliganOffer? { await room.view(for: player, since: nil).mulligan }

    @discardableResult
    private func mulligan(_ room: Room) async throws -> [MoveAction]? {
        try await room.mulligan(try #require(await offered(room)).step, by: "p1")
    }

    private func same(_ a: Race, _ b: Race) -> Bool {
        a.turn == b.turn && a.stage == b.stage && a.events == b.events && a.eventDice == b.eventDice && a.chariots == b.chariots
            && a.markers == b.markers && a.lineUp == b.lineUp && a.snapshots.count == b.snapshots.count && a.declared.count == b.declared.count
    }

    /// Every decision of two turns, taken back one at a time to the first.
    @Test func itTakesBackOneDecisionAtATime() async throws {
        let room = try await racing()
        #expect(await offered(room) == nil, "nothing to take back yet")
        let me = try await mine(race(room)).faction
        var before: [(Race, Decision)] = []
        while try await race(room).turn < 3 {
            let now = try await race(room)
            if now.stage == .orders {
                before.append((now, .speed))
                _ = try await room.orders([me.rawValue: 3], by: "p1")
            } else if case .awaitingStart = now.stage {
                before.append((now, .start))
                _ = try await room.begin(strain: false, boost: false, by: "p1")
            } else if case .moving(let p) = now.stage, p.pendingAttack != nil {
                before.append((now, .defence))
                _ = try await room.defend(DefendRequest(defence: .hold), by: "p1")
            } else if case .moving(let p) = now.stage {
                before.append((now, .move))
                _ = try await room.commit(p.remaining > 0 ? [.forward] : [], by: "p1")
            }
        }
        var taken = 0
        while let (then, decision) = before.popLast() {
            if let offer = await offered(room) {
                #expect(offer.decision == decision)
                _ = try await room.mulligan(offer.step, by: "p1")
                taken += 1
                // A double click doesn't take back two.
                await #expect(throws: Abort.self) { try await room.mulligan(offer.step, by: "p1") }
            } else {
                #expect(await room.view(for: "p1", since: nil).race?.canUndo == true)
                _ = try await room.undo(by: "p1")
            }
            #expect(try await same(race(room), then), "\(decision)")
        }
        #expect(await offered(room) == nil)
        #expect(await room.view(for: "p1", since: nil).race?.canUndo == false)
        #expect(await room.view(for: "p1", since: nil).mulligans == taken)
        #expect(taken >= 4, "each turn's speed and finished move at least")
        try await playTurn(room)
        #expect(try await race(room).turn == 2)
    }

    /// The Move panel's line: undoing as far as undo goes leaves exactly the lines above it.
    @Test func thePointOfNoUndoIsWhereUndoStops() async throws {
        let room = try await racing()
        let me = try await mine(race(room)).faction
        for _ in 0..<400 {
            let now = try await race(room)
            if now.stage == .orders {
                _ = try await room.orders([me.rawValue: 13], by: "p1")
            } else if case .awaitingStart = now.stage {
                _ = try await room.begin(strain: false, boost: false, by: "p1")
            } else if case .moving(let p) = now.stage, p.pendingAttack != nil {
                _ = try await room.defend(DefendRequest(defence: .hold), by: "p1")
            } else if case .moving(let p) = now.stage, p.ledger != nil, let o = now.attackOptions().first {
                _ = try await room.attack(AttackRequest(defender: o.defender, kind: .ram, target: o.target, approach: o.approach), by: "p1")
            } else if case .moving = now.stage {
                let step = now.legalActions().contains(.forward) ? MoveAction.forward : now.legalActions()[0]
                var view = try await room.commit([step], by: "p1")
                guard view.canUndo, let line = view.finalSpends, line > 0 else { continue }
                #expect(line < view.phase?.ledger?.count ?? 0)
                while view.canUndo { view = try await room.undo(by: "p1") }
                #expect(view.phase?.ledger?.count == line)
                return
            }
        }
        Issue.record("no plain step after a final one: turn \(try await race(room).turn), \(try await race(room).stage), \(try await race(room).chariot(me).status)")
    }

    /// Undo stays plain, and the race counts, until something final is next.
    @Test func plainStepsNeedNoMulligan() async throws {
        let room = try await racing()
        try await playTurn(room)
        let me = try await mine(race(room)).faction
        _ = try await room.orders([me.rawValue: 3], by: "p1")
        while case .moving(let p) = try await race(room).stage, p.pendingAttack != nil { _ = try await room.defend(DefendRequest(defence: .hold), by: "p1") }
        guard case .awaitingStart = try await race(room).stage else { Issue.record("not my move"); return }
        _ = try await room.begin(strain: false, boost: false, by: "p1")
        #expect(try await room.commit([.forward], by: "p1").canUndo)
        #expect(await offered(room) == nil)
        await #expect(throws: Abort.self) { try await room.mulligan(3, by: "p1") }
        let back = try await room.undo(by: "p1")
        #expect(back.undone == [.forward] && back.canUndo, "starting a move that rolled nothing is plain too")
        #expect(try await room.undo(by: "p1").canUndo == false)
        guard case .awaitingStart = try await race(room).stage else { Issue.record("the start wasn't taken back"); return }
        #expect(await room.view(for: "p1", since: nil).mulligans == nil)
        #expect(await offered(room)?.decision == .speed)
        await #expect(throws: Abort.self) { try await room.undo(by: "p1") }
    }

    @Test func aFinishedMoveComesBackWithItsSteps() async throws {
        let room = try await racing()
        try await playTurn(room)
        let me = try await mine(race(room)).faction
        _ = try await room.orders([me.rawValue: 3], by: "p1")
        while case .moving(let p) = try await race(room).stage, p.pendingAttack != nil { _ = try await room.defend(DefendRequest(defence: .hold), by: "p1") }
        _ = try await room.begin(strain: false, boost: false, by: "p1")
        let path = [MoveAction.forward, .forward, .forward]
        _ = try await room.commit(path, by: "p1")
        #expect(await offered(room)?.decision == .move)
        #expect(try await mulligan(room) == path)
        guard case .moving(let p) = try await race(room).stage else { Issue.record("not moving again"); return }
        #expect(p.faction == me && p.remaining == 3)
    }

    @Test func aLockedInTurnSpeedCanBeTakenBack() async throws {
        let room = try await racing()
        _ = try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        #expect(await offered(room)?.decision == .speed)
        try await mulligan(room)
        #expect(try await race(room).stage == .orders)
        #expect(try await race(room).orders(visibleTo: "p1").isEmpty)
        #expect(try await race(room).awaitingOrders == [mine(race(room)).faction], "the bots have written theirs again")
    }

    @Test func theDiceAreNew() async throws {
        let room = try await racing()
        var seen: Set<UInt64> = [await room.snapshot.dice.state]
        _ = try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        for _ in 0..<3 {
            try await mulligan(room)
            #expect(seen.insert(await room.snapshot.dice.state).inserted)
            _ = try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        }
    }

    @Test func aPlayerWhoIsOutCanComeBack() async throws {
        let room = try await racing()
        try await playTurn(room)
        await room.rigRace { race in
            for i in race.chariots.indices where race.chariots[i].owner == "p1" { race.chariots[i].status = .flipped }
        }
        try await room.nextTurn(2, finish: false, by: "p1")
        #expect(try await race(room).turn == 3)
        // Back to the last thing they decided, in turn 1.
        try await mulligan(room)
        #expect(try await race(room).turn == 1)
        #expect(try await mine(race(room)).status == .racing)
    }

    @Test func itSurvivesARestartWithoutSavingWholeRaces() async throws {
        let room = try await racing()
        for _ in 0..<3 { try await playTurn(room) }
        let data = try JSONEncoder().encode(await room.snapshot)
        let saved = try SnapshotFormat.decode(Room.Snapshot.self, from: data)
        let steps = try #require(saved.undoable)
        let points = try JSONEncoder().encode(steps.map(\.point))
        #expect(points.count / steps.count < 12_000, "bytes a step: \(points.count / steps.count), of \(data.count) saved")
        let logs = try JSONSerialization.jsonObject(with: points) as? [[String: Any]]
        #expect(logs?.allSatisfy { ($0["race"] as? [String: Any]).map { ($0["events"] as? [Any])?.isEmpty == true } == true } == true)
        let restored = try Room(saved, store: nil, clock: ManualClock())
        #expect(await offered(restored) == offered(room))
        try await mulligan(restored)
        #expect(try await race(restored).turn == 3)
        #expect(await restored.snapshot.mulligans == 1)
    }

    @Test func onlyAloneCasualAndWithUndoOn() async throws {
        let book = RaceRules(teams: .oneEach, byTheBook: true), off = RaceRules(undo: false, teams: .oneEach)
        for room in [try await racing(rules: book), try await racing(rules: off), try await racing(guest: true)] {
            _ = try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
            #expect(await offered(room) == nil)
            let saved = await room.snapshot
            #expect(saved.undoable == nil && saved.turnStart == nil)
            await #expect(throws: Abort.self) { try await room.mulligan(1, by: "p1") }
        }
        let room = try await racing()
        _ = try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        #expect(await offered(room, "watcher") == nil)
        await #expect(throws: Abort.self) { try await room.mulligan(1, by: "watcher") }
        try await room.pause(by: "p1")
        await #expect(throws: Abort.self) { try await room.mulligan(1, by: "p1") }
    }

    /// ttt (2026-12-24): it hides the first-race offer like any finished race.
    @Test func aRaceWithAMulliganStillMeansYouHaveRaced() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let ann = Player(name: "Ann"), bo = Player(name: "Bo")
            for p in [ann, bo] { try await p.create(on: app.db) }
            let me = ann.id!
            let row = RaceRecord()
            row.id = "MULL02"
            row.host = me
            row.track = Tracks.oval.id
            row.seats = 2
            row.status = Room.Status.racing.rawValue
            row.players = [me.uuidString, "bot:steady"]
            row.mulligan = true
            try await row.create(on: app.db)
            for p in [ann, bo] { try await RaceMembership(race: "MULL02", player: p.id!).create(on: app.db) }
            #expect(try await stats(for: me, on: app.db).uncounted == nil, "not finished yet")
            row.status = Room.Status.finished.rawValue
            try await row.update(on: app.db)
            let mine = try await stats(for: me, on: app.db)
            #expect(mine.races == 0 && mine.uncounted == true)
            #expect(try await stats(for: bo.id!, on: app.db).uncounted == nil, "left before the start")
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    /// Two finished races, one with a mulligan: only the other reaches history, the leaderboard and recent results.
    @Test func aRaceWithAMulliganDoesNotCount() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let ann = Player(name: "Ann")
            try await ann.create(on: app.db)
            let id = ann.id!.uuidString
            let registry = RoomRegistry(store: store, directory: directory)
            var codes: [String] = []
            for mulligan in [false, true] {
                let room = try await registry.create(track: Tracks.oval, host: Member(id: id, name: "Ann"), seats: 2,
                                                     rules: RaceRules(teams: .oneEach))
                try await room.addBot(.steady, by: id)
                try await room.start(by: id)
                for e in try #require(await room.view(for: id, since: nil).setup).entrants where e.owner == id {
                    try await room.prepare(prep, for: e.faction, by: id)
                }
                let faction = try #require(await room.view(for: id, since: nil).race?.chariots.first { $0.owner == id }?.faction)
                if mulligan {
                    _ = try await room.orders([faction.rawValue: 3], by: id)
                    try await room.mulligan(1, by: id)
                }
                var saved = await room.snapshot
                guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
                let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, BotKind.steady.driver) })
                try race.play(bots: bots, dice: &saved.dice, limit: 20_000)
                #expect(race.stage == .over)
                saved.phase = .racing(race)
                let summary = await (try Room(saved, store: nil)).summary
                #expect((summary.mulligans ?? 0 > 0) == mulligan)
                // A finished race is recorded again whenever its summary changes.
                for _ in 0..<2 { try await directory.record(summary, host: id) }
                codes.append(summary.code)
            }
            let me = ann.id!
            #expect(try await History.view(for: me, on: app.db).races.map(\.code) == [codes[0]])
            #expect(try await Leaderboard.view(build: nil, for: me, on: app.db).rows.first { $0.you }?.races == 1)
            #expect(try await stats(for: me, on: app.db).races == 1)
            let recent = try await directory.recent(limit: 50).map(\.code)
            #expect(recent.contains(codes[0]) && !recent.contains(codes[1]))
            let row = try #require(try await RaceRecord.find(codes[1], on: app.db))
            #expect(row.status == Room.Status.finished.rawValue && row.mulligan == true && row.endedAt != nil)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}
