import Foundation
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
private func middle(_ square: Square) -> Point {
    guard case .polygon(let points) = square.shape else { return Point(.nan, .nan) }
    let n = Double(points.count)
    return Point(points.map(\.x).reduce(0, +) / n, points.map(\.y).reduce(0, +) / n)
}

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

@Suite struct GridEvadeTests {
    @Test func anEvadeFromTheGridKeepsTheCarOnTheGrid() throws {
        let team = sq(6, 10, "start")
        let c = chariot(.brown, team: team, car: track.square(team).previous!)
        let race = Race(track: track, chariots: [c], turn: 1)
        let landing = try #require(race.evadeLanding(c, side: .outside))
        #expect(track.square(landing.team).segment == "home")
        #expect(track.square(landing.car).isStart && track.square(landing.car).next == landing.team)
    }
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

    @Test func startGridIsStaggeredLikeTheOval() {
        let boxes = (1...8).map { track.squares(lane: $0, segment: "start") }
        #expect(boxes.map(\.count) == [16, 15, 14, 13, 12, 11, 10, 9])
        for start in track.startPositions {
            let lane = boxes[start.lane - 1]
            #expect(start.car == lane[0].id && start.team == lane[1].id)
            #expect(zip(lane, lane.dropFirst()).allSatisfy { $0.next == $1.id && $1.previous == $0.id })
            #expect(lane.last!.next == sq(start.lane, 0, "home"))
        }
    }

