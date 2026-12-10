public enum AttackKind: String, Codable, Sendable {
    case lash, ram
}

/// What the attacker's car is beside (9.2.1): the horses, or the driver and car.
public enum AttackTarget: String, Codable, Sendable {
    case team, car
}

public enum Defence: String, Codable, Sendable {
    case hold, brake, evade
}

public struct Attack: Codable, Sendable, Hashable {
    public var attacker: Faction
    public var defender: Faction
    public var kind: AttackKind
    public var target: AttackTarget
    /// The defender's side the attacker is on.
    public var side: Track.Side
    /// 9.6: forced by a chart result rather than chosen.
    public var involuntary = false
    /// 9.6.2: taken off the attacker's CDM for every roll of this attack.
    public var modifierPenalty = 0
    /// 6.7.4, 9.6.1: from the chariot directly ahead, so the defender picks the horse.
    public var fromAhead = false
}

public struct AttackOption: Codable, Sendable, Hashable {
    public var defender: Faction
    public var target: AttackTarget
    public var side: Track.Side
    public var kinds: [AttackKind]
}

extension Track.Side {
    var opposite: Track.Side { self == .inside ? .outside : .inside }
}

extension Race {
    // MARK: Announcing

    /// 9.1, 9.2: one MF each, from a car square not used for an attack yet this phase, with
    /// the car beside the defender's team or car and not partially behind it.
    public func attackOptions() -> [AttackOption] {
        guard let phase = currentPhase, phase.pendingCheck == nil, phase.pendingAttack == nil,
              phase.remaining >= 1, !phase.cuttingFree else { return [] }
        let a = chariot(phase.faction)
        guard !phase.attackedFrom.contains(a.car), !track.square(a.team).isStart, !track.square(a.car).isStart
        else { return [] }
        let kinds: [AttackKind] = a.stats.driver.hasWhip ? [.lash, .ram] : [.ram]
        var options: [AttackOption] = []
        for d in racing where d.faction != a.faction {
            for (target, square) in [(AttackTarget.team, d.team), (.car, d.car)] {
                let relation = track.relation(of: a.car, to: square)
                guard relation == .parallel || relation == .partiallyAhead else { continue }
                let side: Track.Side = track.square(a.car).lane < track.square(square).lane ? .inside : .outside
                if target == .team, fallenSides(d).contains(side) { continue }
                options.append(AttackOption(defender: d.faction, target: target, side: side, kinds: kinds))
            }
        }
        return options
    }

    public mutating func attack(_ defender: Faction, kind: AttackKind, target: AttackTarget) throws {
        guard var phase = currentPhase else { throw Failure.wrongStage }
        if phase.pendingAttack != nil { throw Failure.attackPending }
        guard let option = attackOptions().first(where: { $0.defender == defender && $0.target == target }),
              option.kinds.contains(kind) else { throw Failure.cannotAttack }
        let a = chariot(phase.faction)
        phase.remaining -= 1
        phase.used += 1
        phase.attackedFrom.append(a.car)
        let attack = Attack(attacker: a.faction, defender: defender, kind: kind, target: target, side: option.side)
        phase.pendingAttack = attack
        stage = .moving(phase)
        events.append(.attacked(attack))
    }

    /// 9.6: a forced move into another chariot becomes a ram attack.
    mutating func announceInvoluntary(_ attack: Attack) {
        guard var phase = currentPhase else { return }
        if attack.target == .team, fallenSides(chariot(attack.defender)).contains(attack.side) { return }
        phase.pendingAttack = attack
        stage = .moving(phase)
        events.append(.attacked(attack))
    }

    /// 9.5.2: a fallen horse shields its side of the team until cut free.
    func fallenSides(_ c: RaceChariot) -> Set<Track.Side> {
        let horses = c.stats.team.horses
        var sides = Set<Track.Side>()
        if horses.first?.isDead == true { sides.insert(.inside) }
        if horses.last?.isDead == true { sides.insert(.outside) }
        return sides
    }

