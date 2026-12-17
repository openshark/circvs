import Foundation
import Testing
@testable import RaceEngine

@Suite struct DiceTests {
    @Test func seededDiceReplay() {
        var a = SeededDice(seed: 42), b = SeededDice(seed: 42)
        #expect((0..<50).map { _ in a.d6() } == (0..<50).map { _ in b.d6() })
    }

    @Test func seededDiceCoverAllFaces() {
        var dice = SeededDice(seed: 7)
        #expect(Set((0..<600).map { _ in dice.d6() }) == Set(1...6))
    }
}

@Suite struct SetupTableTests {
    @Test(arguments: [(1, 0, 5), (2, 0, 6), (6, 0, 8), (6, 2, 10), (5, 2, 9), (3, 1, 7)])
    func driverHits(roll: Int, modifier: Int, hits: Int) {
        #expect(SetupTables.driverHits(roll: roll, modifier: modifier) == hits)
    }

    @Test func teamSpeedChartSpotChecks() {
        #expect(SetupTables.teamSpeed[2][0] == [7, 4, 4, 7])
        #expect(SetupTables.teamSpeed[1][3] == [6, 3, 3, 5])
        #expect(SetupTables.teamSpeed[0][1] == [4, 4, 4, 4])
        #expect(SetupTables.teamSpeed[0][5] == [4, 3, 3, 4])
    }

    @Test func enduranceChartSpotChecks() {
        #expect(SetupTables.endurance[2][0] == 74)
        #expect(SetupTables.endurance[1][5] == 40)
        #expect(SetupTables.endurance[0][5] == 21)
    }
}

@Suite struct PreparationTests {
    @Test func nameIsTrimmedCappedAndCarriedToTheChariot() throws {
        let json = #"{"driver":1,"car":"normal","teamSpeed":1,"endurance":1,"name":"  Thunder of the Long Straight, Again  "}"#
        let prep = try JSONDecoder().decode(Preparation.self, from: Data(json.utf8))
        #expect(prep.name == "Thunder of the Long Stra")
        var dice = SeededDice(seed: 1)
        #expect(prep.roll(for: .red, dice: &dice).name == prep.name)
        #expect(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1, name: "   ").name == nil)
    }

    @Test func mustSpendExactlyFourPoints() {
        #expect(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1).isValid)
        #expect(Preparation(driver: 2, car: .light, teamSpeed: 2, endurance: 0).isValid)
        #expect(!Preparation(driver: 1, car: .light, teamSpeed: 1, endurance: 1).isValid)
        #expect(!Preparation(driver: 2, car: .heavy, teamSpeed: 2, endurance: 0).isValid)
        #expect(!Preparation(driver: 3, car: .light, teamSpeed: 1, endurance: 0).isValid)
    }

    @Test func rollsDriverThenSpeedThenEndurance() {
        var dice = ScriptedDice([4, 2, 6])
        let chariot = Preparation(driver: 1, car: .heavy, teamSpeed: 1, endurance: 0).roll(for: .red, dice: &dice)
        #expect(chariot.driver.modifier == 1)
        #expect(chariot.driver.hits == 7)
        #expect(chariot.team.horses.map(\.speed) == [6, 4, 3, 5])
        #expect(chariot.team.speed == 18)
        #expect(chariot.team.endurance == 21)
        #expect(chariot.car.type == .heavy)
        #expect(chariot.driver.hasWhip)
        #expect(chariot.maximumTurnSpeed == 19)
        #expect(dice.isExhausted)
    }

    @Test func rulebookJostleExampleMaximumSpeed() {
        var dice = ScriptedDice([1, 2, 1])
        var chariot = Preparation(driver: 1, car: .normal, teamSpeed: 0, endurance: 2).roll(for: .blue, dice: &dice)
        #expect(chariot.team.horses.map(\.speed) == [4, 4, 4, 4])
        #expect(chariot.maximumTurnSpeed == 17)
        chariot.driver.currentModifier -= 3
        #expect(chariot.maximumTurnSpeed == 14)
    }
}

