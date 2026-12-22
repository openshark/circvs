import Foundation
import Testing
@testable import RaceEngine

private let oval = Tracks.oval

private func chariot(_ faction: Faction, lane: Int, at index: Int) -> RaceChariot {
    let team = oval.squares(lane: lane, segment: "home")[index].id
    return RaceChariot(
        faction: faction, owner: "p",
        stats: Chariot(faction: faction, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                       team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
        team: team, car: oval.square(team).previous!)
}

/// Red lashes blue's driver for a W (factor +5, chart roll 6, then 4 MFs lost), then `critical` dice follow.
private func wounded(_ ruleset: Ruleset, critical: [Int]) throws -> Race {
    let chariots = [chariot(.red, lane: 4, at: 10), chariot(.blue, lane: 5, at: 10)]
    var race = Race(track: oval, chariots: chariots, turn: 2)
    race.ruleset = ruleset
    for c in chariots { try race.submitTurnSpeed(c.faction == .red ? 10 : 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    var none = ScriptedDice([])
    while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &none) }
    try race.beginMove(strain: false, dice: &none)
    try race.attack(.blue, kind: .lash, target: .car)
    var dice = ScriptedDice([6, 6, 1, 1, 3, 3, 4] + critical)
    try race.defend(.hold, dice: &dice)
    return race
}

@Suite struct CriticalHitTests {
    @Test func tableRows() {
        #expect((2...12).map(CriticalHitTable.result) == [.pulledOut, .severeWound, .armWound, .eyeWound, .surprise, .deepWound,
                                                         .none, .none, .none, .none, .entangled])
    }

    @Test func theStandardGameHasNoCriticalHits() throws {
        let race = try wounded(.standard, critical: [])
        #expect(!race.events.contains { if case .criticalHit = $0 { true } else { false } })
    }

    @Test func severeWoundLowersTheModifier() throws {
        let blue = try wounded(.advanced, critical: [1, 2]).chariot(.blue)
        #expect(blue.stats.driver.modifier == -1 && blue.stats.driver.currentModifier == -1)
    }

    @Test func armWoundHalvesStrainRolls() throws {
        #expect(try wounded(.advanced, critical: [2, 2]).chariot(.blue).stats.driver.armWound)
    }

    @Test func eyeWoundBlindsTheLashedSide() throws {
        let race = try wounded(.advanced, critical: [2, 3])
        let blue = race.chariot(.blue)
        #expect(blue.stats.driver.blindLeft == oval.isLeft(.inside, at: blue.car))
    }

    @Test func deepWoundTakesAnotherHit() throws {
        #expect(try wounded(.advanced, critical: [3, 4]).chariot(.blue).stats.driver.hitsTaken == 2)
    }

    @Test func surpriseRepeatsTheLashOneFactorLower() throws {
        // Repeat at factor +4, chart roll 2: M, then a die of movement loss.
        let race = try wounded(.advanced, critical: [3, 3, 1, 1, 2])
        let lashes = race.events.compactMap { if case .lashedDriver(_, _, _, let factor, _, _) = $0 { factor } else { nil } }
        #expect(lashes == [5, 4])
        #expect(race.chariot(.blue).next.speedLoss == 6)
    }

    @Test func pulledOutFlipsTheDefenderAndCostsTheWhip() throws {
        let race = try wounded(.advanced, critical: [1, 1])
        #expect(race.chariot(.blue).status == .runaway)
        #expect(race.events.contains(.flipped(.blue, .pulledOut)))
        // The replay draws the team (and the empty car it pulls) from this event, before it moves.
        #expect(race.events.contains(.ranAway(.blue, dragging: true, emptyCar: true)))
        #expect(!race.chariot(.red).stats.driver.hasWhip)
    }

    @Test func entangledHigherTotalPullsTheOtherOut() throws {
        // Red 12 + 7 hits against blue 2 + 6 hits.
        let race = try wounded(.advanced, critical: [6, 6, 6, 6, 1, 1])
        #expect(race.events.contains(.whipTangle(.red, attackerTotal: 19, defenderTotal: 8, pulledOut: .blue)))
        #expect(race.chariot(.blue).status == .runaway && !race.chariot(.red).stats.driver.hasWhip)
    }

    @Test func entangledTiePullsNobody() throws {
        // Red 1+1+7 against blue 2+1+6.
        let race = try wounded(.advanced, critical: [6, 6, 1, 1, 2, 1])
        #expect(race.events.contains(.whipTangle(.red, attackerTotal: 9, defenderTotal: 9, pulledOut: nil)))
        #expect(race.chariot(.blue).status == .racing && race.chariot(.red).status == .racing)
    }
}

private func sq(_ lane: Int, _ index: Int) -> SquareID { oval.squares(lane: lane, segment: "home")[index].id }

/// Red alone in lane 4 at square 10, moving at `speed`, with wrecks already down.
private func movingPast(_ wrecks: [SquareID], speed: Int, ruleset: Ruleset = .advanced, others: [RaceChariot] = []) throws -> Race {
    let chariots = [chariot(.red, lane: 4, at: 10)] + others
    var race = Race(track: oval, chariots: chariots, turn: 2)
    race.ruleset = ruleset
    race.wrecks = wrecks.map { Wreck(faction: .black, square: $0) }
    for c in chariots { try race.submitTurnSpeed(c.faction == .red ? speed : 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    var none = ScriptedDice([])
    while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &none) }
    try race.beginMove(strain: false, dice: &none)
    return race
}

@Suite struct WreckTests {
    @Test func locationChart() {
        #expect(WreckLocationChart.offset(roll: 4) == (0, 0))
        #expect(WreckLocationChart.offset(roll: 11) == (4, 6))
        #expect(WreckLocationChart.offset(roll: 12) == (-3, 4))
    }

    @Test func landingTravelsForwardThenShiftsLanes() {
        let race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 2)], turn: 2)
        // On the home straight the driver's right is the outside.
        #expect(oval.square(race.wreckLanding(from: sq(4, 10), (1, 3))).lane == 5)
        #expect(race.wreckLanding(from: sq(4, 10), (0, 2)) == sq(4, 12))
        #expect(race.wreckLanding(from: sq(4, 10), (-1, 1)) == sq(3, 11))
        // Into a corner, where lanes don't line up square for square.
        let edge = oval.squares(lane: 2, segment: "home").count - 1
        let entered = race.wreckLanding(from: sq(2, edge), (0, 2))
        #expect(race.wreckLanding(from: sq(2, edge), (3, 2)) == race.wreckLanding(from: entered, (3, 0)))
    }

    @Test func aWreckPastTheWallStaysInTheEdgeLane() {
        let race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 2)], turn: 2)
        let landed = oval.square(race.wreckLanding(from: sq(6, 10), (4, 6)))
        #expect(landed.lane == 8)
    }

    @Test func sharedWrecksAreJumpedAtTheWorstModifier() throws {
        var race = try movingPast([], speed: 4)
        race.wrecks = [Wreck(faction: .black, square: sq(4, 12), jumpModifier: -1, carcass: true),
                       Wreck(faction: .blue, square: sq(4, 12), jumpModifier: 3)]
        var dice = ScriptedDice([3, 2, 2, 2])
        try race.commit([.forward, .forward, .forward], dice: &dice)
        #expect(race.events.contains(.wreckJump(.red, enduranceRoll: 3, enduranceLost: 3, roll: 6, total: 9, result: .jostle)))
    }

    @Test func clearingAWreckRollsTheJump() throws {
        var race = try movingPast([sq(4, 12)], speed: 4)
        // Endurance die 3 paid in full; 3 dice of 6 against CDM 0: no effect.
        var dice = ScriptedDice([3, 2, 2, 2])
        try race.commit([.forward, .forward, .forward], dice: &dice)
        #expect(race.events.contains(.wreckJump(.red, enduranceRoll: 3, enduranceLost: 3, roll: 6, total: 6, result: .none)))
        #expect(race.chariot(.red).stats.team.endurance == 37)
    }

    @Test func aJumpJostleKeepsAnEarlierDoubleSideslipBanOnNextTurn() throws {
        var race = try movingPast([sq(4, 12)], speed: 4)
        race.chariots[0].noStrainThroughTurn = 3
        // Endurance die 3, then 3 dice of 9 against CDM 0: jostled (14.3).
        var dice = ScriptedDice([3, 3, 3, 3])
        try race.commit([.forward, .forward, .forward], dice: &dice)
        #expect(race.events.contains(.jostled(.red, modifier: -3)))
        #expect(race.chariot(.red).noStrainThroughTurn == 3)
    }

    @Test func aBadJumpFlipsAndInterruptsThePath() throws {
        var race = try movingPast([sq(4, 12)], speed: 4)
        var dice = ScriptedDice([1, 6, 6, 6])
        let outcome = try race.commit([.forward, .forward, .forward, .forward], dice: &dice)
        #expect(outcome.applied == 3)
        #expect(race.chariot(.red).status == .runaway)
        #expect(race.events.contains(.flipped(.red, .wreck)))
    }

    @Test func stoppingOnAWreckFlips() throws {
        var race = try movingPast([sq(4, 12)], speed: 2)
        var none = ScriptedDice([])
        try race.commit([.forward, .forward], dice: &none)
        #expect(race.events.contains(.flipped(.red, .wreck)))
    }

    @Test func aFlipLeavesAWreckThatLandsBeforeTheNextRoll() throws {
        var race = try movingPast([sq(4, 12)], speed: 2, others: [chariot(.blue, lane: 6, at: 5)])
        var none = ScriptedDice([])
        try race.commit([.forward, .forward], dice: &none)
        #expect(race.wrecks.count == 1)
        try race.submitTurnSpeed(0, for: .blue, by: "p")
        // The driver fails to cut loose (12 against 7 hits), then the wreck rolls 6.
        var dice = ScriptedDice([6, 6, 3, 3] + Array(repeating: 1, count: 10))
        race.startTurnIfReady(dice: &dice)
        #expect(race.events.contains(.cutLoose(.red, roll: 12, total: 12, freed: false)))
        // Roll 6: same lane, one square forward of the car.
        #expect(race.wrecks.count == 2)
        #expect(race.wrecks.last == Wreck(faction: .red, square: oval.square(sq(4, 11)).next))
    }

    @Test func theLastMoversWreckLandsBeforeTheTurnEnds() throws {
        var blue = chariot(.blue, lane: 6, at: 2)
        blue.stats.driver.currentModifier = blue.stats.driver.modifier - 1
        var race = try movingPast([sq(4, 12)], speed: 6, others: [blue])
        var dice = ScriptedDice([1, 6, 6, 6])
        try race.commit([.forward, .forward, .forward, .forward], dice: &dice)
        #expect(race.stage == .orders && race.turn == 2)
        #expect(race.chariot(.blue).stats.driver.currentModifier == blue.stats.driver.modifier - 1)
        var settle = ScriptedDice([1, 1, 2, 2])
        race.landFallingWrecks(dice: &settle)
        #expect(race.fallingWrecks.isEmpty)
        #expect(race.chariot(.blue).stats.driver.currentModifier == blue.stats.driver.modifier)
        #expect(race.turn == 3)
    }

    @Test func theStandardGameLeavesNoWrecks() throws {
        var race = try movingPast([], speed: 2, ruleset: .standard)
        race.flip(0, .wall)
        #expect(race.fallingWrecks.isEmpty)
    }
}