    // MARK: Defending

    /// 9.3: hold always; brake or evade only if the move itself would be possible.
    public func defenceOptions() -> [Defence] {
        guard let attack = currentPhase?.pendingAttack else { return [] }
        let d = chariot(attack.defender)
        guard d.cutFreeTurn != turn, !d.stats.team.hasDeadHorse else { return [.hold] }
        var options: [Defence] = [.hold]
        if brakeLanding(d) != nil { options.append(.brake) }
        if evadeLanding(d, side: attack.side.opposite) != nil { options.append(.evade) }
        return options
    }

    /// 6.6.2: back one square for two endurance, if nothing is directly behind (8.4.2).
    func brakeLanding(_ c: RaceChariot) -> (team: SquareID, car: SquareID)? {
        guard c.stats.team.endurance >= 2, !c.stats.team.hasDeadHorse,
              let car = track.square(c.car).previous, !isOccupied(car, ignoring: c.faction) else { return nil }
        return (c.car, car)
    }

    /// 9.3.1: a normal lane change away from the attacker.
    func evadeLanding(_ c: RaceChariot, side: Track.Side) -> (team: SquareID, car: SquareID)? {
        guard !isBlocked(c.faction), let target = track.laneChangeTarget(from: c.team, side: side),
              let car = target.previous, !isOccupied(target.id, ignoring: c.faction), !isOccupied(car, ignoring: c.faction)
        else { return nil }
        if side == .inside {
            if (c.noInsideThroughTurn ?? 0) >= turn { return nil }
            // 9.3.1.2: an inside evasion over the safe speed strains; not if straining is barred.
            let overSafe = [target.id, car].compactMap { track.square($0).safeSpeed }.contains { $0 < movingSpeed(c) }
            if overSafe, isStrainBanned(c.faction) || c.stats.team.endurance <= 0 { return nil }
        }
        return (target.id, car)
    }

    /// The speed a forced or defensive inside move is judged at (9.3.1.2, 9.4.3 S).
    func movingSpeed(_ c: RaceChariot) -> Int {
        if let phase = currentPhase, phase.faction == c.faction { return phase.speed }
        return c.lastSpeed
    }

    /// `horse`: the defender's pick when rammed from directly ahead (9.6.1).
    public mutating func defend(_ defence: Defence, horse: Int? = nil, dice: inout some Dice) throws {
        guard var phase = currentPhase, let attack = phase.pendingAttack else { throw Failure.wrongStage }
        guard defenceOptions().contains(defence) else { throw Failure.cannotDefend }
        phase.pendingAttack = nil
        stage = .moving(phase)
        let ai = index(of: attack.attacker), di = index(of: attack.defender)

        var avoided = false
        if defence == .hold {
            events.append(.defended(attack.defender, .hold, attackerTotal: nil, defenderTotal: nil, succeeded: false))
        } else {
            // 9.3.2: the defender's total must at least equal the attacker's.
            let at = roll(2, &dice) + attackModifier(ai, attack)
            let dt = roll(2, &dice) + defenceModifier(di)
            avoided = dt >= at
            events.append(.defended(attack.defender, defence, attackerTotal: at, defenderTotal: dt, succeeded: avoided))
            if avoided {
                if defence == .brake { brakeBack(di) } else { evade(di, side: attack.side.opposite, dice: &dice) }
            }
        }
        if !avoided { resolve(attack, horse: horse, dice: &dice) }
        if currentPhase?.faction == phase.faction { finishIfDone() }
    }

    func attackModifier(_ i: Int, _ attack: Attack) -> Int {
        chariots[i].stats.driver.currentModifier + attack.modifierPenalty
    }

    /// 9.5.2: a chariot that must cut a horse free defends at CDM 0 unless already negative.
    func defenceModifier(_ i: Int) -> Int {
        let cdm = chariots[i].stats.driver.currentModifier
        return chariots[i].stats.team.hasDeadHorse ? min(cdm, 0) : cdm
    }

