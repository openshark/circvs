public struct RaceChariot: Codable, Sendable, Hashable {
    public enum Status: String, Codable, Sendable {
        case racing
        /// Basic Game: removed from the board (7.3.3 FP).
        case flipped
        /// 10.3: crossed the finish line and left the track.
        case finished
        /// 15: the car is wrecked; the team runs on alone.
        case runaway
    }

    public var faction: Faction
    public var owner: PlayerID
    public var stats: Chariot
    public var team: SquareID
    public var car: SquareID
    public var status = Status.racing
    /// 7.3.3 J and SS: no straining, including cornering over the safe speed.
    public var noStrainThroughTurn: Int?
    /// 7.3.3 S and SS: no willing move to the inside.
    public var noInsideThroughTurn: Int?
    /// 8.4: endurance has run out.
    public var exhausted = false
    /// Rulings 10.2: can never move again. Rain and bribes can lift, so they don't count; mud can't.
    var spent: Bool {
        let team = stats.team, driver = stats.driver
        if exhausted, team.horses.reduce(0) { $0 + $1.currentSpeed } - team.fatigue + driver.modifier <= 0 { return true }
        let top = max(bestRun + driver.modifier, 0)
        if team.hasDeadHorse {
            // 9.5.3 at its best: a 1 on every live horse's die, written at top speed.
            return !driver.hasKnife || top + driver.modifier < team.horses.filter { !$0.isDead }.count
        }
        let canStrain = driver.hasWhip && team.endurance > 0 && driver.modifier >= 0
        return top == 0 && next.forcedBoost + next.optionalBoost == 0 && !canStrain
    }
    private var mud: Int { stats.team.weather == 2 ? 2 : 0 }
    /// 15.2.2: the most a runaway team can still run in a turn.
    var bestRun: Int { max(stats.team.horses.reduce(0) { $0 + $1.currentSpeed } - stats.team.fatigue - mud, 0) }
    /// MFs used in the chariot's last movement phase: the speed for forced inside moves (9.4.3 S).
    public var lastSpeed = 0
    public var next = NextPhase()
    /// 9.5.2: no attacking, braking or evading in a turn spent cutting a horse free.
    public var cutFreeTurn: Int?
    /// Corners entered from the straight before them, in race order: half laps (10.1).
    public var cornersEntered = 0
    /// 10.3, 10.4: MFs left on crossing the finish line.
    public var finishRemaining: Int?
    /// 16.1: the driver is dragged behind a runaway team, in the car square.
    public var dragging: Bool?
    /// 16.7: pulled out by a critical hit, so the car runs on behind the team, the driver on it.
    public var emptyCar: Bool?
    /// 16.7: the empty car's worst corner check this move, rolled once the move is over.
    public var pendingCarCheck: StrainCheck?
    var trailing: Bool { dragging == true || emptyCar == true }
    /// 16.2, 16.3: rolled once the phase the chariot flipped in is over.
    public var pendingDrag: DragCheck?
    /// 28.4.2: rolled for this stay in the crossing.
    public var boltRolled: Bool?
    /// 28.4.1: bolted onto the crossing leg against the race direction.
    public var wrongWay: Bool?
    /// 24.3.2.1: factions this driver was bribed not to attack.
    public var wontAttack: [Faction]?
}

/// A chariot's status-table data after a move, so looking back can show the table as it was.
public struct RosterRow: Codable, Sendable, Hashable {
    public var faction: Faction
    public var stats: Chariot
    public var status: RaceChariot.Status
    public var next: NextPhase
    public var cornersEntered: Int
    public var finishRemaining: Int?

    init(_ c: RaceChariot) {
        (faction, stats, status, next, cornersEntered, finishRemaining) = (c.faction, c.stats, c.status, c.next, c.cornersEntered, c.finishRemaining)
    }
}

/// The rows that changed by the first `at` events; the first snapshot holds every row.
public struct RosterSnapshot: Codable, Sendable, Hashable {
    public var at: Int
    public var rows: [RosterRow]
}

/// A Turn Speed as written, logged when its move starts so replays can label it.
public struct DeclaredSpeed: Codable, Sendable, Hashable {
    public var at: Int
    public var turn: Int
    public var faction: Faction
    public var speed: Int
    public var square: SquareID
    /// 9.4.1: the won-contest lash MFs the driver chose to take.
    public var optionalMFs: Int?
    /// 27.6: the S written with the Turn Speed.
    public var strainOrder: Bool?
}

public struct DragCheck: Codable, Sendable, Hashable {
    public var cutLoose: Bool
    public var moved: Bool
    public var turn: Int?
    /// Car squares the driver was dragged through since the flip, for where he comes free (16.2).
    public var trail: [SquareID]?
    public var flippedAt: SquareID?
    /// 16.2 "can attempt": the owner's choice to try cutting free (true) or hang on (false); nil until made.
    public var choice: Bool?
}

/// 17: a driver who cut himself free, on foot on the track.
public struct FootDriver: Codable, Sendable, Hashable {
    public var faction: Faction
    public var square: SquareID
    /// 17.1: first moves at the end of the turn after the one he came free in.
    public var movesFrom: Int
    /// 17.3: once he moves along a wall he may not reverse: true forward (race direction), false back.
    public var wallHeading: Bool?
}

/// 17.2, 17.3: a square a driver on foot can step to, and whether the step rolls to climb the wall.
public struct FootOption: Codable, Sendable, Hashable {
    public var square: SquareID
    public var climb: Bool
}

/// Combat effects on the chariot's coming movement phase (9.3.1.1, 9.4.1, 9.4.3 M, 9.6.3).
public struct NextPhase: Codable, Sendable, Hashable {
    public var speedLoss = 0
    /// 6.5.1.1: evasion MFs owed to the coming phase still count toward its corner strain.
    public var evaded: Int?
    public var forcedBoost = 0
    public var optionalBoost = 0
}

public struct StrainCheck: Codable, Sendable, Hashable {
    public var square: SquareID
    public var points: Int
    public var enduranceLost: Int
    /// The phase's lowest checked safe speed before this check, restored if a skid replaces it.
    public var checkedBefore: Int? = nil
    /// What the points were worked out from, for the result card.
    public var detail: StrainDetail? = nil
}

/// How a corner strain check came about, shown on its result card: the speed against the corner
/// speed (weather included), then what was added to the dice to find the chart row.
public struct StrainDetail: Codable, Sendable, Hashable {
    /// The MFs judged against the corner speed (6.5.1.1, 7.3.1).
    public var speed: Int
    /// The Turn Speed written for this turn; nil when checked outside the chariot's own move.
    public var turnSpeed: Int? = nil
    public var strainAdded: Int? = nil
    public var lashAdded: Int? = nil
    /// 9.3.1: evasion MFs owed from an attack, counted toward the speed.
    public var evasion: Int? = nil
    public var lane: Int
    /// The corner speed printed for the lane, and after weather (27.9.3: mud −3).
    public var laneSpeed: Int
    public var cornerSpeed: Int
    public var mud: Bool? = nil
    /// Added to the 3 dice: rain or mud (27.8.3, 27.9.2) and a lopsided car; then less CDM.
    public var weatherRoll: Int? = nil
    public var raining: Bool? = nil
    public var lopsided: Int? = nil
    public var modifier: Int? = nil
    /// A lone swerve in a head-on showdown, not a corner: there is no speed to compare.
    public var swerve: Bool? = nil
}

/// The rulebook's game layers; optional rules join a layer as they are built.
public enum Ruleset: String, Codable, Sendable, CaseIterable {
    case standard, advanced
}

/// 27: the host's pick of optional rules, on top of the Advanced Game.
public enum OptionalRule: String, Codable, Sendable, CaseIterable {
    case horseCarcasses, criticalHorseHits, firstTurnAcceleration, voluntaryStraining, weather, detailedSpec, specialWeapons
}

public enum FlipCause: String, Codable, Sendable {
    case cornerStrain, wall, exhaustedInCorner, wheel, driverDown
    /// Ruling: the last horse cut free leaves nothing to pull the car.
    case noHorses
    /// 13.1: pulled from the car by the whip; the empty car runs on with the team (16.7).
    case pulledOut
    /// 14.2: stopped on a wreck, or 14.3: the jump went wrong.
    case wreck
    /// 28.3: horses lashed from the front reared up.
    case reared
    /// 27.2: dust or a blade took the driver out; the car stays with the team.
    case thrownOut, slain
    /// The strain of swerving out of a head-on ram: see `Showdown`.
    case swerve
}

public enum MoveAction: Sendable, Hashable {
    case forward
    case laneChange(Track.Side)
    case sideslip(Track.Side)
    case brake(Int)

    var side: Track.Side? {
        switch self {
        case .laneChange(let s), .sideslip(let s): s
        default: nil
        }
    }

    /// 6.3, 6.4, 6.6.1, 6.7.3. A lane change onto neutral ground costs less: see `Track.cost(of:to:)`.
    public var cost: Int {
        switch self {
        case .forward: 1
        case .laneChange(.inside): 2
        case .laneChange(.outside): 1
        case .sideslip: 3
        case .brake(let n): n
        }
    }

    var isSideslip: Bool {
        if case .sideslip = self { return true }
        return false
    }

    var isBrake: Bool {
        if case .brake = self { return true }
        return false
    }
}

extension MoveAction: Codable {
    private enum Kind: String, Codable { case forward, laneChange, sideslip, brake }
    private enum Keys: String, CodingKey { case type, side, count }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(Kind.self, forKey: .type) {
        case .forward: self = .forward
        case .laneChange: self = .laneChange(try c.decode(Track.Side.self, forKey: .side))
        case .sideslip: self = .sideslip(try c.decode(Track.Side.self, forKey: .side))
        case .brake: self = .brake(try c.decode(Int.self, forKey: .count))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .forward: try c.encode(Kind.forward, forKey: .type)
        case .laneChange(let side): try c.encode(Kind.laneChange, forKey: .type); try c.encode(side, forKey: .side)
        case .sideslip(let side): try c.encode(Kind.sideslip, forKey: .type); try c.encode(side, forKey: .side)
        case .brake(let n): try c.encode(Kind.brake, forKey: .type); try c.encode(n, forKey: .count)
        }
    }
}

