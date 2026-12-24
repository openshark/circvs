/// Every choice a player makes in a race, so code can drive a seat. A new bot, scripted or
/// AI-guided, only implements this; `Race.play(bots:dice:)` asks it whenever its chariot is up.
public protocol BotDriver: Sendable {
    func prepare(_ setup: RaceSetup, for faction: Faction) -> Preparation
    func turnSpeed(_ race: Race, for faction: Faction) -> (speed: Int, strain: Bool)
    func start(_ race: Race, for faction: Faction) -> (strain: Bool, boost: Bool)
    func move(_ race: Race, for faction: Faction) -> BotMove
    func defend(_ race: Race, for faction: Faction) -> Defence
    /// The percent chance it stays the course in a head-on showdown rather than swerve.
    func courage(_ race: Race, for faction: Faction) -> Int
    /// 16.2: try to cut free (true) or hang on.
    func cutLoose(_ race: Race, for faction: Faction) -> Bool
    /// 17.2: the squares the driver on foot runs through this end of turn.
    func footPath(_ race: Race, for faction: Faction) -> [SquareID]
}

public extension BotDriver {
    /// A timeout or stand-in never swerves.
    func courage(_ race: Race, for faction: Faction) -> Int { 100 }
    /// The automatic choice: always try.
    func cutLoose(_ race: Race, for faction: Faction) -> Bool { true }
    /// The automatic run for the nearer wall.
    func footPath(_ race: Race, for faction: Faction) -> [SquareID] {
        race.footDrivers.first { $0.faction == faction }.map(race.autoFootPath) ?? []
    }
}

public enum BotMove: Sendable, Hashable {
    /// Tried in order; the first legal one is taken.
    case steps([MoveAction])
    case attack(defender: Faction, kind: AttackKind, target: AttackTarget, approach: Approach?)
    case weapon(Weapon, defender: Faction, target: AttackTarget)
}

public enum BotKind: String, Codable, Sendable, CaseIterable {
    case steady, brawler, veteran, daredevil
    /// Walk-away stand-ins, not offered when adding a bot.
    case holding, coasting
    /// 11.3, 11.7: what a player's time running out does by the rules.
    case book

    public static let presets: [BotKind] = [.steady, .brawler, .veteran, .daredevil]

    public var name: String {
        switch self {
        case .steady: "Steady"
        case .brawler: "Brawler"
        case .veteran: "Veteran"
        case .daredevil: "Daredevil"
        case .holding: "Holding speed"
        case .coasting: "Coasting"
        case .book: "By the book"
        }
    }

    public var summary: String {
        switch self {
        case .steady: "Light car, heads for lane 6 when the way is clear and stays 2 under corner safe speeds. Doesn't whip or attack before its last two moves. Extra careful in the wet."
        case .brawler: "Heavy car, keeps its lane unless blocked, takes corners up to 2 over the safe speed, whips only within that or when it has no speed left, and attacks any driver it draws level with."
        case .veteran: "Light car, whips when no corner is in reach, and takes corners up to 2 over the safe speed. Lashes rivals' horses into corners they are about to take near the limit, otherwise rams horses on the straights and lashes drivers in the corners."
        case .daredevil: "Normal car, flat out and whipping, takes corners up to 3 over the safe speed, and cuts to the inside lane in corners. Ignores the weather."
        case .holding: "Repeats its last Turn Speed in its lane."
        case .coasting: "Slows each turn and stays in its lane."
        case .book: "Repeats the last Turn Speed and drives straight ahead with no attacks; defences go uncontested."
        }
    }

    public var driver: any BotDriver {
        switch self {
        // Tuned for even wins with `SimRun probe`, oval and Figure 8; a change to one preset moves them all.
        case .steady:
            StyleBot(build: Preparation(driver: 2, car: .light, teamSpeed: 2, endurance: 0), lane: 6, wetMargin: 3, dryMargin: 2,
                     spec: Spec(horses: [6, 5, 5, 6], driver: 1, hits: 8, whip: .none, leftWheel: 8, rightWheel: 8, endurance: 20), wheelCaution: 4,
                     courage: 40)
        case .brawler:
            StyleBot(build: Preparation(driver: 0, car: .heavy, teamSpeed: 2, endurance: 0), lane: nil, whip: .always, attacks: .any, risk: 2,
                     spec: Spec(horses: [6, 5, 5, 6], driver: 1, hits: 8, whip: .none, leftWheel: 8, rightWheel: 8, endurance: 20), wheelCaution: 4,
                     armedSpec: .armed(Spec(horses: [7, 5, 5, 6], driver: 1, hits: 2, whip: .none, leftWheel: 6, rightWheel: 6, endurance: 20),
                                       spear: true), courage: 70)
        case .veteran:
            StyleBot(build: Preparation(driver: 2, car: .light, teamSpeed: 1, endurance: 1), lane: nil, whip: .straights, attacks: .tactical, risk: 2, wheelCaution: 4,
                     armedSpec: Spec(horses: [6, 5, 4, 5], driver: 1, hits: 4, whip: .long, leftWheel: 8, rightWheel: 8, endurance: 20), courage: 50)
        case .daredevil:
            StyleBot(build: Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), lane: nil, whip: .always, risk: 3, cutsInside: true, ignoresWeather: true,
                     spec: Spec(horses: [6, 4, 4, 5], driver: 1, hits: 6, whip: .regular, leftWheel: 8, rightWheel: 8, endurance: 30),
                     armedSpec: .armed(Spec(horses: [6, 5, 4, 5], driver: 1, hits: 4, whip: .regular, leftWheel: 8, rightWheel: 6, endurance: 20),
                                       dust: true, knife: true), courage: 65)
        case .holding: StyleBot(build: .walkAway, lane: nil, speed: .hold, avoidsTraffic: false, sprints: false)
        case .coasting: StyleBot(build: .walkAway, lane: nil, speed: .coast, avoidsTraffic: false, sprints: false)
        case .book: StyleBot(build: .walkAway, lane: nil, risk: nil, speed: .hold, contest: false, throwsWeapons: false, byTheBook: true, avoidsTraffic: false, sprints: false)
        }
    }
}