    /// Races saved on the level grid hold these ids.
    @Test func staggeringKeepsTheOldSquareIDs() {
        var level = Tracks.figureEightSpec
        level.startBoxesPerLane = Array(repeating: 9, count: 8)
        let old = FigureEightTrackBuilder.build(level)
        #expect(old.squares.count + 28 == track.squares.count)
        for (a, b) in zip(old.squares, track.squares) {
            #expect(a.shape == b.shape && a.lane == b.lane && a.segment == b.segment && a.next == b.next)
        }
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

    @Test(arguments: [Tracks.oval, Tracks.figureEight]) func distanceGrowsOnEverySquareOfALap(_ track: Track) {
        for start in track.startPositions {
            var id = start.team, corners = 0
            var last = track.progress(team: id, cornersEntered: 0)
            for _ in 0..<400 {
                let next = track.square(id).next
                func inCorner(_ s: SquareID) -> Bool { track.segments.first { $0.id == track.square(s).segment }?.kind == .corner }
                if inCorner(next), !inCorner(id) { corners += 1 }
                let now = track.progress(team: next, cornersEntered: corners)
                #expect(now > last, "lane \(start.lane), square \(next)")
                (id, last) = (next, now)
            }
        }
    }

    @Test func onlyEndTurnsMarkLaps() {
        #expect(track.segments.filter { $0.kind == .corner }.map(\.id) == ["turn1", "turn2"])
        #expect(track.squares(lane: 1, segment: "bend1").allSatisfy { $0.safeSpeed == 11 })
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

    @Test func bothCarsHurtInARearRamTakeTheDefendersDamageFirst() throws {
        var race = try crossing({ $0.previous! }, of: \.car)
        let red = race.index(of: .red)
        race.chariots[red].stats.car.leftWheelDamage = 7
        race.chariots[red].stats.car.rightWheelDamage = 7
        try race.attack(.blue, kind: .ram, target: .car, approach: .rear)
        // 3 + 3 + 2 = 8: both cars; the driver hit (1 + 1) comes before red's wheel goes.
        var dice = ScriptedDice([3, 3, 2, 1, 1, 6, 6] + Array(repeating: 3, count: 20))
        try race.defend(.hold, rearDamage: .driver, dice: &dice)
        let hit = race.events.firstIndex { if case .driverHit(.blue, _, _) = $0 { true } else { false } }
        let flip = race.events.firstIndex { if case .flipped(.red, _) = $0 { true } else { false } }
        #expect(hit != nil && flip != nil && hit! < flip!)
    }

    @Test func aRearRamHurtsTheAttackersSideNearestTheDefender() throws {
        for square in track.squares {
            guard let twin = square.coincident else { continue }
            let defender = track.square(track.square(twin).next)
            let race = Race(track: track, chariots: [chariot(.red, team: square.next, car: square.id),
                                                     chariot(.blue, team: defender.next, car: defender.id)], turn: 2)
            let side = race.rearRamSide(race.index(of: .red), race.index(of: .blue))
            let (at, ahead, target) = (middle(square), middle(track.square(square.next)), middle(defender))
            // y runs down the board, so a positive turn is to the right.
            let turn = (ahead.x - at.x) * (target.y - at.y) - (ahead.y - at.y) * (target.x - at.x)
            #expect(track.isLeft(side, at: square.id) == (turn < 0), "\(square.id)")
        }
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

}

/// A head-on ram is a game of chicken (ttt, 2026-12-23).
@Suite struct ShowdownTests {
    private func headOn() throws -> Race {
        var race = try crossing({ $0.next }, of: \.team)
        try race.attack(.blue, kind: .ram, target: .team, approach: .front)
        return race
    }

    private func settled(_ a: Swerve, _ d: Swerve, _ faces: [Int] = Array(repeating: 3, count: 40)) throws -> Race {
        var race = try headOn(), dice = ScriptedDice(faces)
        try race.pickSwerve(d, for: .blue, by: "p", dice: &dice)
        try race.pickSwerve(a, for: .red, by: "p", dice: &dice)
        return race
    }

    @Test func threeOfNineCrashTwoMissAndFourLeaveOneStraining() throws {
        var crashes = 0, misses = 0, strains = 0
        for a in Swerve.allCases {
            for d in Swerve.allCases {
                let race = try settled(a, d)
                let hurt = race.events.contains { if case .wheelDamaged = $0 { true } else { false } }
                let strained = race.events.compactMap { if case .cornerStrain(let f, _, _, _, _, _, _, _) = $0 { f } else { nil } }
                #expect(race.events.contains(.showdown(.red, pick: a, defender: .blue, answer: d, crash: hurt)))
                #expect(race.showdown == nil && race.swerves.isEmpty)
                if hurt { crashes += 1; #expect(strained.isEmpty) }
                else if strained.isEmpty { misses += 1; #expect(a != .stay && a == d) }
                else { strains += 1; #expect(strained == [a == .stay ? .blue : .red]) }
            }
        }
        #expect(crashes == 3 && misses == 2 && strains == 4)
    }

    @Test func aCrashHurtsAHorseAndAWheelOnBothSides() throws {
        let race = try settled(.stay, .stay)
        for f in [Faction.red, .blue] {
            let c = race.chariot(f).stats
            #expect(c.team.horses.map(\.damage).reduce(0, +) > 0)
            #expect(c.car.leftWheelDamage + c.car.rightWheelDamage > 0)
        }
        let hurt = race.events.compactMap { if case .horseInjured(let f, _, let roll, _, _, _, _) = $0 { "\(f) \(roll)" } else { nil } }
        #expect(hurt == ["blue 8", "red 8"], "3 + 3 + 2 for the crash, the defender first")
    }

    @Test func aCleanMissCostsNothing() throws {
        let before = try headOn(), after = try settled(.left, .left)
        #expect(after.chariots == before.chariots)
    }

    @Test func theSwerverPaysFourPointsAndTheOtherNothing() throws {
        let before = try headOn(), after = try settled(.stay, .right)
        #expect(after.chariot(.red) == before.chariot(.red))
        #expect(after.chariot(.blue).stats.team.endurance == 36)
        let points = after.events.compactMap { if case .cornerStrain(_, _, let p, _, _, _, _, let detail) = $0 { detail?.swerve == true ? p : nil } else { nil } }
        #expect(points == [Showdown.swervePoints])
    }

    @Test(arguments: [(3, 3), (0, 0)]) func aTiredSwerverLosesOnlyWhatItHas(left: Int, lost: Int) throws {
        var race = try headOn(), dice = ScriptedDice(Array(repeating: 3, count: 40))
        let i = race.index(of: .blue)
        race.chariots[i].stats.team.endurance = left
        race.chariots[i].exhausted = left == 0
        try race.pickSwerve(.right, for: .blue, by: "p", dice: &dice)
        try race.pickSwerve(.stay, for: .red, by: "p", dice: &dice)
        #expect(race.chariot(.blue).stats.team.endurance == 0)
        let costs = race.events.compactMap { if case .cornerStrain(_, _, _, let cost, _, _, _, _) = $0 { cost } else { nil } }
        #expect(costs == [lost])
    }

    @Test func nothingIsSettledOrToldUntilBothHavePicked() throws {
        var race = try headOn(), dice = ScriptedDice(Array(repeating: 3, count: 40))
        #expect(race.showdownAwaiting == [.blue, .red])
        #expect(race.defenceOptions().isEmpty)
        let events = race.events
        try race.pickSwerve(.left, for: .red, by: "p", dice: &dice)
        #expect(race.showdownAwaiting == [.blue] && race.events == events)
        #expect(throws: Race.Failure.self) { try race.pickSwerve(.stay, for: .red, by: "p", dice: &dice) }
        #expect(throws: Race.Failure.self) { try race.pickSwerve(.stay, for: .blue, by: "someone else", dice: &dice) }
    }

    @Test func aDeadHorseHoldsTheTeamInLine() throws {
        var race = try crossing({ $0.next }, of: \.team)
        let i = race.index(of: .blue)
        race.chariots[i].stats.team.horses[0].damage = race.chariots[i].stats.team.horses[0].speed
        try race.attack(.blue, kind: .ram, target: .team, approach: .front)
        #expect(race.showdownAwaiting == [.red] && !race.canSwerve(.blue))
        var dice = ScriptedDice(Array(repeating: 3, count: 40))
        try race.pickSwerve(.stay, for: .red, by: "p", dice: &dice)
        #expect(race.events.contains(.showdown(.red, pick: .stay, defender: .blue, answer: .stay, crash: true)))
    }

    @Test func aSavedRaceKeepsTheFirstPick() throws {
        var race = try headOn(), dice = ScriptedDice([])
        try race.pickSwerve(.left, for: .blue, by: "p", dice: &dice)
        let back = try JSONDecoder().decode(Race.self, from: JSONEncoder().encode(race))
        #expect(back.swerves == [.blue: .left])
    }
}

/// Red's runaway team in lane 4, one square short of the crossing.
private func bolting(_ faces: [Int], mfs: Int) -> (Race, entry: Square) {
    let entry = track.squares(lane: 4, segment: "cross1a").first { $0.coincident != nil }!
    var red = chariot(.red, team: entry.previous!)
    red.status = .runaway
    red.car = red.team
    var race = Race(track: track, chariots: [red], turn: 2)
    race.ruleset = .advanced
    var dice: ScriptedDice? = ScriptedDice(faces)
    race.runaway(0, mfs: mfs, dice: &dice)
    #expect(dice!.isExhausted)
    return (race, entry)
}

private func bolts(_ race: Race) -> [Int] {
    race.events.compactMap { if case .bolted(_, let roll, _, _, _) = $0 { roll } else { nil } }
}

@Suite struct BoltingTests {
    @Test func runsStraightOnFromTwoToFiveAndRollsOncePerVisit() {
        let (race, _) = bolting([3], mfs: 6)
        #expect(bolts(race) == [3])
        #expect(track.square(race.chariot(.red).team).segment.hasPrefix("cross1"))
        #expect(race.chariot(.red).wrongWay == nil)
    }

    @Test func turnsLeftOntoTheOtherLegOnAOne() {
        let (race, entry) = bolting([1], mfs: 1)
        let red = race.chariot(.red)
        #expect(race.events.contains(.bolted(.red, roll: 1, left: true, team: entry.coincident!, car: entry.coincident!)))
        #expect(red.team == entry.coincident!)
        // Heading up-right, a left turn runs with the other leg's race direction.
        #expect(red.wrongWay == nil)
    }

    @Test func turnsRightAgainstTheOtherLegOnASix() {
        let (race, entry) = bolting([6], mfs: 3)
        let red = race.chariot(.red)
        #expect(red.wrongWay == true)
        let twin = track.square(entry.coincident!)
        #expect(red.team == track.square(twin.previous!).previous!)
    }

    @Test func aWrongWayTeamPushedIntoACornerCountsNothing() {
        var red = chariot(.red, team: sq(4, 0, "turn1"))
        red.status = .runaway
        red.wrongWay = true
        var race = Race(track: track, chariots: [red], turn: 2)
        let finished = race.passedMarker(0)
        #expect(!finished)
        #expect(race.chariot(.red).cornersEntered == 0)
    }

    @Test func clearsTheRollOnLeaving() {
        let (race, _) = bolting([3], mfs: 30)
        #expect(bolts(race) == [3])
        #expect(race.chariot(.red).boltRolled == nil)
    }
}

/// House rule (ttt, 2026-12-22): the squares both legs share are neutral ground, by the book too.
@Suite struct NeutralCrossingTests {
    @Test func onlyTheSharedSquaresAreNeutral() {
        #expect(track.squares.filter { track.isNeutral($0.id) }.count == 128)
        #expect(!Tracks.oval.squares.contains { Tracks.oval.isNeutral($0.id) })
    }

    @Test(arguments: [Track.Side.inside, .outside]) func aLaneChangeOntoSharedGroundCostsOneEitherWay(_ side: Track.Side) throws {
        for segment in ["cross1a", "cross1b", "cross2a", "cross2b"] {
            var race = try moving([chariot(.red, team: sq(4, segment.hasSuffix("a") ? 2 : 1, segment))])
            try race.perform(.laneChange(side))
            #expect(track.isNeutral(race.chariot(.red).team))
            #expect(race.currentPhase?.used == 1 && race.currentPhase?.remaining == 9)
        }
        var race = try moving([chariot(.red, team: sq(4, 0, "cross1a"))])
        try race.perform(.laneChange(side))
        #expect(race.currentPhase?.used == (side == .inside ? 2 : 1))
    }

    @Test func oneMFIsEnoughToGoInside() throws {
        #expect(try moving([chariot(.red, team: sq(4, 2, "cross1a"))], speed: 1).check(.laneChange(.inside)) == nil)
        #expect(try moving([chariot(.red, team: sq(4, 0, "cross1a"))], speed: 1).check(.laneChange(.inside)) == .notEnoughMovement)
    }

    @Test func aBanOnMovingInsideDoesNotApply() throws {
        for (index, failure) in [(2, nil), (0, .insideBanned)] as [(Int, Race.Failure?)] {
            var red = chariot(.red, team: sq(4, index, "cross1a"))
            red.noInsideThroughTurn = 2
            #expect(try moving([red]).check(.laneChange(.inside)) == failure)
        }
    }

    @Test(arguments: [Track.Side.inside, .outside]) func aSideslipStillCostsThree(_ side: Track.Side) throws {
        var red = chariot(.red, team: sq(4, 3, "cross1a"))
        red.noInsideThroughTurn = 2
        var race = try moving([red, chariot(.blue, team: sq(4, 5, "cross1a"))])
        try race.perform(.sideslip(side))
        #expect(race.currentPhase?.used == 3)
    }

    @Test func theDefenderPicksWhichWayToEvade() throws {
        for (side, lane) in [(.inside, 3), (.outside, 5), (nil, 5)] as [(Track.Side?, Int)] {
            var race = try crossing({ $0.previous! }, of: \.car)
            try race.attack(.blue, kind: .ram, target: .car, approach: .rear)
            #expect(race.evadeOptions() == [.outside, .inside])
            var dice = ScriptedDice([1, 1, 6, 6])
            try race.defend(.evade, side: side, dice: &dice)
            #expect(track.square(race.chariot(.blue).team).lane == lane)
            #expect(race.chariot(.blue).next.speedLoss == 1)
        }
    }

    /// The attacker's car fills the square ahead, and a lane change starts with a step forward (6.7.1).
    @Test func aHeadOnAttackCannotBeEvaded() throws {
        var race = try crossing({ $0.next }, of: \.team)
        try race.attack(.blue, kind: .lash, target: .team, approach: .front)
        #expect(race.defenceOptions() == [.hold, .brake] && race.evadeOptions().isEmpty)
    }

    @Test func theMoveMapAndDistanceToTheFinishUseTheNewCost() throws {
        let far = sq(8, 0, "cross1b")
        let map = try moving([chariot(.red, team: far)], speed: 16).reach()
        #expect(map.filter { track.square($0.key).lane == 1 && track.square($0.key).segment == "bend2" }.map(\.value.cost).min() == 11)
        #expect(map.values.allSatisfy { $0.cost + $0.left == 16 })

        var squares = track.squares
        for i in squares.indices { squares[i].coincident = nil }
        let plain = Track(id: track.id, name: track.name, laneCount: track.laneCount, segments: track.segments, squares: squares,
                          startPositions: track.startPositions, finishSegment: track.finishSegment, spina: track.spina)
        #expect(track.mfToFinish(from: far, cornersEntered: 0) < plain.mfToFinish(from: far, cornersEntered: 0))
        for start in track.startPositions {
            #expect(track.mfToFinish(from: start.team, cornersEntered: 0) == plain.mfToFinish(from: start.team, cornersEntered: 0), "lane \(start.lane)")
        }
    }
}