/// Red flips on a wreck at once: speed 1 into a wreck one square ahead.
private func flippedRed(others: [RaceChariot] = []) throws -> Race {
    var race = try movingPast([sq(4, 11)], speed: 1, others: others)
    var none = ScriptedDice([])
    try race.commit([.forward], dice: &none)
    return race
}

@Suite struct RunawayTests {
    @Test func aFlippedChariotRunsOnAsATeamDraggingItsDriver() throws {
        let race = try flippedRed()
        let red = race.chariot(.red)
        #expect(red.status == .runaway && red.dragging == true)
        #expect(race.onTrack.map(\.faction).contains(.red))
        #expect(race.awaitingOrders == [])
    }

    @Test func theTeamCompletesTheMoveItFlippedIn() throws {
        var race = try movingPast([sq(4, 12)], speed: 4)
        var dice = ScriptedDice([1, 6, 6, 6])
        try race.commit([.forward, .forward, .forward, .forward], dice: &dice)
        // Flipped after 3 MFs on clearing the wreck; the team runs the 4th.
        #expect(race.chariot(.red).team == sq(4, 14))
        #expect(race.chariot(.red).pendingDrag == DragCheck(cutLoose: true, moved: true, turn: 2, trail: [sq(4, 13)], flippedAt: sq(4, 12)))
    }

    @Test func aDriverWhoCutsLooseLeavesTheBoard() throws {
        var race = try flippedRed()
        // 2 + 2 − 0 is within 7 hits.
        var dice = ScriptedDice([2, 2, 2, 2])
        race.landFallingWrecks(dice: &dice)
        #expect(race.events.contains(.cutLoose(.red, roll: 4, total: 4, freed: true)))
        #expect(race.chariot(.red).dragging == false && race.chariot(.red).car == race.chariot(.red).team)
    }

    @Test func theRunawayMovesAtTeamSpeedAndTheDriverIsHurt() throws {
        var race = try flippedRed()
        var settle = ScriptedDice([6, 6, 2, 2])
        race.landFallingWrecks(dice: &settle)
        race.wrecks.removeFirst()
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        #expect(race.stage == .awaitingStart(.red))
        let start = race.chariot(.red).team
        var dice = ScriptedDice([5])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.dragged(.red, roll: 5, hits: 3)))
        #expect(race.chariot(.red).stats.driver.hitsLeft == 4)
        var square = start
        for _ in 0..<18 { square = oval.square(square).next }
        #expect(race.chariot(.red).team == square)
    }

    @Test func theRunawaySwervesRoundAWreck() throws {
        var race = try flippedRed()
        var settle = ScriptedDice([6, 6, 2, 2])
        race.landFallingWrecks(dice: &settle)
        let ahead = oval.square(race.chariot(.red).team).next
        race.wrecks.append(Wreck(faction: .black, square: ahead))
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([1])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains { if case .moved(.red, .laneChange(.outside), _, _) = $0 { true } else { false } })
    }

    @Test func draggingADriverOverAWreckKillsHim() throws {
        var race = try flippedRed()
        var settle = ScriptedDice([6, 6, 2, 2])
        race.landFallingWrecks(dice: &settle)
        let team = race.chariot(.red).team
        let blocked = [oval.square(team).next] + [Track.Side.outside, .inside].compactMap { oval.laneChangeTarget(from: team, side: $0)?.id }
        race.wrecks += blocked.map { Wreck(faction: .black, square: $0) }
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        try race.beginMove(strain: false, dice: &order)
        #expect(race.events.contains(.driverKilled(.red, overWreck: true)))
        #expect(race.chariot(.red).dragging == false && race.chariot(.red).stats.driver.hitsLeft == 0)
    }

    @Test func aTeamWithNoDriverEndsTheRaceForNobody() throws {
        var race = try flippedRed(others: [chariot(.blue, lane: 6, at: 5)])
        race.chariots[0].dragging = false
        race.chariots[0].pendingDrag = nil
        race.flip(1, .wall)
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.landFallingWrecks(dice: &order)
        #expect(race.contenders.isEmpty)
    }
}

@Suite struct EmptyCarTests {
    @Test func aPulledOutDriverLeavesTheCarRunningBehindTheTeam() throws {
        let race = try wounded(.advanced, critical: [1, 1])
        let blue = race.chariot(.blue)
        #expect(blue.status == .runaway && blue.emptyCar == true && blue.dragging == true)
        #expect(blue.car == oval.square(blue.team).previous)
        #expect(race.fallingWrecks.isEmpty)
        #expect(race.occupant(blue.car) == .blue)
    }

    /// Blue's runaway team with its empty car at the end of the home straight, lane 1, about to run 18 into turn 1.
    private func intoTheCorner(dice: [Int]) throws -> Race {
        let home = oval.squares(lane: 1, segment: "home")
        var blue = chariot(.blue, lane: 1, at: home.count - 1)
        blue.status = .runaway
        blue.dragging = true
        blue.emptyCar = true
        var race = Race(track: oval, chariots: [blue], turn: 2)
        race.ruleset = .advanced
        var order = ScriptedDice([1])
        race.startTurnIfReady(dice: &order)
        var rolls = ScriptedDice(dice + Array(repeating: 1, count: 10))
        try race.beginMove(strain: false, dice: &rolls)
        return race
    }

    @Test func theEmptyCarFlipsTakingACornerTooFast() throws {
        let race = try intoTheCorner(dice: [6, 6, 6])
        #expect(race.events.contains(.carWrecked(.blue)))
        #expect(race.chariot(.blue).emptyCar == nil && race.chariot(.blue).dragging == true)
        #expect(race.fallingWrecks.map(\.faction) == [.blue])
    }

    @Test func aLowRollKeepsTheCarUp() throws {
        let race = try intoTheCorner(dice: [1, 1, 1])
        #expect(race.events.contains { if case .cornerStrain(.blue, _, _, 0, 3, .some(.none), _, _) = $0 { true } else { false } })
        #expect(race.chariot(.blue).emptyCar == true && race.fallingWrecks.isEmpty)
    }

    @Test func theDraggedDriverIsRammedFromBehindTheCar() throws {
        var race = try movingPast([], speed: 4, others: [chariot(.blue, lane: 4, at: 14)])
        let b = race.chariots.firstIndex { $0.faction == .blue }!
        race.chariots[b].status = .runaway
        race.chariots[b].dragging = true
        race.chariots[b].emptyCar = true
        var none = ScriptedDice([])
        try race.commit([.forward, .forward], dice: &none)
        #expect(race.check(.forward) == .blocked)
        #expect(race.attackOptions().contains(AttackOption(defender: .blue, target: .car, side: .outside, kinds: [.ram])))
    }

    @Test func aWreckOnAnEmptyCarWithNoDriverDoesNothing() throws {
        var race = try wounded(.advanced, critical: [1, 1])
        let b = race.chariots.firstIndex { $0.faction == .blue }!
        race.chariots[b].dragging = false
        let attack = Attack(attacker: .red, defender: .blue, kind: .ram, target: .car, side: .outside, fromWreck: true)
        var dice = ScriptedDice(Array(repeating: 6, count: 10))
        race.resolve(attack, horse: nil, dice: &dice)
        #expect(!race.events.contains { if case .draggedRam = $0 { true } else { false } })
        #expect(race.chariot(.blue).emptyCar == true)
    }

    @Test func aDriverWhoCutsLooseLeavesTheCarWithTheTeam() throws {
        var race = try wounded(.advanced, critical: [1, 1])
        let car = race.chariot(.blue).car
        // 1 + 1 − 0 is within his hits.
        var dice = ScriptedDice([1, 1] + Array(repeating: 1, count: 10))
        race.settleDrag(race.chariots.firstIndex { $0.faction == .blue }!, dice: &dice)
        #expect(race.chariot(.blue).dragging == false && race.chariot(.blue).emptyCar == true)
        #expect(race.chariot(.blue).car == car)
    }
}

@Suite struct DriverOnFootTests {
    /// Red flipped with the team running on 3 MFs; the driver cuts loose with `roll`.
    private func freed(roll: [Int]) throws -> Race {
        var race = try movingPast([sq(4, 12)], speed: 6)
        var dice = ScriptedDice([1, 6, 6, 6])
        try race.commit([.forward, .forward, .forward, .forward], dice: &dice)
        var settle = ScriptedDice(roll + [2, 2])
        race.landFallingWrecks(dice: &settle)
        return race
    }