extension Preparation {
    static let walkAway = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
}

extension BotKind {
    public var build: Preparation { (driver as? StyleBot)?.build ?? .walkAway }

    /// Who takes a timed-out decision: 11.3 and 11.7 by the book, otherwise the player's pick.
    public static func onTimeout(_ kind: BotKind?, byTheBook: Bool) -> any BotDriver {
        byTheBook ? missedTurnSpeed : CornerCapped(base: kind?.driver ?? missedTurnSpeed)
    }

    /// Ruling (ttt, 2026-12-17): a timeout repeats a written 0 (11.7); a book walk-away stand-in never parks at 0.
    static let missedTurnSpeed = StyleBot(build: .walkAway, lane: nil, risk: nil, speed: .repeatLast, contest: false, throwsWeapons: false,
                                          byTheBook: true, avoidsTraffic: false, sprints: false)
}

/// Timeouts outside By the book (rulings.md, Timeouts).
struct CornerCapped: BotDriver {
    let base: any BotDriver

    func prepare(_ setup: RaceSetup, for faction: Faction) -> Preparation { base.prepare(setup, for: faction) }
    func start(_ race: Race, for faction: Faction) -> (strain: Bool, boost: Bool) { base.start(race, for: faction) }
    func move(_ race: Race, for faction: Faction) -> BotMove { base.move(race, for: faction) }
    func defend(_ race: Race, for faction: Faction) -> Defence { base.defend(race, for: faction) }

    func turnSpeed(_ race: Race, for faction: Faction) -> (speed: Int, strain: Bool) {
        let order = base.turnSpeed(race, for: faction)
        guard let cap = race.barredCornerSpeed(faction) else { return order }
        return (min(order.speed, cap), order.strain)
    }
}

extension RaceChariot {
    /// The next corner it enters is the finish.
    var onLastLeg: Bool { cornersEntered == LapMarkers.total - 1 && wrongWay != true }
}

extension Race {
    /// Lowest safe speed under a chariot barred from straining; nil if it may strain or is on a straight.
    public func barredCornerSpeed(_ faction: Faction) -> Int? {
        guard isStrainBanned(faction) else { return nil }
        let c = chariot(faction)
        return [c.team, c.car].compactMap { safeSpeed(track.square($0)) }.min()
    }
}

/// The presets: a few dials on one simple driver.
public struct StyleBot: BotDriver {
    public enum Whip: Sendable { case never, straights, always }
    public enum Attacks: Sendable { case never, any, tactical }
    public enum Speed: Sendable { case fast, hold, coast, repeatLast }

    /// The Preparation Point spend when the race does not use detailed specifications.
    var build: Preparation
    /// Preferred lane, 1 innermost; nil stays in the lane it is in.
    var lane: Int?
    var whip = Whip.never
    var attacks = Attacks.never
    /// Corner strain points it accepts over the safe speed; nil takes any.
    var risk: Int? = 0
    var speed = Speed.fast
    var cutsInside = false
    /// Judges corners and lane changes by the dry speeds and odds, and gets caught out.
    var ignoresWeather = false
    /// MFs its Turn Speed stays under the safe speed in the wet; in mud only until it is in the corner, or it falls too far behind.
    var wetMargin = 0
    /// The same in the dry.
    var dryMargin = 0
    /// False holds against every attack (no contest).
    var contest = true
    var throwsWeapons = true
    /// 11.3, ruling (ttt, 2026-12-18): blocked ahead, it sideslips outside if it can, else inside, never back onto a square this phase.
    var byTheBook = false
    /// Pulls out before it is stuck behind a chariot, and heads for its lane only when that way is clear (ttt, 2026-12-22).
    /// Off for the stand-ins that keep their lane.
    var avoidsTraffic = true
    /// Drives its last two moves to win, whatever its type (LastMoves.swift). Off for the stand-ins.
    var sprints = true
    /// The 27.1 build when the race uses detailed specifications. Measured: faster, flimsier builds wrecked more whipping bots.
    var spec = Spec(horses: [6, 5, 4, 5], driver: 1, hits: 6, whip: .regular, leftWheel: 8, rightWheel: 8, endurance: 25)