@Suite struct FactionDrawTests {
    func counts(_ owners: [Faction: PlayerID]) -> [PlayerID: Int] {
        owners.values.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    @Test(arguments: [2, 4, 8])
    func evenSplitWhenPlayersDivideEight(players: Int) throws {
        var dice = SeededDice(seed: UInt64(players))
        let ids = (1...players).map { "p\($0)" }
        let owners = try FactionDraw.assign(players: ids, dice: &dice)
        #expect(owners.count == 8)
        #expect(Set(counts(owners).values) == [8 / players])
    }

    @Test(arguments: [3, 5, 6, 7])
    func extraFactionsWhenTheyDoNot(players: Int) throws {
        var dice = SeededDice(seed: UInt64(players) * 31)
        let ids = (1...players).map { "p\($0)" }
        let owners = try FactionDraw.assign(players: ids, dice: &dice)
        #expect(owners.count == 8)
        let perPlayer = counts(owners).values
        #expect(perPlayer.min()! == 8 / players)
        #expect(perPlayer.max()! == 8 / players + 1)
    }

    @Test func highestRollGetsTheExtraFaction() throws {
        // 7 players draw one each (7 faces), then roll 3 dice: p3 totals 18, the rest less.
        let draws = Array(repeating: 1, count: 7)
        let rolls = [1, 1, 1, 2, 2, 2, 6, 6, 6, 1, 1, 2, 1, 2, 2, 3, 3, 1, 1, 1, 6]
        var dice = ScriptedDice(draws + rolls + [1])
        let owners = try FactionDraw.assign(players: (1...7).map { "p\($0)" }, dice: &dice)
        #expect(counts(owners)["p3"] == 2)
        #expect(dice.isExhausted)
    }

    @Test func tiedRollsRollAgain() {
        var dice = ScriptedDice([3, 3, 3, 3, 3, 3, 1, 1, 1, 6, 6, 6])
        #expect(FactionDraw.rollOrder(["a", "b"], dice: &dice) == ["b", "a"])
    }

    @Test func rejectsTooFewOrTooManyPlayers() {
        var dice = SeededDice(seed: 1)
        #expect(throws: FactionDraw.Failure.playerCount(1)) { try FactionDraw.assign(players: ["a"], dice: &dice) }
        #expect(throws: FactionDraw.Failure.playerCount(9)) {
            try FactionDraw.assign(players: (1...9).map { "p\($0)" }, dice: &dice)
        }
    }

    @Test func aLonePlayerDrawsOneTeamWhenLanesAreLeftEmpty() throws {
        var dice = SeededDice(seed: 1)
        #expect(try FactionDraw.assign(players: ["a"], share: .oneEach, dice: &dice).count == 1)
    }
}

@Suite struct RaceSetupTests {
    let track = Tracks.oval
    let fair = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)

    func makeSetup(seed: UInt64 = 3) throws -> RaceSetup {
        var dice = SeededDice(seed: seed)
        return try RaceSetup(track: track, players: ["ann", "bo", "cy"], dice: &dice)
    }

    @Test func everyFactionGetsItsOwnStartLane() throws {
        let setup = try makeSetup()
        #expect(setup.entrants.count == 8)
        #expect(Set(setup.entrants.map(\.lane)) == Set(1...8))
        for entrant in setup.entrants {
            let start = track.startPositions.first { $0.lane == entrant.lane }!
            #expect(entrant.car == start.car && entrant.team == start.team)
        }
        #expect(setup.markers == LapMarkers())
    }

    @Test func playersOnlyPrepareTheirOwnFactions() throws {
        var setup = try makeSetup()
        let annFaction = setup.factions(of: "ann")[0]
        #expect(throws: RaceSetup.Failure.notYourFaction(annFaction)) {
            try setup.submit(fair, for: annFaction, by: "bo")
        }
        let bad = Preparation(driver: 2, car: .heavy, teamSpeed: 2, endurance: 2)
        #expect(throws: RaceSetup.Failure.invalidPreparation) { try setup.submit(bad, for: annFaction, by: "ann") }
        try setup.submit(fair, for: annFaction, by: "ann")
        #expect(throws: RaceSetup.Failure.alreadySubmitted(annFaction)) {
            try setup.submit(fair, for: annFaction, by: "ann")
        }
    }

    @Test func preparationsStaySecretUntilAllAreIn() throws {
        var setup = try makeSetup()
        var dice = SeededDice(seed: 9)
        for entrant in setup.entrants.dropLast() {
            try setup.submit(fair, for: entrant.faction, by: entrant.owner)
        }
        setup.revealIfComplete(dice: &dice)
        #expect(setup.phase == .preparing)
        let bo = setup.factions(of: "bo")
        #expect(setup.preparations(visibleTo: "bo").keys.allSatisfy(bo.contains))
        #expect(setup.entrants.allSatisfy { $0.chariot == nil })

        let last = setup.entrants.last!
        try setup.submit(fair, for: last.faction, by: last.owner)
        setup.revealIfComplete(dice: &dice)
        #expect(setup.phase == .ready)
        #expect(setup.preparations(visibleTo: "bo").count == 8)
        #expect(setup.entrants.allSatisfy { $0.chariot?.faction == $0.faction })
        #expect(throws: RaceSetup.Failure.notPreparing) { try setup.submit(fair, for: last.faction, by: last.owner) }
    }

    @Test func sameSeedSameSetup() throws {
        let a = try makeSetup(seed: 11), b = try makeSetup(seed: 11)
        #expect(a.entrants == b.entrants)
    }
}

