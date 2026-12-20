@testable import App
@testable import RaceEngine
import Testing
import Vapor

/// ttt: a runaway team needs no player input: it moves as soon as it is drawn.
@Suite struct RunawayPaceTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    /// Two players at the first chariot's start, with `timer` seconds a decision.
    private func started(_ clock: ManualClock, timer: Int?) async throws -> Room {
        let room = Room(code: "RUN001", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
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

    private func rigRunaways(_ room: Room, dragging: Bool = false) async {
        await room.rigRace { race in
            for i in race.chariots.indices { race.chariots[i].status = .runaway; race.chariots[i].dragging = dragging }
        }
    }

    private func phasesEnded(_ room: Room) async -> Int {
        await room.view(for: "p1", since: 0).race?.events.filter { if case .phaseEnded = $0 { true } else { false } }.count ?? 0
    }

    @Test(arguments: [nil, 20])
    func runawaysMoveAtOnceWithNoInput(timer: Int?) async throws {
        let room = try await started(ManualClock(), timer: timer)
        let before = try #require(await room.view(for: "p1", since: 0).race).eventCount
        await rigRunaways(room)
        #expect(await phasesEnded(room) == 2)
        #expect(await room.members.allSatisfy { $0.timeouts == nil && $0.away == nil })
        let race = try #require(await room.view(for: "p1", since: 0).race)
        let ends = race.events.indices.filter { if case .phaseEnded = race.events[$0] { true } else { false } }
        #expect(ends.allSatisfy { i in i >= before && race.auto.contains { $0[0] <= i && i < $0[1] } })
    }

    @Test func aPausedRunawayWaitsForTheResume() async throws {
        let room = try await started(ManualClock(), timer: 20)
        try await room.pause(by: "p1")
        await rigRunaways(room)
        #expect(await phasesEnded(room) == 0)
        try await room.resume(by: "p1")
        #expect(await phasesEnded(room) == 2)
    }

    @Test func draggedDriversAloneRaceOnWithoutTurnSpeeds() async throws {
        let room = try await started(ManualClock(), timer: nil)
        await rigRunaways(room, dragging: true)
        let race = try #require(await room.view(for: "p1", since: 0).race)
        #expect(race.stage.kind == "over")
        #expect(race.events.filter { if case .turnStarted = $0 { true } else { false } }.count > 1)
    }
}
