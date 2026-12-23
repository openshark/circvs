/// Where a chariot's race is heading if it just drives on: the turn it crosses the line, counted from this one,
/// and the MFs it has left there. The first to cross ends the race with that turn (10.2), and the most MFs left wins it (10.4).
struct Sprint: Hashable {
    var turns: Int
    var left: Int

    func beats(_ other: Sprint?) -> Bool {
        guard let other else { return true }
        return (turns, -left) < (other.turns, -other.left)
    }
}

/// `over`: MFs over a corner's safe speed it accepts; below 0, a margin under it.
struct Nerve: Hashable {
    var over: Int
    var sparesWheel: Bool
    var points: Int { max(over, 0) }
}

/// Every rival expected over the line by the end of the next turn.
struct Finale {
    var rivals: [(faction: Faction, sprint: Sprint)]
    var best: Sprint? { rivals.map(\.sprint).min { $0.beats($1) } }
}

extension Race {
    static let usualWhip = 3, luckyWhip = 6
    static let rivalNerve = 2
    /// Places that earn season points and experience (23.1).
    static let paidPlaces = 4

    /// Nil if it won't cross within two turns. `now` is the MFs for this turn's move, nil for a whole move;
    /// `used` is set once it is under way, when no whip can be added.
    func sprint(_ chariot: RaceChariot, now: Int?, used: Int? = nil, over: Int, whip: Int, cap: Int = .max, dry: Bool = false) -> Sprint? {
        guard chariot.wrongWay != true else { return nil }
        var c = chariot
        for turns in 0...1 {
            let midMove = turns == 0 && used != nil
            var mfs = turns == 0 ? now ?? c.stats.maximumTurnSpeed : c.stats.maximumTurnSpeed
            if !midMove { mfs = min(mfs, cap) }
            let spent = midMove ? used ?? 0 : 0
            while mfs > 0, !isSafe(c, at: mfs + spent - over, ahead: mfs, dry: dry) { mfs -= 1 }
            if !midMove {
                if canStrain(c.faction) {
                    let more = mfs + min(whip, c.stats.team.endurance)
                    if more <= cap, isSafe(c, at: more - over, ahead: more, dry: dry) { mfs = more }
                }
                mfs = max(mfs + c.next.forcedBoost - c.next.speedLoss, 0)
                c.next = NextPhase()
            }
            let need = track.mfToFinish(from: c.team, cornersEntered: c.cornersEntered)
            if mfs >= need { return Sprint(turns: turns, left: mfs - need) }
            for _ in 0..<mfs {
                c.team = track.square(c.team).next
                if enteringCorner(c, team: c.team) { c.cornersEntered += 1 }
            }
        }
        return nil
    }

    /// Speeds others have written stay secret, so the forecast never reads them.
    private func isToMove(_ faction: Faction) -> Bool {
        let mover: Faction
        switch stage {
        case .orders: return true
        case .awaitingStart(let f): mover = f
        case .moving(let p): mover = p.faction
        case .over: return false
        }
        guard let mine = order.firstIndex(of: faction), let theirs = order.firstIndex(of: mover) else { return false }
        return mine > theirs
    }

    func finale(for faction: Faction) -> Finale? {
        guard (chariots.map(\.cornersEntered).max() ?? 0) >= LapMarkers.total - 2 else { return nil }
        return Finale(rivals: chariots.compactMap { c in
            guard c.faction != faction else { return nil }
            if c.status == .finished { return (c.faction, Sprint(turns: 0, left: c.finishRemaining ?? 0)) }
            guard c.status == .racing else { return nil }
            let toMove = isToMove(c.faction)
            return sprint(c, now: toMove ? nil : 0, used: toMove ? nil : 0, over: Self.rivalNerve, whip: Self.usualWhip).map { (c.faction, $0) }
        })
    }

    /// The most MFs the chariot can have left if it crosses the line this move, and the step that starts that way.
    func bestFinish(_ faction: Faction) -> (left: Int, step: MoveAction)? {
        let c = chariot(faction)
        guard c.onLastLeg, let phase = currentPhase, phase.remaining >= track.mfToFinish(from: c.team, cornersEntered: c.cornersEntered)
        else { return nil }
        let map = reach()
        guard let end = map.filter({ $0.value.finishes }).min(by: { ($1.value.left, $0.value.checks, $0.key) < ($0.value.left, $1.value.checks, $1.key) }),
              let step = path(to: end.key, in: map).first else { return nil }
        return (end.value.left, step)
    }
}

/// Not a book rule (ttt, 2026-12-22): on its last two moves a bot drives to win, and one that can't goes for whoever will.
extension StyleBot {
    /// Flips likelier than this aren't worth it, even to win.
    static let worstFlipOdds = 0.25

