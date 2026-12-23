import Foundation
import RaceEngine

// All-bot races for QA, outside `swift test` so they run as a release build and stream progress.
//   SimRun audit [--races 20] [--seed 1] [--out qa/runs] [--every 5] [--bots random|<bot>|chaos:<seats>,...] [--players n|lo-hi] [--share byTheBook|oneEach|equal] [--ruleset standard|advanced] [--optionals all|<rule>,...] [--track oval|figure8] [--dice fair|loaded] [--start grid|scrambled]
//                [--timeouts <percent>] [--walkaways <percent>] [--book] [--stable <percent>] [--tempers]
//   SimRun probe [--races 200] [--seed 1000] [--field basic|advanced|weather|detailed|optionals|all] [--sky rain|mud] [--track oval|figure8] [--every 10] [--tempers]

/// The auditor ties setup rolls to the 3.6 tables through this log.
struct RecordingDice: Dice {
    var base: SeededDice
    /// 1 and 6 come up 30% of the time each, 2 to 5 10% each.
    var loaded = false
    var log: [[Int]] = []

    mutating func next(below bound: Int) -> Int {
        let v = loaded && bound == 6 ? [0, 0, 0, 5, 5, 5, 1, 2, 3, 4][base.next(below: 10)] : base.next(below: bound)
        log.append([bound, v])
        return v
    }
}

struct SimRecord: Encodable {
    var seed: UInt64
    var ruleset: String
    var track: String
    var optionals: [String]
    var share: String
    var loadedDice: Bool
    var bots: [String: String]
    /// Bot seats' tempers with --tempers; chaos seats have none.
    var tempers: [String: String]?
    var setup: RaceSetup
    /// Three per chariot, in faction order: hits, team speed, endurance.
    var revealDice: [Int]
    var dice: [[Int]]
    var completed: Bool
    var error: String?
    var race: Race
    /// Set when the race began mid-way instead of from the grid.
    var start: StartState?
    var book: Bool
    /// Each seat's own timeout pick outside By the book; absent means By the book (11.3, 11.7).
    var timeoutPicks: [String: String]
    var forfeits: [Forfeit]
    /// Every Turn Speed written; the race itself keeps only those whose chariot began its move.
    var written: [WrittenSpeed]
    /// Choices the engine offered a chaos seat and then refused.
    var rejections: [Rejection]
    /// Stable sheets of the factions that entered a stable chariot, before carrying over.
    var stable: [String: Chariot]?
}

/// A decision taken from its seat: a timeout, or a walk-away from then on. `event` is the event count when it was taken.
struct Forfeit: Encodable {
    var turn: Int
    var faction: String
    var decision: String
    var event: Int
    var by: String
    /// A walk-away before the turn's orders are in, so the stand-in writes them.
    var beforeOrders: Bool?
}

struct WrittenSpeed: Encodable {
    var turn: Int
    var faction: String
    var speed: Int
}

final class OrderLog: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [WrittenSpeed] = []
    func add(_ w: WrittenSpeed) { lock.lock(); list.append(w); lock.unlock() }
    var all: [WrittenSpeed] { lock.lock(); defer { lock.unlock() }; return list }
}

/// Plays as `base`, noting each Turn Speed it writes.
struct LoggedDriver: BotDriver {
    var base: any BotDriver
    var log: OrderLog

    func turnSpeed(_ race: Race, for faction: Faction) -> (speed: Int, strain: Bool) {
        let order = base.turnSpeed(race, for: faction)
        log.add(WrittenSpeed(turn: race.turn, faction: faction.rawValue, speed: order.speed))
        return order
    }

    func prepare(_ setup: RaceSetup, for faction: Faction) -> Preparation { base.prepare(setup, for: faction) }
    func start(_ race: Race, for faction: Faction) -> (strain: Bool, boost: Bool) { base.start(race, for: faction) }
    func move(_ race: Race, for faction: Faction) -> BotMove { base.move(race, for: faction) }
    func defend(_ race: Race, for faction: Faction) -> Defence { base.defend(race, for: faction) }
    func courage(_ race: Race, for faction: Faction) -> Int { base.courage(race, for: faction) }
    func cutLoose(_ race: Race, for faction: Faction) -> Bool { base.cutLoose(race, for: faction) }
    func footPath(_ race: Race, for faction: Faction) -> [SquareID] { base.footPath(race, for: faction) }
}

