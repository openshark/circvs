@testable import App
@testable import RaceEngine
import Testing
import Vapor

/// ttt: no player's timer runs while their browser is replaying moves or showing the end-of-turn pause.
@Suite struct TimerHoldTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    /// Two players with browsers open, at their first Turn Speeds, with a 2 s turn timer. Returns the sockets' ids.
    private func racing(_ clock: ManualClock) async throws -> (Room, [PlayerID: UUID]) {
        let room = Room(code: "HOLD01", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 2), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        var sockets: [PlayerID: UUID] = [:]
        for p: PlayerID in ["p1", "p2"] {
            let id = UUID()
            sockets[p] = id
            await room.listen(id, player: p) { _ in }
        }
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        #expect(await room.view(for: "p1", since: nil).race?.stage.kind == "orders")
        return (room, sockets)
    }

    private var noTimeouts: @Sendable (Room) async -> Bool { { await $0.members.allSatisfy { $0.timeouts == nil } } }

    @Test func theTimerWaitsUntilEveryOpenBrowserIsReady() async throws {
        let clock = ManualClock()
        let (room, _) = try await racing(clock)
        var view = await room.view(for: "p1", since: nil)
        let key = try #require(view.timerKey)
        #expect(view.timerLeft == nil && view.timerHeld == ["p1", "p2"])

        await clock.advance(by: 30)
        #expect(await noTimeouts(room))

        await room.ready("p1", key: key)
        await room.ready("p1", key: "orders-99")
        view = await room.view(for: "p2", since: nil)
        #expect(view.timerLeft == nil && view.timerHeld == ["p2"])

        await room.ready("p2", key: key)
        view = await room.view(for: "p2", since: nil)
        #expect(view.timerHeld == nil && view.timerKey == key && abs((view.timerLeft ?? 0) - 2) < 0.01)
        await clock.advance(by: 1.9)
        #expect(await noTimeouts(room))
        await clock.advance(by: 0.2)
        #expect(await room.members.allSatisfy { $0.timeouts == 1 })
    }

    @Test func aStalledBrowserHoldsTheTimerOnlySoLong() async throws {
        let clock = ManualClock()
        let (room, _) = try await racing(clock)
        let limit = SiteSettings().seconds(.holdLimit) + Double(RaceRules.defaultRoundPause)
        await clock.advance(by: limit - 0.1)
        #expect(await room.view(for: "p1", since: nil).timerLeft == nil)
        await clock.advance(by: 0.2)
        let view = await room.view(for: "p1", since: nil)
        #expect(view.timerHeld == nil && abs((view.timerLeft ?? 0) - 1.9) < 0.01)
        #expect(await noTimeouts(room))
    }

    @Test func aClosedBrowserIsNotWaitedFor() async throws {
        let clock = ManualClock()
        let (room, sockets) = try await racing(clock)
        let key = try #require(await room.view(for: "p1", since: nil).timerKey)
        await room.ready("p1", key: key)
        await room.stopListening(try #require(sockets["p2"]))
        let view = await room.view(for: "p1", since: nil)
        #expect(view.timerHeld == nil && abs((view.timerLeft ?? 0) - 2) < 0.01)
    }

    @Test func plottingRestartsTheTimerWithoutANewHold() async throws {
        let clock = ManualClock()
        let (room, _) = try await racing(clock)
        let key = try #require(await room.view(for: "p1", since: nil).timerKey)
        await room.ready("p1", key: key)
        await room.ready("p2", key: key)
        await clock.advance(by: 1)
        try await room.back("p1")
        let view = await room.view(for: "p1", since: nil)
        #expect(view.timerHeld == nil && abs((view.timerLeft ?? 0) - 2) < 0.01)
    }

    @Test func aPauseDuringTheHoldStartsItOver() async throws {
        let clock = ManualClock()
        let (room, _) = try await racing(clock)
        let key = try #require(await room.view(for: "p1", since: nil).timerKey)
        await room.ready("p1", key: key)
        try await room.pause(by: "p1")
        #expect(await room.view(for: "p1", since: nil).timerHeld == nil)
        try await room.resume(by: "p1")
        #expect(await room.view(for: "p1", since: nil).timerHeld == ["p1", "p2"])
        await room.ready("p1", key: key)
        await room.ready("p2", key: key)
        let view = await room.view(for: "p1", since: nil)
        #expect(view.timerHeld == nil && abs((view.timerLeft ?? 0) - 2) < 0.01)
    }
}