/// How the cheapest route reaches a square: the step into it and the square it comes from.
public struct ReachStep: Codable, Sendable, Hashable {
    /// Nil when the step starts from the team's square.
    public var from: SquareID?
    public var action: MoveAction
    public var cost: Int
    /// MF still to spend on arrival; 0 ends the move there.
    public var left: Int
    /// Corner strain checks on the way.
    public var checks: Int
    /// Chance that any of those checks has an effect.
    public var strainChance: Double
    /// Crosses the finish line: the move ends there and `left` counts for placing.
    public var finishes = false
}

public struct MoveOption: Codable, Sendable, Hashable {
    public var action: MoveAction
    public var team: SquareID
    public var car: SquareID
}

public struct PendingPush: Codable, Sendable, Hashable {
    public var faction: Faction
    public var lanes: Int
    public var side: Track.Side
}

public struct MovementPhase: Codable, Sendable, Hashable {
    public var faction: Faction
    public var turnSpeed: Int
    public var standingStartRoll: Int?
    public var strainRoll: Int?
    public var strainAdded = 0
    /// 9.4.1: MFs gained from enemy lashes.
    public var lashAdded = 0
    /// Turn Speed plus MFs added by straining or lashes (6.5.1.1, 7.3.1).
    public var totalSpeed: Int { turnSpeed + strainAdded + lashAdded }
    public var remaining: Int
    public var used = 0
    /// Where the starting MFs came from, and what each one has gone on since. Nil in races saved before these were kept.
    public var sources: [MFSource]?
    public var ledger: [MFSpend]?
    public var path: [SquareID]
    /// Lowest corner safe speed already checked this phase (7.2.1, 7.2.2).
    public var checkedSafeSpeed: Int?
    public var cornerStrainLoss = 0
    /// A corner strain check waiting for its dice.
    public var pendingCheck: StrainCheck?
    /// 9.1.4: car squares already attacked from.
    public var attackedFrom: [SquareID] = []
    /// Announced and waiting for the defender's choice (9.3).
    public var pendingAttack: Attack?
    /// 27.2: lanes a dust push still owes once `pendingAttack` is resolved.
    public var pendingPush: PendingPush?
    public var cuttingFree = false
    /// 14.2: the wreck square the team entered this phase and has not yet cleared.
    public var wreckUnder: SquareID?
    /// 14.2: the team just cleared this wreck; the jump is rolled before the next step.
    public var pendingJump: SquareID?
    /// 17.4: ran down a driver on foot; the MFs lost are rolled before the next step.
    public var pendingRunDown: Bool?
    /// 27.8.4: a wet lane change waiting for its skid die.
    public var pendingSkid: Track.Side?

    /// MFs this phase will actually use.
    public var speed: Int { used + remaining }
    public var evasionCarried: Int?
    /// 6.5.1.1, 7.3.1: compared with the safe speed, evasion MFs owed from the last attack included.
    public var strainSpeed: Int { speed + (evasionCarried ?? 0) }
}

public struct CommitOutcome: Codable, Sendable, Hashable {
    public var applied: Int
    /// A chance result changed the chariot's situation before the path ended.
    public var interrupted: Bool
}

public enum RaceEvent: Codable, Sendable, Hashable {
    case turnStarted(turn: Int, order: [Faction])
    case standingStart(Faction, roll: Int)
    case acceleration(Faction, roll: Int, lost: Int)
    case criticalHorseHit(Faction, horse: Int, roll: Int, extra: Int, killed: Bool)
    case carcass(Faction, square: SquareID)
    case weather(roll: Int, raining: Bool, mud: Bool)
    case weaponThrown(Faction, weapon: Weapon, at: Faction, roll: Int, total: Int, hit: Bool)
    case weaponHit(Faction, weapon: Weapon, roll: Int, result: WeaponResult)
    case spearSlip(Faction, roll: Int, hurt: Bool)
    case blindRecovery(Faction, roll: Int, recovered: Bool)
    case noKnife(Faction)
    /// 16.2: the dragged driver chose not to try cutting free.
    case heldOn(Faction)
    case skid(Faction, roll: Int, skidded: Bool)
    case strained(Faction, roll: Int, added: Int)
    case moved(Faction, MoveAction, team: SquareID, car: SquareID)
    case stuck(Faction, enduranceLost: Int)
    /// `roll`, `result` and `column` are nil in a preview.
    case cornerStrain(Faction, square: SquareID, points: Int, enduranceLost: Int, roll: Int?, result: CornerStrainResult?,
                      row: Int? = nil, detail: StrainDetail? = nil)
    case forcedSideslip(Faction, team: SquareID, car: SquareID)
    case jostled(Faction, modifier: Int)
    case horseInjured(Faction, horse: Int, roll: Int, points: Int, dead: Bool, enduranceLost: Int, left: Int? = nil)
    case wheelCheck(Faction, left: Bool, roll: Int, damage: Int)
    case attacked(Attack)
    case defended(Faction, Defence, attackerTotal: Int?, defenderTotal: Int?, succeeded: Bool)
    /// House rule: both picks of a head-on ram, the attacker's first.
    case showdown(Faction, pick: Swerve, defender: Faction, answer: Swerve, crash: Bool)
    case braked(Faction, team: SquareID, car: SquareID)
    case evaded(Faction, team: SquareID, car: SquareID)
    case lashedTeam(Faction, attackerTotal: Int, defenderTotal: Int, enduranceLost: Int, boost: Int, forced: Bool)
    case lashedDriver(Faction, attackerTotal: Int, defenderTotal: Int, factor: Int, roll: Int, result: LashResult)
    case swerved(Faction, team: SquareID, car: SquareID)
    case movementLoss(Faction, roll: Int)
    case wounded(Faction, hitsLeft: Int, modifier: Int)
    case criticalHit(Faction, roll: Int, result: CriticalHit)
    /// 13.1 roll 12: two dice plus unmarked driver hits each; the higher pulls the other out, a tie pulls nobody.
    case whipTangle(Faction, attackerTotal: Int, defenderTotal: Int, pulledOut: Faction?)
    case wreckLanded(Faction, roll: Int, square: SquareID, on: Faction?)
    case wreckJump(Faction, enduranceRoll: Int, enduranceLost: Int, roll: Int, total: Int, result: WreckJumpResult)
    case cutLoose(Faction, roll: Int, total: Int, freed: Bool)
    case dragged(Faction, roll: Int, hits: Int)
    case driverKilled(Faction, overWreck: Bool)
    case teamLeft(Faction)
    /// Issue 45: its player left and the host's rules retire it.
    case withdrew(Faction)
    case draggedRam(Faction, roll: Int, points: Int)
    case teamDown(Faction)
    /// 16.7: the empty car flipped in a corner or ran into a wreck.
    case carWrecked(Faction)
    case onFoot(Faction, square: SquareID)
    case ranForCover(Faction, path: [SquareID])
    case climbedWall(Faction, roll: Int, escaped: Bool)
    case ranDown(Faction, driver: Faction)
    case runDownLoss(Faction, roll: Int, now: Int)
    case whipGrabbed(Faction, keptBy: Faction?)
    case carRam(Faction, total: Int, result: CarDamage)
    case wheelDamaged(Faction, left: Bool, roll: Int, points: Int)
    /// 28.3.2: 5 dice + CDM against this turn's MFs.
    case reared(Faction, total: Int, speed: Int, flipped: Bool)
    /// 28.2: ram damage the defender took on the driver, as hits.
    case driverHit(Faction, roll: Int, points: Int)
    /// 28.4: `left` is nil when the team runs straight on.
    case bolted(Faction, roll: Int, left: Bool?, team: SquareID, car: SquareID)
    case cutFree(Faction, roll: Int, success: Bool)
    case markerRemoved(Faction, egg: Bool, eggs: Int, dolphins: Int)
    /// 24: a skullduggery attempt revealed and resolved.
    case foulPlay(FoulPlay)
    /// 24.3.2.1: the briber attacked the bribed driver.
    case bribeOff(Faction, by: Faction)
    case finalTurn(Faction, turn: Int)
    case finished(Faction, remaining: Int)
    case raceOver(standings: [Faction])
    case exhausted(Faction)
    case flipped(Faction, FlipCause)
    /// 15, 16.7: the flipped chariot's team runs on by itself from where it stands, dragging its
    /// driver or pulling its empty car, or neither (the car square is then the team's own).
    case ranAway(Faction, dragging: Bool, emptyCar: Bool)
    case phaseEnded(Faction)
}

public struct Race: Codable, Sendable {
    public enum Stage: Codable, Sendable, Hashable {
        /// 5.1: every faction secretly writes a Turn Speed.
        case orders
        /// 6.5.2.2: the mover may announce voluntary straining before moving.
        case awaitingStart(Faction)
        case moving(MovementPhase)
        /// 10.2: the final turn has been played out.
        case over
    }

    public enum Failure: Error, Equatable {
        case notYourFaction(Faction)
        case wrongStage
        case wreckJumpPending
        case speedOutOfRange(max: Int)
        case alreadyOrdered(Faction)
        case cannotStrain
        case notEnoughMovement
        case blocked
        case occupied
        case noSquare
        case wall
        case notBlocked
        case notEnoughEndurance
        case strainCheckPending
        case strainBanned
        case insideBanned
        case attackPending
        /// A dragged driver's or a driver on foot's owner has yet to choose (16.2, 17.2).
        case driverChoicePending
        case cannotAttack
        case notDefender
        case cannotDefend
        case mustGoStraight
    }