    func finale(_ race: Race, _ faction: Faction) -> Finale? {
        guard sprints, let finale = race.finale(for: faction) else { return nil }
        guard finale.rivals.isEmpty, sprint(race, faction, Nerve(over: mostOver(race, faction), sparesWheel: false), whip: Race.luckyWhip) == nil
        else { return finale }
        return nil
    }

    func sprint(_ race: Race, _ faction: Faction, _ nerve: Nerve, whip: Int) -> Sprint? {
        let phase = race.currentPhase.flatMap { $0.faction == faction ? $0 : nil }
        return race.sprint(race.chariot(faction), now: phase?.remaining ?? race.writtenSpeed(faction),
                           used: phase.map { $0.strainSpeed - $0.remaining }, over: nerve.over, whip: whip,
                           cap: nerve.sparesWheel ? Self.sparingSpeed : .max, dry: ignoresWeather)
    }

    /// The furthest over a safe speed it would go to win.
    func mostOver(_ race: Race, _ faction: Faction) -> Int {
        guard !race.isStrainBanned(faction) else { return 0 }
        let c = race.chariot(faction)
        let modifier = c.stats.driver.currentModifier - race.strainRollBonus(c) + (ignoresWeather ? race.strainWeather(c) : 0)
        // 8.4.1: running out of endurance in a corner over its safe speed flips the chariot.
        let most = min(6, c.stats.team.endurance - 1)
        guard most > 0 else { return 0 }
        return (1...most).last { CornerStrainChart.odds(points: $0, modifier: modifier)[.flip] ?? 0 <= Self.worstFlipOdds } ?? 0
    }

    /// In a season a place earns points and experience, and a wreck costs a car, so a bot on course for one doesn't gamble it.
    func keepsPlace(_ race: Race, _ faction: Faction, _ finale: Finale, _ usual: Nerve) -> Bool {
        guard race.placesPay == true, let mine = sprint(race, faction, usual, whip: Race.usualWhip) else { return false }
        return mine.turns <= finale.best?.turns ?? mine.turns
            && finale.rivals.count { $0.sprint.beats(mine) } < Race.paidPlaces
    }

    /// The least risk that should still win, up to `mostOver`. If none would, it drives as usual, but takes the corner its speed was written for.
    func lastNerve(_ race: Race, _ faction: Faction, _ finale: Finale, usual: Nerve) -> Nerve {
        let rival = finale.best
        for over in 0..<max(usual.over, 0) {
            let safer = Nerve(over: over, sparesWheel: usual.sparesWheel)
            guard let mine = sprint(race, faction, safer, whip: 0) else { continue }
            guard let rival else { return safer }
            if Sprint(turns: mine.turns, left: mine.left - Race.usualWhip).beats(rival) { return safer }
        }
        let wins = { (nerve: Nerve) in
            sprint(race, faction, nerve, whip: Race.luckyWhip).map { !(rival?.beats($0) ?? false) } ?? false
        }
        if wins(usual) { return usual }
        let most = mostOver(race, faction)
        if !keepsPlace(race, faction, finale, usual) {
            let c = race.chariot(faction)
            let wheel = max(c.stats.car.leftWheelDamage, c.stats.car.rightWheelDamage)
            for sparesWheel in usual.sparesWheel && Self.wheelLossOdds(wheel) <= Self.worstFlipOdds ? [true, false] : [usual.sparesWheel] {
                for over in stride(from: usual.over, through: most, by: 1) where wins(Nerve(over: over, sparesWheel: sparesWheel)) {
                    return Nerve(over: over, sparesWheel: sparesWheel)
                }
            }
        }
        guard let phase = race.currentPhase, phase.faction == faction else { return usual }
        let written = (0...most).first {
            race.isSafe(race.chariot(faction), at: phase.strainSpeed - $0, ahead: phase.remaining, dry: ignoresWeather)
        } ?? most
        return Nerve(over: max(usual.over, written), sparesWheel: usual.sparesWheel)
    }

    /// 7.4.3: two dice under the damage lose the wheel.
    static func wheelLossOdds(_ damage: Int) -> Double {
        var lost = 0
        for a in 1...6 { for b in 1...6 where a + b < damage { lost += 1 } }
        return Double(lost) / 36
    }

    /// Whips on its last two moves while the worst roll leaves endurance for the next one.
    /// On the very last, what is left over is worth nothing, so any will do where no corner can catch it out.
    func whipsHome(_ race: Race, _ faction: Faction, _ finale: Finale, nerve: Nerve, speed: Int) -> Bool {
        let c = race.chariot(faction), reach = speed + Race.luckyWhip
        let safe = { (at: Int) in race.isSafe(c, at: at, ahead: reach, dry: ignoresWeather) }
        if safe(99) {
            let last = finale.best?.turns == 0 || sprint(race, faction, nerve, whip: Race.usualWhip)?.turns == 0
            return last || c.stats.team.endurance > Race.luckyWhip
        }
        return c.stats.team.endurance > Race.luckyWhip + nerve.points && safe(reach - nerve.over)
    }

