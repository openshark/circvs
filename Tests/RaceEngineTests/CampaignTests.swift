import Testing
@testable import RaceEngine

@Suite struct CampaignTests {
    private func chariot(_ speeds: [Int] = [5, 4, 4, 5]) -> Chariot {
        Chariot(faction: .red, driver: Driver(modifier: 1, hits: 7), car: Car(type: .normal), team: Team(speeds: speeds, endurance: 20))
    }

    @Test(arguments: [(1, 12, 22), (1, 6, 17), (1, 5, 14), (2, nil, 13), (3, 6, 5), (4, 11, 3), (5, 20, 0)] as [(Int, Int?, Int)])
    func experiencePointChart(place: Int, margin: Int?, points: Int) {
        #expect(Experience.points(place: place, margin: margin) == points)
    }

    @Test(arguments: [(3, 1), (4, 0), (5, -1)])
    func carriedHitsSetTheStartingModifier(taken: Int, modifier: Int) {
        var c = chariot()
        c.driver.hitsTaken = taken
        c.driver.currentModifier = -3
        let next = c.carriedOver
        #expect(next.driver.modifier == modifier && next.driver.currentModifier == modifier)
    }

    @Test func aCarriedThresholdIsNotChargedAgain() throws {
        var c = chariot()
        c.driver.hitsTaken = 4
        let oval = Tracks.oval, team = oval.squares(lane: 2, segment: "back")[3].id
        var race = Race(track: oval, chariots: [RaceChariot(faction: .red, owner: "p", stats: c.carriedOver, team: team, car: oval.square(team).previous!)], turn: 1)
        let standing = race.wound(0)
        #expect(standing)
        #expect(race.chariots[0].stats.driver.modifier == -1)
    }

    @Test func onePointRecoversPerRaceAndDeadHorsesStayDead() {
        var c = chariot()
        c.driver.hitsTaken = 2
        c.driver.armWound = true
        c.team.horses[0].damage = 1
        c.team.horses[1].damage = 4
        #expect(c.racesToRecover == 2)
        let once = c.recovered
        #expect(once.driver.hitsTaken == 1 && once.driver.armWound && once.team.horses[0].damage == 0 && once.team.horses[1].damage == 4)
        let twice = once.recovered
        #expect(twice.driver.hitsTaken == 0 && !twice.driver.armWound && twice.racesToRecover == 0)
    }

    @Test func horseTrainingStopsAtEightUntilAllAreSixAndAtTen() throws {
        var c = chariot([8, 5, 6, 6])
        #expect(throws: Experience.Failure.othersBelowSix) { try c.trainHorse(0) }
        try c.trainHorse(1)
        try c.trainHorse(0)
        try c.trainHorse(0)
        #expect(throws: Experience.Failure.horseAtTen) { try c.trainHorse(0) }
        #expect(c.team.horses.map(\.speed) == [10, 6, 6, 6])
    }

    @Test func newHorseSpeedChart() {
        #expect(Purchase.horseSpeed(roll: 2, spend: 500) == 3)
        #expect(Purchase.horseSpeed(roll: 7, spend: 4_000) == 5)
        #expect(Purchase.horseSpeed(roll: 12, spend: 2_500) == 8)
        #expect(Purchase.horseSpeed(roll: 10, spend: 3_500) == 7)
        #expect(Purchase.horseSpeed(roll: 7, spend: 750) == nil)
    }

    @Test func aChariotSellsForHalfWhatItsPartsCost() throws {
        #expect([4, 5, 6, 7, 8, 9].map(Purchase.cheapest) == [500, 1_000, 1_500, 2_000, 2_500, 4_000])
        var c = chariot()
        c.driver.modifier = 1
        c.team.horses = [5, 6, 4, 8].map(Horse.init)
        // 500 for the car, 2,500 for a +1 driver, 1,000 + 1,500 + 500 + 2,500 for the horses.
        #expect(c.saleValue(driverKilled: false, carLost: false) == 4_200)
        #expect(c.saleValue(driverKilled: true, carLost: true) == 2_700)
        c.team.horses[3].damage = 8
        #expect(c.saleValue(driverKilled: true, carLost: true) == 1_500)
        var dice = SeededDice(seed: 3)
        try c.replaceHorse(3, spend: 4_000, dice: &dice)
        try c.replaceDriver(modifier: 0, dice: &dice)
        #expect(c.team.horses[3].bought == 4_000 && c.driver.bought == 1_500)
        #expect(c.saleValue(driverKilled: false, carLost: false) == (500 + 1_500 + 3_000 + 4_000) / 2)
        try c.replaceTeam(spends: [500, 500, 500, 4_000], dice: &dice)
        #expect(c.saleValue(driverKilled: false, carLost: false) == (500 + 1_500 + 5_500) / 2 / 100 * 100)
    }

    @Test func aReplacementHorseCostsEnduranceAndNeedsADeadOne() throws {
        var c = chariot()
        var dice = SeededDice(seed: 3)
        #expect(throws: Purchase.Failure.notNeeded) { try c.replaceHorse(2, spend: 1_000, dice: &dice) }
        c.team.horses[2].damage = 4
        try c.replaceHorse(2, spend: 1_000, dice: &dice)
        #expect(!c.team.hasDeadHorse && c.team.startingEndurance < 20 && c.team.endurance == c.team.startingEndurance)
    }

    @Test func aNewHorseLetsTheTeamBeArrangedUntilTheNextRace() throws {
        var c = chariot([5, 4, 3, 6])
        var dice = SeededDice(seed: 3)
        #expect(throws: Purchase.Failure.notNeeded) { try c.arrangeHorses([3, 0, 1, 2]) }
        c.team.horses[0].damage = 2
        c.team.horses[2].damage = 3
        try c.replaceHorse(2, spend: 1_000, dice: &dice)
        let new = c.team.horses[2], hurt = c.team.horses[0]
        for bad in [[0, 1, 2], [0, 0, 1, 2], [1, 2, 3, 4]] {
            #expect(throws: Purchase.Failure.badOrder) { try c.arrangeHorses(bad) }
        }
        try c.arrangeHorses([3, 2, 0, 1])
        #expect(c.team.horses[1] == new && c.team.horses[2] == hurt && c.team.horses.map(\.speed) == [6, new.speed, 5, 4])
        var raced = c.carriedOver
        #expect(raced.team.horses == c.team.horses)
        #expect(throws: Purchase.Failure.notNeeded) { try raced.arrangeHorses([0, 1, 2, 3]) }
    }

    @Test func aHorseCutFreeIsReplacedLikeADeadOne() throws {
        var c = chariot()
        var dice = SeededDice(seed: 3)
        c.team.horses[0].damage = 5
        c.team.horses.removeLast()
        c.team.horsesLost = 2
        #expect(c.team.needsHorse)
        try c.replaceHorse(0, spend: 1_000, dice: &dice)
        #expect(c.team.needsHorse && c.team.horsesLost == 1)
        #expect(throws: Purchase.Failure.notNeeded) { try c.replaceHorse(4, spend: 1_000, dice: &dice) }
        try c.replaceHorse(3, spend: 1_000, dice: &dice)
        #expect(c.team.horses.count == 4 && !c.team.needsHorse && c.team.horsesLost == 0)
    }
}
