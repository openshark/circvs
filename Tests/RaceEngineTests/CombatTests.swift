import Testing
@testable import RaceEngine

private let oval = Tracks.oval

private func sq(_ lane: Int, _ index: Int, _ segment: String = "home") -> SquareID {
    oval.squares(lane: lane, segment: segment)[index].id
}

private func chariot(_ faction: Faction, lane: Int, at index: Int, car: CarType = .normal, modifier: Int = 0,
                     hits: Int = 7, speeds: [Int] = [5, 4, 4, 5], endurance: Int = 40) -> RaceChariot {
    let team = sq(lane, index)
    return RaceChariot(
        faction: faction, owner: "p",
        stats: Chariot(faction: faction, driver: Driver(modifier: modifier, hits: hits), car: Car(type: car),
                       team: Team(speeds: speeds, endurance: endurance)),
        team: team, car: oval.square(team).previous!)
}

/// Turn 2, `mover` moving at `speed`, everyone else ordered 0 and already done.
private func moving(_ chariots: [RaceChariot], mover: Faction = .red, speed: Int = 10, boost: Bool = false) throws -> Race {
    var race = Race(track: oval, chariots: chariots, turn: 2)
    for c in chariots { try race.submitTurnSpeed(c.faction == mover ? speed : 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    var none = ScriptedDice([])
    while race.stage != .awaitingStart(mover) { try race.beginMove(strain: false, dice: &none) }
    try race.beginMove(strain: false, boost: boost, dice: &none)
    return race
}

/// Red in lane 4 with its car beside blue's team in lane 5.
private func sideBySide(red: RaceChariot? = nil, blue: RaceChariot? = nil, others: [RaceChariot] = []) throws -> Race {
    try moving([red ?? chariot(.red, lane: 4, at: 10), blue ?? chariot(.blue, lane: 5, at: 9)] + others)
}

private func attacked(_ race: Race, _ kind: AttackKind, _ target: AttackTarget = .team,
                      defence: Defence = .hold, dice: [Int]) throws -> Race {
    var race = race
    try race.attack(.blue, kind: kind, target: target)
    var d = ScriptedDice(dice)
    try race.defend(defence, dice: &d)
    return race
}

@Suite struct CombatTableTests {
    @Test func lashFactorChartCorners() {
        #expect(LashFactorChart.result(roll: 2, factor: -4) == .movementLoss)
        #expect(LashFactorChart.result(roll: 2, factor: 5) == .whipGrabbed)
        #expect(LashFactorChart.result(roll: 7, factor: 0) == .whipGrabbed)
        #expect(LashFactorChart.result(roll: 12, factor: 5) == .brake)
        #expect(LashFactorChart.result(roll: 8, factor: -1) == .none)
        #expect((2...12).map { LashFactorChart.result(roll: $0, factor: 1) }
            == [.movementLoss, .wound, .brake, .movementLoss, .whipGrabbed, .swerve, .wound, .none, .brake, .none, .brake])
    }

    @Test func lashFactorIsClamped() {
        #expect(LashFactorChart.factor(attacker: 20, defender: 2) == 5)
        #expect(LashFactorChart.factor(attacker: 2, defender: 20) == -4)
    }

    @Test func carAndWheelTables() {
        #expect([6, 7, 9, 10, 12, 13].map(CarDamageTable.result) == [.attacker, .both, .both, .none, .none, .defender])
        #expect([0, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 18].map(WheelDamageChart.points)
            == [1, 1, 2, 2, 3, 3, 4, 4, 5, 6, 7, 8, 8])
    }
}

@Suite struct AttackTests {
    @Test func carBesideTeamOrCarPicksTheTarget() throws {
        let race = try sideBySide()
        #expect(race.attackOptions() == [AttackOption(defender: .blue, target: .team, side: .inside, kinds: [.lash, .ram])])
        let besideCar = try sideBySide(blue: chariot(.blue, lane: 5, at: 10))
        #expect(besideCar.attackOptions().map(\.target) == [.car])
    }