    /// Wheel damage at which it stays under 14 MFs, the speed that calls for a wheel check (7.4.1); nil never.
    var wheelCaution: Int?
    /// The 27.1 build when special weapons are allowed too; it carries the blades, long whip and weapons.
    var armedSpec: Spec?

    /// Below this endurance, whipping and corner risk stop: 8.4.1 flips an exhausted team in any corner over safe speed.
    static let reserve = 8
    /// Endurance a cautious temper keeps back on top of that before it whips.
    var extraReserve = 0
    /// Percent chance it stays the course in a head-on showdown; the stand-ins never swerve.
    var courage = 100
    /// A roll of six plus the corner risk must not empty the team mid-phase.
    var whipReserve: Int { max(Self.reserve, 7 + (risk ?? 0)) + extraReserve }

    /// The most it writes while it spares a damaged wheel: 14 calls for a wheel check (7.4.1).
    static let sparingSpeed = 13

    func nursing(_ c: RaceChariot) -> Bool {
        guard let wheelCaution else { return false }
        return max(c.stats.car.leftWheelDamage, c.stats.car.rightWheelDamage) >= wheelCaution
    }

    func risk(_ race: Race, _ faction: Faction) -> Int? {
        guard let risk else { return nil }
        // 7.3.3: a barred chariot can't corner over the safe speed, so any excess is braked off.
        if race.isStrainBanned(faction) { return 0 }
        let c = race.chariot(faction)
        guard c.stats.team.endurance >= Self.reserve else { return 0 }
        let rougher = race.strainRollBonus(c) - (ignoresWeather ? race.strainWeather(c) : 0)
        return Self.tolerated(risk, modifier: c.stats.driver.currentModifier, rougher: rougher)
    }

    /// The most points no likelier to go wrong on the rougher roll than `risk` is on the plain one.
    static func tolerated(_ risk: Int, modifier: Int, rougher: Int) -> Int {
        guard rougher > 0, risk > 0 else { return risk }
        func calm(_ points: Int, _ modifier: Int) -> Double { CornerStrainChart.odds(points: points, modifier: modifier)[.none] ?? 0 }
        let plain = calm(risk, modifier)
        return (1...risk).last { calm($0, modifier - rougher) >= plain } ?? 0
    }

    /// Nil takes any corner.
    func nerve(_ race: Race, _ faction: Faction) -> Nerve? {
        guard let risk = risk(race, faction) else { return nil }
        let c = race.chariot(faction)
        let usual = Nerve(over: risk - margin(race, c), sparesWheel: nursing(c))
        guard let finale = finale(race, faction) else { return usual }
        return lastNerve(race, faction, finale, usual: usual)
    }

    private func margin(_ race: Race, _ c: RaceChariot) -> Int {
        guard let w = race.weather, w.mud || w.raining else { return dryMargin }
        return w.mud && race.track.square(c.team).safeSpeed != nil ? 0 : wetMargin
    }

    private func isSafe(_ race: Race, _ c: RaceChariot, at speed: Int, ahead: Int) -> Bool {
        race.isSafe(c, at: speed, ahead: ahead, dry: ignoresWeather)
    }

    private func strainPoints(_ race: Race, _ action: MoveAction) -> Int {
        race.strainPoints(action, dry: ignoresWeather)
    }

    public func prepare(_ setup: RaceSetup, for faction: Faction) -> Preparation {
        guard setup.detailed == true else { return build }
        return Preparation(detail: setup.weapons == true ? armedSpec ?? spec : spec)
    }

    public func turnSpeed(_ race: Race, for faction: Faction) -> (speed: Int, strain: Bool) {
        let c = race.chariot(faction)
        let top = c.stats.maximumTurnSpeed
        let wanted: Int
        switch speed {
        case .fast: wanted = top
        case .hold:
            // 11.7: the last Turn Speed written, not the MFs used.
            let written = race.declared.last { $0.faction == faction }?.speed ?? 0
            wanted = written > 0 ? written : top
        case .repeatLast:
            wanted = race.declared.last { $0.faction == faction }?.speed ?? top
        case .coast: wanted = max(c.lastSpeed - 2, 2)
        }
        var s = min(wanted, top)
        let nerve = nerve(race, faction)
        if nerve?.sparesWheel ?? nursing(c) { s = min(s, Self.sparingSpeed) }
        if let nerve {
            while s > 0, !isSafe(race, c, at: s - nerve.over, ahead: s) { s -= 1 }
        }
        return (s, wantsWhip(race, faction, speed: s))
    }

    public func start(_ race: Race, for faction: Faction) -> (strain: Bool, boost: Bool) {
        let speed = race.writtenSpeed(faction) ?? 0
        return (wantsWhip(race, faction, speed: speed), whip != .never)
    }

