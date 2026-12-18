import Testing
@testable import RaceEngine

private func square(_ track: Track, _ lane: Int, _ segment: String, _ index: Int) -> SquareID {
    track.squares(lane: lane, segment: segment)[index].id
}

private func chariot(_ faction: Faction, on track: Track, lane: Int, segment: String = "home", at index: Int? = nil,
                     speeds: [Int] = [5, 4, 4, 5], modifier: Int = 0, endurance: Int = 40) -> RaceChariot {
    let run = track.squares(lane: lane, segment: segment)
    let team = run[index ?? run.count - 1].id
    return RaceChariot(
        faction: faction, owner: "p",
        stats: Chariot(faction: faction, driver: Driver(modifier: modifier, hits: 7), car: Car(type: .normal),
                       team: Team(speeds: speeds, endurance: endurance)),
        team: team, car: track.square(team).previous!)
}

/// Turn 2 (no standing start), `mover` moving at `speed`, everyone else at 0 and already done.
private func moving(_ chariots: [RaceChariot], on track: Track = Tracks.oval, mover: Faction = .red, speed: Int,
                    strain: Bool = false, dice: [Int] = []) throws -> Race {
    var race = Race(track: track, chariots: chariots, turn: 2)
    for c in chariots { try race.submitTurnSpeed(c.faction == mover ? speed : 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    var none = ScriptedDice([])
    while race.stage != .awaitingStart(mover) { try race.beginMove(strain: false, dice: &none) }
    var d = ScriptedDice(dice)
    try race.beginMove(strain: strain, dice: &d)
    return race
}

private let oval = Tracks.oval

@Suite struct CornerStrainChartTests {
    @Test func rowElevenAcrossThePoints() {
        let row = (1...9).map { CornerStrainChart.result(row: 11, points: $0) }
        #expect(row == [.none, .none, .sideslip, .doubleSideslip, .jostle, .leftHorse, .rightHorse, .flip, .flip])
    }

    @Test func chartCorners() {
        #expect(CornerStrainChart.result(row: 4, points: 9) == .none)
        #expect(CornerStrainChart.result(row: 5, points: 9) == .sideslip)
        #expect(CornerStrainChart.result(row: 5, points: 8) == .none)
        #expect(CornerStrainChart.result(row: 10, points: 9) == .flip)
        #expect(CornerStrainChart.result(row: 13, points: 1) == .sideslip)
        #expect(CornerStrainChart.result(row: 14, points: 1) == .doubleSideslip)
        #expect(CornerStrainChart.result(row: 16, points: 2) == .rightHorse)
        #expect(CornerStrainChart.result(row: 18, points: 1) == .flip)
        #expect(CornerStrainChart.result(row: 18, points: 0) == .none)
    }

    @Test func rowIsThreeDiceMinusCurrentModifier() {
        #expect(CornerStrainChart.row(roll: 10, modifier: 2) == 8)
        #expect(CornerStrainChart.row(roll: 10, modifier: -3) == 13)
        #expect(CornerStrainChart.row(roll: 3, modifier: 2) == 4)
        #expect(CornerStrainChart.row(roll: 18, modifier: -3) == 18)
    }

    @Test func oddsSumToOne() {
        let odds = CornerStrainChart.odds(points: 10, modifier: 0)
        #expect(abs(odds.values.reduce(0, +) - 1) < 1e-9)
        #expect(abs((odds[.flip] ?? 0) - 135.0 / 216) < 1e-9)
        #expect(abs((CornerStrainChart.odds(points: 4, modifier: 0)[.none] ?? 0) - 81.0 / 216) < 1e-9)
    }

    @Test func horseInjuryTable() {
        #expect([5, 6, 8, 9, 10, 11, 12, 13, 14, 15].map(HorseInjuryTable.points) == [0, 1, 1, 2, 2, 3, 4, 5, 6, 8])
    }
}

@Suite struct CornerStrainTests {
    @Test func rulebookExampleTurnSpeedElevenInLaneOne() throws {
        // 6.5.2.5 example: speed 11 into a safe-8 lane costs three endurance and a check.
        var race = try moving([chariot(.red, on: oval, lane: 1)], speed: 11)
        try race.perform(.forward)
        #expect(race.currentPhase?.pendingCheck?.points == 3)
        #expect(race.chariot(.red).stats.team.endurance == 37)
        var dice = ScriptedDice([1, 1, 1])
        #expect(race.resolveStrainCheck(dice: &dice) == .none)
        #expect(race.currentPhase?.remaining == 10)
    }

    @Test func evasionMFsCarriedCountTowardStrain() throws {
        // 6.5.1.1 example: two MFs owed for evading inside count, though not moved.
        var red = chariot(.red, on: oval, lane: 1)
        red.next = NextPhase(speedLoss: 2, evaded: 2)
        var race = try moving([red], speed: 11)
        try race.perform(.forward)
        #expect(race.currentPhase?.pendingCheck?.points == 5)
        #expect(race.chariot(.red).stats.team.endurance == 35)
    }

    @Test func rulebookExampleWithWhip() throws {
        // Same, whipped for 2: total 13, two endurance for the whip and five for the corner.
        var race = try moving([chariot(.red, on: oval, lane: 1)], speed: 11, strain: true, dice: [2])
        try race.perform(.forward)
        #expect(race.currentPhase?.pendingCheck?.points == 5)
        #expect(race.chariot(.red).stats.team.endurance == 33)
    }

    @Test func checkedOncePerLaneAndAgainOnlyMovingInside() throws {
        var race = try moving([chariot(.red, on: oval, lane: 2)], speed: 12)
        var dice = ScriptedDice([1, 1, 1, 1, 1, 1])
        try race.commit([.forward], dice: &dice)
        #expect(race.chariot(.red).stats.team.endurance == 37)
        try race.commit([.forward], dice: &dice)
        #expect(race.check(.forward) == nil)
        try race.perform(.laneChange(.inside))
        #expect(race.currentPhase?.pendingCheck?.points == 4)
        #expect(race.chariot(.red).stats.team.endurance == 36)
        race.resolveStrainCheck(dice: &dice)
        try race.perform(.laneChange(.outside))
        #expect(race.currentPhase?.pendingCheck == nil)
    }

    @Test func anEvadeIntoTheCornerDoesNotStandForTheLanesCheck() throws {
        var race = try moving([chariot(.red, on: oval, lane: 2)], speed: 12)
        var dice = ScriptedDice(Array(repeating: 1, count: 12))
        race.evade(race.chariots.firstIndex { $0.faction == .red }!, side: .inside, dice: &dice)
        #expect(oval.square(race.chariot(.red).team).safeSpeed != nil)
        #expect(race.chariot(.red).stats.team.endurance < 40)
        try race.perform(.forward)
        #expect(race.currentPhase?.pendingCheck != nil)
    }

    @Test func noMoveWhileACheckIsWaiting() throws {
        var race = try moving([chariot(.red, on: oval, lane: 1)], speed: 11)
        try race.perform(.forward)
        #expect(race.check(.forward) == .strainCheckPending)
    }

    // Lane 1 at speed 18: 10 strain points, so 3 dice of 5…10 give S, SS, J, LH, RH, FP.
    func strained(roll: [Int], others: [RaceChariot] = [], red: RaceChariot = chariot(.red, on: oval, lane: 1))
        throws -> (Race, CornerStrainResult) {
        var race = try moving([red] + others, speed: 18)
        try race.perform(.forward)
        var dice = ScriptedDice(roll)
        let result = race.resolveStrainCheck(dice: &dice)
        return (race, result)
    }

    @Test func sideslipResultMovesOutFreeAndBansMovingIn() throws {
        let before = oval.square(square(oval, 1, "turn1", 0))
        let (race, result) = try strained(roll: [1, 1, 3])
        #expect(result == .sideslip)
        let red = race.chariot(.red)
        #expect(oval.square(red.team).lane == 2)
        #expect([.parallel, .partiallyBehind].contains(oval.relation(of: red.team, to: before.id)))
        #expect(race.currentPhase?.remaining == 17)
        #expect(race.check(.laneChange(.inside)) == .insideBanned)
    }

    @Test func doubleSideslipMovesTwoLanesAndBansStrainNextTurn() throws {
        let (race, result) = try strained(roll: [1, 1, 4])
        #expect(result == .doubleSideslip)
        #expect(oval.square(race.chariot(.red).team).lane == 3)
        #expect(race.chariot(.red).noStrainThroughTurn == 3)
    }

    @Test func blockedSideslipIsAnInvoluntaryRam() throws {
        let blue = chariot(.blue, on: oval, lane: 2, segment: "turn1", at: 0)
        let (race, _) = try strained(roll: [1, 1, 3], others: [blue])
        #expect(oval.square(race.chariot(.red).team).lane == 1)
        let ram = try #require(race.currentPhase?.pendingAttack)
        #expect(ram.involuntary && ram.kind == .ram)
        #expect(ram.attacker == .red && ram.defender == .blue && ram.modifierPenalty == -3)
        #expect(race.chariot(.red).next.speedLoss == 1)
    }

    @Test func aDeadHorseShieldsItsSideFromAForcedRam() throws {
        let blue = chariot(.blue, on: oval, lane: 2)
        var race = try moving([chariot(.red, on: oval, lane: 1), blue], speed: 18)
        try race.perform(.forward)
        var shielded = race
        shielded.chariots[shielded.index(of: .blue)].stats.team.horses[0].damage = 9
        var dice = ScriptedDice([1, 1, 3]), same = dice
        #expect(race.resolveStrainCheck(dice: &dice) == .sideslip)
        #expect(race.currentPhase?.pendingAttack?.target == .team)
        #expect(shielded.resolveStrainCheck(dice: &same) == .sideslip)
        #expect(shielded.currentPhase?.pendingAttack == nil)
        #expect(shielded.chariot(.red).team == race.chariot(.red).team)
        #expect(shielded.chariot(.red).next.speedLoss == 1)
    }

    @Test func doubleSideslipBlockedAtOnceDoublesThePenalty() throws {
        let blue = chariot(.blue, on: oval, lane: 2, segment: "turn1", at: 0)
        let (race, _) = try strained(roll: [1, 1, 4], others: [blue])
        #expect(race.currentPhase?.pendingAttack?.modifierPenalty == -6)
    }

    @Test func jostleCutsModifierAndSpeed() throws {
        let (race, result) = try strained(roll: [1, 1, 5])
        #expect(result == .jostle)
        #expect(race.chariot(.red).stats.driver.currentModifier == -3)
        // New maximum 18 - 3 = 15, one MF already used.
        #expect(race.currentPhase?.remaining == 14)
        #expect(race.isStrainBanned(.red))
    }

    @Test func jostleNegatesWhipMFsEvenUnderTheNewMaximum() throws {
        // Maximum 20; written 12, whipped 4: 16 into the safe-8 lane, 8 points. 3 dice of 10 less CDM 2: J.
        let red = chariot(.red, on: oval, lane: 1, modifier: 2)
        var race = try moving([red], speed: 12, strain: true, dice: [4])
        try race.perform(.forward)
        var dice = ScriptedDice([3, 3, 4])
        #expect(race.resolveStrainCheck(dice: &dice) == .jostle)
        // New maximum 17 would keep all 16; the whip's 4 go, one MF already used.
        #expect(race.currentPhase?.remaining == 11)
        #expect(race.chariot(.red).stats.team.endurance == 40 - 4 - 8)
    }

    @Test func jostleWearsOffOnePerTurn() throws {
        var (race, _) = try strained(roll: [1, 1, 5])
        var dice = ScriptedDice([])
        try race.commit(Array(repeating: .forward, count: 14), dice: &dice)
        #expect(race.turn == 3)
        #expect(race.chariot(.red).stats.driver.currentModifier == -2)
        #expect(race.chariot(.red).stats.maximumTurnSpeed == 16)
    }

    @Test func leftHorseInjuryCutsTeamAndTurnSpeed() throws {
        let (race, result) = try strained(roll: [1, 1, 6, 6, 6])
        #expect(result == .leftHorse)
        let team = race.chariot(.red).stats.team
        #expect(team.horses[0].damage == 4)
        #expect(team.speed == 14)
        #expect(race.currentPhase?.turnSpeed == 14)
        #expect(race.currentPhase?.remaining == 13)
    }

    @Test func eachEventKeepsTheFacesItRolled() throws {
        let (race, _) = try strained(roll: [1, 1, 6, 6, 6])
        #expect(race.eventDice.count == race.events.count)
        let faces = zip(race.events, race.eventDice).compactMap { event, dice -> [[Int]]? in
            switch event {
            case .cornerStrain, .horseInjured: dice
            default: nil
            }
        }
        #expect(faces == [[[1, 1, 6]], [[6, 6]]])
    }

    @Test func rightHorseCanDie() throws {
        // Horse four has speed 4; CDM 1 moves roll 10 to row 9.
        let red = chariot(.red, on: oval, lane: 1, speeds: [5, 4, 4, 4], modifier: 1)
        let (race, result) = try strained(roll: [1, 3, 6, 6, 6], red: red)
        #expect(result == .rightHorse)
        let after = race.chariot(.red)
        #expect(after.stats.team.horses[3].isDead)
        // 40 - 10 strain = 30; a first dead horse costs a quarter: 7.
        #expect(after.stats.team.endurance == 23)
    }

    @Test func flipRemovesTheChariot() throws {
        let blue = chariot(.blue, on: oval, lane: 3)
        let (race, result) = try strained(roll: [1, 3, 6], others: [blue])
        #expect(result == .flip)
        #expect(race.chariot(.red).status == .flipped)
        #expect(race.events.contains(.flipped(.red, .cornerStrain)))
        #expect(race.stage == .orders)
        #expect(race.awaitingOrders == [.blue])
    }

    @Test func sideslipIntoTheOuterWallFlips() throws {
        let narrow = OvalTrackBuilder.build(OvalTrackSpec(id: "narrow", name: "Narrow", laneCount: 2, straightLength: 6,
                                                           innerRadius: 2, safeSpeeds: [8, 9]))
        var race = try moving([chariot(.red, on: narrow, lane: 2)], on: narrow, speed: 18)
        try race.perform(.forward)
        #expect(race.currentPhase?.pendingCheck?.points == 9)
        var dice = ScriptedDice([1, 1, 3])
        #expect(race.resolveStrainCheck(dice: &dice) == .sideslip)
        #expect(race.events.contains(.flipped(.red, .wall)))
    }

    @Test func strainBanStopsCorneringOverSafeSpeed() throws {
        var red = chariot(.red, on: oval, lane: 1)
        red.noStrainThroughTurn = 2
        let race = try moving([red], speed: 9)
        #expect(!race.canStrain(.red))
        #expect(race.check(.forward) == .strainBanned)
        #expect(race.check(.laneChange(.outside)) == nil)
    }

    /// Race 2BQY87: jostled the turn before, Green began its move in a bend at 16 with a negative CDM.
    /// Every step would corner over the safe speed, but braking was refused too, so the engine called it
    /// stuck (6.7.4) and took all 31 endurance. It must brake instead, one endurance per MF (6.6.1).
    @Test func strainBannedChariotInACornerBrakesInsteadOfGettingStuck() throws {
        let red = chariot(.red, on: oval, lane: 1, segment: "turn1", at: 2, modifier: -1, endurance: 31)
        var race = try moving([red], speed: 16)
        #expect(race.isStrainBanned(.red))
        #expect(race.check(.forward) == .strainBanned)
        #expect(race.check(.brake(1)) == nil)
        #expect(race.legalActions().contains(.brake(16)))
        let square = race.chariot(.red).team
        try race.perform(.brake(16))
        #expect(race.currentPhase == nil)
        #expect(!race.events.contains { if case .stuck = $0 { true } else { false } })
        #expect(!race.events.contains { if case .cornerStrain = $0 { true } else { false } })
        let after = race.chariot(.red)
        #expect(after.team == square)
        #expect(after.stats.team.endurance == 15)
        #expect(!after.exhausted)
    }
}

@Suite struct EnduranceTests {
    @Test func runningOutCostsADriverModifierAndThenSpeed() throws {
        var race = try moving([chariot(.red, on: oval, lane: 4, at: 5, modifier: 1, endurance: 2)], speed: 3)
        var dice = ScriptedDice([])
        try race.commit([.brake(2), .forward], dice: &dice)
        let red = race.chariot(.red)
        #expect(red.exhausted)
        #expect(red.stats.driver.modifier == 0)
        #expect(race.events.contains(.exhausted(.red)))
        #expect(race.turn == 3)
        #expect(red.stats.team.fatigue == 1)
        #expect(red.stats.team.speed == 17)
        #expect(red.stats.maximumTurnSpeed == 17)
    }

    @Test func noBrakingOnceExhausted() throws {
        var red = chariot(.red, on: oval, lane: 4, at: 5, endurance: 0)
        red.exhausted = true
        let race = try moving([red], speed: 3)
        #expect(race.check(.brake(1)) == .notEnoughEndurance)
        #expect(!race.canStrain(.red))
    }

    @Test func exhaustedChariotFlipsCorneringTooFast() throws {
        var red = chariot(.red, on: oval, lane: 1, endurance: 0)
        red.exhausted = true
        var race = try moving([red], speed: 10)
        try race.perform(.forward)
        #expect(race.events.contains(.flipped(.red, .exhaustedInCorner)))
    }
}

@Suite struct WheelTests {
    func damaged(_ damage: Int, roll: [Int], speed: Int = 14) throws -> Race {
        var red = chariot(.red, on: oval, lane: 4, at: 5, speeds: [5, 5, 5, 5])
        red.stats.car.leftWheelDamage = damage
        return try moving([red], speed: speed, dice: roll)
    }

    @Test func wheelHoldsOnAHighRoll() throws {
        let race = try damaged(5, roll: [3, 3])
        #expect(race.chariot(.red).status == .racing)
        #expect(race.chariot(.red).stats.car.leftWheelDamage == 5)
    }

    @Test func equalRollAddsDamage() throws {
        let race = try damaged(5, roll: [2, 3])
        #expect(race.chariot(.red).stats.car.leftWheelDamage == 6)
    }

    @Test func lowRollLosesTheWheel() throws {
        let race = try damaged(5, roll: [1, 2])
        #expect(race.events.contains(.flipped(.red, .wheel)))
    }

    @Test func noCheckBelowFourteen() throws {
        let race = try damaged(5, roll: [], speed: 13)
        #expect(race.chariot(.red).status == .racing)
    }
}

@Suite struct PreviewAndCommitTests {
    @Test func previewForecastsWithoutRolling() throws {
        let race = try moving([chariot(.red, on: oval, lane: 1)], speed: 18)
        let trial = try race.preview([.forward, .forward])
        #expect(trial.events.contains(.cornerStrain(.red, square: square(oval, 1, "turn1", 0), points: 10,
                                                   enduranceLost: 10, roll: nil, result: nil)))
        #expect(trial.currentPhase?.remaining == 16)
        #expect(race.chariot(.red).stats.team.endurance == 40)
    }

    @Test func reachCountsStrainChecksOnTheWay() throws {
        let home = oval.squares(lane: 1, segment: "home").count
        let race = try moving([chariot(.red, on: oval, lane: 1, at: home - 4)], speed: 18)
        let map = race.reach()
        let straight = try #require(map[square(oval, 1, "home", home - 1)])
        #expect(straight.checks == 0 && straight.strainChance == 0)
        let corner = try #require(map[square(oval, 1, "turn1", 0)])
        #expect(corner.cost == 4 && corner.checks == 1 && corner.strainChance > 0)
    }

    @Test func commitStopsAtAChanceResult() throws {
        var race = try moving([chariot(.red, on: oval, lane: 1)], speed: 18)
        var dice = ScriptedDice([1, 1, 3])
        let outcome = try race.commit([.forward, .forward, .forward], dice: &dice)
        #expect(outcome == CommitOutcome(applied: 1, interrupted: true))
        #expect(oval.square(race.chariot(.red).team).lane == 2)
        #expect(race.currentPhase?.remaining == 17)
    }

    @Test func commitCarriesOnWhenTheCheckPasses() throws {
        var race = try moving([chariot(.red, on: oval, lane: 1)], speed: 18)
        var dice = ScriptedDice([1, 1, 1])
        let outcome = try race.commit([.forward, .forward, .forward], dice: &dice)
        #expect(outcome == CommitOutcome(applied: 3, interrupted: false))
    }
}

@Suite struct StartBoxTests {
    @Test func laneChangeOffTheLastStartBoxKeepsTheCarOutOfTurnTwo() throws {
        let boxes = oval.squares(lane: 1, segment: "start")
        var red = chariot(.red, on: oval, lane: 1, segment: "start")
        red.car = boxes[boxes.count - 2].id
        var race = try moving([red], speed: 18)
        try race.perform(.laneChange(.outside))
        let car = oval.square(race.chariot(.red).car)
        #expect(car.isStart && car.lane == 2)
        #expect(race.currentPhase?.pendingCheck == nil)
        #expect(!race.events.contains { if case .cornerStrain = $0 { true } else { false } })
    }
}