    /// Nil if it can still win by driving. An attack must leave the MFs to cross the line when it can cross this move.
    func spoil(_ race: Race, _ faction: Faction, nerve: Nerve) -> BotMove? {
        guard let finale = finale(race, faction), let phase = race.currentPhase, phase.wreckUnder == nil,
              !keepsPlace(race, faction, finale, nerve) else { return nil }
        let finish = race.bestFinish(faction)
        let mine = finish.map { Sprint(turns: 0, left: $0.left) } ?? sprint(race, faction, nerve, whip: Race.luckyWhip)
        let winning = finale.rivals.filter { mine == nil || $0.sprint.beats(mine) }.sorted { $0.sprint.beats($1.sprint) }.map(\.faction)
        let targets = winning.filter { race.chariot($0).status == .racing }
        guard !targets.isEmpty else { return nil }
        // Someone home with more MFs left can't be caught by hitting anyone else.
        if finish != nil, targets.count < winning.count { return nil }
        let spare = finish?.left ?? phase.remaining
        for target in targets {
            if let blow = blow(race, at: target, spare: spare) { return blow }
        }
        guard finish == nil else { return nil }
        return approach(race, faction, targets, nerve: nerve)
    }

    private func blow(_ race: Race, at target: Faction, spare: Int) -> BotMove? {
        if throwsWeapons, let weapon = pickWeapon(race, at: target), case .weapon(let kind, _, _) = weapon, kind.cost <= spare { return weapon }
        guard spare >= 1 else { return nil }
        let choices = race.attackOptions().filter { $0.defender == target }.flatMap { o in o.kinds.map { (o, $0) } }
        // A lash on the horses speeds them up (9.4.1), so only into a corner.
        let pick = choices.first { $0.1 == .lash && $0.0.target == .team && lashForcesStrain(race, target) }
            ?? choices.first { $0.1 == .ram && $0.0.target == .team }
            ?? choices.first { $0.1 == .lash && $0.0.target == .car }
            ?? choices.first { $0.1 == .ram }
        return pick.map { .attack(defender: target, kind: $0.1, target: $0.0.target, approach: $0.0.approach) }
    }

    private func approach(_ race: Race, _ faction: Faction, _ targets: [Faction], nerve: Nerve) -> BotMove? {
        let c = race.chariot(faction)
        let modifier = c.stats.driver.currentModifier - race.strainRollBonus(c)
        let accepted = 1 - (CornerStrainChart.odds(points: nerve.points, modifier: modifier)[.none] ?? 0)
        let map = race.reach()
        let near = map.filter { $0.value.left >= 1 && !$0.value.finishes && $0.value.strainChance <= accepted + 0.001 }
            .sorted { ($0.value.cost, $0.value.checks, $0.key) < ($1.value.cost, $1.value.checks, $1.key) }
        for target in targets {
            let d = race.chariot(target)
            for (square, _) in near {
                guard let car = race.track.square(square).previous,
                      [d.team, d.car].contains(where: { [.parallel, .partiallyAhead].contains(race.track.relation(of: car, to: $0)) }) else { continue }
                let path = race.path(to: square, in: map)
                guard let there = try? race.preview(path), there.currentPhase?.wreckUnder == nil,
                      there.attackOptions().contains(where: { $0.defender == target }), let first = path.first else { continue }
                return .steps([first])
            }
        }
        return nil
    }

    /// On the last leg the cheapest way to the line comes first; a change of lane must not add corner strain.
    func shortestWay(_ race: Race, _ faction: Faction, _ steps: [MoveAction], points: Int) -> [MoveAction] {
        let ways = [MoveAction.forward, .laneChange(.outside), .laneChange(.inside)].filter(steps.contains)
        let straight = race.strainPoints(.forward, dry: ignoresWeather)
        if let finish = race.bestFinish(faction), ways.contains(finish.step),
           race.strainPoints(finish.step, dry: ignoresWeather) <= max(points, straight == .max ? 0 : straight) {
            return [finish.step] + steps.filter { $0 != finish.step }
        }
        let c = race.chariot(faction)
        let costs = ways.compactMap { way -> (way: MoveAction, cost: Int)? in
            guard way == .forward || race.strainPoints(way, dry: ignoresWeather) <= straight, let to = race.landed(way), !to.blocked else { return nil }
            return (way, race.track.cost(of: way, to: to.team) + race.track.mfToFinish(from: to.team, cornersEntered: c.cornersEntered))
        }
        guard let least = costs.map(\.cost).min(), let best = costs.first(where: { $0.cost == least })?.way else { return steps }
        return [best] + steps.filter { $0 != best }
    }
}
