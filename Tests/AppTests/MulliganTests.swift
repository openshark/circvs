@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

/// ttt (2026-12-24, issue 349): alone against bots, a player may go back to the start of a turn, and the race then doesn't count.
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
        try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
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

    private func offered(_ room: Room, _ player: PlayerID = "p1") async -> Int? { await room.view(for: player, since: nil).mulligan }

    @Test func itGoesBackToTheStartOfTheTurnAndThenATurnAtATime() async throws {
        let room = try await racing()
        #expect(await offered(room) == nil, "nothing to take back yet")
        let first = try await race(room)
        try await playTurn(room)
        let second = try await race(room)
        #expect(second.turn == 2)
        #expect(await offered(room) == 1)
        try await playTurn(room)
        #expect(try await race(room).turn == 3)

        // Turn 3 is untouched, so the offer is turn 2, exactly as it opened.
        #expect(await offered(room) == 2)
        try await room.mulligan(to: 2, by: "p1")
        var back = try await race(room)
        #expect(back.turn == 2 && back.events == second.events && back.eventDice == second.eventDice)
        #expect(back.chariots == second.chariots && back.markers == second.markers && back.lineUp == second.lineUp)
        #expect(back.snapshots.count == second.snapshots.count && back.declared.count == second.declared.count)
        #expect(back.awaitingOrders == [mine(back).faction], "the bots have written theirs again")

        // A double click doesn't go back twice.
        await #expect(throws: Abort.self) { try await room.mulligan(to: 2, by: "p1") }
        #expect(await offered(room) == 1)
        try await room.mulligan(to: 1, by: "p1")
        back = try await race(room)
        #expect(back.turn == 1 && back.events == first.events && back.chariots == first.chariots)
        #expect(await offered(room) == nil)
        #expect(await room.view(for: "p1", since: nil).mulligans == 2)
        try await playTurn(room)
        #expect(try await race(room).turn == 2)
    }

    @Test func aLockedInTurnSpeedCanBeTakenBack() async throws {
        let room = try await racing()
        try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        #expect(await offered(room) == 1)
        try await room.mulligan(to: 1, by: "p1")
        #expect(try await race(room).stage == .orders)
        #expect(try await race(room).orders(visibleTo: "p1").isEmpty)
    }

    @Test func theDiceAreNew() async throws {
        let room = try await racing()
        let before = await room.snapshot.dice.state
        try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        var seen: Set<UInt64> = [before]
        for _ in 0..<3 {
            try await room.mulligan(to: 1, by: "p1")
            #expect(seen.insert(await room.snapshot.dice.state).inserted)
            try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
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
        #expect(await offered(room) == 2)
        // The rigged wreck came after turn 2 opened, so turn 2 still has the chariot.
        try await room.mulligan(to: 2, by: "p1")
        #expect(try await mine(race(room)).status == .racing)
        #expect(await room.entry(for: "p1").need == .orders)
    }

    @Test func itSurvivesARestartWithoutSavingWholeRaces() async throws {
        let room = try await racing()
        for _ in 0..<3 { try await playTurn(room) }
        let data = try JSONEncoder().encode(await room.snapshot)
        let saved = try SnapshotFormat.decode(Room.Snapshot.self, from: data)
        let points = try #require(saved.turnStarts)
        #expect(points.map(\.turn) == [1, 2, 3, 4])
        let logs = try JSONSerialization.jsonObject(with: JSONEncoder().encode(points)) as? [[String: Any]]
        #expect(logs?.allSatisfy { ($0["race"] as? [String: Any]).map { ($0["events"] as? [Any])?.isEmpty == true } == true } == true)
        let restored = try Room(saved, store: nil, clock: ManualClock())
        #expect(await offered(restored) == 3)
        try await restored.mulligan(to: 3, by: "p1")
        #expect(try await race(restored).turn == 3)
        #expect(await restored.snapshot.mulligans == 1)
    }

    @Test func onlyAloneCasualAndWithUndoOn() async throws {
        let book = RaceRules(teams: .oneEach, byTheBook: true), off = RaceRules(undo: false, teams: .oneEach)
        for room in [try await racing(rules: book), try await racing(rules: off), try await racing(guest: true)] {
            try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
            #expect(await offered(room) == nil)
            #expect(await room.snapshot.turnStarts == nil)
            await #expect(throws: Abort.self) { try await room.mulligan(to: 1, by: "p1") }
        }
        let room = try await racing()
        try await room.orders([mine(race(room)).faction.rawValue: 3], by: "p1")
        #expect(await offered(room, "watcher") == nil)
        await #expect(throws: Abort.self) { try await room.mulligan(to: 1, by: "watcher") }
        try await room.pause(by: "p1")
        await #expect(throws: Abort.self) { try await room.mulligan(to: 1, by: "p1") }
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
                    try await room.orders([faction.rawValue: 3], by: id)
                    try await room.mulligan(to: 1, by: id)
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