    @Test func noAttackFromBehindOrTwoLanesOver() throws {
        #expect(try sideBySide(blue: chariot(.blue, lane: 5, at: 12)).attackOptions().isEmpty)
        #expect(try sideBySide(blue: chariot(.blue, lane: 6, at: 9)).attackOptions().isEmpty)
    }

    @Test func attackCostsOneAndOnlyOncePerSquare() throws {
        let race = try attacked(try sideBySide(), .ram, dice: [1, 1])
        #expect(race.currentPhase?.remaining == 9)
        #expect(race.attackOptions().isEmpty)
    }

    @Test func noLashWithoutAWhip() throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.stats.driver.hasWhip = false
        #expect(try sideBySide(red: red).attackOptions().first?.kinds == [.ram])
    }

    @Test func movingIsBlockedUntilTheDefenderAnswers() throws {
        var race = try sideBySide()
        try race.attack(.blue, kind: .ram, target: .team)
        #expect(race.check(.forward) == .attackPending)
        #expect(race.legalActions().isEmpty)
    }
}

@Suite struct DefenceTests {
    @Test func successfulBrakeMovesBackForTwoEndurance() throws {
        let race = try attacked(try sideBySide(), .ram, defence: .brake, dice: [1, 1, 3, 3])
        let blue = race.chariot(.blue)
        #expect(blue.team == sq(5, 8) && blue.car == sq(5, 7))
        #expect(blue.stats.team.endurance == 38)
        #expect(blue.stats.team.horses.allSatisfy { $0.damage == 0 })
    }

    @Test func failedDefenceHoldsAndTakesTheAttack() throws {
        // Attacker 12 beats 2; the ram then rolls 9: two points on the inside horse.
        let race = try attacked(try sideBySide(), .ram, defence: .brake, dice: [6, 6, 1, 1, 5, 4])
        let blue = race.chariot(.blue)
        #expect(blue.team == sq(5, 9))
        #expect(blue.stats.team.horses[0].damage == 2)
    }

    @Test func evadeIsALaneChangeAwayPaidNextPhase() throws {
        let race = try attacked(try sideBySide(), .lash, defence: .evade, dice: [1, 1, 1, 1])
        let blue = race.chariot(.blue)
        #expect(blue.team == sq(6, 10))
        #expect(blue.next.speedLoss == 1)
    }

    @Test func noBrakeWithAChariotBehind() throws {
        var race = try sideBySide(others: [chariot(.white, lane: 5, at: 7)])
        try race.attack(.blue, kind: .ram, target: .team)
        #expect(race.defenceOptions() == [.hold, .evade])
    }
}

@Suite struct LashTests {
    @Test func heldOffLashOffersOneMF() throws {
        let race = try attacked(try sideBySide(), .lash, dice: [2, 2])
        let blue = race.chariot(.blue)
        #expect(blue.stats.team.endurance == 39)
        #expect(blue.next.optionalBoost == 1 && blue.next.forcedBoost == 0)
    }

    @Test func winningLashForcesTheDifference() throws {
        let race = try attacked(try sideBySide(), .lash, dice: [6, 3])
        let blue = race.chariot(.blue)
        #expect(blue.stats.team.endurance == 37)
        #expect(blue.next.forcedBoost == 3)
    }

    @Test func lashBoostCountsInTheNextPhase() throws {
        var blue = chariot(.blue, lane: 5, at: 9)
        blue.next = NextPhase(speedLoss: 0, forcedBoost: 3, optionalBoost: 1)
        let race = try moving([chariot(.red, lane: 4, at: 2), blue], mover: .blue, speed: 10, boost: true)
        #expect(race.currentPhase?.totalSpeed == 14)
        #expect(race.chariot(.blue).next == NextPhase())
        #expect(race.declared.last?.optionalMFs == 1)
    }

