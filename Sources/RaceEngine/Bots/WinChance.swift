import Foundation

/// Issue 131: how likely each chariot is to win, from what any player can see.
/// Fitted rather than simulated: playing the race ahead often enough takes minutes of processor time per bet.
public enum WinChance {
    /// By stage, then in the order of `features`; from `SimRun odds` and qa/odds.py.
    /// Wheels are seldom hurt by turn two except by sabotage, so the first two stages borrow the third's weight for them.
    public static let weights: [[Double]] = [
        [0.424, 0.228, 0.228, 0.028, 0.413, 0.123, -0.324, 21.960, 0.220],
        [0.246, 0.193, 0.123, 0.022, 0.092, -0.004, -0.324, 13.843, 0.255],
        [0.234, 0.140, 0.090, 0.028, 0.103, 0.011, -0.324, 7.458, 0.314],
        [0.171, 0.074, -0.034, 0.027, -0.084, -0.088, -0.536, 6.711, 0.304],
        [0.129, 0.008, -0.181, 0.031, -0.150, -0.088, -0.427, 6.685, 0.329],
        [0.117, -0.002, -0.407, 0.020, -0.109, -0.064, -0.375, 6.749, 0.382],
    ]

    /// 0 on the grid, then one more than the half laps the leader has completed.
    public static func stage(_ race: Race) -> Int {
        guard race.turn > 1 else { return 0 }
        return LapMarkers.total - race.markers.eggs - race.markers.dolphins + 1
    }

    public static func features(_ race: Race, _ faction: Faction) -> [Double] {
        let c = race.chariot(faction), team = c.stats.team
        return [
            Double(c.stats.maximumTurnSpeed),
            Double(c.stats.driver.currentModifier),
            Double(team.endurance) / 10,
            Double(c.stats.driver.hitsLeft),
            c.stats.car.type == .heavy ? 1 : 0,
            c.stats.car.type == .normal ? 1 : 0,
            Double(max(c.stats.car.leftWheelDamage, c.stats.car.rightWheelDamage)),
            race.track.progress(team: c.team, cornersEntered: c.cornersEntered),
            Double(race.track.square(c.team).lane),
        ]
    }

    /// `leaning` shifts a chariot's log odds: an opinion of it beyond the figures.
    public static func estimate(_ race: Race, leaning: [Faction: Double] = [:]) -> [Faction: Double] {
        let running = race.chariots.filter { $0.status == .racing }.map(\.faction)
        let w = weights[min(stage(race), weights.count - 1)]
        let score = running.map { f in zip(features(race, f), w).reduce(leaning[f] ?? 0) { $0 + $1.0 * $1.1 } }
        let top = score.max() ?? 0, odds = score.map { exp($0 - top) }, total = odds.reduce(0, +)
        return Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, 0) })
            .merging(zip(running, odds.map { $0 / total })) { _, new in new }
    }
}