struct Chaos {
    var timeouts = 0
    var walkaways = 0
    var book = false
    /// Percent of seats that enter a stable chariot instead of a preparation.
    var stable = 0
    var any: Bool { timeouts > 0 || walkaways > 0 }
}

/// Mirrors the room's walk-away choices (issue 45); `retire` withdraws the chariot.
let walkAwayStands: [(String, BotKind?)] = [("bot", .steady), ("hold", .holding), ("coast", .coasting), ("retire", nil)]

func say(_ line: String) {
    FileHandle.standardError.write(Data("\(line)\n".utf8))
}

/// Counts finished races across threads and reports every `every`.
final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var done = 0
    let total: Int, every: Int, label: String, start = Date()
    init(_ total: Int, every: Int, label: String) { (self.total, self.every, self.label) = (total, every, label) }

    func tick() {
        lock.lock(); defer { lock.unlock() }
        done += 1
        if done % every == 0 || done == total {
            say("\(label) \(done)/\(total), \(Int(Date().timeIntervalSince(start)))s")
        }
    }
}

enum Seat {
    case bot(BotKind), chaos

    init?(_ name: String) {
        if name == "chaos" { self = .chaos; return }
        guard let kind = BotKind(rawValue: name), BotKind.presets.contains(kind) else { return nil }
        self = .bot(kind)
    }

    var name: String { if case .bot(let kind) = self { kind.rawValue } else { "chaos" } }
    var kind: BotKind? { if case .bot(let kind) = self { kind } else { nil } }
}

enum Field {
    case random(players: ClosedRange<Int>)
    case fixed([Seat])

    var hasChaos: Bool { if case .fixed(let seats) = self { seats.contains { $0.kind == nil } } else { false } }

    /// "random", or one to eight players such as "brawler:5,steady:1,veteran:1,daredevil:1"; nil if it is neither.
    init?(_ text: String?, players: ClosedRange<Int> = 8...8) {
        guard let text else { self = .fixed((BotKind.presets + BotKind.presets).map(Seat.bot)); return }
        if text == "random" { self = .random(players: players); return }
        var kinds: [Seat] = []
        for part in text.split(separator: ",") {
            let pair = part.split(separator: ":")
            guard pair.count == 2, let kind = Seat(String(pair[0])),
                  let seats = Int(pair[1]), (0...8).contains(seats) else { return nil }
            kinds += Array(repeating: kind, count: seats)
        }
        guard (1...8).contains(kinds.count) else { return nil }
        self = .fixed(kinds)
    }
}

/// Random seats draw from their own stream, so the race dice match the fixed field's for a seed.
func seats(seed: UInt64, bots: Field) -> [Seat] {
    if case .fixed(let kinds) = bots { return kinds }
    guard case .random(let players) = bots else { return [] }
    var pick = SeededDice(seed: seed &+ 0x5EA7_5EA7)
    let count = players.count == 1 ? players.lowerBound : players.lowerBound + pick.next(below: players.count)
    return (0..<count).map { _ in .bot(BotKind.presets[pick.next(below: BotKind.presets.count)]) }
}

