import Testing
@testable import RaceEngine

private let oval = Tracks.oval

private func chariot(_ faction: Faction, owner: String, lane: Int, at index: Int) -> RaceChariot {
    let team = oval.squares(lane: lane, segment: "home")[index].id
    return RaceChariot(faction: faction, owner: owner,
                       stats: Chariot(faction: faction, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                      team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
                       team: team, car: oval.square(team).previous!)
}

private func race() -> Race {
    Race(track: oval, chariots: [chariot(.red, owner: "r", lane: 4, at: 10), chariot(.blue, owner: "b", lane: 5, at: 9)], turn: 2)
}

@Suite struct SkullduggeryTests {
    @Test func aSpeedBribeTakesOnADieTimes500WithinTheNetBribe() {
        var r = race()
        var dice = ScriptedDice([3])
        r.bribe(.red, .slow, by: "b", spent: 2_000, security: 500, protecting: [], dice: &dice)
        // Net 1,500: a 3 takes, three speed lost.
        #expect(r.chariot(.red).stats.team.bribed == 3 && r.chariot(.red).stats.team.speed == 15)
        dice = ScriptedDice([4])
        r.bribe(.red, .slow, by: "x", spent: 2_000, security: 500, protecting: [], dice: &dice)
        #expect(r.chariot(.red).stats.team.bribed == 3)
        dice = ScriptedDice([])
        r.bribe(.red, .slow, by: "y", spent: 900, security: 500, protecting: [], dice: &dice)
        guard case .foulPlay(let last) = r.events.last else { Issue.record("no event"); return }
        #expect(last.roll == nil && last.effect == 0)
    }

    @Test func aSpeedBribeTopsOutAt3000() {
        var r = race()
        var dice = ScriptedDice([1])
        r.bribe(.red, .slow, by: "b", spent: 9_000, security: 0, protecting: [], dice: &dice)
        #expect(r.chariot(.red).stats.team.bribed == 6)
    }

    @Test func aBribedDriverWontAttackTheBriberUntilAttackedByThem() {
        var r = race()
        var dice = ScriptedDice([1])
        r.bribe(.red, .noAttack, by: "b", spent: 500, security: 0, protecting: [.blue], dice: &dice)
        #expect(r.chariot(.red).wontAttack == [.blue])
        r.breakBribe(attacker: .blue, defender: .red)
        #expect(r.chariot(.red).wontAttack == nil)
        guard case .bribeOff(.red, by: .blue) = r.events.last else { Issue.record("no bribeOff"); return }
    }

    @Test func drugsHurtTheChosenHorsesForThisRaceOnly() {
        var r = race()
        r.drug(.blue, by: "r", spent: 2_000, security: 400, horses: [1, 2])
        // 1,600 over security: three points, round horses two and three.
        let horses = r.chariot(.blue).stats.team.horses
        #expect(horses.map(\.damage) == [0, 2, 1, 0] && horses.map(\.drugged) == [nil, 2, 1, nil])
        r.drug(.blue, by: "x", spent: 900, security: 500, horses: [0])
        #expect(r.chariot(.blue).stats.team.horses[0].damage == 0)
    }

    @Test func sabotageDamagesAWheelOnALowEnoughDie() {
        var r = race()
        var dice = ScriptedDice([6])
        r.sabotage(.blue, by: "r", spent: 2_500, security: 0, left: true, dice: &dice)
        // 2,500 over: two points, and two more for the further 2,000s (24.5.2).
        #expect(r.chariot(.blue).stats.car.leftWheelDamage == 4)
        dice = ScriptedDice([6])
        r.sabotage(.blue, by: "x", spent: 1_000, security: 500, left: false, dice: &dice)
        #expect(r.chariot(.blue).stats.car.rightWheelDamage == 0)
    }
}