    func wantsWhip(_ race: Race, _ faction: Faction, speed: Int) -> Bool {
        // Only more MFs than it can write will get it out, so the reserve is no use to it.
        if whip != .never, race.canStrain(faction), race.circled(by: faction) != nil { return true }
        // With no speed to write, the whip is its only way to move, and to wear out so the race can end (10.2).
        if whip != .never, race.canStrain(faction), race.chariot(faction).stats.maximumTurnSpeed == 0 { return true }
        guard race.canStrain(faction) else { return false }
        let nerve = nerve(race, faction)
        guard !(nerve?.sparesWheel ?? nursing(race.chariot(faction))) else { return false }
        if let nerve, let finale = finale(race, faction) { return whipsHome(race, faction, finale, nerve: nerve, speed: speed) }
        guard race.chariot(faction).stats.team.endurance >= whipReserve else { return false }
        switch whip {
        case .never: return false
        case .always:
            // A whip adds up to six, which must stay within the risk at every corner it could reach.
            guard let nerve else { return true }
            return isSafe(race, race.chariot(faction), at: speed + 6 - nerve.points, ahead: speed + 6)
        // A whip adds up to six; only when no corner can come of it.
        case .straights: return isSafe(race, race.chariot(faction), at: 99, ahead: speed + 6)
        }
    }

    public func move(_ race: Race, for faction: Faction) -> BotMove {
        let chosen = choose(race, for: faction)
        guard byTheBook, case .steps(let steps) = chosen, let path = race.currentPhase?.path else { return chosen }
        let back = Set(race.options().filter { if case .sideslip = $0.action { path.contains($0.team) } else { false } }.map(\.action))
        let onward = steps.filter { !back.contains($0) && race.check($0) == nil }
        // Too tired to brake, a slide back is all that is left.
        return .steps(onward.isEmpty ? steps : onward)
    }

    private func choose(_ race: Race, for faction: Faction) -> BotMove {
        // MFs left at the line decide the winner (10.4), so a finish in reach comes first.
        let nerve = nerve(race, faction)
        if let nerve, let move = spoil(race, faction, nerve: nerve) { return move }
        if throwsWeapons, let weapon = pickWeapon(race), !race.canFinish(faction) { return weapon }
        if let attack = pickAttack(race, faction), !race.canFinish(faction) { return attack }
        let c = race.chariot(faction)
        let here = race.track.square(c.team).lane
        var prefer: [MoveAction] = []
        if let lane, !c.onLastLeg, !(avoidsTraffic && race.justPushedAside(faction)) {
            let target = min(lane, race.track.laneCount)
            if here > target { prefer.append(.laneChange(.inside)) }
            if here < target { prefer.append(.laneChange(.outside)) }
            if avoidsTraffic { prefer.removeAll { !race.keepsWayClear($0) } }
        }
        // A daring line dives inside on its last two MFs as a corner ends, taking the strain check it costs.
        if cutsInside, !c.onLastLeg, race.currentPhase?.remaining == 2, let risk = nerve?.points,
           let dive = race.options().first(where: { $0.action == .laneChange(.inside) }),
           race.track.square(dive.team).safeSpeed != nil, race.track.square(race.track.square(dive.team).next).safeSpeed == nil,
           (1...max(risk, 1)).contains(strainPoints(race, .laneChange(.inside))), risk >= 1 {
            prefer.append(.laneChange(.inside))
        }
        prefer += [.forward, .laneChange(.outside), .laneChange(.inside), .sideslip(.outside), .sideslip(.inside)]
        let remaining = race.currentPhase?.remaining ?? 0
        let brakes = (0..<max(remaining, 0)).map { MoveAction.brake($0 + 1) }
        let legal = (prefer + brakes).filter { race.check($0) == nil }
        if case .sideslip = legal.first, let been = race.circled(by: faction) {
            if let out = race.sideslipOut(avoiding: been) { return .steps([out] + legal) }
            // Sliding is free and never ends; braking wears the team out, which does (10.2).
            if whip == .never || !race.canStrain(faction) { return .steps(brakes + legal) }
        }
        guard let risk = nerve?.points else { return .steps(legal) }
        let calm = legal.filter { strainPoints(race, $0) <= risk }
        var steps = calm + legal.filter { !calm.contains($0) }
        if calm.allSatisfy(\.isBrake), let strain = beatsBraking(race, faction, legal) { steps = [strain] + steps.filter { $0 != strain } }
        if sprints, c.onLastLeg { steps = shortestWay(race, faction, steps, points: risk) }
        return .steps(avoidsTraffic ? pullingOut(race, faction, steps, risk: risk) : steps)
    }