    mutating func brakeBack(_ i: Int) {
        guard let (team, car) = brakeLanding(chariots[i]) else { return }
        chariots[i].team = team
        chariots[i].car = car
        events.append(.braked(chariots[i].faction, team: team, car: car))
        loseEndurance(i, 2)
    }

    mutating func evade(_ i: Int, side: Track.Side, dice: inout some Dice) {
        guard let (team, car) = evadeLanding(chariots[i], side: side) else { return }
        chariots[i].team = team
        chariots[i].car = car
        chariots[i].next.speedLoss += MoveAction.laneChange(side).cost
        events.append(.evaded(chariots[i].faction, team: team, car: car))
        if passedMarker(i) { return }
        if side == .inside { forcedInsideStrain(i, dice: &dice) }
    }

    // MARK: Resolving

    mutating func resolve(_ attack: Attack, horse: Int?, dice: inout some Dice) {
        let ai = index(of: attack.attacker), di = index(of: attack.defender)
        switch (attack.kind, attack.target) {
        case (.lash, .team): lashTeam(ai, di, attack, dice: &dice)
        case (.lash, .car): lashDriver(ai, di, attack, dice: &dice)
        case (.ram, .team):
            let horses = chariots[di].stats.team.horses
            let nearest = attack.side == .inside ? 0 : horses.count - 1
            let pick = horse.flatMap { attack.fromAhead && horses.indices.contains($0) ? $0 : nil }
            injureHorse(di, horse: pick ?? nearest, modifier: chariots[ai].stats.car.type.opponentDamageModifier, dice: &dice)
        case (.ram, .car): ramCar(ai, di, attack, dice: &dice)
        }
    }

    /// 9.4.1, 8.5.
    mutating func lashTeam(_ ai: Int, _ di: Int, _ attack: Attack, dice: inout some Dice) {
        let at = roll(1, &dice) + attackModifier(ai, attack)
        let dt = roll(1, &dice) + defenceModifier(di)
        let faction = chariots[di].faction
        guard chariots[di].stats.team.endurance > 0 else {
            events.append(.lashedTeam(faction, attackerTotal: at, defenderTotal: dt, enduranceLost: 0, boost: 0, forced: false))
            return
        }
        let forced = at > dt
        let amount = forced ? at - dt : 1
        if forced { chariots[di].next.forcedBoost += amount } else { chariots[di].next.optionalBoost += amount }
        events.append(.lashedTeam(faction, attackerTotal: at, defenderTotal: dt, enduranceLost: amount, boost: amount, forced: forced))
        loseEndurance(di, amount)
    }

    /// 9.4.2, 9.4.3.
    mutating func lashDriver(_ ai: Int, _ di: Int, _ attack: Attack, dice: inout some Dice) {
        let at = roll(2, &dice) + attackModifier(ai, attack)
        let dt = roll(2, &dice) + defenceModifier(di)
        let factor = LashFactorChart.factor(attacker: at, defender: dt)
        let roll = roll(2, &dice)
        var result = LashFactorChart.result(roll: roll, factor: factor)
        let faction = chariots[di].faction
        events.append(.lashedDriver(faction, attackerTotal: at, defenderTotal: dt, factor: factor, roll: roll, result: result))
        if result == .brake {
            if chariots[di].stats.team.hasDeadHorse {
                // 9.5.2: forced movement is ignored, its endurance cost is not.
                loseEndurance(di, 2)
                return
            }
            if brakeLanding(chariots[di]) == nil { result = .wound } else { brakeBack(di); return }
        }
        switch result {
        case .none, .brake:
            break
        case .swerve:
            _ = forcedSideways(di, lanes: 1, side: attack.side.opposite, swerve: true, dice: &dice)
        case .movementLoss:
            movementLoss(di, dice: &dice)
        case .wound:
            guard wound(di) else { return }
            movementLoss(di, dice: &dice)
        case .whipGrabbed:
            chariots[ai].stats.driver.hasWhip = false
            let kept = !chariots[di].stats.driver.hasWhip
            if kept { chariots[di].stats.driver.hasWhip = true }
            events.append(.whipGrabbed(chariots[ai].faction, keptBy: kept ? faction : nil))
        }
    }

