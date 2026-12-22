import Foundation
import Testing
@testable import RaceEngine

private let track = Tracks.oval

private func sq(_ lane: Int, _ segment: String, _ index: Int) -> SquareID {
    track.squares(lane: lane, segment: segment)[index].id
}

private func stats(_ faction: Faction, endurance: Int = 40, modifier: Int = 0) -> Chariot {
    Chariot(
        faction: faction,
        driver: Driver(modifier: modifier, hits: 7),
        car: Car(type: .normal),
        team: Team(speeds: [5, 4, 4, 5], endurance: endurance)
    )
}

/// Team at `index` of a lane/segment, car directly behind it.
private func entrant(_ faction: Faction, _ owner: PlayerID = "p", lane: Int, segment: String = "home", at index: Int,
                     endurance: Int = 40) -> RaceChariot {
    let team = sq(lane, segment, index)
    return RaceChariot(faction: faction, owner: owner, stats: stats(faction, endurance: endurance),
                       team: team, car: track.square(team).previous!)
}

/// Orders in, `mover` first, its phase begun without straining.
private func moving(_ chariots: [RaceChariot], speeds: [Faction: Int], turn: Int = 2) throws -> Race {
    var race = Race(track: track, chariots: chariots, turn: turn)
    for c in chariots { try race.submitTurnSpeed(speeds[c.faction] ?? 0, for: c.faction, by: c.owner) }
    var dice = ScriptedDice([1, 1, 1, 1, 1, 1, 1, 1, 1, 1].map { _ in 1 })
    race.startTurnIfReady(dice: &dice)
    return race
}

@Suite struct TurnOrderTests {
    @Test func turnSpeedsAreBoundedAndSecret() throws {
        var race = Race(track: track, chariots: [entrant(.red, "ann", lane: 1, at: 5), entrant(.blue, "bo", lane: 2, at: 5)], turn: 2)
        #expect(throws: Race.Failure.speedOutOfRange(max: 18)) { try race.submitTurnSpeed(19, for: .red, by: "ann") }
        #expect(throws: Race.Failure.notYourFaction(.red)) { try race.submitTurnSpeed(5, for: .red, by: "bo") }
        try race.submitTurnSpeed(18, for: .red, by: "ann")
        #expect(race.orders(visibleTo: "bo").isEmpty)
        #expect(race.awaitingOrders == [.blue])
        var dice = SeededDice(seed: 1)
        race.startTurnIfReady(dice: &dice)
        #expect(race.stage == .orders)
        try race.submitTurnSpeed(0, for: .blue, by: "bo")
        race.startTurnIfReady(dice: &dice)
        #expect(Set(race.order) == [.red, .blue])
        #expect(race.stage == .awaitingStart(race.order[0]))
        #expect(race.orders(visibleTo: "bo").count == 2)
    }

    @Test func everyChariotMovesOnceThenANewTurn() throws {
        var race = try moving([entrant(.red, lane: 1, at: 5), entrant(.blue, lane: 3, at: 5)], speeds: [.red: 2, .blue: 1])
        var dice = ScriptedDice([])
        for _ in 0..<2 {
            try race.beginMove(strain: false, dice: &dice)
            while race.currentPhase != nil { try race.perform(.forward) }
        }
        #expect(race.turn == 3)
        #expect(race.stage == .orders)
        #expect(race.chariot(.red).team == sq(1, "home", 7))
        #expect(race.chariot(.blue).team == sq(3, "home", 6))
    }
}

