import RaceEngine

/// A choice the engine offered and then refused: a bug, as the offer and the check should agree.
struct Rejection: Encodable {
    var turn: Int
    var faction: String
    var event: Int
    var choice: String
    var error: String
}

/// Picks at random from whatever the engine offers, to reach code no sensible driver does.
/// It drives the race itself, as a person's client does, because `BotDriver` can't pick a horse or where rear damage lands.
final class ChaosSeat {
    /// Stands in on the seat's calm decisions, so some chaos chariots live to finish.
    static let calm = BotKind.veteran

    let faction: Faction
    private var roll: SeededDice
    /// Percent of decisions left to `calm`.
    private let calmness: Int
    private(set) var rejections: [Rejection] = []

    init(_ faction: Faction, seed: UInt64) {
        self.faction = faction
        roll = SeededDice(seed: seed &* 8 &+ UInt64(Faction.allCases.firstIndex(of: faction)!) &+ 0xC4A0_5B07)
        calmness = [0, 40, 70, 90][roll.next(below: 4)]
    }

    private func chance(_ percent: Int) -> Bool { roll.next(below: 100) < percent }
    private func pick<T>(_ list: [T]) -> T { list[roll.next(below: list.count)] }

    func prepare(_ setup: RaceSetup) -> Preparation {
        guard setup.detailed == true else { return pick(Preparation.allValid) }
        while true {
            let speeds = (0..<4).map { _ in pick(Array(Spec.horseSpeeds)) }.sorted(by: >)
            var spec = Spec(horses: [speeds[0], speeds[2], speeds[3], speeds[1]], driver: pick(Array(Spec.driverModifiers)),
                            hits: pick(Array(Spec.driverHits)), whip: pick([.none, .regular, .long]),
                            leftWheel: pick(Array(Spec.wheelBoxes)), rightWheel: pick(Array(Spec.wheelBoxes)),
                            endurance: pick(Array(Spec.endurances)),
                            leftBlades: pick([nil, nil, .regular, .long]), rightBlades: pick([nil, nil, .regular, .long]))
            if setup.weapons == true { spec = .armed(spec, dust: chance(40), knife: chance(40), spear: chance(40)) }
            if spec.isValid { return Preparation(detail: spec) }
        }
    }

    func order(_ race: Race) -> (speed: Int, strain: Bool) {
        if chance(calmness) { return Self.calm.driver.turnSpeed(race, for: faction) }
        let top = race.chariot(faction).stats.maximumTurnSpeed
        return (chance(50) ? top : roll.next(below: top + 1), chance(50))
    }

    /// True once the seat has acted; false leaves the decision to `calm`.
    func act(_ race: inout Race, _ decision: BotDecision, dice: inout some Dice) -> Bool {
        if decision == .orders || chance(calmness) { return false }
        switch decision {
        case .orders: return false
        case .start:
            let ordered = race.optionals.contains(.voluntaryStraining) && race.ruleset == .advanced
            let strain = !ordered && race.canStrain(faction) && !race.chariot(faction).stats.team.hasDeadHorse && chance(50)
            let boost = chance(50)
            return attempt(&race, "start strain \(strain) boost \(boost)") { try $0.beginMove(strain: strain, boost: boost, dice: &dice) }
        case .defend:
            // Dead horses too, as the client's list has them.
            let horses = race.chariot(faction).stats.team.horses.indices
            let horse = horses.isEmpty ? nil : pick(Array(horses))
            let defence = pick(race.defenceOptions()), rear = pick([RearDamage.leftWheel, .rightWheel, .driver])
            // One pick only where there is a choice, so other seeds keep their dice.
            let ways = race.evadeOptions(), side = ways.count > 1 ? pick(ways) : nil
            return attempt(&race, "defence \(defence) horse \(horse ?? -1) rear \(rear)") {
                try $0.defend(defence, side: side, horse: horse, rearDamage: rear, dice: &dice)
            }
        case .swerve:
            let way = race.canSwerve(faction) ? pick(Swerve.allCases) : .stay
            return attempt(&race, "showdown \(way)") { try $0.pickSwerve(way, for: faction, by: $0.chariot(faction).owner, dice: &dice) }
        case .move:
            return move(&race, dice: &dice)
        case .cutLoose:
            let cut = chance(50)
            return attempt(&race, "cut loose \(cut)") { try $0.chooseCutLoose(cut, for: faction, by: $0.chariot(faction).owner, dice: &dice) }
        case .footMove:
            guard let d = race.footDriverDue(faction) else { return false }
            // A random walk, sometimes one step too many or a reversal along the wall, as a client could send.
            var path: [SquareID] = [], at = d.square
            for _ in 0..<(race.footSteps(faction) + (chance(10) ? 1 : 0)) {
                let options = race.footStepOptions(from: at, heading: chance(10) ? nil : d.wallHeading)
                guard !options.isEmpty, chance(85) else { break }
                at = pick(options)
                path.append(at)
            }
            guard race.isLegalFootPath(path, for: d) else {
                // Deliberately bad: the engine must refuse it, which is no failure.
                if (try? race.sendOnFoot(path, for: faction, by: race.chariot(faction).owner, dice: &dice)) != nil {
                    rejections.append(Rejection(turn: race.turn, faction: faction.rawValue, event: race.events.count, choice: "on foot \(path)", error: "illegal path accepted"))
                    return true
                }
                return false
            }
            return attempt(&race, "on foot \(path)") { try $0.sendOnFoot(path, for: faction, by: $0.chariot(faction).owner, dice: &dice) }
        }
    }

