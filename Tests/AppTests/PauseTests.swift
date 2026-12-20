@testable import App
@testable import RaceEngine
import Testing
import Vapor

@Suite struct PauseTests {
    private let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    /// Two players at their first Turn Speeds, with a 2 s turn timer.
    private func racing(_ clock: ManualClock, code: String = "PAUSE1") async throws -> Room {
        let room = Room(code: code, track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 2), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        #expect(await room.view(for: "p1", since: nil).race?.stage.kind == "orders")
        return room
    }

    private func faction(_ room: Room, of player: PlayerID) async throws -> Faction {
        try #require(await room.view(for: player, since: nil).race?.chariots.first { $0.owner == player }).faction
    }

    @Test func aPauseFreezesTheTimerAndResumeContinuesFromWhatWasLeft() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        await clock.advance(by: 1.2)
        try await room.pause(by: "p2")
        var view = await room.view(for: "p1", since: nil)
        #expect(view.pause?.name == "P2" && abs((view.timerLeft ?? 0) - 0.8) < 0.01)

        await clock.advance(by: 120)
        view = await room.view(for: "p1", since: nil)
        #expect(view.race?.stage.kind == "orders" && view.members.allSatisfy { $0.timeouts == nil })
        let p1 = try await faction(room, of: "p1")
        await #expect(throws: Abort.self) { try await room.orders([p1.rawValue: 4], by: "p1") }

        try await room.resume(by: "p1")
        view = await room.view(for: "p1", since: nil)
        #expect(view.pause == nil && view.pauses?.first?.resumedBy == "P1" && abs((view.timerLeft ?? 0) - 0.8) < 0.01)
        await clock.advance(by: 0.7)
        #expect(await room.members.allSatisfy { $0.timeouts == nil })
        await clock.advance(by: 0.2)
        #expect(await room.members.allSatisfy { $0.timeouts == 1 })
    }

    @Test func eachPlayerHasTwoPausesThatRunOutOnTheirOwn() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        try await room.pause(by: "p2")
        await #expect(throws: Abort.self) { try await room.pause(by: "p1") }
        await #expect(throws: Abort.self) { try await room.resume(by: "outsider") }
        await clock.advance(by: SiteSettings().seconds(.pauseLength) + 1)
        #expect(await room.pause == nil)
        #expect(await room.view(for: "p2", since: nil).pauses?.last?.resumedBy == "Time")

        try await room.pause(by: "p2")
        try await room.resume(by: "p2")
        #expect(await room.view(for: "p2", since: nil).pausesLeft == 0)
        await #expect(throws: Abort.self) { try await room.pause(by: "p2") }
        try await room.pause(by: nil)
        await clock.advance(by: SiteSettings().seconds(.pauseLength) * 3)
        #expect(await room.pause != nil, "the admin's pause has no time limit")
        #expect(await room.summary.paused == true)
    }

    @Test func aPausedRaceIsStillPausedAfterARestart() async throws {
        let clock = ManualClock()
        let room = try await racing(clock)
        await clock.advance(by: 1.5)
        try await room.pause(by: "p1")
        let restored = try Room(await room.snapshot, store: nil, clock: clock)
        await restored.resumeTimer()
        await clock.advance(by: 60)
        var view = await restored.view(for: "p2", since: nil)
        #expect(view.pause?.by == "p1" && abs((view.timerLeft ?? 0) - 0.5) < 0.01 && view.members.allSatisfy { $0.timeouts == nil })
        await clock.advance(by: SiteSettings().seconds(.pauseLength) - 60 + 0.6)
        view = await restored.view(for: "p2", since: nil)
        #expect(view.pause == nil && view.members.allSatisfy { $0.timeouts == 1 })
    }

    @Test func aPlayerWhoNeverPreparesIsAbandonedToABot() async throws {
        let clock = ManualClock()
        let room = Room(code: "GONE01", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 45), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants where e.owner == "p1" {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) - 1)
        #expect(await room.members.first { $0.id == "p2" }?.left == nil)
        await clock.advance(by: 2)
        let p2 = try #require(await room.members.first { $0.id == "p2" })
        #expect(p2.left == true && p2.abandoned == true && p2.bot == .steady)
        #expect(await room.view(for: "p1", since: nil).phase == .racing)

        try await room.join(Member(id: "p2", name: "P2"))
        let back = try #require(await room.members.first { $0.id == "p2" })
        #expect(back.left == nil && back.abandoned == nil && back.bot == nil)
    }

    @Test func aPauseStopsTheAbandonClock() async throws {
        let clock = ManualClock()
        let room = Room(code: "GONE02", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 45), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants where e.owner == "p1" {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        await clock.advance(by: 100)
        try await room.pause(by: "p1")
        await clock.advance(by: 250)
        try await room.resume(by: "p1")
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) - 100 - 10)
        #expect(await room.members.first { $0.id == "p2" }?.left == nil)
        await clock.advance(by: 20)
        #expect(await room.members.first { $0.id == "p2" }?.abandoned == true)
    }

    @Test(arguments: [(WalkAway.hold, BotKind.holding), (.coast, .coasting), (.retire, .holding)])
    func anAbandonedPlayerFollowsTheHostsWalkAwayChoice(walkAway: WalkAway, stand: BotKind) async throws {
        let clock = ManualClock()
        let room = Room(code: "GONE03", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, walkAway: walkAway, turnTimer: 45), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2", onTimeout: .veteran))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants where e.owner == "p1" {
            try await room.prepare(prep, for: e.faction, by: e.owner)
        }
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) + 1)
        let p2 = try #require(await room.members.first { $0.id == "p2" })
        #expect(p2.abandoned == true && p2.bot == stand)
        let mine = try #require(await room.view(for: "p1", since: nil).race?.chariots.first { $0.owner == "p2" })
        #expect((mine.status == .flipped) == (walkAway == .retire))
    }

    @Test func withABotChoiceTheAbandonedPlayersOwnTimeoutBotDrives() async throws {
        let clock = ManualClock()
        let room = Room(code: "GONE05", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 45), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2", onTimeout: .veteran))
        try await room.start(by: "p1")
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) + 1)
        #expect(await room.members.first { $0.id == "p2" }?.bot == .veteran)
    }

    @Test func byTheBookTheAbandonedPlayerMissesEveryCountdown() async throws {
        let clock = ManualClock()
        let room = Room(code: "GONE04", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, turnTimer: 5, byTheBook: true), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2", onTimeout: .veteran))
        try await room.start(by: "p1")
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) + 1)
        #expect(await room.members.allSatisfy { $0.abandoned == true && $0.bot == .book })
    }

    @Test func anUntimedRaceHasNoAbandonTimer() async throws {
        let clock = ManualClock()
        let room = Room(code: "GONE03", track: Tracks.oval, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        await clock.advance(by: SiteSettings().seconds(.abandonAfter) * 4)
        #expect(await room.members.allSatisfy { $0.left == nil && $0.idle == nil })
    }
}