    @Test func aDriverWhoCutsLooseIsDraggedAsFarAsHisRoll() throws {
        // 1 + 1 = 2 is within 7 hits: dragged 2 of the team's 3 squares.
        let race = try freed(roll: [1, 1])
        #expect(race.footDrivers.count == 1)
        let d = race.footDrivers[0]
        #expect(d.square == sq(4, 14) && d.movesFrom == 3)
        #expect(race.events.contains(.onFoot(.red, square: sq(4, 14))))
    }

    @Test func aDriverWhoRollsNothingComesFreeWhereHeFlipped() throws {
        var race = try movingPast([sq(4, 12)], speed: 6)
        var dice = ScriptedDice([1, 6, 6, 6])
        try race.commit([.forward, .forward, .forward, .forward], dice: &dice)
        race.chariots[race.index(of: .red)].stats.driver.currentModifier = 2
        let flippedAt = try #require(race.chariot(.red).pendingDrag?.flippedAt)
        var settle = ScriptedDice([1, 1, 2, 2])
        race.landFallingWrecks(dice: &settle)
        #expect(race.footDrivers.first?.square == flippedAt)
        #expect(race.chariot(.red).car != flippedAt)
    }

    @Test func heRunsForTheNearerWallAndClimbsOnAnEvenRoll() {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 2)], turn: 3)
        race.footDrivers = [FootDriver(faction: .red, square: sq(2, 10), movesFrom: 3)]
        // 7 hits: 4 squares. Lane 2 → lane 1, then along the wall: odd, then even.
        var dice = ScriptedDice([3, 4])
        race.runForCover(endOfTurn: 3, dice: &dice)
        #expect(race.events.contains(.climbedWall(.red, roll: 4, escaped: true)))
        #expect(race.footDrivers.isEmpty)
    }

    @Test func heKeepsToTheSameWallWhereTheLanesFlip() {
        let f8 = Tracks.figureEight
        let start = f8.squares(lane: 1, segment: "cross1a").last!.id
        var race = Race(track: f8, chariots: [chariot(.red, lane: 4, at: 2)], turn: 3)
        race.footDrivers = [FootDriver(faction: .red, square: start, movesFrom: 3)]
        // 7 hits: 4 squares along the wall, every climb odd.
        var dice = ScriptedDice([1, 1, 1, 1])
        race.runForCover(endOfTurn: 3, dice: &dice)
        guard case .ranForCover(_, let path) = race.events.first(where: { if case .ranForCover = $0 { true } else { false } }) else {
            Issue.record("no run")
            return
        }
        #expect(path.allSatisfy { [1, 8].contains(f8.square($0).lane) })
    }

    @Test func heWaitsOutTheTurnHeCameFreeIn() {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 2)], turn: 3)
        race.footDrivers = [FootDriver(faction: .red, square: sq(2, 10), movesFrom: 4)]
        var dice = ScriptedDice([])
        race.runForCover(endOfTurn: 3, dice: &dice)
        #expect(race.footDrivers[0].square == sq(2, 10))
    }

    @Test func aChariotRunningHimDownLosesADieOfMFs() throws {
        var race = try movingPast([], speed: 5)
        race.footDrivers = [FootDriver(faction: .black, square: sq(4, 12), movesFrom: 9)]
        var dice = ScriptedDice([2])
        let outcome = try race.commit([.forward, .forward, .forward, .forward, .forward], dice: &dice)
        #expect(outcome.interrupted && outcome.applied == 2)
        #expect(race.events.contains(.ranDown(.red, driver: .black)))
        #expect(race.currentPhase?.remaining == 1)
        #expect(race.footDrivers.isEmpty)
    }

    @Test func aLossBeyondThisMoveComesOffTheNext() throws {
        var race = try movingPast([], speed: 3)
        race.footDrivers = [FootDriver(faction: .black, square: sq(4, 12), movesFrom: 9)]
        var dice = ScriptedDice([6])
        try race.commit([.forward, .forward], dice: &dice)
        #expect(race.events.contains(.runDownLoss(.red, roll: 6, now: 1)))
        #expect(race.chariot(.red).next.speedLoss == 5)
    }
}

@Suite struct AttackingRunawaysTests {
    /// Blue, a runaway dragging its driver, sits alongside red's car; red moves at `speed`.
    private func alongside(dragging: Bool = true) throws -> Race {
        var race = try movingPast([], speed: 4, others: [chariot(.blue, lane: 5, at: 9)])
        let b = race.chariots.firstIndex { $0.faction == .blue }!
        race.chariots[b].status = .runaway
        race.chariots[b].dragging = dragging
        if !dragging { race.chariots[b].car = race.chariots[b].team }
        return race
    }

    @Test func aRunawayCanOnlyBeAttackedAtTheTeam() throws {
        let race = try alongside()
        let options = race.attackOptions().filter { $0.defender == .blue }
        #expect(options.map(\.target) == [.team])
        #expect(options[0].kinds == [.lash, .ram])
    }

    @Test func aRunawayIsNeverBraked() throws {
        var race = try alongside()
        try race.attack(.blue, kind: .ram, target: .team)
        #expect(!race.defenceOptions().contains(.brake))
    }

    @Test func aDeadHorseStopsTheRunawayAsAWreck() throws {
        var race = try alongside()
        try race.attack(.blue, kind: .ram, target: .team)
        let b = race.chariots.firstIndex { $0.faction == .blue }!
        for h in race.chariots[b].stats.team.horses.indices { race.chariots[b].stats.team.horses[h].damage = race.chariots[b].stats.team.horses[h].speed - 1 }
        var dice = ScriptedDice([6, 6])
        try race.defend(.hold, dice: &dice)
        #expect(race.chariot(.blue).status == .flipped)
        #expect(race.events.contains(.teamDown(.blue)))
        #expect(race.wrecks.last == Wreck(faction: .blue, square: race.chariot(.blue).team, jumpModifier: 3))
        #expect(race.footDrivers.map(\.faction) == [.blue])
    }

    @Test func aRunawayDownedByAWreckAsItsMoveStartsLosesTheMove() throws {
        let chariots = [chariot(.red, lane: 4, at: 10), chariot(.blue, lane: 5, at: 4), chariot(.green, lane: 2, at: 2)]
        var race = Race(track: oval, chariots: chariots, turn: 2)
        race.ruleset = .advanced
        for c in chariots { try race.submitTurnSpeed(c.faction == .red ? 10 : 0, for: c.faction, by: "p") }
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        var none = ScriptedDice([])
        while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &none) }
        let r = race.chariots.firstIndex { $0.faction == .red }!
        race.chariots[r].status = .runaway
        race.chariots[r].dragging = true
        for h in race.chariots[r].stats.team.horses.indices { race.chariots[r].stats.team.horses[h].damage = race.chariots[r].stats.team.horses[h].speed - 1 }
        // Lands where it fell (2+2), then the horse injury roll kills.
        race.chariots[race.chariots.firstIndex { $0.faction == .green }!].status = .flipped
        race.fallingWrecks = [Wreck(faction: .green, square: race.chariot(.red).team)]
        var dice = ScriptedDice([2, 2, 6, 6] + Array(repeating: 3, count: 20))
        try race.beginMove(strain: false, dice: &dice)
        try race.defendWreck(.hold, horse: 0, dice: &dice)
        #expect(race.events.contains(.teamDown(.red)))
        let before = race.events.count
        try race.beginMove(strain: false, dice: &dice)
        #expect(!race.events[before...].contains { if case .cutFree(.red, _, _) = $0 { true } else { false } })
        #expect(race.currentPhase?.faction != .red && race.stage != .awaitingStart(.red))
    }

    @Test func aRunawayFelledByASpearmansRamStopsBeforeHisSlipEndsHisMove() throws {
        var race = try alongside()
        let r = race.chariots.firstIndex { $0.faction == .red }!
        race.chariots[r].stats.driver.arms = Arms(spear: true)
        try race.attack(.blue, kind: .ram, target: .team)
        let b = race.chariots.firstIndex { $0.faction == .blue }!
        for h in race.chariots[b].stats.team.horses.indices { race.chariots[b].stats.team.horses[h].damage = race.chariots[b].stats.team.horses[h].speed - 1 }
        // Horse injury 6+6 kills; the spear slips (6+6) and kills its carrier (6+6).
        var dice = ScriptedDice([6, 6, 6, 6, 6, 6] + Array(repeating: 3, count: 20))
        try race.defend(.hold, dice: &dice)
        let down = race.events.firstIndex(of: .teamDown(.blue))
        let slain = race.events.firstIndex(of: .flipped(.red, .slain))
        #expect(down != nil && slain != nil && down! < slain!)
    }

    @Test func aTeamOnTheDraggedDriversSquareRamsHim() throws {
        var race = try movingPast([], speed: 4, others: [chariot(.blue, lane: 4, at: 14)])
        let b = race.chariots.firstIndex { $0.faction == .blue }!
        race.chariots[b].status = .runaway
        race.chariots[b].dragging = true
        // Blue's driver is at square 13; red's team gets there in 3.
        var none = ScriptedDice([])
        try race.commit([.forward, .forward, .forward], dice: &none)
        #expect(race.chariot(.red).team == race.chariot(.blue).car)
        #expect(race.attackOptions().contains(AttackOption(defender: .blue, target: .car, side: .outside, kinds: [.ram])))
        try race.attack(.blue, kind: .ram, target: .car)
        #expect(race.defenceOptions() == [.hold])
        var dice = ScriptedDice([5, 5])
        try race.defend(.hold, dice: &dice)
        let points = WheelDamageChart.points(roll: 10)
        #expect(race.events.contains(.draggedRam(.blue, roll: 10, points: points)))
        #expect(race.chariot(.blue).stats.driver.hitsTaken == min(2 * points, 7))
    }
}

