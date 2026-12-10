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
        #expect(race.chariot(.blue).status == .flipped)
        #expect(race.events.contains(.flipped(.blue, .pulledOut)))
        #expect(!race.chariot(.red).stats.driver.hasWhip)
    }

    @Test func entangledHigherTotalPullsTheOtherOut() throws {
        // Red 12 + 7 hits against blue 2 + 6 hits.
        let race = try wounded(.advanced, critical: [6, 6, 6, 6, 1, 1])
        #expect(race.events.contains(.whipTangle(.red, attackerTotal: 19, defenderTotal: 8, pulledOut: .blue)))
        #expect(race.chariot(.blue).status == .flipped && !race.chariot(.red).stats.driver.hasWhip)
    }

    @Test func entangledTiePullsNobody() throws {
        // Red 1+1+7 against blue 2+1+6.
        let race = try wounded(.advanced, critical: [6, 6, 1, 1, 2, 1])
        #expect(race.events.contains(.whipTangle(.red, attackerTotal: 9, defenderTotal: 9, pulledOut: nil)))
        #expect(race.chariot(.blue).status == .racing && race.chariot(.red).status == .racing)
    }
}
