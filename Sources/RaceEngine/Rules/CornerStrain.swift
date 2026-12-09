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
    public static let bands: [Band<Int>] = [
        Band(low: nil, high: 5, result: 0),
        Band(low: 6, high: 8, result: 1),
        Band(low: 9, high: 10, result: 2),
        Band(low: 11, high: 11, result: 3),
        Band(low: 12, high: 12, result: 4),
        Band(low: 13, high: 13, result: 5),
        Band(low: 14, high: 14, result: 6),
        Band(low: 15, high: nil, result: 8),
    ]

    public static func points(roll: Int) -> Int {
        bands.first { $0.contains(roll) }!.result
    }
}
