/// One line of what a phase's MFs went on. With `remaining`, a phase's lines always add up to the MFs it started with.
/// One of `action`, `attack`, `weapon` or `lost` says what it was.
public struct MFSpend: Codable, Sendable, Hashable {
    public var mfs: Int
    public var action: MoveAction?
    /// Where the action landed.
    public var square: SquareID?
    public var attack: AttackKind?
    public var weapon: Weapon?
    public var defender: Faction?
    public var target: AttackTarget?
    public var approach: Approach?
    public var lost: MFLoss?

    init(_ mfs: Int, action: MoveAction, square: SquareID) {
        self.mfs = mfs
        self.action = action
        self.square = square
    }

    init(_ mfs: Int, attack: Attack) {
        self.mfs = mfs
        self.attack = attack.kind
        defender = attack.defender
        target = attack.target
        approach = attack.approach
    }

    init(_ mfs: Int, weapon: Weapon, defender: Faction, target: AttackTarget) {
        self.mfs = mfs
        self.weapon = weapon
        self.defender = defender
        self.target = target
    }

    init(_ mfs: Int, lost: MFLoss) {
        self.mfs = mfs
        self.lost = lost
    }
}

/// Why MFs went without being used.
public enum MFLoss: String, Codable, Sendable {
    /// 7.3.3 J.
    case jostle
    /// 9.5.1, 9.5.2.
    case horseInjury
    /// 17.4.
    case ranDown
    /// 24.4.1.
    case bribe
    /// 6.7.4.
    case stuck
}

/// A part of the MFs a phase starts with. The parts add up to it.
public struct MFSource: Codable, Sendable, Hashable {
    public enum Reason: String, Codable, Sendable {
        /// The Turn Speed written.
        case turnSpeed
        /// Injuries since it was written lowered the maximum (9.5.1, 9.4.3).
        case injuries
        /// Evading, a forced ram and the like, owed since the last phase.
        case owed
        case blinded, standingStart, cutFree, whip, lash
    }

    public var reason: Reason
    public var mfs: Int
}

extension MovementPhase {
    /// Books what changed the starting MFs since the last source.
    mutating func book(_ reason: MFSource.Reason, now: Int) {
        let change = now - (sources ?? []).reduce(0) { $0 + $1.mfs }
        if change != 0 || reason == .turnSpeed { sources = (sources ?? []) + [MFSource(reason: reason, mfs: change)] }
    }

    mutating func record(_ spend: MFSpend) {
        if spend.mfs > 0 { ledger = (ledger ?? []) + [spend] }
    }
}