func simulate(seed: UInt64, bots field: Field, ruleset: Ruleset, optionals: Set<OptionalRule>, track: Track = Tracks.oval,
              chaos: Chaos = Chaos(), loaded: Bool = false, scrambled: Bool = false, share: TeamShare = .byTheBook,
              tempers: Bool = false) -> SimRecord {
    let kinds = seats(seed: seed, bots: field)
    let temper = { (owner: String) -> BotTemper? in
        let i = Int(owner.dropFirst())!
        return tempers && kinds[i].kind != nil ? BotTemper.allCases[(Int(seed % 3) + i) % 3] : nil
    }
    let driver = { (owner: String) in (kinds[Int(owner.dropFirst())!].kind ?? ChaosSeat.calm).driver(temper(owner)) }
    var dice = RecordingDice(base: SeededDice(seed: seed), loaded: loaded)
    let players = kinds.indices.map { "p\($0)" }
    let seat = { (owner: String) in kinds[Int(owner.dropFirst())!] }
    var wild: [Faction: ChaosSeat] = [:]
    var setup = try! RaceSetup(track: track, players: players, share: share, detailed: optionals.contains(.detailedSpec),
                               weapons: optionals.contains(.specialWeapons), dice: &dice)
    var sheets: [String: Chariot] = [:]
    var stableRoll = SeededDice(seed: seed &+ 0x57AB_1E00)
    for e in setup.entrants {
        if seat(e.owner).kind == nil { wild[e.faction] = ChaosSeat(e.faction, seed: seed) }
        if stableRoll.next(below: 100) < chaos.stable {
            let sheet = stableChariot(e.faction, roll: &stableRoll)
            sheets[e.faction.rawValue] = sheet
            try! setup.enter(sheet.carriedOver, for: e.faction, by: e.owner)
        } else {
            let build = wild[e.faction]?.prepare(setup) ?? driver(e.owner).prepare(setup, for: e.faction)
            try! setup.submit(build, for: e.faction, by: e.owner)
        }
    }
    let before = dice.log.count
    setup.revealIfComplete(dice: &dice)
    let reveal = Array(before..<dice.log.count)
    var race = Race(setup: setup, track: track)
    race.ruleset = ruleset
    race.optionals = optionals
    // As a room plays: owners choose for dragged drivers and drivers on foot; bots take the automatic choice.
    race.driverChoices = true
    race.randomRamHorse = chaos.book ? nil : true
    var failure: String?
    var start: StartState?
    if scrambled {
        var scrambler = Scrambler(seed: seed, track: track)
        do { start = try scrambler.scramble(&race) } catch { failure = "start refused: \(error)" }
    }
    let orders = OrderLog()
    let bots = Dictionary(uniqueKeysWithValues: race.chariots.map {
        ($0.faction, LoggedDriver(base: driver($0.owner), log: orders))
    })
    var picks: [Faction: BotKind?] = [:]
    var forfeits: [Forfeit] = []
    if failure == nil { do {
        if chaos.any {
            (picks, forfeits) = try playWithChaos(&race, bots: bots, chaos: chaos, orders: orders, seed: seed, dice: &dice)
        } else if !wild.isEmpty {
            try playWild(&race, wild: wild, bots: bots, orders: orders, dice: &dice)
        } else {
            try race.play(bots: bots, dice: &dice, limit: 20_000)
        }
    } catch { failure = String(describing: error) } }
    return SimRecord(seed: seed, ruleset: ruleset.rawValue, track: track.id, optionals: optionals.map(\.rawValue).sorted(), share: share.rawValue, loadedDice: loaded,
                     bots: Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction.rawValue, seat($0.owner).name) }),
                     tempers: tempers ? Dictionary(uniqueKeysWithValues: race.chariots.compactMap { c in temper(c.owner).map { (c.faction.rawValue, $0.rawValue) } }) : nil,
                     setup: setup, revealDice: reveal, dice: dice.log, completed: race.stage == .over, error: failure, race: race, start: start,
                     book: chaos.book, timeoutPicks: chaos.book ? [:] : Dictionary(uniqueKeysWithValues: picks.map { ($0.key.rawValue, $0.value?.rawValue ?? "book") }),
                     forfeits: forfeits, written: orders.all,
                     rejections: wild.values.flatMap(\.rejections).sorted { $0.event < $1.event }, stable: sheets.isEmpty ? nil : sheets)
}

