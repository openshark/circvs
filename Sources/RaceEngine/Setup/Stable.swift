/// A stable's chariot between races (docs/rulings.md "Stables").
extension Chariot {
    /// What the next race starts from: driver and horse injuries carry over (22.2);
    /// spent endurance, fatigue, weather, dazes and a lost whip do not.
    /// The stable keeps the driver's own modifier; the 13 hit thresholds already passed apply from the start.
    public var carriedOver: Chariot {
        var c = self
        c.driver.modifier -= Driver.woundPenalty(hits: c.driver.hits, taken: c.driver.hitsTaken)
        c.driver.currentModifier = c.driver.modifier
        c.team.endurance = c.team.startingEndurance
        c.team.fatigue = 0
        c.team.weather = nil
        c.team.horsesLost = 0
        c.team.cutLoose = nil
        c.team.cutSpeed = nil
        c.team.newHorses = nil
        c.driver.daze = nil
        c.driver.hasWhip = true
        return c
    }
}

extension Driver {
    /// 13: one off at half the original hits lost, one more at a third or fewer left.
    public static func woundPenalty(hits: Int, taken: Int) -> Int {
        (2 * taken >= hits ? 1 : 0) + (3 * (hits - taken) <= hits ? 1 : 0)
    }
}

/// 22.2: one point restored per race to the driver and to each living horse.
extension Chariot {
    public var recovered: Chariot {
        var c = self
        c.driver.hitsTaken = max(c.driver.hitsTaken - 1, 0)
        // Not in the book: 13.1 wounds heal with the last hit.
        if c.driver.hitsTaken == 0 { c.driver.armWound = false; c.driver.blindLeft = nil }
        for i in c.team.horses.indices where !c.team.horses[i].isDead {
            c.team.horses[i].damage = max(c.team.horses[i].damage - 1, 0)
        }
        return c
    }

    /// Races until fully recovered (22.2); dead horses don't count.
    public var racesToRecover: Int {
        team.horses.filter { !$0.isDead }.map(\.damage).reduce(driver.hitsTaken, max)
    }
}

/// 23: experience points, kept for driver and team separately.
public enum Experience {
    /// 23.1 Experience Point Chart: place points, then the 6+ and 11+ square gap bonuses.
    static let chart: [Int: (Int, Int, Int)] = [1: (14, 3, 5), 2: (8, 2, 3), 3: (4, 1, 2), 4: (1, 1, 1)]
    public static let driverCost = 25
    public static let teamCost = 10

    /// `margin` is the gap to the next chariot behind; nil means none is left behind (23.1: the bonus applies).
    public static func points(place: Int?, margin: Int?) -> Int {
        guard let place, let (base, six, eleven) = chart[place] else { return 0 }
        let gap = margin ?? .max
        return base + (gap >= 6 ? six : 0) + (gap >= 11 ? eleven : 0)
    }

    public enum Failure: Error, Equatable {
        case notEnoughPoints, noSuchHorse, horseDead, horseAtTen, othersBelowSix
    }
}

extension Chariot {
    /// 23.4: +1 driver modifier; hits never increase.
    public mutating func trainDriver() {
        driver.modifier += 1
        driver.currentModifier += 1
    }

    /// 23.5: +1 speed (and damage boxes) to one horse; none above 8 until all are 6 or more, none above 10.
    public mutating func trainHorse(_ i: Int) throws(Experience.Failure) {
        guard team.horses.indices.contains(i) else { throw .noSuchHorse }
        guard !team.horses[i].isDead else { throw .horseDead }
        let speed = team.horses[i].speed + 1
        guard speed <= 10 else { throw .horseAtTen }
        guard speed <= 8 || team.horses.allSatisfy({ $0.speed >= 6 }) else { throw .othersBelowSix }
        team.horses[i].speed = speed
    }

    /// 23.6: endurance up by two dice.
    public mutating func trainEndurance(dice: inout some Dice) {
        let roll = dice.d6() + dice.d6()
        team.startingEndurance += roll
        team.endurance += roll
    }
}

/// 21: replacements bought for a stable chariot.
public enum Purchase {
    public static let car = 500
    /// 21.5: by Driver Modifier.
    public static let drivers = [0: 1_500, 1: 2_500, 2: 4_000]
    public static let horseSpends = Array(stride(from: 500, through: 4_000, by: 500))

    /// 21.4.1 New Horse Speed Chart, by two-dice roll then spend. The book's column headed 4,500 sits
    /// between 3,000 and 4,000: read as 3,500.
    static let horseChart: [Int: [Int]] = [
        2: [3, 4, 5, 6, 7, 8, 8, 8], 3: [2, 3, 4, 5, 6, 7, 7, 8], 4: [2, 2, 3, 4, 5, 6, 7, 7],
        5: [2, 2, 2, 3, 4, 5, 6, 7], 6: [2, 2, 2, 2, 3, 4, 5, 6], 7: [2, 2, 2, 2, 2, 3, 4, 5],
        8: [2, 2, 2, 2, 3, 4, 5, 6], 9: [2, 3, 3, 4, 4, 5, 6, 7], 10: [2, 3, 4, 5, 6, 6, 7, 8],
        11: [3, 4, 5, 6, 7, 7, 7, 8], 12: [4, 5, 6, 7, 8, 8, 8, 8],
    ]