    @Test func aDeclinedLashBoostIsNotLogged() throws {
        var blue = chariot(.blue, lane: 5, at: 9)
        blue.next = NextPhase(speedLoss: 0, forcedBoost: 0, optionalBoost: 1)
        let race = try moving([chariot(.red, lane: 4, at: 2), blue], mover: .blue, speed: 10, boost: false)
        #expect(race.currentPhase?.totalSpeed == 10)
        #expect(race.declared.last?.optionalMFs == nil)
    }

    @Test func exhaustedTeamIgnoresLashes() throws {
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 9, endurance: 0)), .lash, dice: [6, 6, 1, 1])
        #expect(race.chariot(.blue).next == NextPhase())
    }

    @Test func woundAlsoCostsMovement() throws {
        // Factor +5 (12 against 2), chart roll 6: W; then a die of movement loss.
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 10)), .lash, .car, dice: [6, 6, 1, 1, 3, 3, 4])
        let blue = race.chariot(.blue)
        #expect(blue.stats.driver.hitsTaken == 1)
        #expect(blue.next.speedLoss == 4)
    }

    @Test func grabbedWhipIsLost() throws {
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 10)), .lash, .car, dice: [6, 6, 1, 1, 1, 1])
        #expect(!race.chariot(.red).stats.driver.hasWhip)
        #expect(race.chariot(.blue).stats.driver.hasWhip)
    }

    /// Ruling (ttt, 2026-12-18): the factor is capped first, then the long whip adds 2, capped again at +5.
    @Test(arguments: [(true, [1, 1, 6, 6], -2), (true, [6, 6, 1, 1], 5), (false, [1, 1, 6, 6], -4)])
    func longWhipAddsTwoAfterTheCap(long: Bool, totals: [Int], factor: Int) throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.stats.driver.longWhip = long ? true : nil
        let race = try attacked(try sideBySide(red: red, blue: chariot(.blue, lane: 5, at: 10)), .lash, .car,
                                dice: totals + [4, 4] + Array(repeating: 1, count: 10))
        let lashed = race.events.compactMap { event -> Int? in
            if case .lashedDriver(_, _, _, let factor, _, _) = event { return factor }
            return nil
        }
        #expect(lashed == [factor])
    }

    @Test func swerveMovesAwayFromTheAttacker() throws {
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 10)), .lash, .car, dice: [6, 6, 1, 1, 1, 2])
        #expect(oval.square(race.chariot(.blue).team).lane == 6)
    }

    @Test func blockedSwerveRamsTheBlocker() throws {
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 10), others: [chariot(.white, lane: 6, at: 10)]),
                                .lash, .car, dice: [6, 6, 1, 1, 1, 2])
        let ram = try #require(race.currentPhase?.pendingAttack)
        #expect(ram.attacker == .blue && ram.defender == .white && ram.involuntary && ram.modifierPenalty == -3)
        #expect(race.chariot(.blue).next.speedLoss == 1)
    }

    @Test func swerveFromLaneEightFlips() throws {
        let race = try attacked(try moving([chariot(.red, lane: 7, at: 10), chariot(.blue, lane: 8, at: 10)]),
                                .lash, .car, dice: [6, 6, 1, 1, 1, 2])
        #expect(race.chariot(.blue).status == .flipped)
    }

    @Test func woundsLowerTheModifierAtHalfAndAThird() throws {
        var race = try sideBySide()
        let i = race.chariots.firstIndex { $0.faction == .blue }!
        let modifiers = (1...7).map { _ in
            _ = race.wound(i)
            return race.chariots[i].stats.driver.modifier
        }
        #expect(modifiers == [0, 0, 0, -1, -2, -2, -2])
        #expect(race.chariot(.blue).status == .flipped)
    }
}

@Suite struct RamTests {
    @Test func heavyCarAddsThreeToHorseInjury() throws {
        let race = try attacked(try sideBySide(red: chariot(.red, lane: 4, at: 10, car: .heavy)), .ram, dice: [3, 3])
        #expect(race.chariot(.blue).stats.team.horses[0].damage == 2)
    }

