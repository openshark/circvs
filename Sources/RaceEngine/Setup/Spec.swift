/// 27.1: 32 points bought straight off the Specification Chart; nothing is rolled.
public struct Spec: Codable, Sendable, Hashable {
    public enum Whip: String, Codable, Sendable { case none, regular, long }

    public static let totalPoints = 32
    public static let horseSpeeds = 1...8
    public static let driverModifiers = 0...3
    public static let driverHits = stride(from: 2, through: 12, by: 2)
    public static let wheelBoxes = stride(from: 2, through: 10, by: 2)
    public static let endurances = stride(from: 20, through: 80, by: 5)

    public var horses: [Int]
    public var driver: Int
    public var hits: Int
    public var whip: Whip
    public var leftWheel: Int
    public var rightWheel: Int
    public var endurance: Int
    public var leftBlades: Blades?
    public var rightBlades: Blades?
    /// 27.2: 1, 2 and 4 points.
    public var dust: Bool?
    public var knife: Bool?
    public var spear: Bool?

    var armed: Bool { dust == true || knife == true || spear == true }

    public init(horses: [Int], driver: Int, hits: Int, whip: Whip, leftWheel: Int, rightWheel: Int, endurance: Int,
                leftBlades: Blades? = nil, rightBlades: Blades? = nil) {
        self.horses = horses
        self.driver = driver
        self.hits = hits
        self.whip = whip
        self.leftWheel = leftWheel
        self.rightWheel = rightWheel
        self.endurance = endurance
        self.leftBlades = leftBlades
        self.rightBlades = rightBlades
    }

    /// The same build with 27.2 weapons bought.
    public static func armed(_ spec: Spec, dust: Bool = false, knife: Bool = false, spear: Bool = false) -> Spec {
        var s = spec
        s.dust = dust ? true : nil
        s.knife = knife ? true : nil
        s.spear = spear ? true : nil
        return s
    }

    var bladeCost: Int {
        if let l = leftBlades, l == rightBlades { return l == .regular ? 7 : 11 }
        return [leftBlades, rightBlades].map { switch $0 { case .regular: 4; case .long: 6; case nil: 0 } }.reduce(0, +)
    }

    public var pointsSpent: Int {
        horses.map { $0 - 1 }.reduce(0, +) + 5 * driver + (hits / 2 - 1)
            + (whip == .regular ? 2 : whip == .long ? 4 : 0)
            + (leftWheel / 2 - 1) + (rightWheel / 2 - 1) + (endurance - 20) / 5 + bladeCost
            + (dust == true ? 1 : 0) + (knife == true ? 2 : 0) + (spear == true ? 4 : 0)
    }

    public var isValid: Bool {
        guard horses.count == 4, horses.allSatisfy(Self.horseSpeeds.contains),
              Self.driverModifiers.contains(driver), Self.driverHits.contains(hits),
              Self.wheelBoxes.contains(leftWheel), Self.wheelBoxes.contains(rightWheel),
              Self.endurances.contains(endurance) else { return false }
        // 27.1.2a: horse one fastest, then four, two, three.
        let ordered = horses[3] <= horses[0] && horses[1] <= horses[3] && horses[2] <= horses[1]
        return ordered && pointsSpent <= Self.totalPoints
    }

    public func chariot(for faction: Faction, name: String?) -> Chariot {
        var driver = Driver(modifier: self.driver, hits: hits)
        driver.hasWhip = whip != .none
        driver.longWhip = whip == .long ? true : nil
        if armed { driver.arms = Arms(dust: dust == true, knife: knife == true, spear: spear == true) }
        var car = Car(type: .normal)
        car.leftBoxes = leftWheel
        car.rightBoxes = rightWheel
        car.leftBlades = leftBlades
        car.rightBlades = rightBlades
        return Chariot(faction: faction, driver: driver, car: car, team: Team(speeds: horses, endurance: endurance), name: name)
    }
}