    /// Ruling: a sale fetches half what was paid; parts the stable started with are priced as the book sells them.
    public static let saleShare = 2

    /// The least that could buy a horse this fast (21.4.1); faster than the chart goes, the most.
    public static func cheapest(speed: Int) -> Int {
        horseSpends.indices.first { column in horseChart.values.contains { $0[column] >= speed } }.map { horseSpends[$0] } ?? horseSpends.last!
    }

    public static func horseSpeed(roll: Int, spend: Int) -> Int? {
        guard let column = horseSpends.firstIndex(of: spend) else { return nil }
        return horseChart[roll]?[column]
    }

    public enum Failure: Error, Equatable {
        case notNeeded, badSpend, badModifier, badOrder
    }
}

extension Chariot {
    /// 21.6: only for a lost car, same class.
    public mutating func replaceCar() {
        car = Car(type: car.type)
    }

    /// 21.5: the team loses a die of endurance breaking in the new driver.
    public mutating func replaceDriver(modifier: Int, dice: inout some Dice) throws(Purchase.Failure) {
        guard Purchase.drivers[modifier] != nil else { throw .badModifier }
        let hits = SetupTables.driverHits(roll: dice.d6(), modifier: modifier)
        driver = Driver(modifier: modifier, hits: hits)
        driver.bought = Purchase.drivers[modifier]
        loseEndurance(dice.d6())
    }

    /// 21.4.1–21.4.3: a dead horse, or at `i == horses.count` one cut free; the team loses a die of endurance.
    public mutating func replaceHorse(_ i: Int, spend: Int, dice: inout some Dice) throws(Purchase.Failure) {
        let cutFree = i == team.horses.count && team.horses.count < 4
        guard cutFree || (team.horses.indices.contains(i) && team.horses[i].isDead) else { throw .notNeeded }
        let roll = dice.d6() + dice.d6()
        guard let speed = Purchase.horseSpeed(roll: roll, spend: spend) else { throw .badSpend }
        var horse = Horse(speed: speed)
        horse.bought = spend
        if cutFree {
            team.horses.append(horse)
        } else {
            team.horses[i] = horse
        }
        team.horsesLost = 4 - team.horses.count + team.horses.filter(\.isDead).count
        team.newHorses = true
        loseEndurance(dice.d6())
    }

    /// 21.4.2: places the horses, `order` naming each place's horse by its place now. Only with a new horse in the
    /// team: without one, a team's order is fixed.
    public mutating func arrangeHorses(_ order: [Int]) throws(Purchase.Failure) {
        guard team.newHorses == true else { throw .notNeeded }
        guard order.sorted() == Array(team.horses.indices) else { throw .badOrder }
        team.horses = order.map { team.horses[$0] }
    }

    /// 21.4: a whole team of four, each horse bought and rolled on its own (21.4.1). Ruling: the new team's
    /// endurance is one die on the Team Endurance Chart's middle row (3.6.4), as for a team of one endurance point.
    public mutating func replaceTeam(spends: [Int], dice: inout some Dice) throws(Purchase.Failure) {
        guard spends.count == 4 else { throw .badSpend }
        var speeds: [Int] = []
        for spend in spends {
            guard let speed = Purchase.horseSpeed(roll: dice.d6() + dice.d6(), spend: spend) else { throw .badSpend }
            speeds.append(speed)
        }
        team = Team(speeds: speeds, endurance: SetupTables.endurance[1][dice.d6() - 1])
        for i in team.horses.indices { team.horses[i].bought = spends[i] }
        team.newHorses = true
    }

    /// What selling the chariot fetches: dead horses, a killed driver and a wrecked car fetch nothing.
    public func saleValue(driverKilled: Bool, carLost: Bool) -> Int {
        let car = carLost ? 0 : Purchase.car
        let driver = driverKilled ? 0 : self.driver.bought ?? Purchase.drivers[min(max(self.driver.modifier, 0), 2)]!
        let horses = team.horses.filter { !$0.isDead }.reduce(0) { $0 + ($1.bought ?? Purchase.cheapest(speed: $1.speed)) }
        return (car + driver + horses) / Purchase.saleShare / 100 * 100
    }

    /// Not in the book: endurance never drops below 1.
    private mutating func loseEndurance(_ n: Int) {
        team.startingEndurance = max(team.startingEndurance - n, 1)
        team.endurance = team.startingEndurance
    }
}