    mutating func movementLoss(_ i: Int, dice: inout some Dice) {
        let roll = roll(1, &dice)
        chariots[i].next.speedLoss += roll
        events.append(.movementLoss(chariots[i].faction, roll: roll))
    }

    /// 9.4.3 W. Returns false if the driver collapsed.
    mutating func wound(_ i: Int) -> Bool {
        var driver = chariots[i].stats.driver
        let before = driver.hits - driver.hitsTaken
        driver.hitsTaken += 1
        let left = driver.hits - driver.hitsTaken
        var penalty = 0
        if 2 * driver.hitsTaken >= driver.hits, 2 * (driver.hits - before) < driver.hits { penalty += 1 }
        if 3 * left <= driver.hits, 3 * before > driver.hits { penalty += 1 }
        driver.modifier -= penalty
        driver.currentModifier -= penalty
        chariots[i].stats.driver = driver
        events.append(.wounded(chariots[i].faction, hitsLeft: left, modifier: driver.modifier))
        if left <= 0 {
            flip(i, .driverDown)
            return false
        }
        return true
    }

    /// 9.5.4, 9.5.5, 9.5.6: each damaged car loses boxes on the wheel nearest the other.
    mutating func ramCar(_ ai: Int, _ di: Int, _ attack: Attack, dice: inout some Dice) {
        let total = roll(3, &dice) + attackModifier(ai, attack) - defenceModifier(di)
        let result = CarDamageTable.result(total: total)
        events.append(.carRam(chariots[ai].faction, total: total, result: result))
        if result == .defender || result == .both {
            damageWheel(di, left: attack.side == .inside, opponent: ai, dice: &dice)
        }
        if result == .attacker || result == .both {
            damageWheel(ai, left: attack.side == .outside, opponent: di, dice: &dice)
        }
    }

    mutating func damageWheel(_ i: Int, left: Bool, opponent: Int, dice: inout some Dice) {
        guard chariots[i].status == .racing else { return }
        let roll = roll(2, &dice) + chariots[opponent].stats.car.type.opponentDamageModifier
        let points = WheelDamageChart.points(roll: roll)
        if left { chariots[i].stats.car.leftWheelDamage += points } else { chariots[i].stats.car.rightWheelDamage += points }
        events.append(.wheelDamaged(chariots[i].faction, left: left, roll: roll, points: points))
        let damage = left ? chariots[i].stats.car.leftWheelDamage : chariots[i].stats.car.rightWheelDamage
        if damage >= Car.wheelBoxes {
            flip(i, .wheel)
        } else if points >= 2 {
            // 7.4: two or more points in one ram call for an immediate check.
            _ = wheelCheck(i, left: left, dice: &dice)
        }
    }

    /// 9.4.3 S, 9.3.1.2: a forced or defensive move to the inside of a corner over its safe
    /// speed strains at once.
    mutating func forcedInsideStrain(_ i: Int, dice: inout some Dice) {
        let c = chariots[i]
        let corner = [c.team, c.car].map(track.square).filter { $0.safeSpeed != nil }
        let speed = movingSpeed(c)
        guard let square = corner.min(by: { $0.safeSpeed! < $1.safeSpeed! }), speed > square.safeSpeed! else { return }
        if c.stats.team.endurance <= 0 {
            flip(i, .exhaustedInCorner)
            return
        }
        let points = speed - square.safeSpeed!
        loseEndurance(i, points)
        strainCheck(i, StrainCheck(square: square.id, points: points, enduranceLost: points), dice: &dice)
    }
}