    public let track: Track
    public var ruleset = Ruleset.standard
    public internal(set) var chariots: [RaceChariot]
    public internal(set) var wrecks: [Wreck] = []
    /// 12.1: flipped this phase, landing when it ends.
    var fallingWrecks: [Wreck] = []
    /// 12.4: chariots a wreck fell onto, due a jump at the start of their move.
    var landedOn: Set<Faction> = []
    /// Set only inside `resolve`, so never saved.
    var resolvingAttack = false
    /// Set only on the copies `boxedIn` searches, so the search never starts another.
    var probingSideslip = false
    public internal(set) var footDrivers: [FootDriver] = []
    /// 16.2, 17.2: owners choose whether to cut free and where a driver on foot goes. Off (nil), both are
    /// automatic, as for bots and timeouts: try to cut free, then run for the nearer wall.
    public var driverChoices: Bool?
    /// 6.7.4, 12.4: a ram on the horses from ahead hits a horse picked at random instead of the
    /// defender's pick (ruling, ttt 2026-12-21; on outside by the book). Off (nil) is the book's way.
    public var randomRamHorse: Bool?
    /// The picks so far in a head-on showdown, secret until both are in.
    var swerves: [Faction: Swerve] = [:]
    /// 23.1: places earn points and experience, as in a season, so bots don't gamble one away.
    public var placesPay: Bool?
    /// 17.2: the squares each driver on foot was sent through this end of turn, by faction.
    public internal(set) var footPlans: [Faction: [SquareID]] = [:]
    public var optionals: Set<OptionalRule> = []
    /// 27.6: Turn Speeds written with an S this turn.
    public internal(set) var strainOrders: Set<Faction> = []
    public internal(set) var weather: Weather?
    /// 12.4: a falling wreck's ram, waiting on the defence between movement phases.
    public internal(set) var pendingWreckRam: Attack?
    /// 17.6: drivers on foot move once this turn's chariots have all moved.
    var footMovesDue: Int?
    /// 12.1: the last mover's falling wrecks land in the turn just ended, so the turn number and
    /// 7.3.5.4, 8.4.3 recovery wait for them.
    var turnDue: Bool?
    public private(set) var turn = 1
    public internal(set) var stage = Stage.orders
    public private(set) var order: [Faction] = []
    public private(set) var markers: LapMarkers
    public internal(set) var events: [RaceEvent] = [] {
        didSet {
            // Dice rolled since the last event belong to the next one.
            if eventDice.count > events.count { eventDice.removeLast(eventDice.count - events.count) }
            while eventDice.count < events.count {
                eventDice.append(pendingDice)
                pendingDice = []
            }
        }
    }
    /// The faces behind each event, parallel to `events`: one group per roll, in roll order.
    public private(set) var eventDice: [[[Int]]] = []
    private var pendingDice: [[Int]] = []
    /// 10.2: set by the first chariot to complete the last stretch.
    public private(set) var finalTurn: Int?
    var orders: [Faction: Int] = [:]
    /// Team squares when the movement order was drawn, so this turn's trails have a first square.
    private var turnStart: [Faction: SquareID] = [:]
    /// Where every chariot lined up, so the event log can be replayed from the start.
    public private(set) var lineUp: [Faction: Placement] = [:]
    public private(set) var snapshots: [RosterSnapshot] = []
    public private(set) var declared: [DeclaredSpeed] = []

    public init(setup: RaceSetup, track: Track) {
        precondition(setup.phase == .ready && setup.trackID == track.id)
        self.track = track
        markers = setup.markers
        chariots = setup.entrants.sorted { $0.faction < $1.faction }.map {
            RaceChariot(faction: $0.faction, owner: $0.owner, stats: $0.chariot!, team: $0.team, car: $0.car)
        }
        lineUp = Dictionary(uniqueKeysWithValues: chariots.map { ($0.faction, Placement(team: $0.team, car: $0.car)) })
        snapshot()
    }

    mutating func snapshot() {
        var table: [Faction: RosterRow] = [:]
        for row in snapshots.flatMap(\.rows) { table[row.faction] = row }
        let changed = chariots.map(RosterRow.init).filter { table[$0.faction] != $0 }
        if !changed.isEmpty { snapshots.append(RosterSnapshot(at: events.count, rows: changed)) }
    }

    // Saved races name their track instead of embedding it.
    private enum CodingKeys: String, CodingKey {
        case trackID, ruleset, chariots, wrecks, fallingWrecks, landedOn, footDrivers, driverChoices, randomRamHorse, placesPay, swerves, footPlans, footMovesDue, pendingWreckRam, optionals, strainOrders, weather, turn, turnDue, stage, order, markers, events, eventDice, pendingDice, finalTurn, orders, turnStart, lineUp, snapshots, declared
    }