@Suite struct FallingWreckTests {
    @Test func aChariotFlippedByTheJumpAtItsStartChecksNoWheel() throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.stats.car.rightWheelDamage = 8
        var race = Race(track: oval, chariots: [red], turn: 2)
        race.ruleset = .advanced
        race.wrecks = [Wreck(faction: .blue, square: red.team)]
        race.landedOn = [.red]
        try race.submitTurnSpeed(16, for: .red, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        // Endurance 1, jump 12: car damaged. Left 0, right 3.
        var dice = ScriptedDice([1, 5, 4, 3, 1, 6, 1, 1, 1, 1])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.flipped(.red, .wheel)))
        #expect(!race.events.contains { if case .wheelCheck = $0 { true } else { false } })
    }

    @Test func theLastHorseTakesAllTheEndurance() {
        func endurance(lost: Int) -> Int {
            var red = chariot(.red, lane: 4, at: 10)
            red.stats.team.horses = Array(red.stats.team.horses.prefix(4 - lost))
            red.stats.team.horsesLost = lost
            var race = Race(track: oval, chariots: [red], turn: 2)
            race.hurtHorse(0, horse: 0, points: 9, roll: 0)
            return race.chariot(.red).stats.team.endurance
        }
        #expect((0...3).map(endurance) == [30, 27, 20, 0])
    }

    /// Red flips on a wreck; a roll of 7 (one lane right, 3 forward of red's car) lands on blue's team.
    private func falling() throws -> Race {
        var race = try flippedRed(others: [chariot(.blue, lane: 5, at: 13)])
        // Red's driver cuts loose (2) so only the wreck is left to land.
        var dice = ScriptedDice([1, 1, 3, 4])
        race.landFallingWrecks(dice: &dice)
        return race
    }

    @Test func aWreckLandingOnAChariotRamsIt() throws {
        let race = try falling()
        let ram = try #require(race.pendingWreckRam)
        #expect(ram.defender == .blue && ram.target == .team && ram.fromWreck == true)
        #expect(race.defenceOptions().contains(.hold))
        #expect(race.landedOn.contains(.blue))
    }

    @Test func nothingMovesUntilTheDefenceIsIn() throws {
        var race = try falling()
        try race.submitTurnSpeed(0, for: .blue, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        #expect(race.stage == .orders)
        // Hold: the horse injury roll.
        var dice = ScriptedDice([2, 2] + Array(repeating: 1, count: 20))
        try race.defend(.hold, dice: &dice)
        #expect(race.pendingWreckRam == nil)
        #expect(race.stage != .orders)
    }

    @Test func aSuccessfulBrakeGetsOffTheWreck() throws {
        var race = try falling()
        #expect(race.defenceOptions().contains(.brake))
        // Wreck 2 against blue 12.
        var dice = ScriptedDice([1, 1, 6, 6])
        try race.defend(.brake, dice: &dice)
        #expect(race.events.contains(.defended(.blue, .brake, attackerTotal: 2, defenderTotal: 12, succeeded: true)))
        #expect(race.wreckUnderfoot(race.chariot(.blue)) == nil)
    }

    @Test func aFallingWrecksBladesDontCutACar() throws {
        var race = try flippedRed(others: [chariot(.blue, lane: 5, at: 14)])
        race.chariots[0].stats.car.leftBlades = .long
        race.chariots[0].stats.car.rightBlades = .long
        // Red's driver cuts loose, then the wreck lands three ahead and one lane right: blue's car.
        var land = ScriptedDice([1, 1, 3, 4])
        race.landFallingWrecks(dice: &land)
        #expect(race.pendingWreckRam?.target == .car)
        // Car damage 18, then a wheel roll of 2.
        var dice = ScriptedDice([6, 6, 6, 1, 1] + Array(repeating: 1, count: 20))
        try race.defend(.hold, dice: &dice)
        let rolls = race.events.compactMap { if case .wheelDamaged(.blue, _, let roll, _) = $0 { roll } else { nil } }
        #expect(rolls.first == 2)
    }

    @Test func aWreckDodgedOntoIsJumpedAtItsOwnModifier() throws {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 10)], turn: 2)
        race.ruleset = .advanced
        race.landedOn = [.red]
        race.wrecks = [Wreck(faction: .black, square: sq(4, 10), jumpModifier: 3)]
        try race.submitTurnSpeed(4, for: .red, by: "p")
        // Draw, then one endurance and a roll of 6.
        var dice = ScriptedDice([1, 2, 2, 2])
        race.startTurnIfReady(dice: &dice)
        dice = ScriptedDice([1, 2, 2, 2, 6, 6])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.wreckJump(.red, enduranceRoll: 1, enduranceLost: 1, roll: 6, total: 9, result: .jostle)))
    }

    @Test func theWreckThatFellIsJumpedNotAnOldCarcassUnderTheTeam() throws {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 10)], turn: 2)
        race.ruleset = .advanced
        race.landedOn = [.red]
        race.wrecks = [Wreck(faction: .red, square: sq(4, 10), jumpModifier: -1, carcass: true),
                       Wreck(faction: .black, square: sq(4, 9))]
        try race.submitTurnSpeed(4, for: .red, by: "p")
        var dice = ScriptedDice([1, 2, 2, 2])
        race.startTurnIfReady(dice: &dice)
        dice = ScriptedDice([1, 2, 2, 2, 6, 6])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.wreckJump(.red, enduranceRoll: 1, enduranceLost: 1, roll: 6, total: 6, result: .none)))
    }

    @Test func aCarWreckThatFellComesBeforeACarcassWhateverTheOrder() throws {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 10)], turn: 2)
        race.ruleset = .advanced
        race.landedOn = [.red]
        race.wrecks = [Wreck(faction: .black, square: sq(4, 10)),
                       Wreck(faction: .blue, square: sq(4, 9), jumpModifier: -1, carcass: true)]
        try race.submitTurnSpeed(4, for: .red, by: "p")
        var dice = ScriptedDice([1, 2, 2, 2])
        race.startTurnIfReady(dice: &dice)
        dice = ScriptedDice([1, 2, 2, 2, 6, 6])
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.events.contains(.wreckJump(.red, enduranceRoll: 1, enduranceLost: 1, roll: 6, total: 6, result: .none)))
    }

    @Test func aFinishWhileAWreckFallsAfterTheLastMoveEndsTheRace() throws {
        var race = try falling()
        let blue = race.chariots.firstIndex { $0.faction == .blue }!
        race.chariots[blue].cornersEntered = LapMarkers.total - 1
        let corners = oval.segments.filter { $0.kind == .corner }.map(\.id)
        race.chariots[blue].team = oval.squares(lane: 5, segment: corners[(LapMarkers.total - 1) % corners.count])[0].id
        let finished = race.passedMarker(blue)
        #expect(finished)
        var dice = ScriptedDice([2, 2] + Array(repeating: 1, count: 20))
        try race.defend(.hold, dice: &dice)
        #expect(race.stage == .over && race.turn == 2)
    }

    @Test func aRaceSavedUnderAFallingWreckStillTurns() throws {
        var race = try falling()
        #expect(race.stage == .orders && race.turn == 2)
        race = try JSONDecoder().decode(Race.self, from: JSONEncoder().encode(race))
        var dice = ScriptedDice([2, 2] + Array(repeating: 1, count: 20))
        try race.defend(.hold, dice: &dice)
        #expect(race.turn == 3)
    }
}

@Suite struct OptionalRuleTests {
    private func race(_ optionals: Set<OptionalRule>, turn: Int = 2) -> Race {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 10)], turn: turn)
        race.ruleset = .advanced
        race.optionals = optionals
        return race
    }

    @Test func criticalHorseHitsAddHits() {
        var r = race([.criticalHorseHits])
        // Injury roll 2 (1 point on the chart or none), then a critical 10: two more hits.
        var dice = ScriptedDice([1, 1, 5, 5])
        r.injureHorse(0, horse: 0, critical: true, dice: &dice)
        #expect(r.events.contains(.criticalHorseHit(.red, horse: 1, roll: 10, extra: 2, killed: false)))
    }

    @Test func aCriticalTwelveKillsTheHorse() {
        var r = race([.criticalHorseHits])
        var dice = ScriptedDice([1, 1, 6, 6])
        r.injureHorse(0, horse: 0, critical: true, dice: &dice)
        #expect(r.chariot(.red).stats.team.horses[0].isDead)
    }

    @Test func withoutTheRuleThereIsNoCritical() {
        var r = race([])
        var dice = ScriptedDice([1, 1])
        r.injureHorse(0, horse: 0, critical: true, dice: &dice)
        #expect(!r.events.contains { if case .criticalHorseHit = $0 { true } else { false } })
    }

    @Test func firstTurnAccelerationTakesTwoDiceLessTheModifier() throws {
        var r = race([.firstTurnAcceleration], turn: 1)
        try r.submitTurnSpeed(14, for: .red, by: "p")
        var order = ScriptedDice([1])
        r.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([4, 5])
        try r.beginMove(strain: false, dice: &dice)
        #expect(r.events.contains(.acceleration(.red, roll: 9, lost: 9)))
        #expect(r.currentPhase?.turnSpeed == 5)
    }

    @Test func aDeadHorseCutFreeLeavesACarcass() throws {
        var r = race([.horseCarcasses])
        r.chariots[0].stats.team.horses[0].damage = r.chariots[0].stats.team.horses[0].speed
        try r.submitTurnSpeed(10, for: .red, by: "p")
        var order = ScriptedDice([1])
        r.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([1, 1, 1])
        try r.beginMove(strain: false, dice: &dice)
        #expect(r.wrecks == [Wreck(faction: .red, square: sq(4, 10), jumpModifier: -1, carcass: true)])
    }

    @Test func strainingIsWrittenWithTheOrder() throws {
        var r = race([.voluntaryStraining])
        try r.submitTurnSpeed(10, for: .red, by: "p", strain: true)
        var order = ScriptedDice([1])
        r.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([4])
        try r.beginMove(strain: false, dice: &dice)
        #expect(r.events.contains(.strained(.red, roll: 4, added: 4)))
    }

    @Test func noSNoStrain() throws {
        var r = race([.voluntaryStraining])
        try r.submitTurnSpeed(10, for: .red, by: "p")
        var order = ScriptedDice([1])
        r.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([])
        try r.beginMove(strain: true, dice: &dice)
        #expect(!r.events.contains { if case .strained = $0 { true } else { false } })
    }
}