@Suite struct TeamShareTests {
    @Test(arguments: [(TeamShare.oneEach, 3, [1, 1, 1]), (.oneEach, 5, [1, 1, 1, 1, 1]), (.equal, 3, [2, 2, 2]),
                      (.equal, 5, [1, 1, 1, 1, 1]), (.equal, 2, [4, 4]), (.byTheBook, 3, [3, 3, 2])])
    func sharesOut(share: TeamShare, players: Int, counts: [Int]) throws {
        var dice = SeededDice(seed: 11)
        let ids = (1...players).map { "p\($0)" }
        let setup = try RaceSetup(track: Tracks.oval, players: ids, share: share, dice: &dice)
        #expect(ids.map { setup.factions(of: $0).count }.sorted(by: >) == counts)
        #expect(Set(setup.entrants.map(\.lane)).count == setup.entrants.count)
    }

    @Test func aShortFieldRaces() throws {
        var dice = SeededDice(seed: 3)
        var setup = try RaceSetup(track: Tracks.oval, players: ["a", "b", "c"], share: .oneEach, dice: &dice)
        for e in setup.entrants {
            try setup.submit(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: e.faction, by: e.owner)
        }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: Tracks.oval)
        for c in race.chariots { try race.submitTurnSpeed(6, for: c.faction, by: c.owner) }
        race.startTurnIfReady(dice: &dice)
        var moved = 0
        while case .awaitingStart = race.stage {
            try race.beginMove(strain: false, dice: &dice)
            if let left = race.currentPhase?.remaining, left > 0 { try race.commit([.brake(left)], dice: &dice) }
            moved += 1
        }
        #expect(race.chariots.count == 3 && moved == 3)
    }
}

@Suite struct BuildCodeTests {
    @Test func everyBasicBuildHasItsOwnCodeAndRoundTrips() {
        #expect(Preparation.allValid.count == 19)
        let codes = Preparation.allValid.map(\.buildCode)
        #expect(Set(codes).count == 19)
        for prep in Preparation.allValid {
            #expect(Preparation(buildCode: prep.buildCode) == prep)
            #expect(prep.buildClass == prep.buildCode)
        }
        #expect(Preparation(driver: 2, car: .normal, teamSpeed: 1, endurance: 0).buildCode == "b2110")
        #expect(Preparation(driver: 0, car: .heavy, teamSpeed: 2, endurance: 0).buildCode == "b0220")
    }

    @Test(arguments: ["", "b", "b211", "b21100", "b1111x", "b3010", "b0300", "b2220", "b0000", "B2110", "b٢110", "x2110", "s2110"])
    func invalidBasicCodesAreRejected(code: String) {
        #expect(Preparation(buildCode: code) == nil)
    }

    @Test func specCodesRoundTripEveryField() throws {
        let specs = [
            Spec(horses: [6, 5, 5, 6], driver: 1, hits: 8, whip: .none, leftWheel: 8, rightWheel: 8, endurance: 20),
            Spec(horses: [3, 2, 2, 2], driver: 1, hits: 4, whip: .long, leftWheel: 8, rightWheel: 6, endurance: 25,
                 leftBlades: .long, rightBlades: .regular),
            Spec.armed(Spec(horses: [6, 4, 4, 5], driver: 0, hits: 4, whip: .regular, leftWheel: 6, rightWheel: 6, endurance: 20),
                       dust: true, spear: true),
            Spec(horses: [1, 1, 1, 1], driver: 0, hits: 12, whip: .none, leftWheel: 10, rightWheel: 10, endurance: 80),
        ]
        for spec in specs {
            #expect(spec.isValid)
            let code = spec.buildCode
            #expect(code.count == 15 && code.hasPrefix("s1"))
            #expect(Spec(buildCode: code) == spec)
            #expect(Preparation(buildCode: code) == Preparation(detail: spec))
            #expect(Preparation(detail: spec).buildCode == code)
        }
        #expect(specs[0].buildCode == "s16556140440000")
        #expect(specs[2].buildCode == "s16445021330005")
        #expect(specs[0].buildClass == "s-h20-d1" && specs[2].buildClass == "s-h16-d0-armed")
    }

    @Test(arguments: ["s1", "s0655614044000", "s26556140440000", "s1655614044000", "s165561404400000", "s16556140440008",
                      "s19556140440000", "s16556143440000", "s15665140440000", "s1655614044d000", "s1655614044000Z", "s18888340440000"])
    func invalidSpecCodesAreRejected(code: String) {
        #expect(Spec(buildCode: code) == nil)
        #expect(Preparation(buildCode: code) == nil)
    }
}
