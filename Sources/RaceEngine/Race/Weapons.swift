/// 27.2.
public enum Weapon: String, Codable, Sendable, CaseIterable {
    case dust, knife, smallKnife, spear

    public var cost: Int { self == .spear ? 2 : 1 }
}

public enum WeaponResult: String, Codable, Sendable {
    case thrownOut, swerveInto, eyeWound, sideslip, blinded, blowback
    case killed, majorWound, minorWound, horseWound, majorHorseWound, horseKilled
}

public struct WeaponOption: Codable, Sendable, Hashable {
    public var weapon: Weapon
    public var defender: Faction
    public var target: AttackTarget
    /// Knives only: squares counted to the target, not from the thrower's.
    public var range: Int?
}

extension Race {
    public func weaponOptions() -> [WeaponOption] {
        guard has(.specialWeapons), let phase = currentPhase, phase.pendingCheck == nil, phase.pendingAttack == nil,
              phase.pendingJump == nil, phase.pendingRunDown != true, phase.pendingSkid == nil,
              phase.remaining >= 1, !phase.cuttingFree else { return [] }
        let a = chariot(phase.faction)
        guard !track.square(a.team).isStart, !track.square(a.car).isStart else { return [] }
        let arms = a.stats.driver.arms ?? Arms()
        let bribed = Set(a.wontAttack ?? [])
        let reach = 3 + max(a.stats.driver.currentModifier, 0)
        var options: [WeaponOption] = []
        for d in racing where d.faction != a.faction && !bribed.contains(d.faction) {
            for (target, square) in [(AttackTarget.car, d.car), (.team, d.team)] {
                let relation = track.relation(of: a.car, to: square)
                let adjacent = relation == .parallel || relation == .partiallyAhead
                if adjacent, target == .car, arms.dust, weather?.raining != true {
                    options.append(WeaponOption(weapon: .dust, defender: d.faction, target: target))
                }
                if adjacent, arms.spear, arms.spearTurn != turn, phase.remaining >= 2 {
                    options.append(WeaponOption(weapon: .spear, defender: d.faction, target: target))
                }
                let knife: Weapon? = arms.knife ? .knife : arms.smallKnife ? .smallKnife : nil
                if let knife, let range = distance(from: a.car, to: square, within: reach) {
                    options.append(WeaponOption(weapon: knife, defender: d.faction, target: target, range: range))
                }
            }
        }
        return options
    }

    /// Squares stepped forward, back or sideways.
    func distance(from start: SquareID, to goal: SquareID, within limit: Int) -> Int? {
        var seen: Set<SquareID> = [track.cell(start)]
        var frontier = [start]
        for step in 1...limit {
            var next: [SquareID] = []
            for id in frontier {
                let s = track.square(id)
                let around = [s.next, s.previous].compactMap { $0 }.filter { $0 >= 0 }
                    + track.besideIDs(id, side: .inside) + track.besideIDs(id, side: .outside)
                for n in around where seen.insert(track.cell(n)).inserted {
                    if track.cell(n) == track.cell(goal) { return step }
                    next.append(n)
                }
            }
            frontier = next
        }
        return nil
    }

    public mutating func useWeapon(_ weapon: Weapon, at defender: Faction, target: AttackTarget, dice: inout some Dice) throws {
        guard let option = weaponOptions().first(where: { $0.weapon == weapon && $0.defender == defender && $0.target == target }),
              var phase = currentPhase else { throw Failure.cannotAttack }
        let ai = index(of: phase.faction), di = index(of: defender)
        phase.remaining -= weapon.cost
        phase.used += weapon.cost
        phase.record(MFSpend(weapon.cost, weapon: weapon, defender: defender, target: target))
        stage = .moving(phase)
        var arms = chariots[ai].stats.driver.arms ?? Arms()
        let modifier = chariots[ai].stats.driver.currentModifier
        let roll: Int, total: Int, hit: Bool
        switch weapon {
        case .dust, .spear:
            roll = self.roll(2, &dice)
            total = roll + modifier
            hit = total >= 10
            if weapon == .dust { arms.dust = false } else { arms.spearTurn = turn }
        case .knife, .smallKnife:
            let range = option.range ?? 1
            roll = self.roll(range, &dice)
            // 27.2.2: the small knife isn't made for throwing.
            total = roll - modifier + (weapon == .smallKnife ? range : 0)
            hit = total <= 3
            if weapon == .knife { arms.knife = false } else { arms.smallKnife = false }
        }
        chariots[ai].stats.driver.arms = arms
        events.append(.weaponThrown(chariots[ai].faction, weapon: weapon, at: defender, roll: roll, total: total, hit: hit))
        breakBribe(attacker: chariots[ai].faction, defender: defender)
        if hit {
            let side: Track.Side = track.square(chariots[ai].car).lane < track.square(chariots[di].car).lane ? .inside : .outside
            weaponHit(weapon, ai, di, side: side, dice: &dice)
        }
        if currentPhase?.faction == chariots[ai].faction { finishIfDone() }
    }

    /// `side` is the defender's side facing the attacker.
    private mutating func weaponHit(_ weapon: Weapon, _ ai: Int, _ di: Int, side: Track.Side, dice: inout some Dice) {
        let roll = roll(2, &dice)
        let total = weapon == .spear ? roll : min(max(roll + chariots[di].stats.driver.currentModifier, 2), 12)
        let result = Self.weaponResult(weapon, total)
        events.append(.weaponHit(chariots[di].faction, weapon: weapon, roll: total, result: result))
        apply(result, ai, di, side: side, dice: &dice)
    }