@Suite struct WeatherTests {
    private func race(others: [RaceChariot] = []) -> Race {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 10)] + others, turn: 1)
        race.ruleset = .advanced
        race.optionals = [.weather]
        return race
    }

    @Test func aOneMeansRainAndTheTeamSlows() throws {
        var r = race()
        try r.submitTurnSpeed(10, for: .red, by: "p")
        var dice = ScriptedDice([1, 3, 1])
        r.startTurnIfReady(dice: &dice)
        #expect(r.weather?.raining == true && r.weather?.mud == false)
        #expect(r.chariot(.red).stats.team.speed == 17)
    }

    @Test func twoOnesMeanMudFromTheStart() throws {
        var r = race()
        try r.submitTurnSpeed(10, for: .red, by: "p")
        var dice = ScriptedDice([1, 1, 1])
        r.startTurnIfReady(dice: &dice)
        #expect(r.weather?.mud == true)
        #expect(r.chariot(.red).stats.team.speed == 16)
        let corner = oval.squares.first { $0.safeSpeed != nil && $0.lane == 1 }!
        #expect(r.safeSpeed(corner) == corner.safeSpeed! - 3)
    }

    @Test func mudComesWhenAnyChariotIsThroughItsThirdCornerOfRain() throws {
        // Red, first in the list and tied on corners, is still in a corner; blue is back on a straight.
        var red = chariot(.red, lane: 4, at: 10)
        red.team = oval.squares(lane: 4, segment: "turn1")[3].id
        red.car = oval.squares(lane: 4, segment: "turn1")[2].id
        var blue = chariot(.blue, lane: 6, at: 10)
        red.cornersEntered = 3
        blue.cornersEntered = 3
        var r = Race(track: oval, chariots: [red, blue], turn: 9)
        r.ruleset = .advanced
        r.optionals = [.weather]
        r.weather = Weather(raining: true, rainCorners: [.red: 0, .blue: 0])
        try r.submitTurnSpeed(5, for: .red, by: "p")
        try r.submitTurnSpeed(5, for: .blue, by: "p")
        var dice = ScriptedDice([1, 2])
        r.startTurnIfReady(dice: &dice)
        #expect(r.weather?.mud == true)
    }

    @Test func aTwoIsClearButRolledAgainEachLap() throws {
        var r = race()
        try r.submitTurnSpeed(10, for: .red, by: "p")
        var dice = ScriptedDice([2, 1])
        r.startTurnIfReady(dice: &dice)
        #expect(r.weather == Weather(raining: false, mud: false, unsettled: true, lapChecked: 1))
    }

    @Test func aRunawayRunningOnStartsNoNewLap() throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.cornersEntered = 4
        var blue = chariot(.blue, lane: 6, at: 10)
        blue.cornersEntered = 6
        blue.status = .runaway
        var r = Race(track: oval, chariots: [red, blue], turn: 9)
        r.ruleset = .advanced
        r.optionals = [.weather]
        r.weather = Weather(raining: false, mud: false, unsettled: true, lapChecked: 3)
        try r.submitTurnSpeed(5, for: .red, by: "p")
        var dice = ScriptedDice([1, 1])
        r.startTurnIfReady(dice: &dice)
        #expect(!r.events.contains { if case .weather = $0 { true } else { false } })
    }

    @Test func aTeamThatHasLeftStartsNoNewLap() throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.cornersEntered = 4
        var blue = chariot(.blue, lane: 6, at: 10)
        blue.cornersEntered = 6
        blue.status = .flipped
        var r = Race(track: oval, chariots: [red, blue], turn: 9)
        r.ruleset = .advanced
        r.optionals = [.weather]
        r.weather = Weather(raining: false, mud: false, unsettled: true, lapChecked: 3)
        try r.submitTurnSpeed(5, for: .red, by: "p")
        var dice = ScriptedDice([1, 1])
        r.startTurnIfReady(dice: &dice)
        #expect(!r.events.contains { if case .weather = $0 { true } else { false } })
    }

    @Test func theRaceEndsWhenOnlySpentTeamsAreLeft() throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.exhausted = true
        red.stats.team.fatigue = 40
        var r = Race(track: oval, chariots: [red], turn: 9)
        r.ruleset = .advanced
        try r.submitTurnSpeed(0, for: .red, by: "p")
        var dice = ScriptedDice([1, 1, 1, 1])
        r.startTurnIfReady(dice: &dice)
        try r.play(bots: [.red: BotKind.steady.driver], dice: &dice, limit: 10)
        #expect(r.stage == .over)
    }

    @Test func aTeamThatCanNeverCutItsDeadHorseFreeEndsTheRace() throws {
        var red = chariot(.red, lane: 4, at: 10)
        red.stats.team.horses[0].damage = red.stats.team.horses[0].speed
        var r = Race(track: oval, chariots: [red], turn: 9)
        #expect(r.contenders.map(\.faction) == [.red])
        r.chariots[0].stats.driver.arms = Arms()
        #expect(r.contenders.map(\.faction) == [.red])
        r.chariots[0].stats.driver.arms?.smallKnife = false
        #expect(r.contenders.isEmpty)
    }

    private func ends(_ change: (inout RaceChariot) -> Void) -> Bool {
        var red = chariot(.red, lane: 4, at: 10)
        change(&red)
        return Race(track: oval, chariots: [red], turn: 9).contenders.isEmpty
    }

    @Test func aDeadHorseNoRollCanFreeEndsTheRace() {
        // One live horse left with speed 2; its die is at least 1.
        func held(_ modifier: Int) -> Bool {
            ends {
                for h in 0..<4 { $0.stats.team.horses[h].damage = $0.stats.team.horses[h].speed - (h == 0 ? 2 : 0) }
                $0.stats.driver.modifier = modifier
                // A jostle wears off.
                $0.stats.driver.currentModifier = modifier - 5
            }
        }
        #expect(!held(0) && held(-1))
    }

    @Test func noSpeedOverTheDriverEndsTheRaceUnlessWhippedOn() {
        func tired(_ modifier: Int, whip: Bool = true, owed: Int = 0, weather: Int? = nil) -> Bool {
            ends {
                for h in 0..<4 { $0.stats.team.horses[h].damage = $0.stats.team.horses[h].speed - 1 }
                $0.stats.team.fatigue = 2
                $0.stats.driver.modifier = modifier
                $0.stats.driver.hasWhip = whip
                $0.next.forcedBoost = owed
                $0.stats.team.weather = weather
            }
        }
        #expect(tired(-2) && !tired(-1))
        #expect(!tired(-2, owed: 3))
        // Mud lasts and rain may not; with no speed, a whip can still strain.
        #expect(tired(-1, weather: 2) && !tired(-1, weather: 1))
        #expect(!tired(0, weather: 2) && tired(0, whip: false, weather: 2))
    }

    @Test func aDraggedDriverBehindAStoppedTeamEndsTheRace() {
        #expect(!ends { $0.status = .runaway; $0.dragging = true })
        #expect(ends { $0.status = .runaway; $0.dragging = true; $0.stats.team.fatigue = 40 })
    }

    @Test func aDraggedDriverShutInBehindSpentChariotsEndsTheRace() {
        var red = chariot(.red, lane: 1, at: 10)
        red.status = .runaway
        red.dragging = true
        var ahead = chariot(.blue, lane: 1, at: 12), beside = chariot(.green, lane: 2, at: 10)
        for i in ahead.stats.team.horses.indices {
            ahead.stats.team.horses[i].damage = 9
            beside.stats.team.horses[i].damage = 9
        }
        ahead.stats.driver.modifier = -1
        beside.stats.driver.modifier = -1
        #expect(Race(track: oval, chariots: [red, ahead, beside], turn: 9).contenders.isEmpty)
        #expect(Race(track: oval, chariots: [red, ahead], turn: 9).contenders.map(\.faction) == [.red])
        // One that can still drive off may clear the way.
        ahead.stats = chariot(.blue, lane: 1, at: 12).stats
        #expect(Race(track: oval, chariots: [red, ahead, beside], turn: 9).contenders.map(\.faction) == [.red, .blue])
    }

    @Test func runawaysThatBlockEachOtherEndTheRace() {
        var red = chariot(.red, lane: 1, at: 10)
        red.status = .runaway
        red.dragging = true
        var purple = chariot(.purple, lane: 1, at: 11)
        purple.status = .runaway
        purple.dragging = false
        purple.wrongWay = true
        purple.car = purple.team
        var spent = [chariot(.green, lane: 2, at: 10), chariot(.black, lane: 2, at: 12)]
        for j in spent.indices {
            for i in spent[j].stats.team.horses.indices { spent[j].stats.team.horses[i].damage = 9 }
            spent[j].stats.driver.modifier = -1
        }
        #expect(Race(track: oval, chariots: [red, purple] + spent, turn: 9).contenders.isEmpty)
        // With a free lane beside them, they can still get round each other.
        #expect(Race(track: oval, chariots: [red, purple], turn: 9).contenders.map(\.faction) == [.red])
    }

    @Test func theSkidsStrainCheckCoversTheRestOfThePhase() throws {
        let last = oval.squares(lane: 4, segment: "home").count - 1
        var r = try movingPast([], speed: 11, others: [])
        r.chariots[0].team = oval.squares(lane: 4, segment: "home")[last].id
        r.chariots[0].car = oval.square(r.chariots[0].team).previous!
        r.optionals = [.weather]
        r.weather = Weather(raining: true)
        var dice = ScriptedDice([5] + Array(repeating: 2, count: 30))
        try r.commit([.laneChange(.inside)], dice: &dice)
        #expect(r.currentPhase?.checkedSafeSpeed == 9)
        try r.commit([.laneChange(.outside)], dice: &dice)
        try r.commit([.laneChange(.inside)], dice: &dice)
        let checks = r.events.filter { if case .cornerStrain = $0 { true } else { false } }
        #expect(checks.count == 1)
    }

    @Test func wetLaneChangesMaySkid() throws {
        var r = try movingPast([], speed: 4)
        r.optionals = [.weather]
        r.weather = Weather(raining: true)
        var dice = ScriptedDice([5])
        let outcome = try r.commit([.laneChange(.outside), .forward], dice: &dice)
        #expect(r.events.contains(.skid(.red, roll: 5, skidded: true)))
        #expect(outcome.interrupted)
        #expect(oval.square(r.chariot(.red).team).lane == 6)
    }

    @Test func aBotCountsTheSkidALaneChangeRisks() throws {
        var r = try movingPast([], speed: 4)
        r.chariots[0].team = oval.squares(lane: 7, segment: "home")[10].id
        r.chariots[0].car = oval.square(r.chariots[0].team).previous!
        r.optionals = [.weather]
        #expect(r.strainPoints(.laneChange(.outside)) == 0)
        r.weather = Weather(raining: true)
        // One lane out is lane 8; a skid from there hits the wall.
        #expect(r.strainPoints(.laneChange(.outside)) == .max)
        #expect(r.strainPoints(.laneChange(.outside), dry: true) == 0)
        #expect(r.strainPoints(.laneChange(.inside)) == 0)
    }

    @Test func aSkidOffAWreckJumpsIt() throws {
        var r = try movingPast([], speed: 1)
        r.optionals = [.weather]
        r.weather = Weather(raining: true)
        r.wrecks = [Wreck(faction: .black, square: oval.laneChangeTarget(from: r.chariot(.red).team, side: .outside)!.id)]
        // Skids on the 5, then one endurance and a jump of 3.
        var dice = ScriptedDice([5, 1, 1, 1, 1] + Array(repeating: 1, count: 20))
        try r.commit([.laneChange(.outside)], dice: &dice)
        #expect(r.events.contains(.wreckJump(.red, enduranceRoll: 1, enduranceLost: 1, roll: 3, total: 3, result: .none)))
        #expect(r.chariot(.red).status == .racing)
    }

    @Test func anInwardSkidTakesTheOnlyStrainCheck() throws {
        let last = oval.squares(lane: 4, segment: "home").count - 1
        var r = try movingPast([], speed: 18, others: [])
        r.chariots[0].team = oval.squares(lane: 4, segment: "home")[last].id
        r.chariots[0].car = oval.square(r.chariots[0].team).previous!
        r.optionals = [.weather]
        r.weather = Weather(raining: true)
        let endurance = r.chariot(.red).stats.team.endurance
        var dice = ScriptedDice([5] + Array(repeating: 3, count: 30))
        try r.commit([.laneChange(.inside)], dice: &dice)
        r.resolveStrainCheck(dice: &dice)
        var checks: [(square: SquareID, lost: Int)] = []
        for e in r.events {
            if case .cornerStrain(_, let square, _, let lost, _, _, _, _) = e { checks.append((square, lost)) }
        }
        #expect(checks.count == 1)
        // At the skid's square, two lanes in, with the lane change's endurance given back.
        #expect(checks.first.map { oval.square($0.square).lane } == 2)
        #expect(r.chariot(.red).stats.team.endurance == endurance - (checks.first?.lost ?? 0))
    }

    @Test func aMuddyStrainCheckRecordsItsSpeedsAndModifiers() throws {
        var r = try movingPast([], speed: 18)
        r.chariots[0].team = oval.squares(lane: 6, segment: "home").last!.id
        r.chariots[0].car = oval.square(r.chariots[0].team).previous!
        r.chariots[0].stats.driver.currentModifier = 1
        r.optionals = [.weather]
        r.weather = Weather(raining: true, mud: true)
        var dice = ScriptedDice([2, 2, 2] + Array(repeating: 3, count: 30))
        try r.commit([.forward], dice: &dice)
        var checks: [(points: Int, roll: Int?, row: Int?, detail: StrainDetail?)] = []
        for e in r.events {
            if case .cornerStrain(_, _, let points, _, let roll, _, let row, let detail) = e { checks.append((points, roll, row, detail)) }
        }
        #expect(checks.count == 1)
        let check = try #require(checks.first)
        #expect(check.points == 1 && check.roll == 6 && check.row == 8)
        #expect(check.detail == StrainDetail(speed: 18, turnSpeed: 18, lane: 6, laneSpeed: 20, cornerSpeed: 17, mud: true,
                                             weatherRoll: 3, raining: true, modifier: 1))
    }

    @Test func rainRoughensTheCornerStrainRoll() {
        var r = race()
        r.weather = Weather(raining: true)
        #expect(r.strainWeather(r.chariot(.red)) == 2)
        r.weather = Weather(raining: true, mud: true)
        #expect(r.strainWeather(r.chariot(.red)) == 3)
    }

    @Test func conditionsShowRainAndWhatItDoes() {
        var r = race()
        r.weather = Weather(raining: true, rainCorners: [.red: 0, .blue: 0])
        let c = r.conditions()
        #expect(c?.weather == "rain" && c?.teamSpeedDrop == 1 && c?.cornerSpeedDrop == 0)
        #expect(r.turn == 1 && c?.stopCheckTurn == 2 && c?.cornersToMud == 3)
        #expect(c?.chariots["red"]?.weather == r.strainWeather(r.chariot(.red)))
        r.weather = Weather(raining: true, mud: true)
        #expect(r.conditions()?.cornerSpeedDrop == 3 && r.conditions()?.teamSpeedDrop == 2 && r.conditions()?.cornersToMud == nil)
        r.weather = Weather(raining: false, mud: false, unsettled: true, lapChecked: 2)
        #expect(r.conditions()?.weather == "unsettled" && r.conditions()?.rerollLap == 3)
    }

    @Test func conditionsNameTheWeathersRestrictions() {
        var r = race()
        r.optionals = [.weather, .specialWeapons]
        r.weather = Weather(raining: true)
        #expect(r.conditions()?.noDust == true && r.conditions()?.slowFoot == nil)
        r.weather = Weather(raining: false, mud: true)
        #expect(r.conditions()?.noDust == nil && r.conditions()?.slowFoot == true)
        r.optionals = [.weather]
        r.weather = Weather(raining: true, mud: true)
        #expect(r.conditions()?.noDust == nil)
    }
}