@Suite struct MovementPhaseTests {
    func solo(speed: Int, lane: Int = 4, segment: String = "home", at index: Int = 5, endurance: Int = 40,
              others: [RaceChariot] = []) throws -> Race {
        var race = try moving([entrant(.red, lane: lane, segment: segment, at: index, endurance: endurance)] + others,
                              speeds: [.red: speed])
        // Others ordered 0 move first and end at once; red is then the mover.
        var dice = ScriptedDice([])
        while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &dice) }
        try race.beginMove(strain: false, dice: &dice)
        return race
    }

    @Test func forwardCostsOneAndTheCarFollows() throws {
        var race = try solo(speed: 3)
        try race.perform(.forward)
        #expect(race.chariot(.red).team == sq(4, "home", 6))
        #expect(race.chariot(.red).car == sq(4, "home", 5))
        #expect(race.currentPhase?.remaining == 2)
    }

    @Test func straightLaneChangesCostTwoInsideOneOutside() throws {
        var race = try solo(speed: 3)
        try race.perform(.laneChange(.outside))
        #expect(race.chariot(.red).team == sq(5, "home", 6))
        #expect(race.chariot(.red).car == sq(5, "home", 5))
        #expect(race.currentPhase?.remaining == 2)
        try race.perform(.laneChange(.inside))
        #expect(race.chariot(.red).team == sq(4, "home", 7))
        #expect(race.currentPhase == nil)
    }

    @Test func insideLaneChangeNeedsTwoMovementFactors() throws {
        var race = try solo(speed: 2)
        try race.perform(.forward)
        #expect(throws: Race.Failure.notEnoughMovement) { try race.perform(.laneChange(.inside)) }
    }

    @Test func laneChangeNeedsTeamAndCarSquaresFree() throws {
        // Blue's team sits where red's car would land.
        let blue = entrant(.blue, lane: 5, at: 5)
        var race = try solo(speed: 3, others: [blue])
        #expect(throws: Race.Failure.occupied) { try race.perform(.laneChange(.outside)) }
        #expect(race.check(.laneChange(.inside)) == nil)
    }

    @Test func innermostLaneCannotTurnIntoTheSpina() throws {
        let race = try solo(speed: 3, lane: 1)
        #expect(race.check(.laneChange(.inside)) == .wall)
        let outer = try solo(speed: 3, lane: 8)
        #expect(outer.check(.laneChange(.outside)) == .wall)
    }

    @Test func blockedChariotMaySideslipForThree() throws {
        let blue = entrant(.blue, lane: 4, at: 8)
        var race = try solo(speed: 4, others: [blue])
        #expect(race.check(.forward) == nil)
        try race.perform(.forward)
        #expect(race.isBlocked(.red))
        #expect(race.check(.forward) == .blocked)
        #expect(race.check(.laneChange(.outside)) == .blocked)
        try race.perform(.sideslip(.outside))
        #expect(race.chariot(.red).team == sq(5, "home", 6))
        #expect(race.chariot(.red).car == sq(5, "home", 5))
        #expect(race.currentPhase == nil)
    }

    @Test func sideslipOnlyWhenBlocked() throws {
        let race = try solo(speed: 4)
        #expect(race.check(.sideslip(.outside)) == .notBlocked)
    }

    /// Lane 1, blue two squares ahead and green beside: one step forward, then nowhere to go.
    private func boxedLane(speed: Int) throws -> Race {
        let others = [
            entrant(.blue, lane: 1, at: 8),
            RaceChariot(faction: .green, owner: "p", stats: stats(.green), team: sq(2, "home", 7), car: sq(2, "home", 6)),
        ]
        return try solo(speed: speed, lane: 1, others: others)
    }

    @Test func boxedInLaterMaySideslipNow() throws {
        var race = try boxedLane(speed: 4)
        #expect(!race.isBlocked(.red))
        #expect(race.check(.forward) == nil)
        try race.perform(.sideslip(.outside))
        #expect(race.chariot(.red).team == sq(2, "home", 5))
        #expect(race.currentPhase?.remaining == 1)
    }

    @Test func aRouteThatOnlyBrakingFinishesStillAllowsTheSideslip() throws {
        let race = try boxedLane(speed: 4)
        #expect(race.check(.brake(3)) == nil)
        #expect(race.legalActions().contains(.sideslip(.outside)))
    }

    @Test func noEarlySideslipWhileARouteSpendsEveryMF() throws {
        // Without green, the lane change out spends them.
        let race = try solo(speed: 4, lane: 1, others: [entrant(.blue, lane: 1, at: 8)])
        #expect(race.check(.sideslip(.outside)) == .notBlocked)
    }

    @Test func cornerSideslipGoesBesideOrPartlyBehind() throws {
        // Lane 2 square 1 of turn 1; ahead is blocked.
        let team = sq(2, "turn1", 1)
        let blue = RaceChariot(faction: .blue, owner: "p", stats: stats(.blue), team: track.square(team).next,
                               car: sq(2, "turn1", 3))
        var race = try moving(
            [RaceChariot(faction: .red, owner: "p", stats: stats(.red), team: team, car: track.square(team).previous!), blue],
            speeds: [.red: 3])
        var dice = ScriptedDice([])
        while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &dice) }
        try race.beginMove(strain: false, dice: &dice)
        try race.perform(.sideslip(.outside))
        let landed = race.chariot(.red).team
        #expect(track.square(landed).lane == 3)
        #expect([.parallel, .partiallyBehind].contains(track.relation(of: landed, to: team)))
    }

    @Test func brakingSpendsEndurance() throws {
        var race = try solo(speed: 3, endurance: 2)
        #expect(race.check(.brake(3)) == .notEnoughEndurance)
        try race.perform(.brake(2))
        #expect(race.chariot(.red).stats.team.endurance == 0)
        #expect(race.chariot(.red).team == sq(4, "home", 5))
        #expect(race.check(.brake(1)) == .notEnoughEndurance)
        try race.perform(.forward)
        #expect(race.currentPhase == nil)
    }

    @Test func stuckChariotLosesItsRemainingEndurance() throws {
        // Ahead and both sideslip squares taken; red cannot move, and 1 endurance cannot brake 3.
        let others = [
            entrant(.blue, lane: 4, at: 6),
            RaceChariot(faction: .green, owner: "p", stats: stats(.green), team: sq(3, "home", 5), car: sq(3, "home", 4)),
            RaceChariot(faction: .white, owner: "p", stats: stats(.white), team: sq(5, "home", 5), car: sq(5, "home", 4)),
        ]
        let race = try moving([entrant(.red, lane: 4, at: 4, endurance: 1)] + others, speeds: [.red: 3])
        var r = race
        var dice = ScriptedDice([])
        while r.stage != .awaitingStart(.red) { try r.beginMove(strain: false, dice: &dice) }
        try r.beginMove(strain: false, dice: &dice)
        try r.perform(.brake(1))
        #expect(r.chariot(.red).stats.team.endurance == 0)
        #expect(r.events.contains(.stuck(.red, enduranceLost: 0)))
        // 6.7.4: the chariot ahead rams the stuck team; red picks the horse (9.6.1).
        let ram = try #require(r.currentPhase?.pendingAttack)
        #expect(ram.attacker == .blue && ram.defender == .red && ram.target == .team && ram.fromAhead)
        #expect(r.defenceOptions() == [.hold])
        var roll = ScriptedDice([3, 3])
        try r.defend(.hold, horse: 2, dice: &roll)
        #expect(r.chariot(.red).stats.team.horses[2].damage == 1)
        #expect(r.currentPhase == nil)
    }

    @Test func outsideTheBookAStuckChariotsRamHitsARandomHorse() throws {
        // Ruling (ttt, 2026-12-21): off the book the horse is drawn at random, whatever the defender asks for.
        let others = [
            entrant(.blue, lane: 4, at: 6),
            RaceChariot(faction: .green, owner: "p", stats: stats(.green), team: sq(3, "home", 5), car: sq(3, "home", 4)),
            RaceChariot(faction: .white, owner: "p", stats: stats(.white), team: sq(5, "home", 5), car: sq(5, "home", 4)),
        ]
        var r = try moving([entrant(.red, lane: 4, at: 4, endurance: 1)] + others, speeds: [.red: 3])
        r.randomRamHorse = true
        var dice = ScriptedDice([])
        while r.stage != .awaitingStart(.red) { try r.beginMove(strain: false, dice: &dice) }
        try r.beginMove(strain: false, dice: &dice)
        try r.perform(.brake(1))
        #expect(r.currentPhase?.pendingAttack?.fromAhead == true)
        // The draw (2 → the second horse) comes before the injury dice.
        var roll = ScriptedDice([2, 3, 3])
        try r.defend(.hold, horse: 2, dice: &roll)
        #expect(roll.isExhausted)
        #expect(r.chariot(.red).stats.team.horses[1].damage == 1)
        #expect(r.chariot(.red).stats.team.horses[2].damage == 0)
        #expect(r.events.contains { if case .horseInjured(.red, horse: 2, roll: _, points: _, dead: _, enduranceLost: _, left: _) = $0 { true } else { false } })
    }
}

