public enum LashResult: String, Codable, Sendable, CaseIterable {
    case none, brake, swerve, movementLoss, wound, whipGrabbed
}

/// 9.4.2: two dice against the lash factor, attacker total minus defender total.
public enum LashFactorChart {
    public static let factors = -4...5

    private static let rows: [String] = [
        "M M B G W M S — M G",
        "G M G B B W B S G S",
        "B — W M B B W G M B",
        "G B M W M M G B S S",
        "— G B B W G M M B W",
        "G — G G G S S S S S",
        "— G — — S W W W W W",
        "M M M S — — — B W B",
        "M W S — — B B W — M",
        "W S — M B — B — B —",
        "S M — W M B — M B B",
    ]

    /// Rows are rolls 2 to 12, columns are factors -4 to +5.
    public static let table: [[LashResult]] = rows.map { row in
        row.split(separator: " ").map { code in
            switch code {
            case "B": .brake
            case "S": .swerve
            case "M": .movementLoss
            case "W": .wound
            case "G": .whipGrabbed
            default: .none
            }
        }
    }

    public static func factor(attacker: Int, defender: Int) -> Int {
        min(max(attacker - defender, factors.lowerBound), factors.upperBound)
    }

    public static func result(roll: Int, factor: Int) -> LashResult {
        table[roll - 2][Self.factor(attacker: factor, defender: 0) - factors.lowerBound]
    }
}

/// 13.1: a driver wound in the Advanced Game also rolls two dice here.
public enum CriticalHit: String, Codable, Sendable, CaseIterable {
    case pulledOut, severeWound, armWound, eyeWound, surprise, deepWound, none, entangled
}

public enum CriticalHitTable {
    public static func result(roll: Int) -> CriticalHit {
        switch roll {
        case ...2: .pulledOut
        case 3: .severeWound
        case 4: .armWound
        case 5: .eyeWound
        case 6: .surprise
        case 7: .deepWound
        case 8...11: .none
        default: .entangled
        }
    }
}

/// 27.4: two dice after a ram on the team.
public enum CriticalHorseHitsTable {
    /// More injury points; nil kills the horse.
    public static func extra(roll: Int) -> Int? { roll == 12 ? nil : max(roll - 8, 0) }
}

public enum CarDamage: String, Codable, Sendable {
    case attacker, both, none, defender
}

/// One row of a range table: every total from `low` to `high` gives `result`; nil is open-ended.
public struct Band<Result: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var low: Int?
    public var high: Int?
    public var result: Result

    func contains(_ total: Int) -> Bool {
        (low.map { total >= $0 } ?? true) && (high.map { total <= $0 } ?? true)
    }
}

/// 9.5.4: three dice plus attacker CDM minus defender CDM.
public enum CarDamageTable {
    public static let bands: [Band<CarDamage>] = [
        Band(low: nil, high: 6, result: .attacker),
        Band(low: 7, high: 9, result: .both),
        Band(low: 10, high: 12, result: .none),
        Band(low: 13, high: nil, result: .defender),
    ]

    public static func result(total: Int) -> CarDamage {
        bands.first { $0.contains(total) }!.result
    }
}

/// 9.5.5: two dice, plus 3 if the opposing car is heavy, minus 3 if light.
public enum WheelDamageChart {
    public static let bands: [Band<Int>] = [
        Band(low: nil, high: 4, result: 1),
        Band(low: 5, high: 7, result: 2),
        Band(low: 8, high: 9, result: 3),
        Band(low: 10, high: 11, result: 4),
        Band(low: 12, high: 12, result: 5),
        Band(low: 13, high: 13, result: 6),
        Band(low: 14, high: 14, result: 7),
        Band(low: 15, high: nil, result: 8),
    ]

    public static func points(roll: Int) -> Int {
        bands.first { $0.contains(roll) }!.result
    }
}
