@testable import App
@testable import RaceEngine
import Testing
import Vapor

/// ttt: a runaway team ("Let it run") has nothing to decide, so it doesn't wait out the turn timer.
@Suite struct RunawayPaceTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    /// Two players at the first chariot's start, with `timer` seconds a decision. Both chariots are made runaways.
    private func runaways(_ clock: ManualClock, timer: Int?) async throws -> Room {
        let room = Room(code: "RUN001", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, ruleset: .advanced, turnTimer: timer), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        let race = try #require(await room.view(for: "p1", since: nil).race)
        for c in race.chariots { _ = try await room.orders([c.faction.rawValue: 5], by: c.owner) }
        await room.rigRace { race in
            for i in race.chariots.indices { race.chariots[i].status = .runaway; race.chariots[i].dragging = false }
        }
        return room
    }

    private func phasesEnded(_ room: Room) async -> Int {
        await room.view(for: "p1", since: 0).race?.events.filter { if case .phaseEnded = $0 { true } else { false } }.count ?? 0
    }

    @Test(arguments: [nil, 20])
    func aRunawayStartsByItselfAfterAFewSecondsAndTheNextAtOnce(timer: Int?) async throws {
        let clock = ManualClock()
        let room = try await runaways(clock, timer: timer)
        let left = try #require(await room.view(for: "p1", since: nil).timerLeft)
        #expect(abs(left - Room.runawaySeconds) < 0.01)
        await clock.advance(by: Room.runawaySeconds - 0.1)
        #expect(await phasesEnded(room) == 0)
        await clock.advance(by: 0.101)
        #expect(await phasesEnded(room) == 1)
        let next = try #require(await room.view(for: "p1", since: nil).timerLeft)
        #expect(abs(next - Room.runawayChainSeconds) < 0.01)
        await clock.advance(by: Room.runawayChainSeconds + 0.1)
        #expect(await phasesEnded(room) == 2)
        #expect(await room.members.allSatisfy { $0.timeouts == nil && $0.away == nil })
    }

    @Test func aChariotThatFlipsIsNoRunawayChainForTheNext() {
        var race = Race(track: Tracks.oval, chariots: [], turn: 1)
        race.events = [.turnStarted(turn: 1, order: [.red, .blue]), .flipped(.red, .cornerStrain), .phaseEnded(.red)]
        #expect(!race.lastMoveWasRunaway)
        race.events.append(.turnStarted(turn: 2, order: [.red, .blue]))
        #expect(!race.lastMoveWasRunaway)
    }
}