    @Test func outsideAttackerHitsTheRightHorse() throws {
        let race = try attacked(try moving([chariot(.red, lane: 6, at: 10), chariot(.blue, lane: 5, at: 9)]), .ram, dice: [3, 3])
        #expect(race.chariot(.blue).stats.team.horses.map(\.damage) == [0, 0, 0, 1])
    }

    @Test func carRamDamagesTheNearWheel() throws {
        // 15 on three dice: defender's car; wheel roll 6 is two points, then a flip check of 12.
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 10)), .ram, .car, dice: [5, 5, 5, 3, 3, 6, 6])
        #expect(race.chariot(.blue).stats.car.leftWheelDamage == 2)
        #expect(race.chariot(.red).stats.car.rightWheelDamage == 0)
    }

    @Test func lowCarRamHurtsBoth() throws {
        let race = try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 10)), .ram, .car, dice: [3, 3, 2, 1, 1, 1, 1])
        #expect(race.chariot(.blue).stats.car.leftWheelDamage == 1)
        #expect(race.chariot(.red).stats.car.rightWheelDamage == 1)
    }

    @Test func wheelOutOfBoxesFlips() throws {
        var blue = chariot(.blue, lane: 5, at: 10)
        blue.stats.car.leftWheelDamage = 9
        let race = try attacked(try sideBySide(blue: blue), .ram, .car, dice: [5, 5, 5, 1, 1])
        #expect(race.chariot(.blue).status == .flipped)
    }
}

@Suite struct DeadHorseTests {
    private func killed() throws -> Race {
        try attacked(try sideBySide(blue: chariot(.blue, lane: 5, at: 9, speeds: [1, 4, 4, 5])), .ram, dice: [3, 3])
    }

    @Test func deadHorseCostsEnduranceAndShieldsItsSide() throws {
        let race = try killed()
        let blue = race.chariot(.blue)
        #expect(blue.stats.team.horses[0].isDead && blue.stats.team.horsesLost == 1)
        #expect(blue.stats.team.endurance == 30)
        var next = race
        try next.perform(.forward)
        #expect(next.attackOptions().allSatisfy { $0.target != .team || $0.defender != .blue })
    }

    @Test func cutFreeTakesDiceLessCDMOffTheTurnSpeed() throws {
        var blue = chariot(.blue, lane: 5, at: 9, speeds: [1, 4, 4, 5])
        blue.stats.team.horses[0].damage = 1
        var race = Race(track: oval, chariots: [chariot(.red, lane: 3, at: 2), blue], turn: 2)
        try race.submitTurnSpeed(0, for: .red, by: "p")
        try race.submitTurnSpeed(10, for: .blue, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        var none = ScriptedDice([])
        while race.stage != .awaitingStart(.blue) { try race.beginMove(strain: false, dice: &none) }
        var dice = ScriptedDice([2, 2, 2])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.currentPhase?.remaining == 4)
        #expect(race.chariot(.blue).stats.team.horses.count == 3)
        #expect(race.attackOptions().isEmpty)
        #expect(race.check(.brake(1)) == .notEnoughEndurance)
    }

    @Test(arguments: [2, 3, 4]) func eachDeadHorseIsCutFreeAndItsPlaceKept(lost: Int) throws {
        var blue = chariot(.blue, lane: 5, at: 9, speeds: [5, 4, 3, 2])
        for h in (4 - lost)..<4 { blue.stats.team.horses[h].damage = blue.stats.team.horses[h].speed }
        blue.stats.team.horsesLost = lost
        var race = Race(track: oval, chariots: [blue], turn: 2)
        var dice = ScriptedDice(Array(repeating: 1, count: 200))
        for n in 1...lost {
            try race.submitTurnSpeed(min(5, blue.stats.maximumTurnSpeed), for: .blue, by: "p")
            race.startTurnIfReady(dice: &dice)
            try race.beginMove(strain: false, dice: &dice)
            #expect(race.chariot(.blue).stats.team.cutLoose == (0..<n).map { 4 - lost + $0 })
            #expect(race.chariot(.blue).stats.team.places.count == 4 - n)
            #expect(race.chariot(.blue).stats.team.cutSpeed == [5, 4, 3, 2].dropFirst(4 - lost).prefix(n).reduce(0, +))
            if n == lost { break }
            #expect(race.currentPhase == nil)
        }
        #expect(race.chariot(.blue).stats.team.places == Array(0..<(4 - lost)))
        #expect(race.chariot(.blue).status == (lost == 4 ? .flipped : .racing))
    }

