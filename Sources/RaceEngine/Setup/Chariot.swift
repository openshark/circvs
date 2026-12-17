public enum Faction: String, Codable, Sendable, CaseIterable, Comparable {
    case yellow, red, blue, green, purple, black, brown, white

    public static func < (a: Faction, b: Faction) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

public enum CarType: String, Codable, Sendable, CaseIterable {
    case light, normal, heavy

    /// Added to the opposing chariot's damage rolls (9.5, 9.5.5).
    public var opponentDamageModifier: Int {
        switch self {
        case .light: -3
        case .normal: 0
        case .heavy: 3
        }
    }
}

public struct Driver: Codable, Sendable, Hashable {
    public var modifier: Int
    public var currentModifier: Int
    public var hits: Int
    public var hitsTaken = 0
    public var hasWhip = true
    /// 13.1 arm wound: voluntary strain rolls are halved, rounding up.
    public var armWound = false
    /// 13.1 eye wound: no evading attacks from this side of the car (true is the left).
    public var blindLeft: Bool?
    /// 27.1.2b: lashes on the driver two columns right.
    public var longWhip: Bool?
    /// 27.2: nil is the small knife alone.
    public var arms: Arms?
    public var daze: Daze?
    /// Sesterces paid for this driver (21.5); nil for one the stable started with.
    public var bought: Int?

    public var hasKnife: Bool { arms.map { $0.knife || $0.smallKnife } ?? true }

    public var hitsLeft: Int { hits - hitsTaken }

    public init(modifier: Int, hits: Int) {
        self.modifier = modifier
        currentModifier = modifier
        self.hits = hits
    }

    private enum CodingKeys: String, CodingKey { case modifier, currentModifier, hits, hitsTaken, hasWhip, armWound, blindLeft, longWhip, arms, daze, bought }

    // Races saved before the Advanced Game keep loading.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        modifier = try c.decode(Int.self, forKey: .modifier)
        currentModifier = try c.decode(Int.self, forKey: .currentModifier)
        hits = try c.decode(Int.self, forKey: .hits)
        hitsTaken = try c.decode(Int.self, forKey: .hitsTaken)
        hasWhip = try c.decode(Bool.self, forKey: .hasWhip)
        armWound = try c.decodeIfPresent(Bool.self, forKey: .armWound) ?? false
        blindLeft = try c.decodeIfPresent(Bool.self, forKey: .blindLeft)
        longWhip = try c.decodeIfPresent(Bool.self, forKey: .longWhip)
        arms = try c.decodeIfPresent(Arms.self, forKey: .arms)
        daze = try c.decodeIfPresent(Daze.self, forKey: .daze)
        bought = try c.decodeIfPresent(Int.self, forKey: .bought)
    }
}

public struct Car: Codable, Sendable, Hashable {
    /// 3.6.2: every wheel has ten damage boxes.
    public static let wheelBoxes = 10

    public var type: CarType
    public var leftWheelDamage = 0
    public var rightWheelDamage = 0
    /// 27.1: bought per wheel; nil is the standard ten.
    public var leftBoxes: Int?
    public var rightBoxes: Int?
    public var leftBlades: Blades?
    public var rightBlades: Blades?

    public init(type: CarType) {
        self.type = type
    }

    public func boxes(left: Bool) -> Int { (left ? leftBoxes : rightBoxes) ?? Self.wheelBoxes }
    public func damage(left: Bool) -> Int { left ? leftWheelDamage : rightWheelDamage }
    /// 27.1.2c: added to ram damage rolls made with that wheel.
    public func bladeBonus(left: Bool) -> Int {
        switch left ? leftBlades : rightBlades { case .regular: 2; case .long: 4; case nil: 0 }
    }
    /// 27.1.2c: blades on one wheel only, or different on each, unbalance the car.
    public var lopsided: Bool { leftBlades != rightBlades }
}

public enum Blades: String, Codable, Sendable, CaseIterable {
    case regular, long
}

public struct Horse: Codable, Sendable, Hashable {
    /// Also the horse's number of damage boxes (3.5).
    public var speed: Int
    public var damage = 0
    /// 24.4.3: drug injury, part of `damage`, gone after the race.
    public var drugged: Int?
    /// Sesterces spent on this horse (21.4.1); nil for one the stable started with.
    public var bought: Int?

    public init(speed: Int) {
        self.speed = speed
    }

    public var currentSpeed: Int { max(speed - damage, 0) }
    public var isDead: Bool { damage >= speed }
}

public struct Team: Codable, Sendable, Hashable {
    /// Horse one is on the left, the inside (3.6.3).
    public var horses: [Horse]
    public var startingEndurance: Int
    public var endurance: Int
    /// 8.4.3: speed lost each turn after endurance runs out; not a horse injury.
    public var fatigue = 0
    /// 9.5.2: deaths so far, cut free or not; sets the endurance lost on the next.
    public var horsesLost = 0
    /// Starting places of the horses cut free this race, in the order cut.
    public var cutLoose: [Int]?
    /// Starting speed of those horses.
    public var cutSpeed: Int?
    /// 27.8, 27.9: speed lost to rain or mud.
    public var weather: Int?
    /// 24.3.2.2: speed a bribed driver gives up.
    public var bribed: Int?
    /// 21.4.2: horses bought since the last race, so the owner may still arrange the team.
    public var newHorses: Bool?

    public init(speeds: [Int], endurance: Int) {
        horses = speeds.map(Horse.init)
        startingEndurance = endurance
        self.endurance = endurance
    }

    public var speed: Int { max(horses.reduce(0) { $0 + $1.currentSpeed } - fatigue - (weather ?? 0) - (bribed ?? 0), 0) }
    public var hasDeadHorse: Bool { horses.contains(where: \.isDead) }
    /// Starting places of the horses still in the team.
    public var places: [Int] {
        let cut = cutLoose ?? []
        return (0..<(horses.count + cut.count)).filter { !cut.contains($0) }
    }
    /// 21.4, 21.7: a stable team is four horses; one dead or cut free waits for a replacement.
    public var needsHorse: Bool { hasDeadHorse || horses.count < 4 }
}

public struct Chariot: Codable, Sendable, Hashable {
    public var faction: Faction
    public var driver: Driver
    public var car: Car
    public var team: Team
    public var name: String? = nil

    /// 4.0: Turn Speed may be up to team speed plus current driver modifier.
    public var maximumTurnSpeed: Int { max(team.speed + driver.currentModifier, 0) }
}

public struct Arms: Codable, Sendable, Hashable {
    public var dust = false
    public var knife = false
    public var spear = false
    /// 27.2.2: everyone carries one for cutting free; without any knife, no cutting free.
    public var smallKnife = true
    public var spearTurn: Int?

    public init(dust: Bool = false, knife: Bool = false, spear: Bool = false) {
        self.dust = dust
        self.knife = knife
        self.spear = spear
    }
}

/// 27.2.1 dust results that last.
public struct Daze: Codable, Sendable, Hashable {
    /// Straight ahead through this turn, swerving outside only to avoid chariots.
    public var straightThrough: Int?
    /// Turn Speed held at this until a 5 or 6.
    public var blindSpeed: Int?
    public var blindTurn: Int?
}
