/// What a driver does as two chariots meet head-on.
public enum Swerve: String, Codable, Sendable, CaseIterable {
    case stay, left, right
}

/// House rule (ttt, 2026-12-23): a head-on ram on the Figure 8 is a game of chicken. Both drivers secretly pick, then:
/// both stay, or both swerve into the same spot: a crash that hurts both; one swerves: that driver makes a strain roll;
/// both swerve clear: a miss.
public enum Showdown {
    /// Strain points of a lone swerve, and the endurance it costs.
    public static let swervePoints = 4
    /// Added to each damage roll of a crash.
    public static let crashBonus = 2

    /// Face to face, one driver's left is the other's right.
    public static func crashes(_ a: Swerve, _ b: Swerve) -> Bool {
        a == .stay || b == .stay ? a == b : a != b
    }
}

extension Race {
    /// The head-on ram waiting on both drivers' picks.
    public var showdown: Attack? {
        currentPhase?.pendingAttack.flatMap { $0.approach == .front && $0.kind == .ram ? $0 : nil }
    }

    /// Who has yet to pick; the picks stay secret until both are in.
    public var showdownAwaiting: [Faction] {
        showdown.map { [$0.defender, $0.attacker].filter { swerves[$0] == nil } } ?? []
    }

    /// 9.5.2: a dead horse holds the chariot in its line.
    public func canSwerve(_ faction: Faction) -> Bool { !chariot(faction).stats.team.hasDeadHorse }

    public mutating func pickSwerve(_ pick: Swerve, for faction: Faction, by player: PlayerID, dice: inout some Dice) throws {
        guard let attack = showdown else { throw Failure.wrongStage }
        // The faction comes from the player and may not be in this race.
        guard chariots.contains(where: { $0.faction == faction && $0.owner == player }) else { throw Failure.notYourFaction(faction) }
        guard showdownAwaiting.contains(faction), pick == .stay || canSwerve(faction) else { throw Failure.cannotDefend }
        swerves[faction] = pick
        if showdownAwaiting.isEmpty { settleShowdown(attack, dice: &dice) }
    }

    private mutating func settleShowdown(_ attack: Attack, dice: inout some Dice) {
        guard var phase = currentPhase, let a = swerves[attack.attacker], let d = swerves[attack.defender] else { return }
        swerves = [:]
        phase.pendingAttack = nil
        stage = .moving(phase)
        let ai = index(of: attack.attacker), di = index(of: attack.defender)
        let crash = Showdown.crashes(a, d)
        events.append(.showdown(attack.attacker, pick: a, defender: attack.defender, answer: d, crash: crash))
        if crash {
            crashHeadOn(ai, di, dice: &dice)
        } else if a == .stay {
            swerveAside(di, d, dice: &dice)
        } else if d == .stay {
            swerveAside(ai, a, dice: &dice)
        }
        if currentPhase?.faction == phase.faction { finishIfDone() }
    }

    /// Each team has a random living horse hurt, then each car a random wheel; the defender first, as in other rams.
    /// Nose to nose, no blade reaches.
    private mutating func crashHeadOn(_ ai: Int, _ di: Int, dice: inout some Dice) {
        resolvingAttack = true
        for (hurt, other) in [(di, ai), (ai, di)] {
            let bonus = Showdown.crashBonus
            let living = chariots[hurt].stats.team.horses.indices.filter { !chariots[hurt].stats.team.horses[$0].isDead }
            if !living.isEmpty {
                injureHorse(hurt, horse: living[dice.next(below: living.count)],
                            modifier: chariots[other].stats.car.type.opponentDamageModifier + bonus, critical: true, dice: &dice)
            }
            damageWheel(hurt, left: dice.next(below: 2) == 0, opponent: other, blades: bonus, dice: &dice)
        }
        _ = spearSlip(ai, dice: &dice)
        _ = spearSlip(di, dice: &dice)
        resolvingAttack = false
        if let mover = currentPhase?.faction, [.flipped, .runaway].contains(chariot(mover).status) { endFlippedPhase() }
    }

    /// Pulled aside and back: no new square, unless the strain roll slips the chariot the way it swerved.
    private mutating func swerveAside(_ i: Int, _ way: Swerve, dice: inout some Dice) {
        let square = track.square(chariots[i].team)
        let side: Track.Side = track.isLeft(.inside, at: square.id) == (way == .left) ? .inside : .outside
        let points = Showdown.swervePoints
        // A spent team has nothing left to lose (8.5).
        let lost = min(points, max(chariots[i].stats.team.endurance, 0))
        loseEndurance(i, lost)
        let detail = StrainDetail(speed: 0, lane: square.lane, laneSpeed: 0, cornerSpeed: 0, swerve: true)
        strainCheck(i, StrainCheck(square: square.id, points: points, enduranceLost: lost, detail: detail), slip: side, dice: &dice)
    }
}