@Suite struct DetailedSpecTests {
    private let base = Spec(horses: [6, 5, 4, 5], driver: 1, hits: 6, whip: .regular, leftWheel: 8, rightWheel: 8, endurance: 25)

    @Test func thirtyTwoPointsOffTheChart() {
        #expect(base.pointsSpent == 32 && base.isValid)
        var both = base
        both.whip = .none
        both.endurance = 20
        both.horses = [3, 3, 3, 3]
        both.leftBlades = .regular
        both.rightBlades = .regular
        #expect(both.bladeCost == 7)
        both.rightBlades = .long
        #expect(both.bladeCost == 10)
    }

    @Test func horseOrderAndBudgetAreEnforced() {
        var s = base
        s.horses = [5, 4, 4, 6]
        #expect(!s.isValid)
        s = base
        s.endurance = 30
        #expect(s.pointsSpent == 33 && !s.isValid)
    }

    @Test func theChariotIsBoughtNotRolled() {
        var s = base
        s.whip = .long
        s.leftBlades = .long
        s.endurance = 20
        s.rightWheel = 2
        s.leftWheel = 2
        var none = ScriptedDice([])
        let c = Preparation(detail: s).roll(for: .red, dice: &none)
        #expect(c.team.horses.map(\.speed) == [6, 5, 4, 5] && c.team.endurance == 20)
        #expect(c.driver.hits == 6 && c.driver.longWhip == true && c.car.boxes(left: true) == 2)
        #expect(c.car.lopsided && c.car.bladeBonus(left: true) == 4)
    }