/// A stable chariot between races (20.1, 22.2, 23.4–23.6), with what its last race left behind.
func stableChariot(_ faction: Faction, roll: inout SeededDice) -> Chariot {
    var c = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1).roll(for: faction, dice: &roll)
    for _ in 0..<roll.next(below: 3) { c.trainDriver() }
    for _ in 0..<roll.next(below: 4) { try? c.trainHorse(roll.next(below: c.team.horses.count)) }
    if roll.next(below: 3) == 0 { c.trainEndurance(dice: &roll) }
    if roll.next(below: 2) == 0 {
        c.driver.hitsTaken = 1 + roll.next(below: c.driver.hits - 1)
        c.driver.armWound = roll.next(below: 4) == 0
        if roll.next(below: 4) == 0 { c.driver.blindLeft = roll.next(below: 2) == 0 }
    }
    for i in c.team.horses.indices where roll.next(below: 3) == 0 {
        c.team.horses[i].damage = roll.next(below: c.team.horses[i].speed)
    }
    c.team.endurance = roll.next(below: c.team.startingEndurance + 3) - 2
    c.team.fatigue = roll.next(below: 3)
    c.driver.hasWhip = roll.next(below: 4) != 0
    return c
}

/// Plays one decision at a time, as the room does, timing some out and walking some seats away.
/// Chaos draws from its own stream, so the race dice stay the race's.
func playWithChaos(_ race: inout Race, bots: [Faction: LoggedDriver], chaos: Chaos, orders: OrderLog, seed: UInt64, dice: inout RecordingDice) throws
    -> ([Faction: BotKind?], [Forfeit]) {
    var roll = SeededDice(seed: seed &+ 0xC4A0_5C4A)
    let factions = race.chariots.map(\.faction)
    let options: [BotKind?] = [nil] + BotKind.presets.map { $0 }
    let picks = Dictionary(uniqueKeysWithValues: factions.map { ($0, options[roll.next(below: options.count)]) })
    let timeoutDriver = { (f: Faction) in BotKind.onTimeout(picks[f]!, byTheBook: chaos.book) }
    var leaveAt: [Faction: (Int, Int)] = [:]
    for f in factions where roll.next(below: 100) < chaos.walkaways {
        leaveAt[f] = (1 + roll.next(below: 600), chaos.book ? -1 : roll.next(below: walkAwayStands.count))
    }
    var stand: [Faction: (String, any BotDriver)] = [:]
    var forfeits: [Forfeit] = []
    var forfeitedPhase: (Faction, Int)?
    func log(_ f: Faction, _ d: String, _ by: String) {
        forfeits.append(Forfeit(turn: race.turn, faction: f.rawValue, decision: d, event: race.events.count, by: by,
                                beforeOrders: d == "walkAway" ? race.awaitingOrders.contains(f) : nil))
    }
    func timesOut() -> Bool { roll.next(below: 100) < chaos.timeouts }
    for n in 1...20_000 {
        guard race.stage != .over else { break }
        for (f, (at, w)) in leaveAt where at == n && stand[f] == nil {
            if w >= 0, walkAwayStands[w].1 == nil {
                log(f, "walkAway", "retire")
                race.withdraw(f)
                stand[f] = ("retire", BotKind.holding.driver)
            } else {
                let kind = w >= 0 ? walkAwayStands[w].1! : BotKind.book
                log(f, "walkAway", w >= 0 ? walkAwayStands[w].0 : "book")
                stand[f] = (kind.rawValue, kind.driver)
            }
        }
        if race.stage == .orders, race.pendingWreckRam == nil, !race.awaitingDriverChoice {
            var turnBots: [Faction: LoggedDriver] = [:]
            for f in race.awaitingOrders {
                if let s = stand[f] {
                    turnBots[f] = LoggedDriver(base: s.1, log: orders)
                    if s.0 == "book" { log(f, "orders", "walkAway") }
                }
                else if timesOut() { log(f, "orders", "timeout"); turnBots[f] = LoggedDriver(base: timeoutDriver(f), log: orders) }
                else { turnBots[f] = bots[f] }
            }
            try race.play(bots: turnBots, dice: &dice, limit: 1)
            continue
        }
        guard let (f, d) = race.nextDecision else { break }
        let name = "\(d)"
        var driver: any BotDriver = bots[f]!
        // 9.3: an answer to an attack is no part of a movement phase.
        let answers = d == .defend || d == .swerve
        if !answers, let (g, turn) = forfeitedPhase, g == f, turn == race.turn {
            // 11.3: a missed start or move forfeits the whole movement phase, as a room plays it out, even past a walk-away.
            driver = timeoutDriver(f)
            log(f, name, "forfeit")
        } else if let s = stand[f] {
            driver = s.1
        } else if !(chaos.book && answers), timesOut() {
            // 11.5: By the book, defences have no countdown.
            driver = timeoutDriver(f)
            log(f, name, "timeout")
            if !answers { forfeitedPhase = (f, race.turn) }
        }
        try race.play(bots: [f: driver], dice: &dice, limit: 1)
    }
    return (picks, forfeits)
}

