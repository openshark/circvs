/// Chariot generation charts, values as printed in the rulebook.
public enum SetupTables {
    /// 3.6.1: index is d6 + driver modifier, 1...8.
    public static let driverHits = [5, 6, 6, 7, 7, 8, 9, 10]

    /// 3.6.3: [category][die - 1] → horse speeds, horse one first.
    public static let teamSpeed: [[[Int]]] = [
        [[5, 4, 3, 4], [4, 4, 4, 4], [5, 3, 2, 5], [5, 4, 2, 4], [5, 3, 2, 4], [4, 3, 3, 4]],
        [[6, 4, 4, 5], [6, 4, 3, 5], [5, 4, 4, 5], [6, 3, 3, 5], [5, 4, 3, 5], [5, 3, 3, 5]],
        [[7, 4, 4, 7], [7, 5, 3, 6], [7, 5, 4, 5], [7, 4, 3, 6], [6, 4, 4, 6], [7, 4, 3, 5]],
    ]

    /// 3.6.4: [category][die - 1].
    public static let endurance: [[Int]] = [
        [36, 33, 30, 27, 24, 21],
        [55, 52, 49, 46, 43, 40],
        [74, 71, 68, 65, 62, 59],
    ]

    /// 3.6.1: a driver never has more than 10 hit boxes.
    public static func driverHits(roll: Int, modifier: Int) -> Int {
        driverHits[min(max(roll + modifier, 1), driverHits.count) - 1]
    }
}