    public enum DecodingFailure: Error { case unknownTrack(String) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .trackID)
        guard let track = Tracks.track(id: id) else { throw DecodingFailure.unknownTrack(id) }
        self.track = track
        ruleset = try c.decodeIfPresent(Ruleset.self, forKey: .ruleset) ?? .standard
        chariots = try c.decode([RaceChariot].self, forKey: .chariots)
        wrecks = try c.decodeIfPresent([Wreck].self, forKey: .wrecks) ?? []
        fallingWrecks = try c.decodeIfPresent([Wreck].self, forKey: .fallingWrecks) ?? []
        landedOn = try c.decodeIfPresent(Set<Faction>.self, forKey: .landedOn) ?? []
        footDrivers = try c.decodeIfPresent([FootDriver].self, forKey: .footDrivers) ?? []
        driverChoices = try c.decodeIfPresent(Bool.self, forKey: .driverChoices)
        randomRamHorse = try c.decodeIfPresent(Bool.self, forKey: .randomRamHorse)
        placesPay = try c.decodeIfPresent(Bool.self, forKey: .placesPay)
        swerves = try c.decodeIfPresent([Faction: Swerve].self, forKey: .swerves) ?? [:]
        footPlans = try c.decodeIfPresent([Faction: [SquareID]].self, forKey: .footPlans) ?? [:]
        footMovesDue = try c.decodeIfPresent(Int.self, forKey: .footMovesDue)
        pendingWreckRam = try c.decodeIfPresent(Attack.self, forKey: .pendingWreckRam)
        optionals = try c.decodeIfPresent(Set<OptionalRule>.self, forKey: .optionals) ?? []
        strainOrders = try c.decodeIfPresent(Set<Faction>.self, forKey: .strainOrders) ?? []
        weather = try c.decodeIfPresent(Weather.self, forKey: .weather)
        turn = try c.decode(Int.self, forKey: .turn)
        turnDue = try c.decodeIfPresent(Bool.self, forKey: .turnDue)
        stage = try c.decode(Stage.self, forKey: .stage)
        order = try c.decode([Faction].self, forKey: .order)
        markers = try c.decode(LapMarkers.self, forKey: .markers)
        events = try c.decode([RaceEvent].self, forKey: .events)
        eventDice = try c.decode([[[Int]]].self, forKey: .eventDice)
        pendingDice = try c.decode([[Int]].self, forKey: .pendingDice)
        finalTurn = try c.decodeIfPresent(Int.self, forKey: .finalTurn)
        orders = try c.decode([Faction: Int].self, forKey: .orders)
        turnStart = try c.decodeIfPresent([Faction: SquareID].self, forKey: .turnStart) ?? [:]
        lineUp = try c.decodeIfPresent([Faction: Placement].self, forKey: .lineUp) ?? [:]
        snapshots = try c.decodeIfPresent([RosterSnapshot].self, forKey: .snapshots) ?? []
        declared = try c.decodeIfPresent([DeclaredSpeed].self, forKey: .declared) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(track.id, forKey: .trackID)
        try c.encode(ruleset, forKey: .ruleset)
        try c.encode(chariots, forKey: .chariots)
        try c.encode(wrecks, forKey: .wrecks)
        try c.encode(fallingWrecks, forKey: .fallingWrecks)
        try c.encode(landedOn, forKey: .landedOn)
        try c.encode(footDrivers, forKey: .footDrivers)
        try c.encodeIfPresent(driverChoices, forKey: .driverChoices)
        try c.encodeIfPresent(randomRamHorse, forKey: .randomRamHorse)
        try c.encodeIfPresent(placesPay, forKey: .placesPay)
        if !swerves.isEmpty { try c.encode(swerves, forKey: .swerves) }
        if !footPlans.isEmpty { try c.encode(footPlans, forKey: .footPlans) }
        try c.encodeIfPresent(footMovesDue, forKey: .footMovesDue)
        try c.encodeIfPresent(pendingWreckRam, forKey: .pendingWreckRam)
        try c.encode(optionals, forKey: .optionals)
        try c.encode(strainOrders, forKey: .strainOrders)
        try c.encodeIfPresent(weather, forKey: .weather)
        try c.encode(turn, forKey: .turn)
        try c.encodeIfPresent(turnDue, forKey: .turnDue)
        try c.encode(stage, forKey: .stage)
        try c.encode(order, forKey: .order)
        try c.encode(markers, forKey: .markers)
        try c.encode(events, forKey: .events)
        try c.encode(eventDice, forKey: .eventDice)
        try c.encode(pendingDice, forKey: .pendingDice)
        try c.encodeIfPresent(finalTurn, forKey: .finalTurn)
        try c.encode(orders, forKey: .orders)
        try c.encode(turnStart, forKey: .turnStart)
        try c.encode(lineUp, forKey: .lineUp)
        try c.encode(snapshots, forKey: .snapshots)
        try c.encode(declared, forKey: .declared)
    }

    /// Mid-race positions, for tests and scenarios.
    init(track: Track, chariots: [RaceChariot], turn: Int, markers: LapMarkers = LapMarkers()) {
        self.track = track
        self.chariots = chariots.sorted { $0.faction < $1.faction }
        self.turn = turn
        self.markers = markers
    }

    public func chariot(_ faction: Faction) -> RaceChariot {
        chariots.first { $0.faction == faction }!
    }

    func index(of faction: Faction) -> Int {
        chariots.firstIndex { $0.faction == faction }!
    }

    public var racing: [RaceChariot] { chariots.filter { $0.status == .racing } }

    public func has(_ rule: OptionalRule) -> Bool { ruleset == .advanced && optionals.contains(rule) }
    /// Racing chariots and runaway teams (15): both are drawn for and take up squares.
    public var onTrack: [RaceChariot] { chariots.filter { $0.status == .racing || $0.status == .runaway } }
    /// Ruling 10.2: the race goes on while a driver can still finish, even one being dragged (16.4).
    var contenders: [RaceChariot] {
        let held = heldForGood
        return chariots.filter { !held.contains($0.faction) && ($0.status == .racing || ($0.status == .runaway && $0.dragging == true)) }
    }

    /// Chariots and teams that can never leave their squares. Runaways have no say in where they go, so any set of them
    /// shut in only by each other and by those already held, head-on or nose to tail, is held too.
    private var heldForGood: Set<Faction> {
        let held = Set(chariots.filter { $0.status == .racing ? $0.spent : $0.status == .runaway && $0.bestRun == 0 }.map(\.faction))
        var boxed = Set(chariots.filter { $0.status == .runaway && !held.contains($0.faction) }.map(\.faction))
        while true {
            var fixed = self
            fixed.chariots.removeAll { $0.status != .flipped && !held.contains($0.faction) && !boxed.contains($0.faction) }
            let shut = boxed.filter { fixed.shutsIn(chariot($0)) }
            if shut == boxed { return held.union(boxed) }
            boxed = shut
        }
    }

    // MARK: Orders

    public var awaitingOrders: [Faction] {
        guard stage == .orders else { return [] }
        return racing.map(\.faction).filter { orders[$0] == nil }
    }

    /// Only the player's own factions until the turn's movement starts.
    public func orders(visibleTo player: PlayerID) -> [Faction: Int] {
        guard stage == .orders else { return orders }
        return orders.filter { chariot($0.key).owner == player }
    }

    public mutating func submitTurnSpeed(_ speed: Int, for faction: Faction, by player: PlayerID, strain: Bool = false) throws {
        guard stage == .orders else { throw Failure.wrongStage }
        // The faction comes from the player and may not be in this race.
        guard chariots.contains(where: { $0.faction == faction && $0.owner == player }) else { throw Failure.notYourFaction(faction) }
        guard orders[faction] == nil else { throw Failure.alreadyOrdered(faction) }
        // 17.6: drivers on foot move before the next turn's speeds are written.
        guard !awaitingDriverChoice else { throw Failure.driverChoicePending }
        advanceTurnIfDue()
        let max = chariot(faction).stats.maximumTurnSpeed
        guard (0...max).contains(speed) else { throw Failure.speedOutOfRange(max: max) }
        orders[faction] = speed
        if strain, has(.voluntaryStraining) { strainOrders.insert(faction) }
    }

    /// 5.2: once every Turn Speed is in, draw the movement order from the cup.
    public mutating func startTurnIfReady(dice: inout some Dice) {
        guard stage == .orders, awaitingOrders.isEmpty else { return }
        landFallingWrecks(dice: &dice)
        guard pendingWreckRam == nil, !awaitingDriverChoice else { return }
        checkWeather(dice: &dice)
        order = dice.shuffled(onTrack.map(\.faction))
        turnStart = Dictionary(uniqueKeysWithValues: onTrack.map { ($0.faction, $0.team) })
        events.append(.turnStarted(turn: turn, order: order))
        stage = order.isEmpty ? .orders : .awaitingStart(order[0])
    }

    // MARK: Movement phase

    /// 6.5.2.1, 7.3.3: CDM not negative and no J or SS ban this turn.
    public func isStrainBanned(_ faction: Faction) -> Bool {
        let c = chariot(faction)
        return c.stats.driver.currentModifier < 0 || (c.noStrainThroughTurn ?? 0) >= turn
    }

    /// 6.5.2.1: whip in hand and endurance left, too.
    public func canStrain(_ faction: Faction) -> Bool {
        let s = chariot(faction).stats
        return chariot(faction).status == .racing && s.driver.hasWhip && s.team.endurance > 0 && !isStrainBanned(faction)
    }

    /// Straining is announced before any die is seen (6.5.2.2, first-turn special rule).
    /// `boost`: take the MF a held-off lash offers (9.4.1).
    public mutating func beginMove(strain: Bool, boost: Bool = false, dice: inout some Dice) throws {
        guard case .awaitingStart(let faction) = stage else { throw Failure.wrongStage }
        guard pendingWreckRam == nil else { throw Failure.attackPending }
        guard !awaitingDriverChoice else { throw Failure.driverChoicePending }
        landFallingWrecks(dice: &dice)
        if pendingWreckRam != nil || awaitingDriverChoice { return }
        let i = index(of: faction)
        // A wreck landing as its move starts can put it out (15.2.5): its turn passes untaken.
        guard [.racing, .runaway].contains(chariots[i].status) else {
            passTurn(after: faction)
            return
        }
        if chariots[i].status == .runaway {
            runawayPhase(i, dice: &dice)
            return
        }
        let cutting = chariots[i].stats.team.hasDeadHorse
        let blind = stillBlind(i, dice: &dice)
        // 27.6: the S written with the Turn Speed decides; the button at the start of the move doesn't.
        let strain = !blind && (has(.voluntaryStraining) ? strainOrders.contains(faction) && !cutting && canStrain(faction) : strain)
        if strain, cutting || !canStrain(faction) { throw Failure.cannotStrain }
        declared.append(DeclaredSpeed(at: events.count, turn: turn, faction: faction, speed: orders[faction]!, square: chariots[i].team,
                                      strainOrder: has(.voluntaryStraining) ? strainOrders.contains(faction) : nil))
        // 9.5.1, 9.4.3: injuries since the order was written cap it.
        let written = min(orders[faction]!, chariots[i].stats.maximumTurnSpeed)
        var phase = MovementPhase(faction: faction, turnSpeed: written, remaining: 0, path: [chariots[i].team])
        phase.book(.turnSpeed, now: orders[faction]!)
        phase.book(.injuries, now: written)
        let next = chariots[i].next
        chariots[i].next = NextPhase()
        phase.evasionCarried = next.evaded
        if next.speedLoss > 0 {
            phase.turnSpeed = min(phase.turnSpeed, max(chariots[i].stats.maximumTurnSpeed - next.speedLoss, 0))
            phase.book(.owed, now: phase.turnSpeed)
        }
        if blind, let fixed = chariots[i].stats.driver.daze?.blindSpeed { phase.turnSpeed = min(fixed, chariots[i].stats.maximumTurnSpeed) }
        phase.book(.blinded, now: phase.turnSpeed)

        // Ruling: the standing-start die comes off the written Turn Speed, not below zero.
        if turn == 1, has(.firstTurnAcceleration) {
            // 27.5: two dice less the driver modifier, in place of the standing-start die.
            let roll = roll(2, &dice)
            let lost = max(roll - chariots[i].stats.driver.currentModifier, 0)
            phase.standingStartRoll = lost
            phase.turnSpeed = max(phase.turnSpeed - lost, 0)
            events.append(.acceleration(faction, roll: roll, lost: lost))
        } else if turn == 1 {
            let roll = roll(1, &dice)
            phase.standingStartRoll = roll
            phase.turnSpeed = max(phase.turnSpeed - roll, 0)
            events.append(.standingStart(faction, roll: roll))
        }
        phase.book(.standingStart, now: phase.turnSpeed)
        // 12.4: read before a carcass can join it in the team's square.
        let fallen = landedOn.remove(faction) != nil ? wreckUnderfoot(chariots[i]) : nil
        if cutting { cutFree(i, phase: &phase, dice: &dice) }
        phase.book(.cutFree, now: phase.turnSpeed)
        if chariots[i].stats.team.horses.isEmpty {
            stage = .moving(phase)
            chariots[i].status = .flipped
            events.append(.flipped(faction, .noHorses))
            if ruleset == .advanced { wrecks.append(Wreck(faction: faction, square: chariots[i].car)) }
            endPhase(faction)
            return
        }
        if strain {
            var roll = roll(1, &dice)
            if chariots[i].stats.driver.armWound { roll = (roll + 1) / 2 }
            let added = min(roll, chariots[i].stats.team.endurance)
            phase.strainRoll = roll
            phase.strainAdded = added
            phase.book(.whip, now: phase.totalSpeed)
            events.append(.strained(faction, roll: roll, added: added))
            loseEndurance(i, added)
        }
        if !chariots[i].stats.team.hasDeadHorse {
            phase.lashAdded = next.forcedBoost + (boost ? next.optionalBoost : 0)
            if boost, next.optionalBoost > 0, declared.last?.faction == faction { declared[declared.count - 1].optionalMFs = next.optionalBoost }
        }
        phase.book(.lash, now: phase.totalSpeed)
        phase.remaining = phase.totalSpeed
        stage = .moving(phase)
        // 12.4: a wreck that fell onto this chariot is jumped before it moves.
        if let fallen {
            runOverWreck(i, extra: jumpModifier(at: fallen), dice: &dice)
            guard chariots[i].status == .racing else { return }
        }
        // 7.4.1: a damaged wheel is checked before a phase of 14 or more MFs.
        if phase.totalSpeed >= 14, !wheelChecks(i, dice: &dice) { return }
        finishIfDone()
    }

    /// 9.5.3: one die per live horse, less CDM, comes off the Turn Speed; below zero fails.
    private mutating func cutFree(_ i: Int, phase: inout MovementPhase, dice: inout some Dice) {
        phase.cuttingFree = true
        chariots[i].cutFreeTurn = turn
        guard chariots[i].stats.driver.hasKnife else {
            events.append(.noKnife(chariots[i].faction))
            phase.turnSpeed = 0
            return
        }
        let live = chariots[i].stats.team.horses.filter { !$0.isDead }.count
        let roll = roll(live, &dice)
        let left = phase.turnSpeed - (roll - chariots[i].stats.driver.currentModifier)
        events.append(.cutFree(chariots[i].faction, roll: roll, success: left >= 0))
        guard left >= 0, let dead = chariots[i].stats.team.horses.firstIndex(where: \.isDead) else {
            phase.turnSpeed = 0
            return
        }
        chariots[i].stats.team.cutLoose = (chariots[i].stats.team.cutLoose ?? []) + [chariots[i].stats.team.places[dead]]
        let cut = chariots[i].stats.team.horses.remove(at: dead)
        chariots[i].stats.team.cutSpeed = (chariots[i].stats.team.cutSpeed ?? 0) + cut.speed
        if has(.horseCarcasses) {
            wrecks.append(Wreck(faction: chariots[i].faction, square: chariots[i].team, jumpModifier: -1, carcass: true))
            events.append(.carcass(chariots[i].faction, square: chariots[i].team))
        }
        phase.turnSpeed = chariots[i].stats.team.hasDeadHorse ? 0 : left
    }

    /// The Turn Speed written this turn, once the faction's counter is drawn (5.2–5.5).
    public func writtenSpeed(_ faction: Faction) -> Int? {
        let mover: Faction
        switch stage {
        case .awaitingStart(let f): mover = f
        case .moving(let p): mover = p.faction
        default: return nil
        }
        guard let i = order.firstIndex(of: faction), let j = order.firstIndex(of: mover), i <= j else { return nil }
        return orders[faction]
    }

    public var currentPhase: MovementPhase? {
        if case .moving(let phase) = stage { return phase }
        return nil
    }

    func occupant(_ id: SquareID, ignoring faction: Faction? = nil) -> Faction? {
        let cell = track.cell(id)
        // 16.5: a dragged driver doesn't hold his square; a team may come onto it to ram him.
        return chariots.first {
            ($0.status == .racing || $0.status == .runaway) && $0.faction != faction
                && (track.cell($0.team) == cell || (($0.status == .racing || $0.emptyCar == true) && track.cell($0.car) == cell))
        }?.faction
    }

    func isOccupied(_ id: SquareID, ignoring faction: Faction? = nil) -> Bool {
        occupant(id, ignoring: faction) != nil
    }

    /// 6.7.1: a chariot directly ahead stops both forward movement and lane changes, which
    /// begin with a step forward.
    public func isBlocked(_ faction: Faction) -> Bool {
        isOccupied(track.square(chariot(faction).team).next, ignoring: faction)
    }

    /// Team square, then car square behind it in the new lane (6.4.5).
    private func landing(_ action: MoveAction, for c: RaceChariot) -> Result<(SquareID, SquareID), Failure> {
        let team = track.square(c.team)
        switch action {
        case .forward:
            if isBlocked(c.faction) { return .failure(.blocked) }
            return .success((team.next, c.team))
        case .laneChange(let side):
            if isBlocked(c.faction) { return .failure(.blocked) }
            guard let target = track.laneChangeTarget(from: c.team, side: side) else {
                return .failure(isWall(track.square(team.next), side) ? .wall : .noSquare)
            }
            return pair(target, for: c)
        case .sideslip(let side):
            let blocked = isBlocked(c.faction)
            if !blocked, probingSideslip { return .failure(.notBlocked) }
            guard let target = sideslipTarget(from: c.team, side: side) else {
                return .failure(!blocked ? .notBlocked : isWall(team, side) ? .wall : .noSquare)
            }
            let landed = pair(target, for: c)
            if !blocked, case .success = landed, !boxedIn() { return .failure(.notBlocked) }
            if !blocked, case .failure = landed { return .failure(.notBlocked) }
            return landed
        case .brake:
            return .success((c.team, c.car))
        }
    }

    /// 6.7.3: a chariot not yet blocked may sideslip if no route of forward and lane-change steps
    /// spends every MF it has left. Ruling (ttt, 2026-12-17): a route that needs braking doesn't count.
    func boxedIn() -> Bool {
        guard let phase = currentPhase else { return false }
        var probe = scratch()
        probe.probingSideslip = true
        var dead = Set<BoxedKey>()
        return !probe.spendsAll(phase.faction, dead: &dead)
    }

    private struct BoxedKey: Hashable {
        var team: SquareID
        var car: SquareID
        var left: Int
        var checked: Int?
    }

    /// Strain checks are taken as "no effect": they are risks, not refusals. Finishing spends the rest;
    /// a certain flip (8.4.1, 14.2) doesn't.
    private func spendsAll(_ faction: Faction, dead: inout Set<BoxedKey>) -> Bool {
        guard let phase = currentPhase, phase.faction == faction else { return false }
        let c = chariot(faction)
        let key = BoxedKey(team: c.team, car: c.car, left: phase.remaining, checked: phase.checkedSafeSpeed)
        if dead.contains(key) { return false }
        for action in [MoveAction.forward, .laneChange(.outside), .laneChange(.inside)] where check(action) == nil {
            var next = self
            guard (try? next.perform(action)) != nil else { continue }
            next.skipPendingCheck()
            let after = next.chariot(faction)
            if after.status == .finished { return true }
            guard after.status == .racing else { continue }
            if track.cost(of: action, to: after.team) == phase.remaining || next.spendsAll(faction, dead: &dead) { return true }
        }
        dead.insert(key)
        return false
    }

    /// 6.7.3: in a corner, only a square totally beside or partially behind.
    func sideslipTarget(from id: SquareID, side: Track.Side) -> Square? {
        let candidates = track.beside(id, side: side)
        return candidates.first { track.relation(of: $0.id, to: id) == .parallel }
            ?? candidates.filter { track.relation(of: $0.id, to: id) == .partiallyBehind }.max { $0.span.mid < $1.span.mid }
    }

    private func pair(_ target: Square, for c: RaceChariot) -> Result<(SquareID, SquareID), Failure> {
        guard let car = carSquare(behind: target, from: c) else { return .failure(.noSquare) }
        if isOccupied(target.id, ignoring: c.faction) || isOccupied(car, ignoring: c.faction) {
            return .failure(.occupied)
        }
        return .success((target.id, car))
    }

    /// Leaving the start boxes, the square behind is the new lane's start box, not the end of turn 2.
    func carSquare(behind target: Square, from c: RaceChariot) -> SquareID? {
        guard track.square(c.car).isStart else { return target.previous }
        return track.squares.first { $0.isStart && $0.lane == target.lane && $0.next == target.id }?.id ?? target.previous
    }

    func isWall(_ square: Square, _ side: Track.Side) -> Bool {
        side == .inside ? square.lane == 1 : square.lane == track.laneCount
    }

    /// The corner square (team's or car's) that would need a new strain check (6.3.2, 7.2).
    func strainTrigger(team: SquareID, car: SquareID, phase: MovementPhase) -> (square: Square, safe: Int)? {
        let corner = [team, car].map(track.square).filter { $0.safeSpeed != nil }
        guard let square = corner.min(by: { $0.safeSpeed! < $1.safeSpeed! }), let safe = safeSpeed(square),
              phase.strainSpeed > safe, safe < (phase.checkedSafeSpeed ?? .max)
        else { return nil }
        return (square, safe)
    }

    /// The speed and corner speed behind a check, for its result card.
    func strainDetail(_ square: Square, safe: Int, speed: Int? = nil, phase: MovementPhase?) -> StrainDetail {
        let nz = { (n: Int) in n == 0 ? nil : n }
        return StrainDetail(speed: speed ?? phase?.strainSpeed ?? 0, turnSpeed: phase?.turnSpeed,
                            strainAdded: phase.flatMap { nz($0.strainAdded) }, lashAdded: phase.flatMap { nz($0.lashAdded) },
                            evasion: phase?.evasionCarried.flatMap(nz), lane: square.lane,
                            laneSpeed: square.safeSpeed ?? safe, cornerSpeed: safe, mud: weather?.mud == true ? true : nil)
    }

    /// Added to a corner strain roll before CDM: weather and a lopsided car (7.3.2).
    public func strainRollBonus(_ c: RaceChariot) -> Int {
        strainWeather(c) + (c.stats.car.lopsided ? 2 : 0)
    }

    /// A lane change or sideslip onto neutral ground, which has no inside.
    private func landsNeutral(_ action: MoveAction, for c: RaceChariot) -> Bool {
        guard let side = action.side else { return false }
        let target = action.isSideslip ? sideslipTarget(from: c.team, side: side) : track.laneChangeTarget(from: c.team, side: side)
        return target.map { track.isNeutral($0.id) } ?? false
    }

    public func check(_ action: MoveAction) -> Failure? {
        guard let phase = currentPhase else { return .wrongStage }
        if phase.pendingCheck != nil { return .strainCheckPending }
        if phase.pendingJump != nil || phase.pendingRunDown == true || phase.pendingSkid != nil { return .wreckJumpPending }
        if phase.pendingAttack != nil { return .attackPending }
        let c = chariot(phase.faction)
        let neutral = landsNeutral(action, for: c)
        let cost = neutral && !action.isSideslip ? 1 : action.cost
        guard cost > 0, cost <= phase.remaining else { return .notEnoughMovement }
        if case .brake(let n) = action, c.stats.team.endurance < n || phase.cuttingFree { return .notEnoughEndurance }
        if !neutral, action == .laneChange(.inside) || action == .sideslip(.inside), (c.noInsideThroughTurn ?? 0) >= turn {
            return .insideBanned
        }
        if (c.stats.driver.daze?.straightThrough ?? 0) >= turn, let side = action.side {
            // 27.2.1 6-8: sideways only to avoid a chariot, and outside where possible.
            if check(.forward) == nil { return .mustGoStraight }
            if side == .inside, !neutral, check(.laneChange(.outside)) == nil { return .mustGoStraight }
        }
        switch landing(action, for: c) {
        case .failure(let failure):
            return failure
        case .success(let (team, car)):
            // Braking stays put and enters no corner square, so the strain ban never refuses it (6.6.1).
            if !action.isBrake, isStrainBanned(c.faction), !finishes(c, team: team),
               strainTrigger(team: team, car: car, phase: phase) != nil {
                return .strainBanned
            }
        }
        return nil
    }

    public func legalActions() -> [MoveAction] {
        guard let phase = currentPhase else { return [] }
        let moves: [MoveAction] = [.forward, .laneChange(.inside), .laneChange(.outside), .sideslip(.inside), .sideslip(.outside)]
        let brakes = (0..<phase.remaining).map { MoveAction.brake($0 + 1) }
        return (moves + brakes).filter { check($0) == nil }
    }

    /// Sideslips last: away from a chariot ahead they need the `boxedIn` search.
    func hasLegalAction() -> Bool {
        guard let phase = currentPhase else { return false }
        let ordinary: [MoveAction] = [.forward, .laneChange(.inside), .laneChange(.outside)] + (0..<phase.remaining).map { .brake($0 + 1) }
        return (ordinary + [.sideslip(.inside), .sideslip(.outside)]).contains { check($0) == nil }
    }

    /// Legal next steps with where each lands, for the client to preview.
    public func options() -> [MoveOption] {
        guard let phase = currentPhase else { return [] }
        let c = chariot(phase.faction)
        return legalActions().compactMap { action in
            guard case .success(let (team, car)) = landing(action, for: c) else { return nil }
            return MoveOption(action: action, team: team, car: car)
        }
    }

    /// Cheapest forward and lane-change steps that put the team on `target` this phase.
    public func route(to target: SquareID) -> [MoveAction]? {
        let map = reach()
        guard let end = map[target] != nil ? target : finish(towards: target, in: map) else { return nil }
        return path(to: end, in: map)
    }

    func path(to target: SquareID, in map: [SquareID: ReachStep]) -> [MoveAction] {
        var path: [MoveAction] = [], at: SquareID? = target
        while let id = at, let step = map[id] {
            path.insert(step.action, at: 0)
            at = step.from
        }
        return path
    }

    /// The move ends at the line, so a target beyond it means finishing with the most MF left.
    private func finish(towards target: SquareID, in map: [SquareID: ReachStep]) -> SquareID? {
        let goal = track.square(target)
        let rank = { (id: SquareID, step: ReachStep) in (-step.left, abs(track.square(id).lane - goal.lane), id) }
        return map.filter { $0.value.finishes && track.square($0.key).segment == goal.segment }
            .min { rank($0.key, $0.value) < rank($1.key, $1.value) }?.key
    }

    /// Every square the team can reach with the movement factors left this phase, by forward and
    /// lane-change steps. Each is reached by its cheapest route in MF, and between equal costs by the
    /// one with the fewest corner strain checks (checks assume "no effect", as previews do).
    public func reach() -> [SquareID: ReachStep] {
        guard let phase = currentPhase else { return [:] }
        let faction = phase.faction
        // The chart row is the roll plus weather and a lopsided car, less CDM.
        let modifier = chariot(faction).stats.driver.currentModifier - strainRollBonus(chariot(faction))
        let start = chariot(faction).team
        typealias Node = (race: Race, square: SquareID, cost: Int, checks: Int, safe: Double)
        var map: [SquareID: ReachStep] = [:]
        var settled: Set<SquareID> = [start]
        var frontier: [Node] = [(scratch(), start, 0, 0, 1)]
        let better = { (a: ReachStep, cost: Int, checks: Int) in (cost, checks) < (a.cost, a.checks) }
        while !frontier.isEmpty {
            let i = frontier.indices.min { (frontier[$0].cost, frontier[$0].checks) < (frontier[$1].cost, frontier[$1].checks) }!
            let node = frontier.remove(at: i)
            if node.square != start {
                guard !settled.contains(node.square) else { continue }
                settled.insert(node.square)
            }
            guard let p = node.race.currentPhase, p.faction == faction else { continue }
            for action in [MoveAction.forward, .laneChange(.outside), .laneChange(.inside)] where node.race.check(action) == nil {
                var next = node.race
                guard (try? next.perform(action)) != nil else { continue }
                var checks = node.checks, safe = node.safe
                if let check = next.currentPhase?.pendingCheck {
                    checks += 1
                    safe *= CornerStrainChart.odds(points: check.points, modifier: modifier)[.none] ?? 0
                }
                next.skipPendingCheck()
                let square = next.chariot(faction).team
                let spent = track.cost(of: action, to: square), cost = node.cost + spent
                guard square != start, !settled.contains(square) else { continue }
                if let old = map[square], !better(old, cost, checks) { continue }
                map[square] = ReachStep(from: node.square == start ? nil : node.square, action: action, cost: cost,
                                        left: p.remaining - spent, checks: checks, strainChance: 1 - safe,
                                        finishes: next.chariot(faction).status == .finished)
                frontier.append((next, square, cost, checks, safe))
            }
        }
        return map
    }

    /// The path's outcome assuming every corner strain check comes up "no effect".
    public func preview(_ path: [MoveAction]) throws -> Race {
        try preview(path, from: self)
    }

    private func preview(_ path: [MoveAction], from start: Race) throws -> Race {
        var trial = start
        for action in path {
            try trial.perform(action)
            trial.skipPendingCheck()
        }
        return trial
    }

    /// A copy without the logs, for trying steps: appending to a shared log would copy all of it.
    func scratch() -> Race {
        var r = self
        r.events = []
        r.snapshots = []
        return r
    }

    /// A plotted path is checked whole, then applied until a chance result changes things;
    /// the player plots the rest from there.
    @discardableResult
    public mutating func commit(_ path: [MoveAction], dice: inout some Dice) throws -> CommitOutcome {
        _ = try preview(path, from: scratch())
        var trial = self
        for (n, action) in path.enumerated() {
            try trial.perform(action)
            if trial.currentPhase?.pendingJump != nil, trial.resolveWreckJump(dice: &dice) != .none, n < path.count - 1 {
                self = trial
                return CommitOutcome(applied: n + 1, interrupted: true)
            }
            if trial.currentPhase?.pendingSkid != nil, trial.resolveSkid(dice: &dice), n < path.count - 1 {
                self = trial
                return CommitOutcome(applied: n + 1, interrupted: true)
            }
            if trial.currentPhase?.pendingRunDown == true {
                trial.resolveRunDown(dice: &dice)
                if n < path.count - 1 {
                    self = trial
                    return CommitOutcome(applied: n + 1, interrupted: true)
                }
            }
            if trial.currentPhase?.pendingCheck != nil {
                let result = trial.resolveStrainCheck(dice: &dice)
                if result != .none, n < path.count - 1 {
                    self = trial
                    return CommitOutcome(applied: n + 1, interrupted: true)
                }
            }
        }
        self = trial
        return CommitOutcome(applied: path.count, interrupted: false)
    }

    public mutating func perform(_ action: MoveAction) throws {
        if let failure = check(action) { throw failure }
        guard var phase = currentPhase, case .success(let (team, car)) = landing(action, for: chariot(phase.faction))
        else { return }
        let i = index(of: phase.faction)
        if let under = phase.wreckUnder, track.cell(team) != track.cell(under) {
            phase.wreckUnder = nil
            phase.pendingJump = under
        }
        if let wreck = wreck(at: team), track.cell(team) != track.cell(chariots[i].team) { phase.wreckUnder = wreck.square }
        if runDown(at: team, by: phase.faction) { phase.pendingRunDown = true }
        if case .laneChange(let side) = action, skidFaces(chariots[i]) != nil { phase.pendingSkid = side }
        chariots[i].team = team
        chariots[i].car = car
        let cost = track.cost(of: action, to: team)
        phase.remaining -= cost
        phase.used += cost
        phase.record(MFSpend(cost, action: action, square: team))
        if team != phase.path.last { phase.path.append(team) }
        stage = .moving(phase)
        events.append(.moved(phase.faction, action, team: team, car: car))
        if case .brake(let n) = action { loseEndurance(i, n) }
        if passedMarker(i) { return }
        let trigger = action.isBrake ? nil : strainTrigger(team: team, car: car, phase: phase)
        let wasExhausted = chariots[i].stats.team.endurance <= 0
        var strainLoss = 0
        if let trigger {
            // 6.5.1.1: one endurance per MF over the lowest safe speed entered this phase.
            let points = phase.strainSpeed - trigger.safe
            strainLoss = max(points - phase.cornerStrainLoss, 0)
            phase.cornerStrainLoss += strainLoss
            phase.pendingCheck = StrainCheck(square: trigger.square.id, points: points, enduranceLost: strainLoss,
                                             checkedBefore: phase.checkedSafeSpeed,
                                             detail: strainDetail(trigger.square, safe: trigger.safe, phase: phase))
            phase.checkedSafeSpeed = trigger.safe
        }
        stage = .moving(phase)
        if trigger != nil {
            if wasExhausted {
                // 8.4.1: with no endurance, corners are taken at the safe speed or the chariot flips.
                flip(i, .exhaustedInCorner)
                return
            }
            loseEndurance(i, strainLoss)
            return
        }
        finishIfDone()
    }

    // MARK: Chance and consequences

    /// Preview only: record the check without rolling, as if it came up "no effect".
    public mutating func skipPendingCheck() {
        if var phase = currentPhase, phase.pendingJump != nil || phase.pendingRunDown == true || phase.pendingSkid != nil {
            phase.pendingJump = nil
            phase.pendingRunDown = nil
            phase.pendingSkid = nil
            stage = .moving(phase)
            finishIfDone()
        }
        guard var phase = currentPhase, let check = phase.pendingCheck else { return }
        phase.pendingCheck = nil
        stage = .moving(phase)
        events.append(.cornerStrain(phase.faction, square: check.square, points: check.points,
                                    enduranceLost: check.enduranceLost, roll: nil, result: nil))
        finishIfDone()
    }

    /// 7.3: roll 3 dice minus CDM on the Corner Strain Chart and apply the result.
    @discardableResult
    public mutating func resolveStrainCheck(dice: inout some Dice) -> CornerStrainResult {
        guard var phase = currentPhase, let check = phase.pendingCheck else { return .none }
        phase.pendingCheck = nil
        stage = .moving(phase)
        let result = strainCheck(index(of: phase.faction), check, dice: &dice)
        if currentPhase?.faction == phase.faction { finishIfDone() }
        return result
    }

    /// 7.3.2, 7.3.3; also for chariots forced inside outside their own phase. `slip`: the way S and SS go.
    @discardableResult
    mutating func strainCheck(_ i: Int, _ check: StrainCheck, slip: Track.Side = .outside, dice: inout some Dice) -> CornerStrainResult {
        let faction = chariots[i].faction
        // 7.4.1: a damaged wheel is also checked whenever the chariot strains in a corner.
        guard wheelChecks(i, dice: &dice) else { return .flip }
        guard spearSlip(i, dice: &dice) else { return .flip }

        let roll = roll(3, &dice)
        let modifier = chariots[i].stats.driver.currentModifier
        let lopsided = chariots[i].stats.car.lopsided ? 2 : 0
        let weatherRoll = strainWeather(chariots[i])
        let row = CornerStrainChart.row(roll: roll + weatherRoll + lopsided, modifier: modifier)
        let result = CornerStrainChart.result(row: row, points: check.points)
        var detail = check.detail
        detail?.weatherRoll = weatherRoll == 0 ? nil : weatherRoll
        detail?.raining = weather?.raining == true ? true : nil
        detail?.lopsided = lopsided == 0 ? nil : lopsided
        detail?.modifier = modifier
        events.append(.cornerStrain(faction, square: check.square, points: check.points,
                                    enduranceLost: check.enduranceLost, roll: roll, result: result, row: row, detail: detail))
        switch result {
        case .none:
            break
        case .sideslip:
            chariots[i].noInsideThroughTurn = turn
            _ = forcedSideways(i, lanes: 1, side: slip, swerve: false, dice: &dice)
        case .doubleSideslip:
            chariots[i].noInsideThroughTurn = turn
            chariots[i].noStrainThroughTurn = turn + 1
            _ = forcedSideways(i, lanes: 2, side: slip, swerve: false, dice: &dice)
        case .jostle:
            jostle(i)
        case .leftHorse, .rightHorse:
            injureHorse(i, horse: result == .leftHorse ? 0 : chariots[i].stats.team.horses.count - 1, dice: &dice)
        case .flip:
            flip(i, check.detail?.swerve == true ? .swerve : .cornerStrain)
        }
        return result
    }

    /// 7.3.3 J and 7.3.5; also the 14.3 wreck-jump J.
    mutating func jostle(_ i: Int) {
        chariots[i].stats.driver.currentModifier -= 3
        // An SS ban on next turn must outlast this one.
        chariots[i].noStrainThroughTurn = max(chariots[i].noStrainThroughTurn ?? 0, turn)
        events.append(.jostled(chariots[i].faction, modifier: chariots[i].stats.driver.currentModifier))
        guard let phase = currentPhase, phase.faction == chariots[i].faction else { return }
        // 7.3.3, 7.3.5.3: whip MFs and MFs over the new maximum are lost unless already used; their endurance stays paid.
        capSpeed(i, to: min(chariots[i].stats.maximumTurnSpeed, phase.turnSpeed + phase.lashAdded), for: .jostle)
    }

    mutating func capSpeed(_ i: Int, to maximum: Int, for reason: MFLoss) {
        guard var phase = currentPhase, phase.faction == chariots[i].faction else { return }
        let left = min(phase.remaining, max(maximum - phase.used, 0))
        phase.record(MFSpend(phase.remaining - left, lost: reason))
        phase.remaining = left
        stage = .moving(phase)
    }

    /// 7.3.3 S/SS and 9.4.3 S: free sideways moves; 7.3.4 and 9.6 when blocked. A dead horse
    /// holds the chariot still (9.5.2). Returns false if the chariot flipped.
    mutating func forcedSideways(_ i: Int, lanes: Int, side: Track.Side, swerve: Bool, dice: inout some Dice) -> Bool {
        let faction = chariots[i].faction
        guard !chariots[i].stats.team.hasDeadHorse else { return true }
        for lane in 1...lanes {
            let team = track.square(chariots[i].team)
            if isWall(team, side) {
                flip(i, .wall)
                return false
            }
            guard let target = sideslipTarget(from: team.id, side: side), let car = carSquare(behind: target, from: chariots[i]) else { return true }
            let carBlocker = occupant(car, ignoring: faction)
            if let blocker = carBlocker ?? occupant(target.id, ignoring: faction) {
                // 9.6.3: the forced chariot stays put and is slower next phase.
                chariots[i].next.speedLoss += 1
                let b = chariot(blocker)
                if carBlocker != nil {
                    // 9.6.2: our car into their team or car; 7.3.4 doubles the penalty if no lane was slipped.
                    let penalty = lanes == 2 && lane == 1 ? -6 : -3
                    announceInvoluntary(Attack(attacker: faction, defender: blocker, kind: .ram,
                                               target: track.cell(b.team) == track.cell(car) ? .team : .car, side: side.opposite,
                                               involuntary: true, modifierPenalty: penalty))
                } else {
                    // 9.6.1: our team into them, as if their car rammed our horses.
                    announceInvoluntary(Attack(attacker: blocker, defender: faction, kind: .ram, target: .team,
                                               side: side, involuntary: true))
                }
                return true
            }
            chariots[i].team = target.id
            chariots[i].car = car
            if var phase = currentPhase, phase.faction == faction {
                phase.path.append(target.id)
                stage = .moving(phase)
            }
            events.append(swerve ? .swerved(faction, team: target.id, car: car) : .forcedSideslip(faction, team: target.id, car: car))
            if passedMarker(i) { return true }
            if var phase = currentPhase, phase.faction == faction, let under = phase.wreckUnder, track.cell(target.id) != track.cell(under) {
                // 14.2: off the wreck, so it is jumped now rather than flipped on.
                phase.wreckUnder = nil
                stage = .moving(phase)
                runOverWreck(i, extra: jumpModifier(at: under), dice: &dice)
                if chariots[i].status != .racing { return false }
            }
            if side == .inside {
                forcedInsideStrain(i, dice: &dice)
                if chariots[i].status != .racing { return false }
                if chariots[i].stats.team.hasDeadHorse { return true }
            }
            if lane < lanes, var phase = currentPhase, phase.pendingAttack != nil {
                // Ruling 27.2: a ram the strain check caused is resolved before the rest of the push.
                phase.pendingPush = PendingPush(faction: faction, lanes: lanes - lane, side: side)
                stage = .moving(phase)
                return true
            }
        }
        return true
    }

    /// Ruling 27.2: the push goes on from where the ram left the chariot, even if the ram ended the thrower's move.
    mutating func finishPush(_ push: PendingPush, dice: inout some Dice) {
        if var phase = currentPhase {
            phase.pendingPush = nil
            stage = .moving(phase)
        }
        guard stage != .over, chariot(push.faction).status == .racing else { return }
        _ = forcedSideways(index(of: push.faction), lanes: push.lanes, side: push.side, swerve: false, dice: &dice)
    }

    /// 9.5 table, 9.5.1, 9.5.2: injury to one horse; a dead horse costs endurance and stops
    /// the chariot until cut free.
    /// `critical`: an attacker's hit, open to 27.4.
    mutating func injureHorse(_ i: Int, horse: Int, modifier: Int = 0, critical: Bool = false, dice: inout some Dice) {
        let roll = roll(2, &dice) + modifier
        hurtHorse(i, horse: horse, points: HorseInjuryTable.points(roll: roll), roll: roll)
        guard critical, has(.criticalHorseHits), chariots[i].status != .flipped,
              !chariots[i].stats.team.horses[horse].isDead else { return }
        let crit = self.roll(2, &dice)
        let h = chariots[i].stats.team.horses[horse]
        let extra = CriticalHorseHitsTable.extra(roll: crit) ?? h.speed - h.damage
        events.append(.criticalHorseHit(chariots[i].faction, horse: horse + 1, roll: crit, extra: extra, killed: crit == 12))
        if extra > 0 { hurtHorse(i, horse: horse, points: extra, roll: crit) }
    }

    mutating func hurtHorse(_ i: Int, horse: Int, points: Int, roll: Int, announce: Bool = true) {
        var team = chariots[i].stats.team
        let wasDead = team.horses[horse].isDead
        let points = min(points, team.horses[horse].speed - team.horses[horse].damage)
        team.horses[horse].damage += points
        let dead = !wasDead && team.horses[horse].isDead
        chariots[i].stats.team.horses = team.horses
        var lost = 0
        if dead {
            chariots[i].stats.team.horsesLost += 1
            // Ruling: the last horse takes all the endurance left.
            let fraction = [4, 3, 2, 1][min(chariots[i].stats.team.horsesLost, 4) - 1]
            lost = max(chariots[i].stats.team.endurance, 0) / fraction
            capSpeed(i, to: 0, for: .horseInjury)
        }
        if announce || dead {
            events.append(.horseInjured(chariots[i].faction, horse: horse + 1, roll: roll, points: points, dead: dead, enduranceLost: lost,
                                        left: team.horses[horse].speed - team.horses[horse].damage))
        }
        loseEndurance(i, lost)
        // 9.5.1: Turn Speed falls with team speed.
        if var phase = currentPhase, phase.faction == chariots[i].faction {
            let cap = chariots[i].stats.maximumTurnSpeed
            if phase.turnSpeed > cap {
                phase.turnSpeed = cap
                stage = .moving(phase)
                capSpeed(i, to: cap + phase.strainAdded, for: .horseInjury)
            }
        }
    }

    /// Every damaged wheel. Returns false if the chariot flipped.
    mutating func wheelChecks(_ i: Int, dice: inout some Dice) -> Bool {
        for left in [true, false] {
            let damage = left ? chariots[i].stats.car.leftWheelDamage : chariots[i].stats.car.rightWheelDamage
            guard damage > 0 else { continue }
            guard wheelCheck(i, left: left, dice: &dice) else { return false }
        }
        return true
    }

    /// 7.4.3: two dice; over the damage is fine, equal adds one, under loses the wheel.
    mutating func wheelCheck(_ i: Int, left: Bool, dice: inout some Dice) -> Bool {
        let damage = left ? chariots[i].stats.car.leftWheelDamage : chariots[i].stats.car.rightWheelDamage
        let roll = roll(2, &dice) - (chariots[i].stats.car.lopsided ? 1 : 0)
        events.append(.wheelCheck(chariots[i].faction, left: left, roll: roll, damage: damage))
        if roll == damage {
            if left { chariots[i].stats.car.leftWheelDamage += 1 } else { chariots[i].stats.car.rightWheelDamage += 1 }
        } else if roll < damage {
            flip(i, .wheel)
            return false
        }
        return true
    }

    /// 8.4.4: the first time endurance runs out, the driver modifier drops by one for good.
    mutating func loseEndurance(_ i: Int, _ amount: Int) {
        guard amount > 0 else { return }
        chariots[i].stats.team.endurance -= amount
        if chariots[i].stats.team.endurance <= 0, !chariots[i].exhausted {
            chariots[i].exhausted = true
            chariots[i].stats.driver.modifier -= 1
            chariots[i].stats.driver.currentModifier -= 1
            events.append(.exhausted(chariots[i].faction))
        }
    }

    mutating func flip(_ i: Int, _ cause: FlipCause) {
        guard chariots[i].status == .racing else { return }
        chariots[i].status = .flipped
        events.append(.flipped(chariots[i].faction, cause))
        if ruleset == .advanced {
            // 16.7: the car only goes on with a team that can run.
            let empty = cause == .pulledOut && !chariots[i].stats.team.hasDeadHorse
            if !empty { fallingWrecks.append(Wreck(faction: chariots[i].faction, square: chariots[i].car)) }
            becomeRunaway(i, emptyCar: empty)
        }
        // Ruling: the rest of the attack is resolved before the mover's team runs on.
        if currentPhase?.faction == chariots[i].faction, !resolvingAttack { endFlippedPhase() }
    }

    /// 15.1: the team completes the flipped chariot's move.
    mutating func endFlippedPhase() {
        guard let phase = currentPhase else { return }
        let i = index(of: phase.faction)
        if chariots[i].status == .runaway {
            stage = .awaitingStart(phase.faction)
            let moved = runaway(i, mfs: phase.remaining, speed: phase.strainSpeed)
            if moved > 0 { chariots[i].pendingDrag?.moved = true }
        }
        endPhase(phase.faction)
    }

    /// 6.2.2: every MF must be spent. 6.7.4: a chariot that can neither move nor brake loses
    /// its remaining endurance and, if blocked, takes an involuntary ram from the chariot ahead.
    mutating func finishIfDone() {
        guard var phase = currentPhase, phase.pendingCheck == nil, phase.pendingJump == nil, phase.pendingRunDown != true,
              phase.pendingSkid == nil,
              phase.pendingAttack == nil else { return }
        if phase.remaining > 0 {
            guard !hasLegalAction() else { return }
            let i = index(of: phase.faction)
            // Ruling (ttt, 2026-12-14): braking is barred on the cut-free turn (9.5.2), so the MFs it can't spend are just lost.
            let lost = phase.cuttingFree ? 0 : max(chariots[i].stats.team.endurance, 0)
            events.append(.stuck(phase.faction, enduranceLost: lost))
            loseEndurance(i, lost)
            phase.record(MFSpend(phase.remaining, lost: .stuck))
            phase.remaining = 0
            stage = .moving(phase)
            if !phase.cuttingFree, let ahead = occupant(track.square(chariots[i].team).next, ignoring: phase.faction),
               chariot(ahead).status == .racing {
                announceInvoluntary(Attack(attacker: ahead, defender: phase.faction, kind: .ram, target: .team,
                                           side: .outside, involuntary: true, fromAhead: true))
                return
            }
        }
        if phase.wreckUnder != nil {
            flip(index(of: phase.faction), .wreck)
            return
        }
        endPhase(phase.faction)
    }

    /// 10.1–10.3: counts a corner entered in race order, removes a marker for the first chariot
    /// there, and finishes a chariot leaving the last stretch. Returns true if it finished.
    @discardableResult
    mutating func passedMarker(_ i: Int, remaining runawayLeft: Int? = nil) -> Bool {
        let c = chariots[i]
        // Rulings 28.4: a wrong-way team counts no corners, however it is moved.
        guard c.wrongWay != true, enteringCorner(c, team: c.team) else { return false }
        chariots[i].cornersEntered += 1
        let n = chariots[i].cornersEntered
        let removed = LapMarkers.total - markers.eggs - markers.dolphins
        // Ruling: a team with no driver behind it takes no marker and cannot start the final turn.
        if n > removed, c.status == .racing || c.dragging == true {
            let egg = n % 2 == 0
            if egg { markers.eggs -= 1 } else { markers.dolphins -= 1 }
            events.append(.markerRemoved(c.faction, egg: egg, eggs: markers.eggs, dolphins: markers.dolphins))
            if n == LapMarkers.total {
                finalTurn = turn
                events.append(.finalTurn(c.faction, turn: turn))
            }
        }
        guard n == LapMarkers.total else { return false }
        if c.status == .runaway, c.dragging != true {
            chariots[i].status = .flipped
            events.append(.teamLeft(c.faction))
            return true
        }
        // A runaway counts its own MFs: in its flip phase the phase's remaining stopped at the flip.
        let remaining = runawayLeft ?? currentPhase.flatMap { $0.faction == c.faction ? $0.remaining : nil } ?? 0
        chariots[i].status = .finished
        chariots[i].finishRemaining = remaining
        events.append(.finished(c.faction, remaining: remaining))
        if currentPhase?.faction == c.faction { endPhase(c.faction) }
        return true
    }

    /// Corners alternate along the course, starting with the one after the home straight.
    func enteringCorner(_ c: RaceChariot, team: SquareID) -> Bool {
        let corners = track.segments.filter { $0.kind == .corner }.map(\.id)
        guard !corners.isEmpty else { return false }
        return track.square(team).segment == corners[c.cornersEntered % corners.count]
    }

    /// 10.3: leaving the last stretch ends the race for that chariot, so no corner strain.
    func finishes(_ c: RaceChariot, team: SquareID) -> Bool {
        c.cornersEntered == LapMarkers.total - 1 && enteringCorner(c, team: team)
    }

    /// 10.4, 10.5: finishers by MFs left, then by draw order in the final turn.
    public var standings: [Faction] {
        chariots.filter { $0.status == .finished }.sorted { a, b in
            if a.finishRemaining != b.finishRemaining { return (a.finishRemaining ?? 0) > (b.finishRemaining ?? 0) }
            return (order.firstIndex(of: a.faction) ?? .max) < (order.firstIndex(of: b.faction) ?? .max)
        }.map(\.faction)
    }

    mutating func endPhase(_ faction: Faction) {
        if let phase = currentPhase, phase.faction == faction { chariots[index(of: faction)].lastSpeed = phase.used }
        events.append(.phaseEnded(faction))
        snapshot()
        passTurn(after: faction)
    }

    private mutating func passTurn(after faction: Faction) {
        let next = (order.firstIndex(of: faction) ?? order.count) + 1
        if let mover = order.dropFirst(next).first(where: { [.racing, .runaway].contains(chariot($0).status) }) {
            stage = .awaitingStart(mover)
        } else {
            startNextTurn()
        }
    }

    /// 7.3.5.4: CDM recovers by one a turn. 8.4.3: an exhausted team loses one speed a turn.
    private mutating func startNextTurn() {
        if finalTurn != nil || contenders.isEmpty {
            stage = .over
            events.append(.raceOver(standings: standings))
            return
        }
        if !footDrivers.isEmpty { footMovesDue = turn }
        orders = [:]
        strainOrders = []
        order = []
        stage = .orders
        turnDue = true
        advanceTurnIfDue()
    }

    mutating func advanceTurnIfDue() {
        guard turnDue == true, fallingWrecks.isEmpty, pendingWreckRam == nil else { return }
        turnDue = nil
        // A finish while the wreck fell, such as a dodge over the line, made this the final turn (10.2).
        if finalTurn != nil || contenders.isEmpty {
            stage = .over
            events.append(.raceOver(standings: standings))
            return
        }
        turn += 1
        for i in chariots.indices where chariots[i].status == .racing {
            let driver = chariots[i].stats.driver
            if driver.currentModifier < driver.modifier { chariots[i].stats.driver.currentModifier += 1 }
            if chariots[i].exhausted { chariots[i].stats.team.fatigue += 1 }
        }
    }
}