    /// Stuck behind a chariot, the only ways on are a 3 MF sideslip or braking. So rather than step up behind one, or jump
    /// a wreck, it changes lane while it can, and it sideslips to the side with a way on, back where it has been only if there is no other.
    /// It stays put when that costs more strain, unless a wreck it can't dodge later is the bigger gamble.
    private func pullingOut(_ race: Race, _ faction: Faction, _ steps: [MoveAction], risk: Int) -> [MoveAction] {
        guard let first = steps.first, let phase = race.currentPhase, let landed = race.landed(first) else { return steps }
        // A finish in reach is worth a wreck: MFs left at the line decide the winner (10.4).
        let minds = !race.canFinish(faction)
        let dodges = { (step: MoveAction, bold: Bool) in !minds || dodgesWreck(race, faction, step, risk: risk, bold: bold) }
        guard landed.blocked || !dodges(first, false) else { return steps }
        let open = { (step: MoveAction) in race.landed(step)?.blocked == false }
        let better: MoveAction?
        if case .sideslip = first {
            let fresh = steps.filter { if case .sideslip = $0 { race.landed($0).map { !phase.path.contains($0.team) } ?? false } else { false } }
            let calm = fresh.filter { strainPoints(race, $0) <= risk }
            let usual = calm.first(where: open) ?? calm.first
            better = calm.first { open($0) && dodges($0, false) }
                ?? (dodges(usual ?? first, true) ? usual : fresh.first { open($0) && dodges($0, true) && beatsWreck(race, faction, $0) } ?? usual)
        } else {
            let most = strainPoints(race, first)
            let changes = Self.laneChanges.filter { steps.contains($0) && open($0) }
            let calm = changes.filter { strainPoints(race, $0) <= most && staysCalm(race, $0, risk: risk) }
            better = calm.first { dodges($0, false) } ?? calm.first
                ?? (dodges(first, true) ? nil : changes.first { dodges($0, true) && beatsWreck(race, faction, $0) })
        }
        guard let better else { return steps }
        return [better] + steps.filter { $0 != better }
    }

    private static let laneChanges = [MoveAction.laneChange(.outside), .laneChange(.inside)]

    /// The new lane takes the rest of the move within `risk`.
    private func staysCalm(_ race: Race, _ change: MoveAction, risk: Int) -> Bool {
        guard let phase = race.currentPhase, let to = race.landed(change) else { return false }
        return isSafe(race, to.chariot, at: phase.strainSpeed - risk, ahead: phase.remaining - race.track.cost(of: change, to: to.team))
    }

    /// After `step`, driving straight on meets no wreck this move, or a lane change gets round it first.
    /// `bold` also counts a lane change that risks strain to do so.
    private func dodgesWreck(_ race: Race, _ faction: Faction, _ step: MoveAction, risk: Int, bold: Bool) -> Bool {
        guard var r = race.after(step) else { return true }
        while r.wreck(at: r.chariot(faction).team) == nil {
            guard let phase = r.currentPhase, phase.faction == faction, r.meetsWreck(faction, within: phase.remaining) else { return true }
            let out = Self.laneChanges.contains { change in
                guard r.check(change) == nil, r.landed(change)?.blocked == false else { return false }
                return strainPoints(r, change) <= risk && staysCalm(r, change, risk: risk) || bold && beatsWreck(r, faction, change)
            }
            if out { return true }
            guard let next = r.after(.forward) else { return true }
            r = next
        }
        return false
    }

    /// The corner strain it risks is no likelier to go wrong, or to flip it, than running over a wreck (14.3).
    private func beatsWreck(_ race: Race, _ faction: Faction, _ step: MoveAction) -> Bool {
        let c = race.chariot(faction)
        guard c.stats.team.endurance >= Self.reserve, let points = strainAhead(race, step) else { return false }
        guard points > 0 else { return true }
        let strain = strainOdds(race, c, points: points)
        let wreck = RunningOverWrecksChart.odds(modifier: c.stats.driver.currentModifier)
        return strain[.none] ?? 0 >= wreck[.none] ?? 0 && strain[.flip] ?? 0 <= wreck[.flip] ?? 0
    }

    /// The worst corner strain of a step and of driving straight on after it, 6 points at most; nil if it is more, or the step can't be taken.
    private func strainAhead(_ race: Race, _ step: MoveAction) -> Int? {
        guard let phase = race.currentPhase, let to = race.landed(step) else { return nil }
        let now = strainPoints(race, step), ahead = phase.remaining - race.track.cost(of: step, to: to.team)
        guard now <= 6, let later = (0...6).first(where: { isSafe(race, to.chariot, at: phase.strainSpeed - $0, ahead: ahead) }) else { return nil }
        return max(now, later)
    }

    private func strainOdds(_ race: Race, _ c: RaceChariot, points: Int) -> [CornerStrainResult: Double] {
        CornerStrainChart.odds(points: points, modifier: c.stats.driver.currentModifier - race.strainRollBonus(c) + (ignoresWeather ? race.strainWeather(c) : 0))
    }

    /// The safest strain worth taking when only braking is calm (ttt, 2026-12-23): it saves at least twice the endurance it costs,
    /// and is as likely as not to do nothing. A team too tired to brake every MF would flip in the corner (8.4.1), so it takes the best there is.
    private func beatsBraking(_ race: Race, _ faction: Faction, _ legal: [MoveAction]) -> MoveAction? {
        guard !byTheBook, let phase = race.currentPhase else { return nil }
        let c = race.chariot(faction), endurance = c.stats.team.endurance
        let doomed = endurance < phase.remaining
        let wheels = (1 - Self.wheelLossOdds(c.stats.car.leftWheelDamage)) * (1 - Self.wheelLossOdds(c.stats.car.rightWheelDamage))
        var best: (step: MoveAction, calm: Double)?
        for step in legal where !step.isBrake {
            guard let points = strainAhead(race, step), points > 0, points < endurance, let to = race.landed(step) else { continue }
            let calm = wheels * (strainOdds(race, c, points: points)[.none] ?? 0)
            if !doomed {
                let cost = race.track.cost(of: step, to: to.team)
                let saved = cost + race.clearSquares(ahead: to.chariot, upTo: phase.remaining - cost)
                guard calm >= 0.5, saved >= 2 * points, !to.blocked || saved == phase.remaining else { continue }
            }
            if calm > best?.calm ?? -1 { best = (step, calm) }
        }
        return best?.step
    }