    @Test func blockedOnTheCutFreeTurnLosesItsMFsButNoEndurance() throws {
        var blue = chariot(.blue, lane: 5, at: 9, speeds: [1, 4, 4, 5])
        blue.stats.team.horses[0].damage = 1
        let others = [chariot(.red, lane: 5, at: 10), chariot(.green, lane: 4, at: 9), chariot(.yellow, lane: 6, at: 9)]
        var race = Race(track: oval, chariots: others + [blue], turn: 2)
        for f in [Faction.red, .green, .yellow] { try race.submitTurnSpeed(0, for: f, by: "p") }
        try race.submitTurnSpeed(10, for: .blue, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        var none = ScriptedDice([])
        while race.stage != .awaitingStart(.blue) { try race.beginMove(strain: false, dice: &none) }
        let endurance = race.chariot(.blue).stats.team.endurance
        var dice = ScriptedDice([2, 2, 2])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.stuck(.blue, enduranceLost: 0)))
        #expect(race.chariot(.blue).stats.team.endurance == endurance)
        #expect(!race.events.contains { if case .attacked = $0 { true } else { false } })
    }

    @Test func failedCutFreeLeavesNoMovement() throws {
        var blue = chariot(.blue, lane: 5, at: 9, speeds: [1, 4, 4, 5])
        blue.stats.team.horses[0].damage = 1
        var race = Race(track: oval, chariots: [blue], turn: 2)
        try race.submitTurnSpeed(4, for: .blue, by: "p")
        var order = ScriptedDice([1])
        race.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([6, 6, 6])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.cutFree(.blue, roll: 18, success: false)))
        #expect(race.chariot(.blue).stats.team.hasDeadHorse)
        #expect(race.currentPhase == nil)
    }
}

@Suite struct NextPhaseTests {
    @Test func movementLossComesOffTheAvailableSpeed() throws {
        var blue = chariot(.blue, lane: 5, at: 9)
        blue.next.speedLoss = 4
        let race = try moving([chariot(.red, lane: 3, at: 2), blue], mover: .blue, speed: 18)
        #expect(race.currentPhase?.remaining == 14)
    }

    @Test func lossBelowTheWrittenSpeedDoesNothing() throws {
        var blue = chariot(.blue, lane: 5, at: 9)
        blue.next.speedLoss = 4
        let race = try moving([chariot(.red, lane: 3, at: 2), blue], mover: .blue, speed: 10)
        #expect(race.currentPhase?.remaining == 10)
    }
}

@Suite struct TurnHistoryTests {
    @Test func trailsFollowTheTeamAndClashesMarkBothChariots() throws {
        var race = try sideBySide()
        let start = race.chariot(.red).team, blue = race.chariot(.blue).team
        race = try attacked(race, .ram, dice: [1, 1, 6, 6, 3, 3, 3])
        try race.perform(.forward)
        let one = race.chariot(.red).team
        let (trails, clashes) = race.history()
        #expect(trails.map(\.faction) == [.red])
        #expect(trails.first?.squares == [start, one])
        var bare = clashes
        bare.indices.forEach { bare[$0].outcome = [] }
        #expect(bare == [Clash(attacker: .red, defender: .blue, kind: .ram, involuntary: false, from: start, at: blue)])
        let outcome = try #require(clashes.first?.outcome)
        #expect(outcome.contains { if case .defended(.blue, _, _, _, _) = $0 { true } else { false } })
        #expect(!outcome.contains { if case .moved = $0 { true } else { false } })
    }
}
