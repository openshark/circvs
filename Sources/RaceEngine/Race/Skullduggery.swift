/// 24: the underhanded devices, resolved against the target's security (25).
public enum Device: String, Codable, Sendable, CaseIterable {
    /// 24.3.2.1
    case noAttack
    /// 24.3.2.2
    case slow
    /// 24.4
    case drug
    /// 24.5
    case sabotage
}

public struct FoulPlay: Codable, Sendable, Hashable {
    public var device: Device
    public var target: Faction
    public var by: PlayerID
    public var spent: Int
    public var security: Int
    /// The one die, where the device rolls.
    public var roll: Int?
    /// Speed lost, injury points or wheel damage; for a no-attack bribe, 1 when it took.
    public var effect: Int
    /// Horses hurt (drugs), one-based.
    public var horses: [Int]?
    /// The wheel (sabotage).
    public var left: Bool?
}

extension Race {
    /// 24.3.2: one die; it takes on a roll that times 500 doesn't exceed the net bribe.
    public mutating func bribe(_ target: Faction, _ device: Device, by player: PlayerID, spent: Int, security: Int,
                               protecting: Set<Faction>, dice: inout some Dice) {
        precondition(device == .noAttack || device == .slow)
        let i = index(of: target)
        let net = spent - security
        var play = FoulPlay(device: device, target: target, by: player, spent: spent, security: security, effect: 0)
        if net >= 500, chariots[i].status == .racing {
            let roll = roll(1, &dice)
            play.roll = roll
            if roll * 500 <= net {
                if device == .slow {
                    play.effect = min(net, 3_000) / 500
                    chariots[i].stats.team.bribed = (chariots[i].stats.team.bribed ?? 0) + play.effect
                } else {
                    play.effect = 1
                    chariots[i].wontAttack = Array(Set(chariots[i].wontAttack ?? []).union(protecting)).sorted()
                }
            }
        }
        events.append(.foulPlay(play))
        guard play.effect > 0, var phase = currentPhase, phase.faction == target else { return }
        if device == .noAttack, let attack = phase.pendingAttack, protecting.contains(attack.defender) {
            phase.pendingAttack = nil
            stage = .moving(phase)
        }
        if device == .slow { capSpeed(i, to: min(chariots[i].stats.maximumTurnSpeed, phase.turnSpeed + phase.strainAdded), for: .bribe) }
    }

    /// 24.4.2: an injury point for each full 500 over security, on the drugger's horses in turn.
    public mutating func drug(_ target: Faction, by player: PlayerID, spent: Int, security: Int, horses: [Int]) {
        let i = index(of: target)
        let points = max(spent - security, 0) / 500
        var hurt = Array(repeating: 0, count: chariots[i].stats.team.horses.count)
        let order = horses.filter(hurt.indices.contains)
        if points > 0, !order.isEmpty {
            for n in 0..<points { hurt[order[n % order.count]] += 1 }
        }
        events.append(.foulPlay(FoulPlay(device: .drug, target: target, by: player, spent: spent, security: security, effect: points,
                                         horses: hurt.indices.filter { hurt[$0] > 0 }.map { $0 + 1 })))
        for (h, n) in hurt.enumerated() where n > 0 {
            let before = chariots[i].stats.team.horses[h].damage
            hurtHorse(i, horse: h, points: n, roll: 0, announce: false)
            let applied = chariots[i].stats.team.horses[h].damage - before
            chariots[i].stats.team.horses[h].drugged = (chariots[i].stats.team.horses[h].drugged ?? 0) + applied
        }
    }

    /// 24.5: one die times 100 must not exceed what was spent over security; then two points on the
    /// chosen wheel, and one more for each further 1,000.
    public mutating func sabotage(_ target: Faction, by player: PlayerID, spent: Int, security: Int, left: Bool, dice: inout some Dice) {
        let i = index(of: target)
        let net = spent - security
        var play = FoulPlay(device: .sabotage, target: target, by: player, spent: spent, security: security, effect: 0, left: left)
        if net >= 100 {
            let roll = roll(1, &dice)
            play.roll = roll
            if roll * 100 <= net { play.effect = 2 + (net - 100) / 1_000 }
        }
        events.append(.foulPlay(play))
        guard play.effect > 0, chariots[i].status == .racing else { return }
        if left { chariots[i].stats.car.leftWheelDamage += play.effect } else { chariots[i].stats.car.rightWheelDamage += play.effect }
        if chariots[i].stats.car.damage(left: left) >= chariots[i].stats.car.boxes(left: left) { flip(i, .wheel) }
    }

    /// 24.3.2.1: attacking the bribed driver calls the bribe off.
    mutating func breakBribe(attacker: Faction, defender: Faction) {
        let d = index(of: defender)
        guard let protected = chariots[d].wontAttack, protected.contains(attacker) else { return }
        let briber = chariot(attacker).owner
        let left = protected.filter { chariot($0).owner != briber }
        chariots[d].wontAttack = left.isEmpty ? nil : left
        events.append(.bribeOff(defender, by: attacker))
    }
}