    /// Bought weapons go at the driver: a spear whenever it reaches, dust and the knife (from two squares) once.
    /// The small knife is kept for cutting free.
    func pickWeapon(_ race: Race, at defender: Faction? = nil) -> BotMove? {
        let remaining = race.currentPhase?.remaining ?? 0
        let o = race.weaponOptions().filter { (defender ?? $0.defender) == $0.defender && $0.target == .car && $0.weapon != .smallKnife && remaining > $0.weapon.cost }
            .first { $0.weapon != .knife || ($0.range ?? 99) <= 2 }
        return o.map { .weapon($0.weapon, defender: $0.defender, target: $0.target) }
    }

    func pickAttack(_ race: Race, _ faction: Faction) -> BotMove? {
        guard attacks != .never, (race.currentPhase?.remaining ?? 0) > 1 else { return nil }
        // ttt, 2026-12-22: hurting a runaway team gains nothing, and a horse killed leaves one more wreck (15.2.5).
        let options = race.attackOptions().filter { race.chariot($0.defender).status == .racing }
        let inCorner = race.track.square(race.chariot(faction).car).safeSpeed != nil
        let choices: [(AttackOption, AttackKind)] = options.flatMap { o in o.kinds.map { (o, $0) } }
        let pick: (AttackOption, AttackKind)?
        switch attacks {
        case .never: pick = nil
        case .any: pick = choices.first { $0.1 == .ram && $0.0.target == .team } ?? choices.first
        case .tactical:
            pick = choices.first { $0.1 == .lash && $0.0.target == .team && lashForcesStrain(race, $0.0.defender) }
                ?? (inCorner ? choices.first { $0.1 == .lash && $0.0.target == .car }
                             : choices.first { $0.1 == .ram && $0.0.target == .team })
        }
        guard let (o, kind) = pick else { return nil }
        return .attack(defender: o.defender, kind: kind, target: o.target, approach: o.approach)
    }

    /// 9.4.1: a lost contest forces MFs onto the defender's coming phase. Only a defender yet to move
    /// this turn takes them on the Turn Speed it already wrote; its last speed stands in for that secret order.
    func lashForcesStrain(_ race: Race, _ defender: Faction) -> Bool {
        let d = race.chariot(defender)
        guard d.stats.team.endurance > 0, let mover = race.currentPhase?.faction,
              let mine = race.order.firstIndex(of: mover), let theirs = race.order.firstIndex(of: defender),
              theirs > mine else { return false }
        let pushed = d.lastSpeed + 2
        return !race.isSafe(d, at: pushed, ahead: pushed)
    }

    public func courage(_ race: Race, for faction: Faction) -> Int { courage }

    public func defend(_ race: Race, for faction: Faction) -> Defence {
        guard contest else { return .hold }
        let options = race.defenceOptions()
        if options.contains(.evade) { return .evade }
        if options.contains(.brake), race.chariot(faction).stats.team.endurance > 10 { return .brake }
        return .hold
    }
}

public enum BotDecision: Sendable, Hashable {
    case orders, start, move, defend
    /// The pick in a head-on showdown, asked of both drivers.
    case swerve
    /// 16.2, 17.2
    case cutLoose, footMove
}

public struct BotStuck: Error, Sendable {
    public var faction: Faction
    public var decision: BotDecision
}

extension Race {
    /// The chariot leaves the race where it stands; an attack on it lapses.
    public mutating func withdraw(_ faction: Faction) {
        let i = index(of: faction)
        guard [.racing, .runaway].contains(chariots[i].status) else { return }
        if pendingWreckRam?.defender == faction { pendingWreckRam = nil }
        if var phase = currentPhase, phase.pendingAttack?.defender == faction {
            phase.pendingAttack = nil
            stage = .moving(phase)
        }
        chariots[i].status = .flipped
        events.append(.withdrew(faction))
        switch stage {
        case .awaitingStart(let f) where f == faction: endPhase(faction)
        case .moving(let p) where p.faction == faction: endPhase(faction)
        case .moving: finishIfDone()
        default: break
        }
    }

    /// Every square `ahead` steps along the chariot's lane, up to the finish line, takes `speed` without strain.
    func isSafe(_ c: RaceChariot, at speed: Int, ahead: Int, dry: Bool = false) -> Bool {
        var id = c.team
        for n in 0...max(ahead, 0) {
            if n > 0 { id = track.square(id).next }
            if n > 0, c.onLastLeg, enteringCorner(c, team: id) { return true }
            if let safe = dry ? track.square(id).safeSpeed : safeSpeed(track.square(id)), safe < speed { return false }
        }
        return true
    }