/// The race as it stood at some point, to go back to. The logs only ever grow, so it keeps their lengths, not the logs.
public struct RaceCheckpoint: Codable, Sendable {
    fileprivate var race: Race
    public let events: Int
    fileprivate let snapshots: Int
    fileprivate let declared: Int
    public var turn: Int { race.turn }
    public var stage: Race.Stage { race.stage }
}

extension Race {
    /// A new turn is open: nothing is left over from the last one, and nobody has written a Turn Speed.
    public var atTurnStart: Bool {
        stage == .orders && orders.isEmpty && turnDue != true && fallingWrecks.isEmpty && footMovesDue == nil
            && pendingWreckRam == nil && !awaitingDriverChoice
    }

    public var checkpoint: RaceCheckpoint {
        var bare = self
        bare.events = []
        bare.eventDice = []
        bare.snapshots = []
        bare.declared = []
        bare.lineUp = [:]
        return RaceCheckpoint(race: bare, events: events.count, snapshots: snapshots.count, declared: declared.count)
    }

    /// This race taken back to one of its own checkpoints.
    public func restored(to point: RaceCheckpoint) -> Race {
        var race = point.race
        race.events = Array(events.prefix(point.events))
        // Setting `events` files the pending dice under them.
        race.eventDice = Array(eventDice.prefix(point.events))
        race.pendingDice = point.race.pendingDice
        race.snapshots = Array(snapshots.prefix(point.snapshots))
        race.declared = Array(declared.prefix(point.declared))
        race.lineUp = lineUp
        return race
    }
}