@Suite struct StartAndStrainTests {
    @Test func firstTurnStandingStartComesOffTurnSpeed() throws {
        var race = try moving([entrant(.red, lane: 4, at: 5)], speeds: [.red: 10], turn: 1)
        var dice = ScriptedDice([4])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.currentPhase?.standingStartRoll == 4)
        #expect(race.currentPhase?.remaining == 6)
    }

    @Test func standingStartNeverGoesBelowZero() throws {
        var race = try moving([entrant(.red, lane: 4, at: 5)], speeds: [.red: 2], turn: 1)
        var dice = ScriptedDice([6])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.stage == .orders)
    }

    @Test func voluntaryStrainAddsTheRollAndCostsEndurance() throws {
        var race = try moving([entrant(.red, lane: 4, at: 5)], speeds: [.red: 11])
        var dice = ScriptedDice([2])
        try race.beginMove(strain: true, dice: &dice)
        #expect(race.currentPhase?.totalSpeed == 13)
        #expect(race.chariot(.red).stats.team.endurance == 38)
    }

    @Test func strainIsCappedByRemainingEndurance() throws {
        var race = try moving([entrant(.red, lane: 4, at: 5, endurance: 2)], speeds: [.red: 5])
        var dice = ScriptedDice([5])
        try race.beginMove(strain: true, dice: &dice)
        #expect(race.currentPhase?.strainAdded == 2)
        #expect(race.currentPhase?.remaining == 7)
        #expect(race.chariot(.red).stats.team.endurance == 0)
    }

    @Test func noStrainWithoutWhipEnduranceOrWithNegativeModifier() throws {
        var c = entrant(.red, lane: 4, at: 5)
        c.stats.driver.hasWhip = false
        var race = try moving([c], speeds: [.red: 5])
        var dice = ScriptedDice([3])
        #expect(throws: Race.Failure.cannotStrain) { try race.beginMove(strain: true, dice: &dice) }

        var d = entrant(.red, lane: 4, at: 5)
        d.stats.driver.currentModifier = -1
        #expect(!(try moving([d], speeds: [.red: 5])).canStrain(.red))
        #expect(!(try moving([entrant(.red, lane: 4, at: 5, endurance: 0)], speeds: [.red: 5])).canStrain(.red))
    }

    @Test func rulebookStrainExampleTotals() throws {
        // 6.5.2.5: Turn Speed 11, whip roll 2: total 13, two endurance for the whip.
        var race = try moving([entrant(.red, lane: 1, at: 5)], speeds: [.red: 11])
        var dice = ScriptedDice([2])
        try race.beginMove(strain: true, dice: &dice)
        #expect(race.currentPhase?.totalSpeed == 13)
        #expect(race.chariot(.red).stats.team.endurance == 38)
    }
}

