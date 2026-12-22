@testable import App
@testable import RaceEngine
import Testing
import Vapor

@Suite struct AwayTests {
    /// Two players at their first Turn Speeds.
    private func racing(_ clock: ManualClock, rules: RaceRules = RaceRules(teams: .oneEach, turnTimer: 20)) async throws -> Room {
        let room = Room(code: "AWAY02", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2, rules: rules, seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        await #expect(throws: Abort.self) { try await room.stepAway(.steady, by: "p2") }
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: e.faction, by: e.owner)
        }
        #expect(await room.view(for: "p1", since: nil).race?.stage.kind == "orders")
        return room
    }

    private func p2(_ room: Room) async throws -> Member { try #require(await room.members.first { $0.id == "p2" }) }

    /// P1 lets every timer run out but keeps coming back, so only P2 is away.
    private func playOn(_ room: Room, _ clock: ManualClock, minutes: Int) async throws {
        for _ in 0..<minutes * 6 where await room.status == .racing {
            await clock.advance(by: 10)
            try await room.back("p1")
        }
    }

    @Test(arguments: [WalkAway.bot, .retire]) func thePickDrivesAndIsNeverAbandoned(walkAway: WalkAway) async throws {
        let clock = ManualClock()
        let room = try await racing(clock, rules: RaceRules(teams: .oneEach, walkAway: walkAway, turnTimer: 20))
        try await room.stepAway(.veteran, by: "p2")
        // The page keeps the Settings choice in step; it must not touch the pick.
        try await room.setOnTimeout(.brawler, by: "p2")
        #expect(await room.view(for: "p1", since: nil).race?.awaitingOrders.count == 1, "P2's Turn Speed is in at once")
        try await playOn(room, clock, minutes: 12)
        let gone = try await p2(room)
        #expect(gone.away == true && gone.awayPick == .veteran && gone.left == nil && gone.bot == nil && gone.idle == nil)
        await #expect(throws: Abort.self) { try await room.handOver("p2", by: "p1") }
        try await room.back("p2")
        let back = try await p2(room)
        #expect(back.away == nil && back.awayPick == nil && back.onTimeout == .brawler)
    }

    @Test func byTheBookThereIsNoBotToPick() async throws {
        let clock = ManualClock()
        let room = try await racing(clock, rules: RaceRules(turnTimer: 5, byTheBook: true))
        await #expect(throws: Abort.self) { try await room.stepAway(.steady, by: "p2") }
        await #expect(throws: Abort.self) { try await room.stepAway(.holding, by: "p2") }
        try await room.stepAway(nil, by: "p2")
        #expect(try await p2(room).awayPick == .book)
    }

    @Test func anUntimedRaceDoesNotWaitForAPlayerAway() async throws {
        let room = try await racing(ManualClock(), rules: RaceRules(teams: .oneEach))
        try await room.stepAway(.steady, by: "p2")
        let race = try #require(await room.view(for: "p1", since: nil).race)
        #expect(race.awaitingOrders == race.chariots.filter { $0.owner == "p1" }.map(\.faction))
    }

    private func turn(_ room: Room) async throws -> Int { try #require(await room.view(for: "p1", since: nil).race).turn }

    @Test(arguments: [BotKind.steady, .book]) func withEveryoneAwayTheRaceGoesOnTurnByTurn(pick: BotKind) async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        try await room.stepAway(pick, by: "p1")
        #expect(try await turn(room) == 1)
        try await room.stepAway(pick, by: "p2")
        #expect(try await turn(room) == 2, "The turn under way plays out at once")
        #expect(await room.entry(for: "p1").need == nil)
        await clock.advance(by: 4)
        #expect(try await turn(room) == 2, "The next one waits while the last is watched")
        await clock.advance(by: Double(RaceRules.defaultRoundPause) - 1)
        #expect(try await turn(room) > 2, "but not for the end-of-turn pause")
        await clock.advance(by: 3600)
        #expect(await room.status == .finished)
        await #expect(throws: Abort.self) { try await room.stepAway(pick, by: "p2") }
    }

    @Test func comingBackInTheWaitStopsTheRaceForThatPlayer() async throws {
        let clock = ManualClock()
        let room = try await racing(clock, rules: RaceRules(teams: .oneEach))
        try await room.stepAway(.steady, by: "p1")
        try await room.stepAway(.steady, by: "p2")
        try await room.back("p1")
        let race = try #require(await room.view(for: "p1", since: nil).race)
        #expect(race.turn == 2)
        #expect(race.awaitingOrders == race.chariots.filter { $0.owner == "p1" }.map(\.faction))
        await clock.advance(by: 3600)
        #expect(try await turn(room) == 2, "An untimed race waits for them")
    }

    @Test func thePaceHoldsThroughAPauseAndARestart() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        try await room.stepAway(.steady, by: "p1")
        try await room.stepAway(.steady, by: "p2")
        try await room.pause(by: "p1")
        await clock.advance(by: 120)
        #expect(try await turn(room) == 2)
        try await room.resume(by: "p1")
        #expect(try await turn(room) == 2)
        let restored = try Room(await room.snapshot, store: nil, clock: clock)
        await restored.resumeTimer()
        #expect(try await turn(restored) == 2)
        await clock.advance(by: 3600)
        #expect(await restored.status == .finished)
    }

    @Test func onceEveryoneHasLeftTheRaceFinishesAtOnce() async throws {
        let room = try await racing(ManualClock())
        try await room.stepAway(.steady, by: "p2")
        try await room.handOver("p1", by: "admin", admin: true)
        #expect(await room.status == .racing, "P2 may still come back")
        try await room.leave("p2")
        #expect(await room.status == .finished)
    }

    @Test func steppingAwayInAPauseWaitsForTheRace() async throws {
        let room = try await racing(ManualClock())
        try await room.pause(by: "p1")
        try await room.stepAway(.steady, by: "p2")
        #expect(await room.view(for: "p1", since: nil).race?.awaitingOrders.count == 2)
        try await room.resume(by: "p1")
        #expect(await room.view(for: "p1", since: nil).race?.awaitingOrders.count == 1)
    }

    @Test func aPickSurvivesARestartButNotARematchOrLeaving() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        try await room.stepAway(.daredevil, by: "p2")
        let restored = try Room(await room.snapshot, store: nil, clock: clock)
        #expect(try await p2(restored).awayPick == .daredevil)
        #expect(try await p2(room).joining.awayPick == nil)
        try await room.leave("p2")
        let left = try await p2(room)
        #expect(left.left == true && left.away == nil && left.awayPick == nil)
        try await room.join(Member(id: "p2", name: "P2"))
        #expect(try await p2(room).away == nil)
    }
}
