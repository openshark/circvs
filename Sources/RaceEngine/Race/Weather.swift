/// 27.7–27.9.
public struct Weather: Codable, Sendable, Hashable {
    public var raining = false
    public var mud = false
    /// 27.7 "2 Clear**": the initial column is rolled again at the start of each lap.
    public var unsettled = false
    public var lapChecked = 1
    /// The leader's corners entered when the rain began, for the turn to mud.
    public var rainFrom: Int?
}

extension Race {
    /// 27.9.3: three off every corner's safe speed in mud.
    func safeSpeed(_ square: Square) -> Int? {
        guard let safe = square.safeSpeed else { return nil }
        return weather?.mud == true ? max(safe - 3, 0) : safe
    }

    /// 27.8.3, 27.9.2: added to the Corner Strain roll.
    func strainWeather(_ c: RaceChariot) -> Int {
        guard let w = weather, w.raining || w.mud else { return 0 }
        let base = switch c.stats.car.type { case .light: 3; case .normal: 2; case .heavy: 1 }
        return base + (w.mud ? 1 : 0)
    }

    /// 27.8.4: the faces of one die that make a lane change slide on another lane.
    func skidFaces(_ c: RaceChariot) -> ClosedRange<Int>? {
        guard let w = weather, w.raining || w.mud else { return nil }
        return switch c.stats.car.type { case .light: 5...6; case .normal: 5...5; case .heavy: nil }
    }

    private var leaderCorners: Int { chariots.map(\.cornersEntered).max() ?? 0 }

    /// Rolled as each turn's draw is made.
    mutating func checkWeather(dice: inout some Dice) {
        guard has(.weather) else { return }
        var w = weather ?? Weather()
        let lap = leaderCorners / 2 + 1
        if weather == nil || (w.unsettled && lap > w.lapChecked) {
            w.lapChecked = lap
            let roll = roll(1, &dice)
            if roll == 1 {
                w.raining = true
                w.unsettled = false
                w.rainFrom = leaderCorners
                if self.roll(1, &dice) == 1 { w.mud = true }
            } else {
                w.unsettled = roll == 2
            }
            report(w, roll: roll)
        } else if w.raining, turn.isMultiple(of: 2) {
            let roll = roll(1, &dice)
            if roll == 1 {
                w.raining = false
                w.rainFrom = nil
            }
            report(w, roll: roll)
        }
        // 27.7: rain lasting until the leader has come through a third corner turns the track to mud.
        if w.raining, !w.mud, let from = w.rainFrom, leaderCorners - from >= 3, !leaderInCorner { w.mud = true }
        if w != weather { weather = w }
        for i in chariots.indices { chariots[i].stats.team.weather = w.mud ? 2 : w.raining ? 1 : nil }
    }

    private var leaderInCorner: Bool {
        guard let leader = chariots.max(by: { $0.cornersEntered < $1.cornersEntered }) else { return false }
        return track.square(leader.team).safeSpeed != nil
    }

    private mutating func report(_ w: Weather, roll: Int) {
        events.append(.weather(roll: roll, raining: w.raining, mud: w.mud))
    }

    /// 27.8.4: a lane change in the wet may carry on one more lane the same way, free.
    mutating func resolveSkid(dice: inout some Dice) -> Bool {
        guard var phase = currentPhase, let side = phase.pendingSkid else { return false }
        phase.pendingSkid = nil
        stage = .moving(phase)
        let i = index(of: phase.faction)
        guard let faces = skidFaces(chariots[i]) else { return false }
        let roll = roll(1, &dice)
        let skidded = faces.contains(roll)
        events.append(.skid(phase.faction, roll: roll, skidded: skidded))
        if skidded { _ = forcedSideways(i, lanes: 1, side: side, swerve: false, dice: &dice) }
        if currentPhase?.faction == phase.faction { finishIfDone() }
        return skidded
    }
}
