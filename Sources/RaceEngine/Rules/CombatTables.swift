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

    private static let table: [[LashResult]] = rows.map { row in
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

public enum CarDamage: String, Codable, Sendable {
    case attacker, both, none, defender
}

/// 9.5.4: three dice plus attacker CDM minus defender CDM.
public enum CarDamageTable {
    public static func result(total: Int) -> CarDamage {
        switch total {
        case ...6: .attacker
        case 7...9: .both
        case 10...12: .none
        default: .defender
        }
    }
}

/// 9.5.5: two dice, plus 3 if the opposing car is heavy, minus 3 if light.
public enum WheelDamageChart {
    public static func points(roll: Int) -> Int {
        switch roll {
        case ...4: 1
        case 5...7: 2
        case 8...9: 3
        case 10...11: 4
        case 12: 5
        case 13: 6
        case 14: 7
        default: 8
        }
    }
}
