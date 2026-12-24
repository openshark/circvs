@testable import App
@testable import RaceEngine
import Testing
import Vapor

/// ttt (2026-12-24): one player against bots goes at their own pace, except by the book.
@Suite struct SoloRaceTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    /// P1 and two bots at the first Turn Speeds, with a 20 s timer; `guest` joins and leaves again once the race runs.
    private func racing(_ clock: ManualClock, book: Bool = false, guest: Bool = false) async throws -> Room {
        let room = Room(code: "SOLO01", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 4,
                        rules: RaceRules(teams: .oneEach, turnTimer: 20, byTheBook: book), seed: 1, store: nil, clock: clock)
        for _ in 0..<2 { try await room.addBot(.steady, by: "p1") }
        if guest { try await room.join(Member(id: "p2", name: "P2")) }
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants where e.owner.hasPrefix("p") {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        if guest { try await room.leave("p2") }
        #expect(await room.view(for: "p1", since: nil).race?.stage.kind == "orders")
        return room
    }

    /// P1's chariot has flipped and left the race.
    private func knockOut(_ room: Room) async {
        await room.rigRace { race in
            for i in race.chariots.indices where race.chariots[i].owner == "p1" { race.chariots[i].status = .flipped }
        }
    }

    private func turn(_ room: Room) async throws -> Int { try #require(await room.view(for: "p1", since: nil).race).turn }
    private func stage(_ room: Room) async -> String? { await room.view(for: "p1", since: nil).race?.stage.kind }

    @Test func nothingIsTimedAndNobodyIsAbandoned() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        #expect(await room.view(for: "p1", since: nil).solo == true)
        #expect(await room.view(for: "p1", since: nil).timerLeft == nil)
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) * 4)
        #expect(await room.members.allSatisfy { $0.timeouts == nil && $0.away == nil && $0.left == nil })
        #expect(try await turn(room) == 1)
    }

    @Test func pausesHaveNoLimitAndDontRunOut() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        for _ in 0..<5 {
            try await room.pause(by: "p1")
            await clock.advance(by: SiteSettings().seconds(.pauseLength) * 3)
            #expect(await room.pause != nil)
            try await room.resume(by: "p1")
            #expect(await room.view(for: "p1", since: nil).pausesLeft ?? 0 > 0)
        }
    }

    @Test func byTheBookKeepsItsTimersAndPauses() async throws {
        let clock = ManualClock()
        let room = try await racing(clock, book: true)
        #expect(await room.view(for: "p1", since: nil).solo == nil)
        for _ in 0..<2 {
            try await room.pause(by: "p1")
            await clock.advance(by: SiteSettings().seconds(.pauseLength) + 1)
            #expect(await room.pause == nil)
        }
        await #expect(throws: Abort.self) { try await room.pause(by: "p1") }
        await clock.advance(by: 21)
        #expect(await room.members.first { $0.id == "p1" }?.timeouts ?? 0 >= 1)
    }

    @Test func aSecondPlayerKeepsTheTimerEvenAfterLeaving() async throws {
        let room = try await racing(ManualClock(), guest: true)
        let view = await room.view(for: "p1", since: nil)
        #expect(view.solo == nil && view.timerLeft != nil)
    }

    @Test func withTheirChariotOutEachTurnWaitsForThePlayer() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        await knockOut(room)
        #expect(await stage(room) == "orders")
        let first = try await turn(room)
        await clock.advance(by: 3600)
        #expect(try await turn(room) == first)
        #expect(await room.entry(for: "p1").need == .next)

        await #expect(throws: Abort.self) { try await room.nextTurn(first, finish: false, by: "p2") }
        try await room.nextTurn(first, finish: false, by: "p1")
        #expect(try await turn(room) == first + 1)
        #expect(await stage(room) == "orders")
        await #expect(throws: Abort.self, "a double click") { try await room.nextTurn(first, finish: false, by: "p1") }

        let restored = try Room(await room.snapshot, store: nil, clock: clock)
        await restored.resumeTimer()
        #expect(try await turn(restored) == first + 1)

        try await room.pause(by: "p1")
        await #expect(throws: Abort.self) { try await room.nextTurn(first + 1, finish: false, by: "p1") }
        try await room.resume(by: "p1")
        #expect(try await turn(room) == first + 1)
        try await room.nextTurn(first + 1, finish: true, by: "p1")
        #expect(await stage(room) == "over")
    }

    @Test func steppedAwayWithTheirChariotOutTheRaceGoesOnTurnByTurn() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        await knockOut(room)
        try await room.stepAway(.steady, by: "p1")
        let first = try await turn(room)
        #expect(await stage(room) == "orders")
        await clock.advance(by: 120)
        let later = try await turn(room)
        #expect(later > first)

        try await room.back("p1")
        await clock.advance(by: 3600)
        #expect(try await turn(room) == later)
        #expect(await stage(room) == "orders")
    }
}