    @Test func setupTakesOnlyItsOwnKind() throws {
        var dice = SeededDice(seed: 3)
        var setup = try RaceSetup(track: oval, players: ["a", "b"], detailed: true, dice: &dice)
        let entrant = setup.entrants[0]
        #expect(throws: RaceSetup.Failure.invalidPreparation) {
            try setup.submit(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: entrant.faction, by: entrant.owner)
        }
        try setup.submit(Preparation(detail: base), for: entrant.faction, by: entrant.owner)
    }

    @Test func bladesCutAndSmallWheelsBreak() {
        var a = chariot(.red, lane: 4, at: 10)
        a.stats.car.leftBlades = .long
        var d = chariot(.blue, lane: 5, at: 10)
        d.stats.car.rightBoxes = 4
        var r = Race(track: oval, chariots: [a, d], turn: 2)
        var dice = ScriptedDice([3, 3])
        r.damageWheel(1, left: false, opponent: 0, blades: a.stats.car.bladeBonus(left: true), dice: &dice)
        #expect(r.events.contains { if case .wheelDamaged(.blue, false, 10, _) = $0 { true } else { false } })
        #expect(r.chariot(.blue).status != .racing)
    }

    @Test func bladesDoNotCutHorsesRunIntoTheCarAhead() {
        var a = chariot(.red, lane: 4, at: 11)
        a.stats.car.leftBlades = .long
        a.stats.car.rightBlades = .long
        var r = Race(track: oval, chariots: [a, chariot(.blue, lane: 4, at: 10)], turn: 2)
        var dice = ScriptedDice([3, 3, 3, 3, 3, 3])
        let ram = Attack(attacker: .red, defender: .blue, kind: .ram, target: .team, side: .outside, involuntary: true, fromAhead: true)
        r.resolve(ram, horse: nil, dice: &dice)
        let horses = r.chariots[1].stats.team.horses
        #expect(r.events.contains {
            if case .horseInjured(.blue, let horse, 6, _, _, _, let left) = $0 { left == horses[horse - 1].speed - horses[horse - 1].damage } else { false }
        })
    }

    @Test func lopsidedBladesHurtWheelChecks() {
        var a = chariot(.red, lane: 4, at: 10)
        a.stats.car.leftBlades = .regular
        a.stats.car.leftWheelDamage = 6
        var r = Race(track: oval, chariots: [a], turn: 2)
        var dice = ScriptedDice([3, 3])
        #expect(!r.wheelCheck(0, left: true, dice: &dice))
    }
}