    /// The chariot can cross the finish line on the MFs it has left this move.
    func canFinish(_ faction: Faction) -> Bool {
        chariot(faction).onLastLeg && reach().values.contains(where: \.finishes)
    }

    /// Where the mover's step would put it, and whether it is then on a wreck or right behind one or a chariot; nil if it can't be taken
    /// or takes the mover out. Crossing the line is never blocked.
    func landed(_ action: MoveAction) -> (team: SquareID, chariot: RaceChariot, blocked: Bool)? {
        guard let mover = currentPhase?.faction else { return nil }
        var trial = scratch()
        guard (try? trial.perform(action)) != nil else { return nil }
        let c = trial.chariot(mover)
        guard c.status == .racing || c.status == .finished else { return nil }
        return (c.team, c, c.status == .racing && (trial.wreck(at: c.team) != nil || trial.clearSquares(ahead: c, upTo: 1) == 0))
    }

    /// The race once the mover's step is taken and its rolls come to nothing; nil if it can't be taken.
    func after(_ action: MoveAction) -> Race? {
        var trial = scratch()
        guard (try? trial.perform(action)) != nil else { return nil }
        trial.skipPendingCheck()
        return trial
    }

    /// A wreck lies in the chariot's lane within `limit` squares, before any chariot or the finish line.
    func meetsWreck(_ faction: Faction, within limit: Int) -> Bool {
        let c = chariot(faction)
        var id = c.team
        for _ in 0..<max(limit, 0) {
            id = track.square(id).next
            if finishes(c, team: id) || isOccupied(id, ignoring: faction) { return false }
            if wreck(at: id) != nil { return true }
        }
        return false
    }

    /// Open squares straight ahead of the chariot, counted up to `limit`. The finish line clears the rest.
    func clearSquares(ahead c: RaceChariot, upTo limit: Int) -> Int {
        var id = c.team
        for n in 0..<max(limit, 0) {
            id = track.square(id).next
            if finishes(c, team: id) { return limit }
            if isOccupied(id, ignoring: c.faction) || wreck(at: id) != nil { return n }
        }
        return max(limit, 0)
    }

    /// The lane change leads at least as far, on the MFs it leaves, as driving on would.
    func keepsWayClear(_ change: MoveAction) -> Bool {
        guard let phase = currentPhase, let to = landed(change), !to.blocked else { return false }
        let left = phase.remaining - track.cost(of: change, to: to.team)
        return clearSquares(ahead: to.chariot, upTo: left) >= clearSquares(ahead: chariot(phase.faction), upTo: left)
    }

    /// Its last move was sideways, by choice or forced, and it has not driven on since.
    func justPushedAside(_ faction: Faction) -> Bool {
        for event in events.reversed() {
            switch event {
            case .moved(faction, .brake, _, _): continue
            case .moved(faction, .sideslip, _, _), .forcedSideslip(faction, _, _), .evaded(faction, _, _), .swerved(faction, _, _): return true
            case .moved(faction, _, _, _): return false
            default: continue
            }
        }
        return false
    }

    /// The squares a chariot keeps sideslipping between, once it is back on one for a third turn with no other move made.
    func circled(by faction: Faction) -> Set<SquareID>? {
        let here = chariot(faction).team
        var been: Set<SquareID> = [], turnsHere: Set<Int> = [], ago = 0
        for event in events.reversed() {
            switch event {
            case .turnStarted: ago += 1
            case .moved(faction, .brake, _, _): continue
            case .moved(faction, .sideslip, let team, _):
                been.insert(team)
                if team == here { turnsHere.insert(ago) }
            case .moved(faction, _, _, _): return turnsHere.count >= 3 ? been : nil
            default: continue
            }
        }
        return turnsHere.count >= 3 ? been : nil
    }

    /// The first of the sideslips this phase can pay for that lead to open track or a new square, without stopping on a wreck.
    func sideslipOut(avoiding been: Set<SquareID>) -> MoveAction? {
        guard let mover = currentPhase?.faction else { return nil }
        for action in [MoveAction.sideslip(.outside), .sideslip(.inside)] where check(action) == nil {
            var trial = scratch()
            guard (try? trial.perform(action)) != nil, trial.chariot(mover).status == .racing else { continue }
            let team = trial.chariot(mover).team
            guard trial.currentPhase?.faction == mover else {
                if been.contains(team) { continue }
                return action
            }
            if trial.check(.forward) == nil { return action }
            if trial.currentPhase?.wreckUnder == nil, !been.contains(team) { return action }
            if trial.sideslipOut(avoiding: been.union([chariot(mover).team])) != nil { return action }
        }
        return nil
    }

    /// Corner strain points the step would cost; an illegal step, or one that flips the chariot, counts as the worst.
    /// In the wet a lane change counts the skid it risks (27.8.4); `dry` judges as if the weather were clear.
    func strainPoints(_ action: MoveAction, dry: Bool = false) -> Int {
        guard let mover = currentPhase?.faction else { return .max }
        var trial = scratch()
        if dry { trial.weather = nil }
        guard (try? trial.perform(action)) != nil else { return .max }
        // 10.3: leaving the last stretch strains nobody.
        if trial.chariot(mover).status == .finished { return 0 }
        guard trial.chariot(mover).status == .racing else { return .max }
        return max(trial.currentPhase?.pendingCheck?.points ?? 0, trial.skidPoints())
    }

