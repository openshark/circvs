import Testing
@testable import RaceEngine

private let track = Tracks.figureEight

private func sq(_ lane: Int, _ index: Int, _ segment: String) -> SquareID {
    track.squares(lane: lane, segment: segment)[index].id
}

private func chariot(_ faction: Faction, team: SquareID, car: SquareID? = nil, modifier: Int = 0) -> RaceChariot {
    RaceChariot(
        faction: faction, owner: "p",
        stats: Chariot(faction: faction, driver: Driver(modifier: modifier, hits: 7), car: Car(type: .normal),
                       team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
        team: team, car: car ?? track.square(team).previous!)
}

/// Turn 2, red moving at `speed`, everyone else ordered 0 and already done.
private func moving(_ chariots: [RaceChariot], speed: Int = 10) throws -> Race {
    var race = Race(track: track, chariots: chariots, turn: 2)
    for c in chariots { try race.submitTurnSpeed(c.faction == .red ? speed : 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    var none = ScriptedDice([])
    while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &none) }
    try race.beginMove(strain: false, dice: &none)
    return race
}

/// Blue heading through the first crossing in lane 4; red on the other way with its car on
/// the patch of ground `blueSquare` reaches by `step`.
private func crossing(_ step: (Square) -> SquareID, of blueSquare: (RaceChariot) -> SquareID) throws -> Race {
    let blue = chariot(.blue, team: sq(4, 4, "cross1a"))
    let redCar = track.square(step(track.square(blueSquare(blue)))).coincident!
    return try moving([chariot(.red, team: track.square(redCar).next, car: redCar), blue])
}

@Suite struct FigureEightTrackTests {
    @Test func validates() {
        #expect(TrackValidator.problems(in: track) == [])
    }

    @Test func everyLaneIsTheSameLength() {
        let lengths = track.startPositions.map { start in
            var first = start.team
            while track.square(first).isStart { first = track.square(first).next }
            var id = first, n = 0
            repeat { id = track.square(id).next; n += 1 } while id != first
            return n
        }
        #expect(Set(lengths).count == 1)
    }

    @Test func crossingIsEightByEightSharedSquares() {
        let shared = track.squares.filter { $0.coincident != nil }
        #expect(shared.count == 2 * 64)
        #expect(Set(shared.map { track.cell($0.id) }).count == 64)
    }

    @Test func laneNumberFlipsAtTheMiddleOfTheCrossing() {
        let last = track.squares(lane: 1, segment: "cross1a").last!
        let next = track.square(last.next)
        #expect(next.segment == "cross1b" && next.lane == 8)
    }

    @Test func onlyEndTurnsMarkLaps() {
        #expect(track.segments.filter { $0.kind == .corner }.map(\.id) == ["turn1", "turn2"])
        #expect(track.squares(lane: 1, segment: "bend1").allSatisfy { $0.safeSpeed == 8 })
    }
}

@Suite struct CrossingTests {
    @Test func aChariotOnTheOtherWayBlocks() throws {
        let red = chariot(.red, team: sq(4, 3, "cross1a"))
        let ahead = track.square(red.team).next
        let blueTeam = track.square(ahead).coincident!
        let race = try moving([red, chariot(.blue, team: blueTeam)])
        #expect(race.isBlocked(.red))
    }

    @Test func rearAttackIsARamOnTheCarWithNoBraking() throws {
        var race = try crossing({ $0.previous! }, of: \.car)
        let options = race.attackOptions().filter { $0.approach == .rear }
        #expect(options.map(\.kinds) == [[.ram]])
        try race.attack(.blue, kind: .ram, target: .car, approach: .rear)
        #expect(!race.defenceOptions().contains(.brake))
    }

    @Test func rearEvasionRollsAtMinusTwo() throws {
        var race = try crossing({ $0.previous! }, of: \.car)
        try race.attack(.blue, kind: .ram, target: .car, approach: .rear)
        // Attacker 2 + 2 = 4; defender 3 + 2 - 2 = 3: caught.
        var dice = ScriptedDice([2, 2, 3, 2, 6, 6, 6, 6, 6])
        try race.defend(.evade, rearDamage: .driver, dice: &dice)
        guard case .defended(_, .evade, 4, 3, false) = race.events.first(where: {
            if case .defended = $0 { true } else { false }
        }) else { Issue.record("no failed evasion"); return }
    }

    @Test func rearRamDamageCanGoToTheDriver() throws {
        var race = try crossing({ $0.previous! }, of: \.car)
        try race.attack(.blue, kind: .ram, target: .car, approach: .rear)
        // 3 dice 6+6+6 = 18: defender's car damaged; 2 dice 1+1 = 2: one point, as one hit.
        var dice = ScriptedDice([6, 6, 6, 1, 1])
        try race.defend(.hold, rearDamage: .driver, dice: &dice)
        #expect(race.chariot(.blue).stats.driver.hitsTaken == 1)
        #expect(race.chariot(.blue).stats.car.leftWheelDamage == 0)
    }

    @Test func frontLashThatLandsCanRearTheHorsesOver() throws {
        var race = try crossing({ $0.next }, of: \.team)
        race.chariots[race.index(of: .blue)].lastSpeed = 12
        try race.attack(.blue, kind: .lash, target: .team, approach: .front)
        // Lash 6 against 1 lands; 5 dice of 2 = 10, not over 12 MFs.
        var dice = ScriptedDice([6, 1, 2, 2, 2, 2, 2])
        try race.defend(.hold, dice: &dice)
        #expect(race.chariot(.blue).status == .flipped)
        #expect(race.chariot(.blue).stats.team.endurance == 40)
    }

    @Test func frontLashThatMissesDoesNothing() throws {
        var race = try crossing({ $0.next }, of: \.team)
        try race.attack(.blue, kind: .lash, target: .team, approach: .front)
        var dice = ScriptedDice([1, 6])
        try race.defend(.hold, dice: &dice)
        #expect(race.chariot(.blue).status == .racing)
        #expect(race.chariot(.blue).next == NextPhase())
    }

    @Test func frontRamLetsTheDefenderPickTheHorse() throws {
        var race = try crossing({ $0.next }, of: \.team)
        try race.attack(.blue, kind: .ram, target: .team, approach: .front)
        #expect(race.currentPhase?.pendingAttack?.fromAhead == true)
        var dice = ScriptedDice([3, 3])
        try race.defend(.hold, horse: 2, dice: &dice)
        #expect(race.chariot(.blue).stats.team.horses[2].damage == 1)
    }
}
