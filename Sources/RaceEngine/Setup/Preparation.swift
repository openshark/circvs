import Foundation

/// 3.6: Preparation Point spending, one level per category, costs 0–2 each
/// (Performance Chart, docs/rulings.md).
public struct Preparation: Codable, Sendable, Hashable {
    public static let totalPoints = 4

    public var driver: Int
    public var car: CarType
    public var teamSpeed: Int
    public var endurance: Int
    public var name: String?
    public var detail: Spec?

    public static let maxNameLength = 24

    public init(detail: Spec, name: String? = nil) {
        self.init(driver: detail.driver, car: .normal, teamSpeed: 0, endurance: 0, name: name)
        self.detail = detail
    }

    public init(driver: Int, car: CarType, teamSpeed: Int, endurance: Int, name: String? = nil) {
        self.driver = driver
        self.car = car
        self.teamSpeed = teamSpeed
        self.endurance = endurance
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength)
        self.name = trimmed.flatMap { $0.isEmpty || !String($0).fits(Self.maxNameLength) ? nil : String($0) }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decodeIfPresent(String.self, forKey: .name)
        if let detail = try c.decodeIfPresent(Spec.self, forKey: .detail) {
            self.init(detail: detail, name: name)
            return
        }
        try self.init(driver: c.decode(Int.self, forKey: .driver), car: c.decode(CarType.self, forKey: .car),
                      teamSpeed: c.decode(Int.self, forKey: .teamSpeed), endurance: c.decode(Int.self, forKey: .endurance),
                      name: c.decodeIfPresent(String.self, forKey: .name))
    }

    public var carCost: Int {
        switch car {
        case .light: 0
        case .normal: 1
        case .heavy: 2
        }
    }

    public var pointsSpent: Int { driver + carCost + teamSpeed + endurance }

    public var isValid: Bool {
        if let detail { return detail.isValid }
        return [driver, teamSpeed, endurance].allSatisfy((0...2).contains) && pointsSpent == Self.totalPoints
    }

    /// 3.6.1–3.6.4, rolled in that order: driver hits, team speed, endurance.
    public func roll(for faction: Faction, dice: inout some Dice) -> Chariot {
        if let detail { return detail.chariot(for: faction, name: name) }
        let hits = SetupTables.driverHits(roll: dice.d6(), modifier: driver)
        let speeds = SetupTables.teamSpeed[teamSpeed][dice.d6() - 1]
        let stamina = SetupTables.endurance[endurance][dice.d6() - 1]
        return Chariot(
            faction: faction,
            driver: Driver(modifier: driver, hits: hits),
            car: Car(type: car),
            team: Team(speeds: speeds, endurance: stamina),
            name: name
        )
    }
}

extension String {
    /// Up to `limit` characters. One character can hold any number of combining marks, so bytes are capped too.
    public func fits(_ limit: Int) -> Bool { utf8.count <= limit * 16 && count <= limit }
}

extension Preparation {
    public static let allValid: [Preparation] = CarType.allCases.flatMap { car in
        (0...2).flatMap { driver in
            (0...2).flatMap { speed in
                (0...2).map { Preparation(driver: driver, car: car, teamSpeed: speed, endurance: $0) }
            }
        }
    }.filter(\.isValid)
}
