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

/// Where the course crosses itself, a chariot on the other way can be directly behind the
/// defender's car or directly ahead of its team (28).
public enum Approach: String, Codable, Sendable {
    case rear, front
}

/// 28.2: the defender of a ram to the rear picks where its damage lands.
public enum RearDamage: String, Codable, Sendable {
    case leftWheel, rightWheel, driver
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
    public var approach: Approach? = nil
    /// 12.4: a falling wreck, with no driver behind it.
    public var fromWreck: Bool? = nil
}

public struct AttackOption: Codable, Sendable, Hashable {
    public var defender: Faction
    public var target: AttackTarget
    public var side: Track.Side
    public var kinds: [AttackKind]
    public var approach: Approach? = nil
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
        let bribed = Set(a.wontAttack ?? [])
        for d in onTrack where d.faction != a.faction && d.status == .runaway && !bribed.contains(d.faction) {
            // 16.5: the only attack a team makes, from the dragged driver's own square;
            // 16.7: from directly behind the empty car he lies on.
            let ramFrom = d.emptyCar == true ? track.square(d.car).previous : d.car
            if d.dragging == true, let ramFrom, track.cell(a.team) == track.cell(ramFrom) {
                options.append(AttackOption(defender: d.faction, target: .car, side: .outside, kinds: [.ram]))
            }
            // 15.2.5: only the team, by lash or ram.
            let relation = track.relation(of: a.car, to: d.team)
            guard relation == .parallel || relation == .partiallyAhead else { continue }
            let side: Track.Side = track.square(a.car).lane < track.square(d.team).lane ? .inside : .outside
            options.append(AttackOption(defender: d.faction, target: .team, side: side, kinds: kinds))
        }
        for d in racing where d.faction != a.faction && !bribed.contains(d.faction) {
            for (target, square) in [(AttackTarget.team, d.team), (.car, d.car)] {
                let relation = track.relation(of: a.car, to: square)
                guard relation == .parallel || relation == .partiallyAhead else { continue }
                let side: Track.Side = track.square(a.car).lane < track.square(square).lane ? .inside : .outside
                if target == .team, fallenSides(d).contains(side) { continue }
                options.append(AttackOption(defender: d.faction, target: target, side: side, kinds: kinds))
            }
            guard let twin = track.square(a.car).coincident else { continue }
            if twin == track.square(d.car).previous {
                options.append(AttackOption(defender: d.faction, target: .car, side: .outside, kinds: [.ram], approach: .rear))
            }
            if twin == track.square(d.team).next {
                options.append(AttackOption(defender: d.faction, target: .team, side: .outside, kinds: kinds, approach: .front))
            }
        }
        return options
    }

    public mutating func attack(_ defender: Faction, kind: AttackKind, target: AttackTarget, approach: Approach? = nil) throws {
        guard var phase = currentPhase else { throw Failure.wrongStage }
        if phase.pendingAttack != nil { throw Failure.attackPending }
        guard let option = attackOptions().first(where: { $0.defender == defender && $0.target == target && $0.approach == approach }),
              option.kinds.contains(kind) else { throw Failure.cannotAttack }
        let a = chariot(phase.faction)
        phase.remaining -= 1
        phase.used += 1
        phase.attackedFrom.append(a.car)
        let attack = Attack(attacker: a.faction, defender: defender, kind: kind, target: target, side: option.side,
                            fromAhead: approach == .front, approach: approach)
        phase.record(MFSpend(1, attack: attack))
        phase.pendingAttack = attack
        swerves = [:]
        stage = .moving(phase)
        // A team that can't leave its line has nothing to pick.
        if showdown != nil, !canSwerve(defender) { swerves[defender] = .stay }
        events.append(.attacked(attack))
        breakBribe(attacker: a.faction, defender: defender)
    }

    /// 9.6: a forced move into another chariot becomes a ram attack.
    mutating func announceInvoluntary(_ attack: Attack) {
        guard var phase = currentPhase else { return }
        if attack.target == .team, fallenSides(chariot(attack.defender)).contains(attack.side), attack.approach == nil { return }
        phase.pendingAttack = attack
        stage = .moving(phase)
        events.append(.attacked(attack))
    }

    /// 9.5.2: a fallen horse shields its side of the team until cut free.
    func fallenSides(_ c: RaceChariot) -> Set<Track.Side> {
        let horses = c.stats.team.horses
        var sides = Set<Track.Side>()
        for side in [Track.Side.inside, .outside] {
            let horse = track.isLeft(side, at: c.team) ? horses.first : horses.last
            if horse?.isDead == true { sides.insert(side) }
        }
        return sides
    }

    // MARK: Defending

    /// 9.3: hold always; brake or evade only if the move itself would be possible. A head-on ram has picks instead: see `showdown`.
    public func defenceOptions() -> [Defence] {
        if showdown != nil { return [] }
        guard let attack = currentPhase?.pendingAttack ?? pendingWreckRam else { return [] }
        let d = chariot(attack.defender)
        // 15.2.3, 16.5: a runaway is never braked; its dragged driver takes what comes.
        if d.status == .runaway {
            return attack.target == .car || evadeSide(d, attack) == nil ? [.hold] : [.hold, .evade]
        }
        guard d.cutFreeTurn != turn, !d.stats.team.hasDeadHorse else { return [.hold] }
        var options: [Defence] = [.hold]
        // 28.1: no braking back into a chariot behind.
        if attack.approach != .rear, brakeLanding(d) != nil { options.append(.brake) }
        let blind = attack.fromWreck != true && d.stats.driver.blindLeft == track.isLeft(attack.side, at: d.car)
        if evadeSide(d, attack) != nil, !blind { options.append(.evade) }
        return options
    }

    /// Away from a side attacker; from a crossing attack or a falling wreck either way, outside first as it is cheaper.
    /// Where both ways cost the same, on neutral ground, the defender may pick: both are listed.
    func evadeSides(_ c: RaceChariot, _ attack: Attack) -> [Track.Side] {
        let sides: [Track.Side] = attack.approach == nil && attack.fromWreck != true ? [attack.side.opposite] : [.outside, .inside]
        let open = sides.compactMap { side in evadeLanding(c, side: side).map { (side, track.cost(of: .laneChange(side), to: $0.team)) } }
        guard let first = open.first else { return [] }
        return open.filter { $0.1 == first.1 }.map(\.0)
    }

    func evadeSide(_ c: RaceChariot, _ attack: Attack, picked: Track.Side? = nil) -> Track.Side? {
        let sides = evadeSides(c, attack)
        return picked.flatMap { sides.contains($0) ? $0 : nil } ?? sides.first
    }

    /// The ways the defender may evade the attack it faces, when it can evade at all.
    public func evadeOptions() -> [Track.Side] {
        guard let attack = currentPhase?.pendingAttack ?? pendingWreckRam, defenceOptions().contains(.evade) else { return [] }
        return evadeSides(chariot(attack.defender), attack)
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
              let car = carSquare(behind: target, from: c), !isOccupied(target.id, ignoring: c.faction), !isOccupied(car, ignoring: c.faction)
        else { return nil }
        if side == .inside {
            if !track.isNeutral(target.id), (c.noInsideThroughTurn ?? 0) >= turn { return nil }
            // 9.3.1.2: an inside evasion over the safe speed strains; not if straining is barred.
            let overSafe = [target.id, car].compactMap { safeSpeed(track.square($0)) }.contains { $0 < movingSpeed(c) }
            if overSafe, isStrainBanned(c.faction) || c.stats.team.endurance <= 0 { return nil }
        }
        return (target.id, car)
    }

    /// The speed a forced or defensive inside move is judged at (9.3.1.2, 9.4.3 S).
    func movingSpeed(_ c: RaceChariot) -> Int {
        if let phase = currentPhase, phase.faction == c.faction { return phase.strainSpeed }
        return c.lastSpeed
    }

    /// `horse`: the defender's pick when rammed from directly ahead (9.6.1, 28.5).
    /// `side`: the way to evade, where `evadeOptions` offers both.
    public mutating func defend(_ defence: Defence, side: Track.Side? = nil, horse: Int? = nil, rearDamage: RearDamage? = nil,
                                dice: inout some Dice) throws {
        if currentPhase?.pendingAttack == nil, pendingWreckRam != nil {
            try defendWreck(defence, side: side, horse: horse, dice: &dice)
            return
        }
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
            // 28.1.1: evading an attack from behind is harder; the other rolls are not.
            let rearEvade = defence == .evade && attack.approach == .rear ? -2 : 0
            let dt = roll(2, &dice) + defenceModifier(di) + rearEvade
            avoided = dt >= at
            events.append(.defended(attack.defender, defence, attackerTotal: at, defenderTotal: dt, succeeded: avoided))
            if avoided {
                if defence == .brake {
                    brakeBack(di)
                } else if let side = evadeSide(chariots[di], attack, picked: side) {
                    evade(di, side: side, dice: &dice)
                }
            }
        }
        if !avoided { resolve(attack, horse: horse, rearDamage: rearDamage, dice: &dice) }
        if let push = phase.pendingPush, currentPhase?.pendingAttack == nil { finishPush(push, dice: &dice) }
        if currentPhase?.faction == phase.faction { finishIfDone() }
    }

    func attackModifier(_ i: Int, _ attack: Attack) -> Int {
        attack.fromWreck == true ? 0 : chariots[i].stats.driver.currentModifier + attack.modifierPenalty
    }

    /// 9.5.2: a chariot that must cut a horse free defends at CDM 0 unless already negative.
    func defenceModifier(_ i: Int) -> Int {
        // 15.2.5, 16.5: no driver in charge.
        if chariots[i].status == .runaway { return 0 }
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
        guard let (team, landing) = evadeLanding(chariots[i], side: side) else { return }
        let alone = chariots[i].status == .runaway && !chariots[i].trailing
        let car = alone ? team : landing
        chariots[i].team = team
        chariots[i].car = car
        chariots[i].pendingDrag?.trail?.append(car)
        let cost = track.cost(of: .laneChange(side), to: team)
        chariots[i].next.speedLoss += cost
        chariots[i].next.evaded = (chariots[i].next.evaded ?? 0) + cost
        events.append(.evaded(chariots[i].faction, team: team, car: car))
        if passedMarker(i) { return }
        // 15.2.4: a runaway has no car to strain.
        // Ruling 7.2.1 (ttt, 2026-12-18): an evade's check doesn't stand for the lane's own check.
        if side == .inside, chariots[i].status == .racing { forcedInsideStrain(i, marksLane: false, dice: &dice) }
    }

    // MARK: Resolving

    mutating func resolve(_ attack: Attack, horse: Int?, rearDamage: RearDamage? = nil, dice: inout some Dice) {
        resolvingAttack = true
        strike(attack, horse: horse, rearDamage: rearDamage, dice: &dice)
        resolvingAttack = false
        if let mover = currentPhase?.faction, [.flipped, .runaway].contains(chariot(mover).status) { endFlippedPhase() }
    }

    private mutating func strike(_ attack: Attack, horse: Int?, rearDamage: RearDamage?, dice: inout some Dice) {
        let ai = index(of: attack.attacker), di = index(of: attack.defender)
        if chariots[di].status == .runaway, attack.target == .car {
            // Ruling (16.7): a wreck falling on an empty car with no driver on it does nothing.
            if chariots[di].dragging == true { ramDraggedDriver(ai, di, dice: &dice) }
            return
        }
        // Defers run last first: a runaway felled by this ram stops before the spear slips.
        defer {
            if attack.kind == .ram {
                _ = spearSlip(ai, dice: &dice)
                _ = spearSlip(di, dice: &dice)
            }
        }
        defer { runawayDown(di) }
        switch (attack.kind, attack.target) {
        case (.lash, .team) where attack.approach == .front: lashFront(ai, di, attack, dice: &dice)
        case (.lash, .team): lashTeam(ai, di, attack, dice: &dice)
        case (.lash, .car): lashDriver(ai, di, attack, dice: &dice)
        case (.ram, .team):
            let horses = chariots[di].stats.team.horses
            let nearest = track.isLeft(attack.side, at: chariots[di].team) ? 0 : horses.count - 1
            let pick = attack.fromAhead ? aheadHorse(di, choice: horse, dice: &dice) : nil
            // Rulings 27.1.2c: blades cut only side-on, so not from the car ahead or a falling wreck.
            let sideOn = attack.fromWreck != true && !attack.fromAhead
            let blades = sideOn ? chariots[ai].stats.car.bladeBonus(left: track.isLeft(attack.side.opposite, at: chariots[ai].car)) : 0
            injureHorse(di, horse: pick ?? nearest, modifier: chariots[ai].stats.car.type.opponentDamageModifier + blades, critical: true, dice: &dice)
        case (.ram, .car) where attack.approach == .rear: ramRear(ai, di, attack, pick: rearDamage, dice: &dice)
        case (.ram, .car): ramCar(ai, di, attack, dice: &dice)
        }
    }

    /// 6.7.4, 12.4: the horse a ram from ahead hits. By the book the defender picks; otherwise
    /// (ruling, ttt 2026-12-21) one of the living horses at random. Nil falls back to the nearest.
    mutating func aheadHorse(_ di: Int, choice: Int?, dice: inout some Dice) -> Int? {
        let horses = chariots[di].stats.team.horses
        guard randomRamHorse == true else { return choice.flatMap { horses.indices.contains($0) ? $0 : nil } }
        let living = horses.indices.filter { !horses[$0].isDead }
        return living.isEmpty ? nil : living[dice.next(below: living.count)]
    }

    /// 28.3: a lash in the horses' faces is no strain; if it lands, they rear, and the driver
    /// keeps the car upright only with 5 dice + CDM over this turn's MFs.
    mutating func lashFront(_ ai: Int, _ di: Int, _ attack: Attack, dice: inout some Dice) {
        let at = roll(1, &dice) + attackModifier(ai, attack)
        let dt = roll(1, &dice) + defenceModifier(di)
        let faction = chariots[di].faction
        events.append(.lashedTeam(faction, attackerTotal: at, defenderTotal: dt, enduranceLost: 0, boost: 0, forced: false))
        guard at > dt else { return }
        let speed = turnMovement(chariots[di])
        let total = roll(5, &dice) + chariots[di].stats.driver.currentModifier
        let upright = total > speed
        events.append(.reared(faction, total: total, speed: speed, flipped: !upright))
        if !upright { flip(di, .reared) }
    }

    /// The defender's MFs for this turn: its move if made, else what it wrote.
    func turnMovement(_ c: RaceChariot) -> Int {
        let moved = (order.firstIndex(of: c.faction) ?? .max) < (order.firstIndex(of: currentPhase?.faction ?? c.faction) ?? 0)
        return moved ? c.lastSpeed : orders[c.faction] ?? c.lastSpeed
    }

    /// 28.2: a car ram from behind; the defender puts its damage on either wheel or the driver.
    mutating func ramRear(_ ai: Int, _ di: Int, _ attack: Attack, pick: RearDamage?, dice: inout some Dice) {
        let total = roll(3, &dice) + attackModifier(ai, attack) - defenceModifier(di)
        let result = CarDamageTable.result(total: total)
        events.append(.carRam(chariots[ai].faction, total: total, result: result))
        // The defender's damage first, as in a side ram.
        if result == .defender || result == .both {
            let car = chariots[di].stats.car
            switch pick ?? (car.leftWheelDamage <= car.rightWheelDamage ? .leftWheel : .rightWheel) {
            case .leftWheel: damageWheel(di, left: true, opponent: ai, dice: &dice)
            case .rightWheel: damageWheel(di, left: false, opponent: ai, dice: &dice)
            case .driver:
                let roll = roll(2, &dice) + chariots[ai].stats.car.type.opponentDamageModifier
                let points = WheelDamageChart.points(roll: roll)
                events.append(.driverHit(chariots[di].faction, roll: roll, points: points))
                for _ in 0..<points where chariots[di].status == .racing { _ = wound(di) }
            }
        }
        if result == .attacker || result == .both {
            damageWheel(ai, left: track.isLeft(rearRamSide(ai, di), at: chariots[ai].car), opponent: di, dice: &dice)
        }
    }

    /// The attacker's side facing the defender's car, across the attacker's own lanes.
    func rearRamSide(_ ai: Int, _ di: Int) -> Track.Side {
        let here = track.square(chariots[ai].car), ahead = track.square(chariots[di].car)
        if let shared = ahead.coincident { return track.square(shared).lane < here.lane ? .inside : .outside }
        // The defender's car is just out of the crossing: it lies opposite the shared square behind the attacker's.
        let back = here.coincident.flatMap { track.square($0).previous }.flatMap { track.square($0).coincident }
        return back.map { track.square($0).lane < here.lane ? .outside : .inside } ?? .inside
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
        let driver = chariots[ai].stats.driver
        let reach = driver.hasWhip && driver.longWhip == true ? 2 : 0
        let factor = min(LashFactorChart.factor(attacker: at, defender: dt) + reach, LashFactorChart.factors.upperBound)
        resolveLash(ai, di, attack, factor: factor, at: at, dt: dt, dice: &dice)
    }

    mutating func resolveLash(_ ai: Int, _ di: Int, _ attack: Attack, factor: Int, at: Int, dt: Int, dice: inout some Dice) {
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
            if ruleset == .advanced { criticalHit(ai, di, attack, factor: factor, at: at, dt: dt, dice: &dice) }
        case .whipGrabbed:
            chariots[ai].stats.driver.hasWhip = false
            let kept = !chariots[di].stats.driver.hasWhip
            if kept {
                chariots[di].stats.driver.hasWhip = true
                chariots[di].stats.driver.longWhip = chariots[ai].stats.driver.longWhip
            }
            events.append(.whipGrabbed(chariots[ai].faction, keptBy: kept ? faction : nil))
        }
    }

    /// 13.1.
    mutating func criticalHit(_ ai: Int, _ di: Int, _ attack: Attack, factor: Int, at: Int, dt: Int, dice: inout some Dice) {
        let roll = roll(2, &dice)
        let result = CriticalHitTable.result(roll: roll)
        events.append(.criticalHit(chariots[di].faction, roll: roll, result: result))
        switch result {
        case .pulledOut:
            chariots[ai].stats.driver.hasWhip = false
            flip(di, .pulledOut)
        case .severeWound:
            chariots[di].stats.driver.modifier -= 1
            chariots[di].stats.driver.currentModifier -= 1
        case .armWound:
            chariots[di].stats.driver.armWound = true
        case .eyeWound:
            chariots[di].stats.driver.blindLeft = track.isLeft(attack.side, at: chariots[di].car)
        case .surprise:
            if chariots[di].status == .racing {
                resolveLash(ai, di, attack, factor: max(factor - 1, LashFactorChart.factors.lowerBound), at: at, dt: dt, dice: &dice)
            }
        case .deepWound:
            _ = wound(di)
        case .none:
            break
        case .entangled:
            let at = self.roll(2, &dice) + chariots[ai].stats.driver.hitsLeft
            let dt = self.roll(2, &dice) + chariots[di].stats.driver.hitsLeft
            let loser = at > dt ? di : dt > at ? ai : nil
            events.append(.whipTangle(chariots[ai].faction, attackerTotal: at, defenderTotal: dt, pulledOut: loser.map { chariots[$0].faction }))
            chariots[ai].stats.driver.hasWhip = false
            if let loser { flip(loser, .pulledOut) }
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
        let before = Driver.woundPenalty(hits: driver.hits, taken: driver.hitsTaken)
        driver.hitsTaken += 1
        let left = driver.hits - driver.hitsTaken
        let penalty = Driver.woundPenalty(hits: driver.hits, taken: driver.hitsTaken) - before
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
        let defenderLeft = track.isLeft(attack.side, at: chariots[di].car)
        let attackerLeft = track.isLeft(attack.side.opposite, at: chariots[ai].car)
        if result == .defender || result == .both {
            let blades = attack.fromWreck == true ? 0 : chariots[ai].stats.car.bladeBonus(left: attackerLeft)
            damageWheel(di, left: defenderLeft, opponent: ai, blades: blades, dice: &dice)
        }
        if result == .attacker || result == .both {
            damageWheel(ai, left: attackerLeft, opponent: di, blades: chariots[di].stats.car.bladeBonus(left: defenderLeft), dice: &dice)
        }
    }

    mutating func damageWheel(_ i: Int, left: Bool, opponent: Int, blades: Int = 0, dice: inout some Dice) {
        guard chariots[i].status == .racing else { return }
        let roll = roll(2, &dice) + chariots[opponent].stats.car.type.opponentDamageModifier + blades
        let points = WheelDamageChart.points(roll: roll)
        if left { chariots[i].stats.car.leftWheelDamage += points } else { chariots[i].stats.car.rightWheelDamage += points }
        events.append(.wheelDamaged(chariots[i].faction, left: left, roll: roll, points: points))
        let damage = left ? chariots[i].stats.car.leftWheelDamage : chariots[i].stats.car.rightWheelDamage
        if damage >= chariots[i].stats.car.boxes(left: left) {
            flip(i, .wheel)
        } else if points >= 2 {
            // 7.4: two or more points in one ram call for an immediate check.
            _ = wheelCheck(i, left: left, dice: &dice)
        }
    }

    /// 9.4.3 S, 9.3.1.2: a forced or defensive move to the inside of a corner over its safe
    /// speed strains at once.
    mutating func forcedInsideStrain(_ i: Int, marksLane: Bool = true, dice: inout some Dice) {
        let c = chariots[i]
        let corner = [c.team, c.car].map(track.square).filter { $0.safeSpeed != nil }
        let speed = movingSpeed(c)
        guard let square = corner.min(by: { $0.safeSpeed! < $1.safeSpeed! }), let safe = safeSpeed(square), speed > safe else { return }
        if var phase = currentPhase, phase.faction == c.faction {
            // 7.2.2: only a safe speed below any checked this phase is checked again.
            guard safe < (phase.checkedSafeSpeed ?? .max) else { return }
            if marksLane {
                phase.checkedSafeSpeed = safe
                stage = .moving(phase)
            }
        }
        if c.stats.team.endurance <= 0 {
            flip(i, .exhaustedInCorner)
            return
        }
        let points = speed - safe
        loseEndurance(i, points)
        let own = currentPhase.flatMap { $0.faction == c.faction ? $0 : nil }
        strainCheck(i, StrainCheck(square: square.id, points: points, enduranceLost: points,
                                   detail: strainDetail(square, safe: safe, speed: speed, phase: own)), dice: &dice)
    }
}