func audit(races: Int, first: UInt64, out: URL, every: Int, bots: Field, ruleset: Ruleset, optionals: Set<OptionalRule>,
           track: Track, chaos: Chaos, loaded: Bool, scrambled: Bool, share: TeamShare, tempers: Bool) throws {
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    try JSONEncoder.sorted.encode(track).write(to: out.appendingPathComponent("track-\(track.id).json"))
    let tally = Tally(races, every: every, label: "audit race")
    let failed = Failures()
    DispatchQueue.concurrentPerform(iterations: races) { i in
        let seed = first + UInt64(i)
        let record = simulate(seed: seed, bots: bots, ruleset: ruleset, optionals: optionals, track: track, chaos: chaos, loaded: loaded, scrambled: scrambled, share: share, tempers: tempers)
        do {
            try JSONEncoder.sorted.encode(record).write(to: out.appendingPathComponent("race-\(seed).json"))
        } catch { failed.add("seed \(seed): \(error)") }
        for r in record.rejections { failed.add("REJECTED seed \(seed), event \(r.event), turn \(r.turn): \(r.faction) \(r.choice): \(r.error)") }
        if !record.completed { failed.add("seed \(seed) did not finish\(record.error.map { ": \($0)" } ?? "")") }
        tally.tick()
    }
    for f in failed.all { say("SIM \(f)") }
}

final class Failures: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    func add(_ s: String) { lock.lock(); list.append(s); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return list }
}