@Suite struct CommitTests {
    func ready(speed: Int) throws -> Race {
        var race = try moving([entrant(.red, lane: 4, at: 5)], speeds: [.red: speed])
        var dice = ScriptedDice([])
        try race.beginMove(strain: false, dice: &dice)
        return race
    }

    @Test func pathIsAllOrNothing() throws {
        var race = try ready(speed: 3)
        #expect(throws: Race.Failure.notEnoughMovement) {
            var dice = ScriptedDice([])
            try race.commit([.forward, .forward, .laneChange(.inside)], dice: &dice)
        }
        #expect(race.chariot(.red).team == sq(4, "home", 5))
        #expect(race.currentPhase?.remaining == 3)
        var dice = ScriptedDice([])
        try race.commit([.forward, .laneChange(.inside)], dice: &dice)
        #expect(race.chariot(.red).team == sq(3, "home", 7))
        #expect(race.currentPhase == nil)
    }

    @Test func optionsShowWhereEachStepLands() throws {
        let race = try ready(speed: 3)
        let options = race.options()
        #expect(options.first { $0.action == .forward }?.team == sq(4, "home", 6))
        #expect(options.first { $0.action == .laneChange(.outside) }?.team == sq(5, "home", 6))
        #expect(options.contains { $0.action == .brake(3) })
        #expect(!options.contains { if case .sideslip = $0.action { true } else { false } })
    }

    @Test func actionsUseReadableJSON() throws {
        let json = try String(decoding: JSONEncoder().encode(MoveAction.laneChange(.inside)), as: UTF8.self)
        #expect(json.contains(#""type":"laneChange""#) && json.contains(#""side":"inside""#))
        let back = try JSONDecoder().decode(MoveAction.self, from: Data(#"{"type":"brake","count":2}"#.utf8))
        #expect(back == .brake(2))
    }
}

@Suite struct RouteTests {
    @Test func cheapestRouteToASquareAhead() throws {
        var race = try moving([entrant(.red, lane: 4, at: 5)], speeds: [.red: 6])
        var dice = ScriptedDice([])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.route(to: sq(4, "home", 9)) == [.forward, .forward, .forward, .forward])
        let outside = try #require(race.route(to: sq(5, "home", 8)))
        #expect(outside.map(\.cost).reduce(0, +) == 3)
        #expect(outside.filter { $0 == .laneChange(.outside) }.count == 1)
        #expect(race.route(to: sq(4, "home", 20)) == nil)
    }

    @Test func reachCoversEverySquareWithinTheMove() throws {
        var race = try moving([entrant(.red, lane: 4, at: 5)], speeds: [.red: 6])
        var dice = ScriptedDice([])
        try race.beginMove(strain: false, dice: &dice)
        let map = race.reach()
        let ahead = try #require(map[sq(4, "home", 6)])
        #expect(ahead.from == nil && ahead.action == .forward && ahead.cost == 1 && ahead.left == 5)
        #expect(map[sq(4, "home", 11)]?.left == 0)
        #expect(map[sq(4, "home", 12)] == nil)
        #expect(map.values.allSatisfy { $0.cost <= 6 && $0.cost + $0.left == 6 && $0.checks == 0 })
        // Inside costs 2 MF (6.3), so Lane 3 is reached one square short of Lane 4.
        #expect(map[sq(3, "home", 10)]?.cost == 6)
        #expect(map[sq(3, "home", 11)] == nil)
        for (square, step) in map {
            #expect(race.route(to: square)?.map(\.cost).reduce(0, +) == step.cost)
        }
    }
}
