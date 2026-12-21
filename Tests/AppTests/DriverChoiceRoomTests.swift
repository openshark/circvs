@testable import App
@testable import RaceEngine
import Testing
import Vapor

/// 16.2, 17.2: owners choose for dragged drivers and drivers on foot; a timeout takes the automatic choice.
@Suite struct DriverChoiceRoomTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    /// Two players at the first chariot's start, with `timer` seconds a decision.
    private func started(_ clock: ManualClock, timer: Int?) async throws -> Room {
        let room = Room(code: "DRAG01", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, ruleset: .advanced, turnTimer: timer), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        let race = try #require(await room.view(for: "p1", since: nil).race)
        for c in race.chariots { _ = try await room.orders([c.faction.rawValue: 5], by: c.owner) }
        return room
    }

    /// p1's chariot has just flipped and drags its driver.
    private func dragged(_ room: Room) async throws -> Faction {
        let f = try #require(await room.view(for: "p1", since: nil).race?.chariots.first { $0.owner == "p1" }?.faction)
        await room.rigRace { race in
            let i = race.index(of: f)
            race.chariots[i].status = .runaway
            race.chariots[i].dragging = true
            race.chariots[i].pendingDrag = DragCheck(cutLoose: true, moved: false, turn: race.turn, trail: [], flippedAt: race.chariots[i].car)
        }
        return f
    }

    @Test func theOwnerChoosesToHangOn() async throws {
        let room = try await started(ManualClock(), timer: nil)
        let f = try await dragged(room)
        let ask = try #require(await room.view(for: "p2", since: nil).race?.cutLoose)
        #expect(ask.faction == f && ask.need == ask.hitsLeft + 1)
        await #expect(throws: Abort.self) { try await room.cutLoose(CutLooseRequest(faction: f, cut: true), by: "p2") }
        let view = try await room.cutLoose(CutLooseRequest(faction: f, cut: false), by: "p1")
        #expect(view.events.contains(.heldOn(f)))
        #expect(view.cutLoose == nil)
    }

    @Test func aTimeoutTriesToCutFree() async throws {
        let clock = ManualClock()
        let room = try await started(clock, timer: 20)
        _ = try await dragged(room)
        await clock.advance(by: 61)
        let race = try #require(await room.view(for: "p1", since: 0).race)
        #expect(race.events.contains { if case .cutLoose = $0 { true } else { false } })
    }

    /// p1's driver is on foot in lane 2, due to move now.
    private func onFoot(_ room: Room) async throws -> Faction {
        let f = try #require(await room.view(for: "p1", since: nil).race?.chariots.first { $0.owner == "p1" }?.faction)
        await room.rigRace { race in
            let i = race.index(of: f)
            race.chariots[i].status = .flipped
            race.footDrivers = [FootDriver(faction: f, square: Tracks.oval.squares(lane: 2, segment: "home")[10].id, movesFrom: race.turn)]
            race.footMovesDue = race.turn
        }
        return f
    }

    @Test func theOwnerSendsHisDriverOnFoot() async throws {
        let room = try await started(ManualClock(), timer: nil)
        let f = try await onFoot(room)
        let ask = try #require(await room.view(for: "p1", since: nil).race?.footMoves.first)
        #expect(ask.faction == f && ask.steps > 0 && !ask.options.isEmpty && !ask.auto.isEmpty)
        let next = try #require(ask.options.first { !$0.climb }).square
        let more = try await room.footOptions(FootRequest(faction: f, path: [next]), by: "p1")
        #expect(!more.options.isEmpty)
        await #expect(throws: Abort.self) { try await room.footOptions(FootRequest(faction: f, path: []), by: "p2") }
        let view = try await room.sendOnFoot(FootRequest(faction: f, path: [next]), by: "p1")
        #expect(view.events.contains(.ranForCover(f, path: [next])))
        #expect(view.footMoves.isEmpty)
    }

    @Test func aTimeoutRunsHimForTheWall() async throws {
        let clock = ManualClock()
        let room = try await started(clock, timer: 20)
        let f = try await onFoot(room)
        let auto = try #require(await room.view(for: "p1", since: nil).race?.footMoves.first?.auto)
        await clock.advance(by: 61)
        let race = try #require(await room.view(for: "p1", since: 0).race)
        #expect(race.events.contains { if case .ranForCover(f, let path) = $0 { path == Array(auto.prefix(path.count)) } else { false } })
    }
}