extension JSONEncoder {
    static var sorted: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

final class Slots: @unchecked Sendable {
    private let lock = NSLock()
    private var races: [Race?]
    init(_ n: Int) { races = Array(repeating: nil, count: n) }
    func set(_ i: Int, _ race: Race?) { lock.lock(); races[i] = race; lock.unlock() }
    var all: [Race?] { lock.lock(); defer { lock.unlock() }; return races }
}

/// A field of two of each preset, `races` times; per preset: wins, finishes, wrecks by cause.
func probe(_ name: String, ruleset: Ruleset, optionals: Set<OptionalRule>, track: Track, first: UInt64, races: Int, every: Int, sky: String? = nil,
           tempers: Bool = false) {
    let kinds = BotKind.presets + BotKind.presets
    let kind: @Sendable (String) -> BotKind = { kinds[Int($0.dropFirst())!] }
    // With tempers, each race's seats take turns through them, so every type races each temper equally often.
    let temper: @Sendable (Int, String) -> BotTemper? = { race, owner in
        tempers ? BotTemper.allCases[(race + Int(owner.dropFirst())! * 2) % BotTemper.allCases.count] : nil
    }
    let tally = Tally(races, every: every, label: "probe \(name)")
    let slots = Slots(races)
    DispatchQueue.concurrentPerform(iterations: races) { i in
        defer { tally.tick() }
        let players = kinds.indices.map { "p\($0)" }
        // With a sky, each slot tries its own seeds until turn 1's draw brings it.
        for attempt in 0..<(sky == nil ? 1 : 1000) {
        var dice = SeededDice(seed: first + UInt64(i + attempt * races))
        guard var setup = try? RaceSetup(track: track, players: players, share: .oneEach,
                                         detailed: optionals.contains(.detailedSpec),
                                         weapons: optionals.contains(.specialWeapons), dice: &dice) else { return }
        for e in setup.entrants { try? setup.submit(kind(e.owner).driver(temper(i, e.owner)).prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: track)
        race.ruleset = ruleset
        race.optionals = optionals
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, kind($0.owner).driver(temper(i, $0.owner))) })
        if let sky {
            guard (try? race.play(bots: bots, dice: &dice, limit: 1)) != nil else { return }
            guard race.weather?.raining == true, race.weather?.mud == (sky == "mud") else { continue }
        }
        let ok = (try? race.play(bots: bots, dice: &dice, limit: 20_000)) != nil && race.stage == .over
        slots.set(i, ok ? race : nil)
        return
        }
    }
    var won: [BotKind: Int] = [:], finished: [BotKind: Int] = [:], wrecked: [BotKind: Int] = [:], laps: [BotKind: Int] = [:]
    var causes: [BotKind: [String: Int]] = [:]
    var byTemper: [String: (won: Int, raced: Int, wrecked: Int)] = [:]
    var stuck = 0, turns = 0, played = 0
    for (i, race) in slots.all.enumerated() {
        guard let race else { stuck += 1; continue }
        played += 1
        turns += race.turn
        var cause: [Faction: FlipCause] = [:]
        for e in race.events { if case .flipped(let f, let c) = e, cause[f] == nil { cause[f] = c } }
        for c in race.chariots {
            let k = kind(c.owner)
            if race.standings.first == c.faction { won[k, default: 0] += 1 }
            if c.status == .finished { finished[k, default: 0] += 1 }
            if let why = cause[c.faction] {
                wrecked[k, default: 0] += 1
                causes[k, default: [:]][why.rawValue, default: 0] += 1
            }
            laps[k, default: 0] += c.cornersEntered
            if let t = temper(i, c.owner) {
                let key = "\(t.name) \(k.name)"
                var row = byTemper[key] ?? (0, 0, 0)
                row.raced += 1
                if race.standings.first == c.faction { row.won += 1 }
                if cause[c.faction] != nil { row.wrecked += 1 }
                byTemper[key] = row
            }
        }
    }
    let n = played * 2
    print("FIELD \(name): \(played) races, \(stuck) stuck, \(String(format: "%.1f", Double(turns) / Double(max(played, 1)))) turns avg, \(Int(Date().timeIntervalSince(tally.start)))s")
    print("| Bot | Wins | Win % | Finished % | Wrecked % | Half laps | Wreck causes |")
    print("|---|---|---|---|---|---|---|")
    for k in BotKind.presets {
        let pct = { (x: Int?, of: Int) in String(format: "%.0f%%", 100 * Double(x ?? 0) / Double(max(of, 1))) }
        let why = (causes[k] ?? [:]).sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        print("| \(k.name) | \(won[k] ?? 0) | \(pct(won[k], played)) | \(pct(finished[k], n)) | \(pct(wrecked[k], n)) | \(String(format: "%.1f", Double(laps[k] ?? 0) / Double(max(n, 1)))) | \(why) |")
    }
    if tempers {
        // A fair share is 1 in 8 of the races a chariot is in.
        print("| Temper | Raced | Wins per 8 races | Wrecked % |")
        print("|---|---|---|---|")
        for k in BotKind.presets {
            for t in BotTemper.allCases {
                let row = byTemper["\(t.name) \(k.name)"] ?? (0, 0, 0)
                print("| \(t.name) \(k.name) | \(row.raced) | \(String(format: "%.2f", 8 * Double(row.won) / Double(max(row.raced, 1)))) | \(String(format: "%.0f%%", 100 * Double(row.wrecked) / Double(max(row.raced, 1)))) |")
            }
        }
    }
    // Every stream: Linux rejects the global `stdout` under Swift 6 concurrency checks.
    fflush(nil)
}

