public enum CornerStrainResult: String, Codable, Sendable, CaseIterable {
    case none
    case sideslip
    case doubleSideslip
    case jostle
    case leftHorse
    case rightHorse
    case flip
}

/// 7.3.2.
public enum CornerStrainChart {
    /// Columns 1...9+ are 3 dice minus CDM. Each row is the same run of results, starting
    /// one column further left for each extra strain point; 5 points first bites in column 9.
    public static func result(points: Int, column: Int) -> CornerStrainResult {
        let col = min(max(column, 1), 9)
        let step = col - (14 - points)
        guard step >= 0 else { return .none }
        let run: [CornerStrainResult] = [.sideslip, .doubleSideslip, .jostle, .leftHorse, .rightHorse]
        return step < run.count ? run[step] : .flip
    }

    public static func column(roll: Int, modifier: Int) -> Int {
        min(max(roll - modifier, 1), 9)
    }

    /// Chance of each result for a chariot with this many points and CDM.
    public static func odds(points: Int, modifier: Int) -> [CornerStrainResult: Double] {
        var counts: [CornerStrainResult: Int] = [:]
        for a in 1...6 { for b in 1...6 { for c in 1...6 {
            counts[result(points: points, column: column(roll: a + b + c, modifier: modifier)), default: 0] += 1
        } } }
        return counts.mapValues { Double($0) / 216 }
    }
}

/// 9.5: two dice, plus 3 for a heavy attacker or minus 3 for a light one.
public enum HorseInjuryTable {
    public static func points(roll: Int) -> Int {
        switch roll {
        case ..<6: 0
        case 6...8: 1
        case 9...10: 2
        case 11: 3
        case 12: 4
        case 13: 5
        case 14: 6
        default: 8
        }
    }
}
