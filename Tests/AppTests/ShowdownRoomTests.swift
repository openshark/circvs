@testable import App
@testable import RaceEngine
import Testing
import Vapor

/// A head-on ram on the Figure 8 in an online race: two secret picks on one clock.
@Suite struct ShowdownRoomTests {
    private let track = Tracks.figureEight

    /// p1 has just rammed p2's team head-on. Returns the attacker and the defender.
    private func headOn(_ clock: ManualClock, timer: Int? = 20) async throws -> (Room, Faction, Faction) {
        let room = Room(code: "BAWK01", track: track, host: Member(id: "p1", name: "P1"), seats: 2,
                        rules: RaceRules(teams: .oneEach, ruleset: .standard, turnTimer: timer), seed: 1, store: nil, clock: clock)
        try await room.join(Member(id: "p2", name: "P2"))
        try await room.start(by: "p1")
        for e in try #require(await room.view(for: "p1", since: nil).setup).entrants {
            try await room.prepare(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: e.faction, by: e.owner)
        }
        let race = try #require(await room.view(for: "p1", since: nil).race)
        for c in race.chariots { _ = try await room.orders([c.faction.rawValue: 12], by: c.owner) }
        let a = try #require(race.chariots.first { $0.owner == "p1" }).faction, d = try #require(race.chariots.first { $0.owner == "p2" }).faction
        let track = track
        await room.rigRace { race in
            let team = track.square(track.squares(lane: 4, segment: "cross1a")[4].id)
            let car = track.square(track.square(team.next).coincident!)
            let ai = race.index(of: a), di = race.index(of: d)
            race.chariots[di].team = team.id
            race.chariots[di].car = team.previous!
            race.chariots[ai].team = car.next
            race.chariots[ai].car = car.id
            race.stage = .awaitingStart(a)
            var dice = SeededDice(seed: 3)
            try? race.beginMove(strain: false, dice: &dice)
            try? race.attack(d, kind: .ram, target: .team, approach: .front)
        }
        #expect(await room.view(for: "p1", since: nil).race?.showdown?.waiting == [d, a])
        return (room, a, d)
    }

    private func picks(_ room: Room) async throws -> (Swerve, Swerve)? {
        let events = try #require(await room.view(for: "p1", since: 0).race).events
        return events.compactMap { if case .showdown(_, let a, _, let d, _) = $0 { (a, d) } else { nil } }.first
    }

    @Test func aPickStaysSecretUntilBothAreIn() async throws {
        let (room, a, d) = try await headOn(ManualClock(), timer: nil)
        await #expect(throws: (any Error).self) { try await room.swerve(SwerveRequest(faction: d, pick: .stay), by: "p1") }
        let first = try await room.swerve(SwerveRequest(faction: a, pick: .left), by: "p1")
        #expect(first.showdown?.waiting == [d])
        #expect(try await picks(room) == nil)
        let both = try await room.swerve(SwerveRequest(faction: d, pick: .left), by: "p2")
        #expect(both.showdown == nil)
        #expect(both.events.contains(.showdown(a, pick: .left, defender: d, answer: .left, crash: false)))
    }

    @Test func aTimeoutStaysTheCourse() async throws {
        let clock = ManualClock()
        let (room, a, _) = try await headOn(clock)
        _ = try await room.swerve(SwerveRequest(faction: a, pick: .right), by: "p1")
        await clock.advance(by: 81)
        let settled = try #require(try await picks(room))
        #expect(settled == (.right, .stay))
    }

    @Test func twoTimeoutsAtOnceCrash() async throws {
        let clock = ManualClock()
        let (room, _, _) = try await headOn(clock)
        await clock.advance(by: 81)
        let settled = try #require(try await picks(room))
        #expect(settled == (.stay, .stay))
    }
}