/// Issue 131: what each chariot looked like before the race and in its second turn and after each half lap up to lap two, and who won, for qa/odds.py to fit.
/// Chariots vary as season ones do: experience, injuries and any build.
func odds(races: Int, first: UInt64, track: Track) throws {
    print("race,stage,bot,won," + (0..<9).map { "x\($0)" }.joined(separator: ","))
    for seed in first..<(first + UInt64(races)) {
        var dice = SeededDice(seed: seed), rows: [(stage: Int, faction: Faction, bot: BotKind, x: [Double])] = []
        var setup = try RaceSetup(track: track, players: (0..<8).map { "p\($0)" }, share: .oneEach, dice: &dice)
        var bots: [Faction: BotKind] = [:]
        for e in setup.entrants {
            let bot = BotKind.presets[dice.next(below: BotKind.presets.count)]
            let build = dice.next(below: 2) == 0 ? bot.build : Preparation.allValid[dice.next(below: Preparation.allValid.count)]
            var chariot = build.roll(for: e.faction, dice: &dice)
            if dice.next(below: 3) == 0 { chariot.trainDriver() }
            for _ in 0..<dice.next(below: 4) { try? chariot.trainHorse(dice.next(below: 4)) }
            if dice.next(below: 4) == 0 { chariot.team.horses[dice.next(below: 4)].damage = 1 }
            if dice.next(below: 4) == 0 { chariot.driver.hitsTaken = dice.next(below: chariot.driver.hits) }
            bots[e.faction] = bot
            try setup.enter(chariot.carriedOver, for: e.faction, by: e.owner)
        }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: track)
        race.ruleset = .advanced
        var next = 0
        for _ in 0..<200_000 where race.stage != .over {
            let stage = WinChance.stage(race)
            if race.stage == .orders, stage >= next, stage < WinChance.weights.count {
                for c in race.chariots where c.status == .racing { rows.append((stage, c.faction, bots[c.faction]!, WinChance.features(race, c.faction))) }
                next = stage + 1
            }
            try race.play(bots: bots.mapValues(\.driver), dice: &dice, limit: 1)
        }
        guard let winner = race.outcomes.first(where: { $0.place == 1 })?.faction else { continue }
        for r in rows { print("\(seed),\(r.stage),\(r.bot.rawValue),\(r.faction == winner ? 1 : 0)," + r.x.map { String(format: "%.3f", $0) }.joined(separator: ",")) }
    }
}

let fields: [(key: String, name: String, ruleset: Ruleset, optionals: Set<OptionalRule>)] = [
    ("basic", "basic", .standard, []),
    ("advanced", "advanced", .advanced, []),
    ("weather", "advanced + weather", .advanced, [.weather]),
    ("detailed", "advanced + detailed spec", .advanced, [.detailedSpec]),
    ("optionals", "advanced + all optionals", .advanced, Set(OptionalRule.allCases)),
]

var args = Array(CommandLine.arguments.dropFirst())
let command = args.isEmpty ? "" : args.removeFirst()
var opts: [String: String] = [:]
while let a = args.first, a.hasPrefix("--") {
    args.removeFirst()
    opts[String(a.dropFirst(2))] = args.first.map { $0.hasPrefix("--") ? "" : args.removeFirst() } ?? ""
}
guard args.isEmpty else { say("unexpected argument \(args[0])"); exit(2) }