    public static func weaponResult(_ weapon: Weapon, _ total: Int) -> WeaponResult {
        switch weapon {
        case .dust:
            switch total {
            case ...2: .thrownOut
            case 3...5: .swerveInto
            case 6...8: .eyeWound
            case 9...10: .sideslip
            case 11: .blinded
            default: .blowback
            }
        case .knife, .smallKnife:
            switch total {
            case ...2: .killed
            case 3...6: .majorWound
            case 7...9: .minorWound
            case 10: .horseWound
            case 11: .majorHorseWound
            default: .horseKilled
            }
        case .spear:
            switch total {
            case ...6: .majorWound
            case 7...9: .minorWound
            default: .killed
            }
        }
    }

    private mutating func apply(_ result: WeaponResult, _ ai: Int, _ di: Int, side: Track.Side, dice: inout some Dice) {
        let horses = chariots[di].stats.team.horses
        let nearest = track.isLeft(side, at: chariots[di].team) ? 0 : horses.count - 1
        switch result {
        case .thrownOut: thrownOut(di, killed: false)
        case .killed: thrownOut(di, killed: true)
        case .swerveInto:
            let defenderLeft = track.isLeft(side, at: chariots[di].car)
            let attackerLeft = track.isLeft(side.opposite, at: chariots[ai].car)
            damageWheel(di, left: defenderLeft, opponent: ai, blades: chariots[ai].stats.car.bladeBonus(left: attackerLeft), dice: &dice)
            damageWheel(ai, left: attackerLeft, opponent: di, blades: chariots[di].stats.car.bladeBonus(left: defenderLeft), dice: &dice)
        case .eyeWound: dazzle(di, facing: side)
        case .blowback: dazzle(ai, facing: side.opposite)
        case .sideslip: _ = forcedSideways(di, lanes: 2, side: side.opposite, swerve: false, dice: &dice)
        case .blinded:
            var daze = chariots[di].stats.driver.daze ?? Daze()
            daze.blindSpeed = chariots[di].stats.team.speed / 2
            daze.blindTurn = turn
            chariots[di].stats.driver.daze = daze
            for _ in 0..<2 where chariots[di].status == .racing { _ = wound(di) }
        case .majorWound:
            let n = self.roll(1, &dice)
            for _ in 0..<n where chariots[di].status == .racing { _ = wound(di) }
        case .minorWound: _ = wound(di)
        case .horseWound: hurtHorse(di, horse: nearest, points: 1, roll: 0)
        case .majorHorseWound:
            let n = self.roll(1, &dice)
            hurtHorse(di, horse: nearest, points: n, roll: n)
        case .horseKilled: hurtHorse(di, horse: nearest, points: horses[nearest].speed, roll: 0)
        }
    }

    /// 27.2.1 6-8: an eye wound, and straight ahead for the next two turns.
    private mutating func dazzle(_ i: Int, facing side: Track.Side) {
        chariots[i].stats.driver.blindLeft = track.isLeft(side, at: chariots[i].car)
        var daze = chariots[i].stats.driver.daze ?? Daze()
        daze.straightThrough = turn + 2
        chariots[i].stats.driver.daze = daze
    }

    /// Ruling: like a flip, but the car goes on with the team, so no wreck falls.
    private mutating func thrownOut(_ i: Int, killed: Bool) {
        guard chariots[i].status == .racing else { return }
        let falling = fallingWrecks.count
        if killed { chariots[i].stats.driver.hitsTaken = chariots[i].stats.driver.hits }
        flip(i, killed ? .slain : .thrownOut)
        if fallingWrecks.count > falling { fallingWrecks.remove(at: falling) }
        if killed, chariots[i].dragging == true { killDriver(i, overWreck: false) }
    }

    /// 27.2.3: a spear carrier straining, ramming or rammed may hurt himself. False if he's out.
    mutating func spearSlip(_ i: Int, dice: inout some Dice) -> Bool {
        guard chariots[i].status == .racing, chariots[i].stats.driver.arms?.spear == true else { return true }
        let roll = roll(2, &dice)
        let hurt = roll - chariots[i].stats.driver.currentModifier >= 10
        events.append(.spearSlip(chariots[i].faction, roll: roll, hurt: hurt))
        guard hurt else { return true }
        let total = self.roll(2, &dice)
        let result = Self.weaponResult(.spear, total)
        events.append(.weaponHit(chariots[i].faction, weapon: .spear, roll: total, result: result))
        apply(result, i, i, side: .outside, dice: &dice)
        return chariots[i].status == .racing
    }

    /// 27.2.1 11: each later turn, a 5 or 6 clears the dust.
    mutating func stillBlind(_ i: Int, dice: inout some Dice) -> Bool {
        guard var daze = chariots[i].stats.driver.daze, daze.blindSpeed != nil else { return false }
        guard (daze.blindTurn ?? turn) < turn else { return true }
        let roll = roll(1, &dice)
        let recovered = roll >= 5
        events.append(.blindRecovery(chariots[i].faction, roll: roll, recovered: recovered))
        if recovered {
            daze.blindSpeed = nil
            daze.blindTurn = nil
            chariots[i].stats.driver.daze = daze
        }
        return !recovered
    }
}
