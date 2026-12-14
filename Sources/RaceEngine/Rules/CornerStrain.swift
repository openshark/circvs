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
    /// Rows are 3 dice minus CDM, 4 or less to 18 or more; columns are strain points, 1 to 9+
    /// (read off the printed board, ttt 2026-12-14).
    public static let rows = 4...18

    public static func result(row: Int, points: Int) -> CornerStrainResult {
        guard points > 0 else { return .none }
        let step = min(points, 9) - 14 + min(max(row, rows.lowerBound), rows.upperBound)
        guard step >= 0 else { return .none }
        let run: [CornerStrainResult] = [.sideslip, .doubleSideslip, .jostle, .leftHorse, .rightHorse]
        return step < run.count ? run[step] : .flip
    }

    public static func row(roll: Int, modifier: Int) -> Int {
        min(max(roll - modifier, rows.lowerBound), rows.upperBound)
    }

    /// Chance of each result for a chariot with this many points and CDM.
    public static func odds(points: Int, modifier: Int) -> [CornerStrainResult: Double] {
        var counts: [CornerStrainResult: Int] = [:]
        for a in 1...6 { for b in 1...6 { for c in 1...6 {
            counts[result(row: row(roll: a + b + c, modifier: modifier), points: points), default: 0] += 1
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