switch command {
case "audit":
    let named = opts["optionals"] ?? ""
    let optionals = named == "all" ? Set(OptionalRule.allCases)
        : Set(named.split(separator: ",").compactMap { OptionalRule(rawValue: String($0)) })
    guard named.isEmpty || named == "all" || optionals.count == named.split(separator: ",").count else {
        say("unknown optional rule in \(named): \(OptionalRule.allCases.map(\.rawValue).joined(separator: ", "))"); exit(2)
    }
    guard let track = Tracks.track(id: opts["track"] ?? "oval") else {
        say("unknown track \(opts["track"]!): \(Tracks.all.map(\.id).joined(separator: ", "))"); exit(2)
    }
    let range = (opts["players"] ?? "8").split(separator: "-").compactMap { Int($0) }
    guard let low = range.first, let high = range.last, range.count == (opts["players"]?.contains("-") == true ? 2 : 1),
          1 <= low, low <= high, high <= 8 else { say("bad --players \(opts["players"]!): a count or range within 1-8, such as 2-7"); exit(2) }
    guard let share = TeamShare(rawValue: opts["share"] ?? "byTheBook") else {
        say("bad --share \(opts["share"]!): \(TeamShare.allCases.map(\.rawValue).joined(separator: ", "))"); exit(2)
    }
    guard let bots = Field(opts["bots"], players: low...high) else {
        say("bad --bots \(opts["bots"]!): random, or one to eight players of \(BotKind.presets.map(\.rawValue).joined(separator: ", ")) or chaos, such as brawler:5,steady:1,veteran:1,daredevil:1"); exit(2)
    }
    guard !bots.hasChaos || (opts["timeouts"] ?? opts["walkaways"]) == nil else {
        say("chaos seats don't take --timeouts or --walkaways"); exit(2)
    }
    guard ["fair", "loaded"].contains(opts["dice"] ?? "fair") else { say("bad --dice \(opts["dice"]!): fair or loaded"); exit(2) }
    guard ["grid", "scrambled"].contains(opts["start"] ?? "grid") else { say("bad --start \(opts["start"]!): grid or scrambled"); exit(2) }
    try audit(races: Int(opts["races"] ?? "") ?? 20, first: UInt64(opts["seed"] ?? "") ?? 1,
              out: URL(fileURLWithPath: opts["out"] ?? "qa/runs"), every: Int(opts["every"] ?? "") ?? 5,
              bots: bots, ruleset: Ruleset(rawValue: opts["ruleset"] ?? "standard") ?? .standard,
              optionals: optionals, track: track,
              chaos: Chaos(timeouts: Int(opts["timeouts"] ?? "") ?? 0, walkaways: Int(opts["walkaways"] ?? "") ?? 0, book: opts["book"] != nil,
                           stable: Int(opts["stable"] ?? "") ?? 0), loaded: opts["dice"] == "loaded",
              scrambled: opts["start"] == "scrambled", share: share, tempers: opts["tempers"] != nil)
case "probe":
    let key = opts["field"] ?? "basic"
    let chosen = key == "all" ? fields : fields.filter { $0.key == key }
    guard !chosen.isEmpty else { say("unknown field \(key): basic, advanced, weather, detailed, optionals or all"); exit(2) }
    guard let track = Tracks.track(id: opts["track"] ?? "oval") else {
        say("unknown track \(opts["track"]!): \(Tracks.all.map(\.id).joined(separator: ", "))"); exit(2)
    }
    guard [nil, "rain", "mud"].contains(opts["sky"]), opts["sky"] == nil || chosen.allSatisfy({ $0.optionals.contains(.weather) }) else {
        say("--sky is rain or mud, with a field that has weather: weather or optionals"); exit(2)
    }
    for f in chosen {
        probe("\(f.name), \(track.id)", ruleset: f.ruleset, optionals: f.optionals, track: track, first: UInt64(opts["seed"] ?? "") ?? 1000, races: Int(opts["races"] ?? "") ?? 200, every: Int(opts["every"] ?? "") ?? 10, sky: opts["sky"],
              tempers: opts["tempers"] != nil)
    }
case "odds":
    guard let track = Tracks.track(id: opts["track"] ?? "oval") else {
        say("unknown track \(opts["track"]!): \(Tracks.all.map(\.id).joined(separator: ", "))"); exit(2)
    }
    try odds(races: Int(opts["races"] ?? "") ?? 200, first: UInt64(opts["seed"] ?? "") ?? 1, track: track)
default:
    say("usage: SimRun audit [--races 20] [--seed 1] [--out qa/runs] [--every 5] [--bots random|<bot>|chaos:<seats>,...] [--ruleset standard|advanced] [--optionals all|<rule>,...] [--track oval|figure8] [--dice fair|loaded] [--start grid|scrambled] [--timeouts <percent>] [--walkaways <percent>] [--book] [--players n|lo-hi] [--share byTheBook|oneEach|equal] [--stable <percent>] [--tempers]")
    say("       SimRun probe [--races 200] [--seed 1000] [--field basic|advanced|weather|detailed|optionals|all] [--sky rain|mud] [--track oval|figure8] [--every 10] [--tempers]")
    say("       SimRun odds [--races 200] [--seed 1] [--track oval|figure8]")
    exit(2)
}