    /// What the pending skid would cost if it happened: a wall flips the chariot, and an inward slide can strain it.
    private func skidPoints() -> Int {
        guard let phase = currentPhase, let side = phase.pendingSkid else { return 0 }
        let c = chariot(phase.faction)
        if isWall(track.square(c.team), side) { return .max }
        guard side == .inside, let target = sideslipTarget(from: c.team, side: side), let car = carSquare(behind: target, from: c),
              let trigger = strainTrigger(team: target.id, car: car, phase: phase) else { return 0 }
        return phase.strainSpeed - trigger.safe
    }

    /// The next choice the race waits on, and whose it is.
    public var nextDecision: (Faction, BotDecision)? {
        if let ram = pendingWreckRam { return (ram.defender, .defend) }
        if let f = awaitingCutLoose { return (f, .cutLoose) }
        if let f = awaitingFootMoves.first { return (f, .footMove) }
        switch stage {
        case .orders: return awaitingOrders.first.map { ($0, .orders) }
        case .awaitingStart(let f): return (f, .start)
        case .moving(let p):
            if let f = showdownAwaiting.first { return (f, .swerve) }
            if let attack = p.pendingAttack { return (attack.defender, .defend) }
            return (p.faction, .move)
        case .over: return nil
        }
    }

    /// Plays every bot choice until a person is needed or the race ends. True if any bot acted.
    @discardableResult
    public mutating func play(bots: [Faction: any BotDriver], dice: inout some Dice, limit: Int = 5000) throws -> Bool {
        var acted = false
        for _ in 0..<limit {
            if stage == .orders, pendingWreckRam == nil, !awaitingDriverChoice {
                let waiting = awaitingOrders.filter { bots[$0] != nil }
                for f in waiting {
                    let (speed, strain) = bots[f]!.turnSpeed(self, for: f)
                    try submitTurnSpeed(speed, for: f, by: chariot(f).owner, strain: strain)
                    acted = true
                }
                startTurnIfReady(dice: &dice)
                if stage == .orders, pendingWreckRam == nil, !awaitingDriverChoice { return acted }
                continue
            }
            // 17.6: drivers on foot all move at once, so bots send theirs without waiting on people's.
            if pendingWreckRam == nil, awaitingCutLoose == nil, let f = awaitingFootMoves.first(where: { bots[$0] != nil }) {
                try decide(bots[f]!, f, .footMove, dice: &dice)
                acted = true
                continue
            }
            // Both picks of a showdown are made at once, so a bot doesn't wait on a person's.
            if let f = showdownAwaiting.first(where: { bots[$0] != nil }) {
                try decide(bots[f]!, f, .swerve, dice: &dice)
                landFallingWrecks(dice: &dice)
                acted = true
                continue
            }
            guard let (f, decision) = nextDecision, let bot = bots[f] else { return acted }
            try decide(bot, f, decision, dice: &dice)
            landFallingWrecks(dice: &dice)
            acted = true
        }
        return acted
    }

    mutating func decide(_ bot: any BotDriver, _ f: Faction, _ decision: BotDecision, dice: inout some Dice) throws {
        switch decision {
        case .orders: return
        case .cutLoose:
            try chooseCutLoose(bot.cutLoose(self, for: f), for: f, by: chariot(f).owner, dice: &dice)
        case .footMove:
            let path = bot.footPath(self, for: f)
            do { try sendOnFoot(path, for: f, by: chariot(f).owner, dice: &dice) }
            catch { try sendOnFoot([], for: f, by: chariot(f).owner, dice: &dice) }
        case .start:
            let (strain, boost) = bot.start(self, for: f)
            do { try beginMove(strain: strain && !has(.voluntaryStraining), boost: boost, dice: &dice) }
            catch { try beginMove(strain: false, boost: boost, dice: &dice) }
        case .swerve:
            let stays = !canSwerve(f) || dice.next(below: 100) < bot.courage(self, for: f)
            try pickSwerve(stays ? .stay : dice.next(below: 2) == 0 ? .left : .right, for: f, by: chariot(f).owner, dice: &dice)
        case .defend:
            let d = bot.defend(self, for: f)
            do { try defend(d, dice: &dice) } catch { try defend(.hold, dice: &dice) }
        case .move:
            switch bot.move(self, for: f) {
            case .attack(let defender, let kind, let target, let approach):
                if (try? attack(defender, kind: kind, target: target, approach: approach)) != nil { return }
            case .weapon(let weapon, let defender, let target):
                if (try? useWeapon(weapon, at: defender, target: target, dice: &dice)) != nil { return }
            case .steps(let steps):
                for step in steps where (try? commit([step], dice: &dice)) != nil { return }
            }
            let fallback = StyleBot(build: .walkAway, lane: nil, avoidsTraffic: false, sprints: false).move(self, for: f)
            if case .steps(let steps) = fallback {
                for step in steps where (try? commit([step], dice: &dice)) != nil { return }
            }
            throw BotStuck(faction: f, decision: decision)
        }
    }
}