@Suite struct WeaponTests {
    /// Red moving in lane 4 with blue parallel in lane 5.
    private func race(arms: Arms?, speed: Int = 6) throws -> Race {
        var red = chariot(.red, lane: 4, at: 10)
        red.stats.driver.arms = arms
        var r = Race(track: oval, chariots: [red, chariot(.blue, lane: 5, at: 10)], turn: 2)
        r.ruleset = .advanced
        r.optionals = [.specialWeapons]
        try r.submitTurnSpeed(speed, for: .red, by: "p")
        try r.submitTurnSpeed(0, for: .blue, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        r.startTurnIfReady(dice: &order)
        var none = ScriptedDice([])
        while r.stage != .awaitingStart(.red) { try r.beginMove(strain: false, dice: &none) }
        try r.beginMove(strain: false, dice: &none)
        return r
    }

    @Test func aMissedMoveThrowsNothing() throws {
        let r = try race(arms: Arms(spear: true))
        #expect(r.weaponOptions().contains { $0.weapon == .spear })
        guard case .steps(let steps) = BotKind.onTimeout(nil, byTheBook: true).move(r, for: .red) else {
            Issue.record("a missed move attacked")
            return
        }
        #expect(steps.first == .forward)
    }

    @Test func everyoneMayThrowTheSmallKnife() throws {
        let r = try race(arms: nil)
        let weapons = Set(r.weaponOptions().map(\.weapon))
        #expect(weapons == [.smallKnife])
        #expect(r.weaponOptions().contains { $0.target == .car && $0.range == 1 })
    }

    @Test func dustInTheEyes() throws {
        var r = try race(arms: Arms(dust: true))
        var dice = ScriptedDice([5, 5, 3, 3])
        try r.useWeapon(.dust, at: .blue, target: .car, dice: &dice)
        #expect(r.events.contains(.weaponHit(.blue, weapon: .dust, roll: 6, result: .eyeWound)))
        #expect(r.chariot(.blue).stats.driver.daze?.straightThrough == 4)
        #expect(r.chariot(.red).stats.driver.arms?.dust == false)
        #expect(r.currentPhase?.remaining == 5)
        #expect(!r.weaponOptions().contains { $0.weapon == .dust })
    }

    /// Dust pushes blue in from lane 4 of a corner, over the safe speed; `strain` dice follow.
    private func dustedInACorner(strain: [Int], redWheel: Int = 0, blueWheel: Int = 0, horseDamage: Int = 0) throws -> Race {
        func cornering(_ faction: Faction, lane: Int) -> RaceChariot {
            var c = chariot(faction, lane: lane, at: 10)
            c.team = oval.squares(lane: lane, segment: "turn1")[0].id
            c.car = oval.square(c.team).previous!
            return c
        }
        var red = cornering(.red, lane: 5), blue = cornering(.blue, lane: 4)
        red.stats.driver.arms = Arms(dust: true)
        red.stats.car.leftWheelDamage = redWheel
        red.stats.car.rightWheelDamage = redWheel
        blue.stats.car.leftWheelDamage = blueWheel
        blue.stats.car.rightWheelDamage = blueWheel
        blue.stats.team.horses[0].damage = horseDamage
        var r = Race(track: oval, chariots: [red, blue], turn: 2)
        r.ruleset = .advanced
        r.optionals = [.specialWeapons]
        try r.submitTurnSpeed(6, for: .red, by: "p")
        try r.submitTurnSpeed(0, for: .blue, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        r.startTurnIfReady(dice: &order)
        var none = ScriptedDice([])
        while r.stage != .awaitingStart(.red) { try r.beginMove(strain: false, dice: &none) }
        try r.beginMove(strain: false, dice: &none)
        r.chariots[r.index(of: .blue)].lastSpeed = 14
        var dice = ScriptedDice([5, 5, 5, 4] + strain)
        try r.useWeapon(.dust, at: .blue, target: .car, dice: &dice)
        return r
    }

    /// The strain check throws blue back out into red's car.
    private func dustedIntoARam(redWheel: Int = 0, blueWheel: Int = 0) throws -> Race {
        let checks = blueWheel > 0 ? [6, 6, 6, 6] : []
        let r = try dustedInACorner(strain: checks + [6, 4, 3], redWheel: redWheel, blueWheel: blueWheel)
        let ram = try #require(r.currentPhase?.pendingAttack)
        #expect(ram.attacker == .blue && ram.defender == .red && ram.involuntary && ram.modifierPenalty == -3)
        #expect(oval.square(r.chariot(.blue).team).lane == 4)
        return r
    }

    @Test func aDustPushFinishesAfterTheRamItCaused() throws {
        var r = try dustedIntoARam()
        var dice = ScriptedDice([6, 4, 3, 3, 3, 3])
        try r.defend(.hold, dice: &dice)
        #expect(oval.square(r.chariot(.blue).team).lane == 3)
        let ram = try #require(r.events.firstIndex { if case .carRam = $0 { true } else { false } })
        let after = r.events[(ram + 1)...]
        #expect(after.contains { if case .forcedSideslip(.blue, _, _) = $0 { true } else { false } })
        #expect(after.contains { if case .cornerStrain(.blue, _, 2, 2, _, _, _, _) = $0 { true } else { false } })
        #expect(r.currentPhase?.faction == .red && r.currentPhase?.pendingPush == nil)
    }

    @Test func aChariotWreckedByTheRamIsPushedNoFurther() throws {
        var r = try dustedIntoARam(blueWheel: 5)
        var dice = ScriptedDice([1, 1, 1, 6, 6])
        try r.defend(.hold, dice: &dice)
        #expect(r.chariot(.blue).status == .runaway)
        #expect(oval.square(r.chariot(.blue).team).lane == 4)
    }

    @Test func aDustPushFinishesEvenIfTheRamWrecksTheThrower() throws {
        var r = try dustedIntoARam(redWheel: 5)
        var dice = ScriptedDice([6, 6, 6, 6, 6, 3, 3, 3])
        try r.defend(.hold, dice: &dice)
        #expect(r.chariot(.red).status == .runaway)
        #expect(oval.square(r.chariot(.blue).team).lane == 3)
    }

    @Test func aDustPushStopsWhenItsStrainCheckFlipsTheChariot() throws {
        let r = try dustedInACorner(strain: [6, 6, 5])
        #expect(r.chariot(.blue).status == .runaway)
        #expect(oval.square(r.chariot(.blue).team).lane == 3)
    }

    @Test func aDustPushStopsWhenItsStrainCheckKillsAHorse() throws {
        let r = try dustedInACorner(strain: [6, 6, 3, 6, 6], horseDamage: 4)
        #expect(r.chariot(.blue).stats.team.hasDeadHorse)
        #expect(oval.square(r.chariot(.blue).team).lane == 3)
    }

    @Test func aRamIsFinishedBeforeTheFlippedMoverRunsOn() throws {
        var r = try race(arms: nil)
        r.chariots[0].stats.car.leftWheelDamage = 6
        r.chariots[0].stats.car.rightWheelDamage = 6
        var dice = ScriptedDice([3, 3, 3, 6, 6, 1, 1])
        let ram = Attack(attacker: .blue, defender: .red, kind: .ram, target: .car, side: .outside, involuntary: true, fromAhead: false)
        r.resolve(ram, horse: nil, dice: &dice)
        let flipped = try #require(r.events.firstIndex(of: .flipped(.red, .wheel)))
        let blueHurt = try #require(r.events.firstIndex { if case .wheelDamaged(.blue, _, _, _) = $0 { true } else { false } })
        let ranOn = try #require(r.events[flipped...].firstIndex { if case .moved(.red, _, _, _) = $0 { true } else { false } })
        #expect(blueHurt < ranOn)
        #expect(r.events[ranOn...].contains(.phaseEnded(.red)))
    }

    @Test func aDriverKilledByHisSpearInARamMovesNoMore() throws {
        var r = try race(arms: Arms(spear: true))
        r.chariots[1].stats.driver.arms = Arms(spear: true)
        // No car damage, then both spears slip and kill.
        var dice = ScriptedDice([4, 4, 4] + Array(repeating: 6, count: 8))
        let ram = Attack(attacker: .red, defender: .blue, kind: .ram, target: .car, side: .inside, involuntary: false, fromAhead: false)
        r.resolve(ram, horse: nil, dice: &dice)
        let blueDead = try #require(r.events.firstIndex(of: .flipped(.blue, .slain)))
        let redDone = try #require(r.events.firstIndex(of: .phaseEnded(.red)))
        #expect(r.events.contains(.flipped(.red, .slain)))
        #expect(blueDead < redDone)
        // A slain driver isn't dragged: the team runs on at once, on its own square (the replay draws it from here).
        #expect(r.events[blueDead + 1] == .ranAway(.blue, dragging: false, emptyCar: false))
        #expect(r.chariot(.blue).status == .runaway && r.chariot(.blue).car == r.chariot(.blue).team)
    }

    @Test func aKnifeThatKills() throws {
        var r = try race(arms: Arms(knife: true))
        var dice = ScriptedDice([2, 1, 1])
        try r.useWeapon(.knife, at: .blue, target: .car, dice: &dice)
        #expect(r.chariot(.blue).status == .runaway)
        #expect(r.fallingWrecks.isEmpty)
        #expect(r.chariot(.red).stats.driver.arms == Arms())
    }

    @Test func withoutAKnifeNoCuttingFree() throws {
        var r = try race(arms: nil)
        var dice = ScriptedDice([6])
        try r.useWeapon(.smallKnife, at: .blue, target: .car, dice: &dice)
        #expect(r.events.contains(.weaponThrown(.red, weapon: .smallKnife, at: .blue, roll: 6, total: 7, hit: false)))
        #expect(!r.chariot(.red).stats.driver.hasKnife)
        #expect(r.weaponOptions().isEmpty)
    }

    @Test func theSpearCutsBothWays() throws {
        var r = try race(arms: Arms(spear: true))
        var dice = ScriptedDice([6, 6, 3, 4])
        try r.useWeapon(.spear, at: .blue, target: .car, dice: &dice)
        #expect(r.events.contains(.weaponHit(.blue, weapon: .spear, roll: 7, result: .minorWound)))
        #expect(r.chariot(.blue).stats.driver.hitsTaken == 1)
        #expect(!r.weaponOptions().contains { $0.weapon == .spear })
    }

    @Test func dazzledDriversGoStraight() throws {
        var r = try race(arms: nil)
        var red = r.chariots[0]
        red.stats.driver.daze = Daze(straightThrough: 3)
        r.chariots[0] = red
        #expect(r.check(.laneChange(.inside)) == .mustGoStraight)
        #expect(r.check(.forward) == nil)
    }

    @Test func weaponsCostPoints() {
        var s = Spec(horses: [6, 5, 4, 5], driver: 1, hits: 6, whip: .regular, leftWheel: 8, rightWheel: 8, endurance: 25)
        s.spear = true
        #expect(s.pointsSpent == 36 && !s.isValid)
    }
}

/// 16.2 "can attempt" and 17.2 "as he desires": the owner's choices, with the automatic ones for bots and timeouts.
@Suite struct DriverChoiceTests {
    /// Red flips on a wreck in a race where owners choose for their drivers.
    private func flippedWithChoices() throws -> Race {
        var race = try flippedRed()
        race.driverChoices = true
        return race
    }

    @Test func theRaceWaitsForTheCutFreeChoice() throws {
        var race = try flippedWithChoices()
        var none = ScriptedDice([])
        race.landFallingWrecks(dice: &none)
        #expect(race.awaitingCutLoose == .red)
        #expect(race.nextDecision! == (.red, .cutLoose))
        #expect(race.chariot(.red).pendingDrag != nil)
        #expect(throws: Race.Failure.notYourFaction(.blue)) { try race.chooseCutLoose(true, for: .blue, by: "p", dice: &none) }
    }

    @Test func choosingToCutFreeRollsAsBefore() throws {
        var race = try flippedWithChoices()
        var dice = ScriptedDice([2, 2, 2, 2])
        try race.chooseCutLoose(true, for: .red, by: "p", dice: &dice)
        #expect(race.events.contains(.cutLoose(.red, roll: 4, total: 4, freed: true)))
        #expect(race.awaitingCutLoose == nil)
    }

    @Test func hangingOnSkipsTheRoll() throws {
        var race = try flippedWithChoices()
        let hits = race.chariot(.red).stats.driver.hitsLeft
        // Only the wreck's landing roll: no cutting free, and the team didn't move after the flip (16.3).
        var dice = ScriptedDice([3, 3])
        try race.chooseCutLoose(false, for: .red, by: "p", dice: &dice)
        #expect(race.events.contains(.heldOn(.red)))
        #expect(!race.events.contains { if case .cutLoose = $0 { true } else { false } })
        #expect(race.chariot(.red).dragging == true)
        #expect(race.chariot(.red).stats.driver.hitsLeft == hits)
        #expect(race.fallingWrecks.isEmpty)
    }

    @Test func noKnifeMeansNoChoice() throws {
        var race = try flippedWithChoices()
        var unarmed = Arms()
        unarmed.smallKnife = false
        race.chariots[race.index(of: .red)].stats.driver.arms = unarmed
        #expect(race.awaitingCutLoose == nil)
    }

    @Test func theTargetCountsTheDriverModifier() throws {
        var race = try flippedWithChoices()
        race.chariots[race.index(of: .red)].stats.driver.currentModifier = -2
        #expect(race.cutLooseTarget(.red) == race.chariot(.red).stats.driver.hitsLeft - 2)
    }

    @Test func botsTakeTheAutomaticChoices() throws {
        var race = try flippedWithChoices()
        let bot = StyleBot(build: .walkAway, lane: nil)
        var dice = ScriptedDice([2, 2, 2, 2])
        try race.decide(bot, .red, .cutLoose, dice: &dice)
        #expect(race.events.contains(.cutLoose(.red, roll: 4, total: 4, freed: true)))
    }

    /// Red's driver on foot in lane 2, due to move at the end of turn 3.
    private func onFoot(at square: SquareID = sq(2, 10), heading: Bool? = nil) -> Race {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, at: 2)], turn: 3)
        race.driverChoices = true
        race.footDrivers = [FootDriver(faction: .red, square: square, movesFrom: 3, wallHeading: heading)]
        race.footMovesDue = 3
        return race
    }

    @Test func theRaceWaitsForDriversOnFootBeforeSpeedsAreWritten() throws {
        var race = onFoot()
        #expect(race.awaitingFootMoves == [.red])
        #expect(race.nextDecision! == (.red, .footMove))
        #expect(throws: Race.Failure.driverChoicePending) { try race.submitTurnSpeed(5, for: .red, by: "p") }
    }

    @Test func heGoesWhereHisOwnerSendsHim() throws {
        var race = onFoot()
        let here = sq(2, 10)
        // 7 hits: 4 squares. Out to lane 3, back a square, and on again.
        let lane3 = try #require(oval.beside(here, side: .outside).first { $0.span.contains(oval.square(here).span.mid) }).id
        let path = [lane3, oval.square(lane3).previous!, lane3]
        var none = ScriptedDice([])
        try race.sendOnFoot(path, for: .red, by: "p", dice: &none)
        #expect(race.footDrivers.first?.square == lane3)
        #expect(race.events.contains(.ranForCover(.red, path: path)))
        #expect(race.awaitingFootMoves.isEmpty && race.footMovesDue == nil)
    }

    @Test func heCanStandStill() throws {
        var race = onFoot()
        var none = ScriptedDice([])
        try race.sendOnFoot([], for: .red, by: "p", dice: &none)
        #expect(race.footDrivers.first?.square == sq(2, 10))
    }

    @Test func noDiagonalsAndNoMoreSquaresThanHisHits() throws {
        var race = onFoot()
        var none = ScriptedDice([])
        let diagonal = oval.square(sq(1, 10)).next
        #expect(throws: Race.Failure.noSquare) { try race.sendOnFoot([diagonal], for: .red, by: "p", dice: &none) }
        var at = sq(2, 10), far: [SquareID] = []
        for _ in 0..<5 { at = oval.square(at).next; far.append(at) }
        #expect(throws: Race.Failure.noSquare) { try race.sendOnFoot(far, for: .red, by: "p", dice: &none) }
    }

    @Test func eachSquareAlongTheWallIsAClimbAndHeCannotTurnBack() throws {
        var race = onFoot(at: sq(1, 10))
        let back = oval.square(sq(1, 10)).previous!
        let options = try #require(race.footOptions(.red, after: []))
        #expect(options.contains(FootOption(square: back, climb: true)))
        #expect(options.contains(FootOption(square: sq(1, 11), climb: true)))
        #expect(race.footOptions(.red, after: [back])?.contains { $0.square == sq(1, 10) } == false)
        var dice = ScriptedDice([1, 3])
        try race.sendOnFoot([back, oval.square(back).previous!], for: .red, by: "p", dice: &dice)
        #expect(race.events.filter { if case .climbedWall = $0 { true } else { false } }.count == 2)
        #expect(race.footDrivers.first?.wallHeading == false)
    }

    @Test func theAutomaticRunMatchesTheOldOne() throws {
        // As heRunsForTheNearerWallAndClimbsOnAnEvenRoll: lane 2 → lane 1, then along the wall: odd, then even.
        var race = onFoot()
        var dice = ScriptedDice([3, 4])
        try race.decide(StyleBot(build: .walkAway, lane: nil), .red, .footMove, dice: &dice)
        #expect(race.events.contains(.climbedWall(.red, roll: 4, escaped: true)))
        #expect(race.footDrivers.isEmpty)
    }

    @Test func aSavedRaceKeepsTheChoices() throws {
        var race = onFoot()
        var none = ScriptedDice([])
        race.footPlans[.blue] = []
        let copy = try JSONDecoder().decode(Race.self, from: JSONEncoder().encode(race))
        #expect(copy.driverChoices == true && copy.footPlans == [.blue: []])
        try race.sendOnFoot([], for: .red, by: "p", dice: &none)
    }
}
