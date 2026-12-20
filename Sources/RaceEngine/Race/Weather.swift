/// 27.7–27.9.
public struct Weather: Codable, Sendable, Hashable {
    public var raining = false
    public var mud = false
    /// 27.7 "2 Clear**": the initial column is rolled again at the start of each lap.
    public var unsettled = false
    public var lapChecked = 1
    /// Races saved before `rainCorners`: the leader's corners entered when the rain began.
    public var rainFrom: Int?
    /// Each chariot's corners entered when the rain began, for the turn to mud.
    public var rainCorners: [Faction: Int]?
}

/// What `Race.conditions()` reports.
public struct Conditions: Codable, Sendable, Hashable {
    /// Each chariot's Corner Strain roll terms and lane-change skid faces (empty: can't skid; nil: dry).
    public struct Chariot: Codable, Sendable, Hashable {
        public var weather: Int
        public var uneven: Int
        public var driver: Int
        public var skid: [Int]?
    }
    /// unrolled, clear, unsettled, rain or mud; nil without the weather rule.
    public var weather: String?
    /// Unsettled: rolled again when the leader starts this lap.
    public var rerollLap: Int?
    /// Raining: the next turn a 1 stops it.
    public var stopCheckTurn: Int?
    /// Raining: corners the furthest chariot still has to come through before mud.
    public var cornersToMud: Int?
    public var cornerSpeedDrop = 0
    public var teamSpeedDrop = 0
    /// No dust while it rains; mud after the rain has stopped allows it.
    public var noDust: Bool?
    /// Mud: a driver on foot or dragged covers a third of the hits, not half.
    public var slowFoot: Bool?
    public var chariots: [String: Chariot] = [:]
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

    /// Public conditions that bear on every move, for the screen: the weather and what it does to each chariot.
    public func conditions() -> Conditions? {
        guard has(.weather) || chariots.contains(where: { $0.stats.car.lopsided }) else { return nil }
        var out = Conditions()
        if has(.weather), let w = weather {
            out.weather = w.mud ? "mud" : w.raining ? "rain" : w.unsettled ? "unsettled" : "clear"
            if w.unsettled, !w.raining { out.rerollLap = w.lapChecked + 1 }
            // checkWeather rolls to stop the rain on even turns, as each turn's draw is made (after the orders).
            if w.raining {
                let due = stage == .orders && turn.isMultiple(of: 2)
                out.stopCheckTurn = due ? turn : turn.isMultiple(of: 2) ? turn + 2 : turn + 1
            }
            if w.raining, !w.mud {
                let into = onTrack.map { $0.cornersEntered - (w.rainCorners?[$0.faction] ?? w.rainFrom ?? $0.cornersEntered) }
                out.cornersToMud = max(3 - (into.max() ?? 0), 0)
            }
            if w.mud { out.cornerSpeedDrop = 3 }
            if w.raining, has(.specialWeapons) { out.noDust = true }
            if w.mud { out.slowFoot = true }
            out.teamSpeedDrop = w.mud ? 2 : w.raining ? 1 : 0
        } else if has(.weather) {
            out.weather = "unrolled"
        }
        for c in chariots {
            out.chariots[c.faction.rawValue] = .init(
                weather: strainWeather(c), uneven: c.stats.car.lopsided ? 2 : 0, driver: c.stats.driver.currentModifier,
                skid: skidFaces(c).map { Array($0) } ?? (out.teamSpeedDrop > 0 ? [] : nil))
        }
        return out
    }

    /// 27.8.4: the faces of one die that make a lane change slide on another lane.
    func skidFaces(_ c: RaceChariot) -> ClosedRange<Int>? {
        guard let w = weather, w.raining || w.mud else { return nil }
        return switch c.stats.car.type { case .light: 5...6; case .normal: 5...5; case .heavy: nil }
    }

    /// Rulings 27.7: the lap of the leader still in the race; a runaway or a chariot out of the race leads none.
    private var leaderCorners: Int { chariots.filter { [.racing, .finished].contains($0.status) }.map(\.cornersEntered).max() ?? 0 }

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
                w.rainCorners = Dictionary(uniqueKeysWithValues: chariots.map { ($0.faction, $0.cornersEntered) })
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
                w.rainCorners = nil
            }
            report(w, roll: roll)
        }
        // 27.7: mud once the first chariot comes through its third corner of rain; a tied leader still in a corner doesn't hold it off.
        if w.raining, !w.mud, w.rainCorners != nil || w.rainFrom != nil,
           onTrack.contains(where: { $0.cornersEntered - (w.rainCorners?[$0.faction] ?? w.rainFrom ?? 0) >= 3 && track.square($0.team).safeSpeed == nil }) {
            w.mud = true
        }
        if w != weather { weather = w }
        for i in chariots.indices { chariots[i].stats.team.weather = w.mud ? 2 : w.raining ? 1 : nil }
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
        if skidded, side == .inside, var moving = currentPhase, let check = moving.pendingCheck {
            // Rulings 27.8.4: an inward skid is strain-checked once, after it, in place of the lane change's check.
            moving.pendingCheck = nil
            moving.cornerStrainLoss -= check.enduranceLost
            moving.checkedSafeSpeed = check.checkedBefore
            stage = .moving(moving)
            chariots[i].stats.team.endurance += check.enduranceLost
        }
        if skidded { _ = forcedSideways(i, lanes: 1, side: side, swerve: false, dice: &dice) }
        if currentPhase?.faction == phase.faction { finishIfDone() }
        return skidded
    }
}