extension Race {
    /// Every race roll goes through here, so its faces reach `eventDice`.
    mutating func roll(_ count: Int, _ dice: inout some Dice) -> Int {
        let faces = (0..<count).map { _ in dice.d6() }
        pendingDice.append(faces)
        return faces.reduce(0, +)
    }
}

public struct Placement: Codable, Sendable, Hashable {
    public var team: SquareID
    public var car: SquareID
}

public struct Trail: Codable, Sendable, Hashable {
    public var faction: Faction
    /// Team squares in order, starting where the team stood when the order was drawn.
    public var squares: [SquareID]
}

public struct Clash: Codable, Sendable, Hashable {
    public var attacker: Faction
    public var defender: Faction
    public var kind: AttackKind
    public var involuntary: Bool
    public var from: SquareID
    public var at: SquareID
    /// What the attack did: the events up to the next attack or move.
    public var outcome: [RaceEvent] = []
}

extension Race {
    /// Where each chariot has gone and who attacked whom since the movement order was drawn.
    public func history() -> (trails: [Trail], clashes: [Clash]) {
        guard let start = events.lastIndex(where: { if case .turnStarted = $0 { true } else { false } }) else { return ([], []) }
        var paths = turnStart.mapValues { [$0] }
        var at = turnStart
        var clashes: [Clash] = []
        func step(_ f: Faction, _ team: SquareID) {
            at[f] = team
            if paths[f]?.last != team { paths[f, default: []].append(team) }
        }
        var open = false
        for event in events[(start + 1)...] {
            switch event {
            case .moved, .phaseEnded, .attacked: open = false
            default: if open { clashes[clashes.count - 1].outcome.append(event) }
            }
            switch event {
            case .moved(let f, _, let team, _), .forcedSideslip(let f, let team, _), .braked(let f, let team, _),
                 .evaded(let f, let team, _), .swerved(let f, let team, _):
                step(f, team)
            case .attacked(let a):
                if let from = at[a.attacker], let to = at[a.defender] {
                    clashes.append(Clash(attacker: a.attacker, defender: a.defender, kind: a.kind, involuntary: a.involuntary,
                                         from: from, at: to))
                    open = true
                }
            default: break
            }
        }
        let trails = paths.filter { $0.value.count > 1 }.map { Trail(faction: $0.key, squares: $0.value) }
            .sorted { $0.faction < $1.faction }
        return (trails, clashes)
    }
}