    private enum Choice { case step(MoveAction), attack(AttackOption, AttackKind), weapon(WeaponOption) }

    private func move(_ race: inout Race, dice: inout some Dice) -> Bool {
        let legal = race.legalActions()
        var choices = legal.filter { if case .brake = $0 { false } else { true } }.map(Choice.step)
        // One entry for braking, or it would swamp the rest at high speed.
        let brakes = legal.filter { if case .brake = $0 { true } else { false } }
        if !brakes.isEmpty { choices.append(.step(pick(brakes))) }
        choices += race.attackOptions().flatMap { o in o.kinds.map { .attack(o, $0) } }
        choices += race.weaponOptions().map(Choice.weapon)
        guard !choices.isEmpty else { return false }
        switch pick(choices) {
        case .step(let action):
            return attempt(&race, "step \(action)") { try $0.commit([action], dice: &dice) }
        case .attack(let o, let kind):
            return attempt(&race, "\(kind) \(o)") { try $0.attack(o.defender, kind: kind, target: o.target, approach: o.approach) }
        case .weapon(let o):
            return attempt(&race, "throw \(o)") { try $0.useWeapon(o.weapon, at: o.defender, target: o.target, dice: &dice) }
        }
    }

    private func attempt(_ race: inout Race, _ choice: String, _ act: (inout Race) throws -> Void) -> Bool {
        do {
            try act(&race)
            return true
        } catch {
            rejections.append(Rejection(turn: race.turn, faction: faction.rawValue, event: race.events.count, choice: choice, error: "\(error)"))
            return false
        }
    }
}

/// `Race.play`, with chaos seats choosing for themselves.
func playWild(_ race: inout Race, wild: [Faction: ChaosSeat], bots: [Faction: LoggedDriver], orders: OrderLog, dice: inout RecordingDice) throws {
    let others = bots.filter { wild[$0.key] == nil }
    for _ in 0..<20_000 {
        guard race.stage != .over else { return }
        if race.stage == .orders, race.pendingWreckRam == nil, !race.awaitingDriverChoice {
            for f in race.awaitingOrders {
                guard let seat = wild[f] else { continue }
                let (speed, strain) = seat.order(race)
                try race.submitTurnSpeed(speed, for: f, by: race.chariot(f).owner, strain: strain)
                orders.add(WrittenSpeed(turn: race.turn, faction: f.rawValue, speed: speed))
            }
            try race.play(bots: others, dice: &dice, limit: 1)
            continue
        }
        guard let (f, decision) = race.nextDecision else { return }
        if let seat = wild[f], seat.act(&race, decision, dice: &dice) {
            race.landFallingWrecks(dice: &dice)
        } else {
            try race.play(bots: [f: bots[f]!], dice: &dice, limit: 1)
        }
    }
}
