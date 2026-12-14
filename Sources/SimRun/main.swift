import Foundation
import RaceEngine

// All-bot races for QA, outside `swift test` so they run as a release build and stream progress.
//   SimRun audit [--races 20] [--seed 1] [--out qa/runs] [--every 5] [--bots random] [--ruleset standard|advanced] [--optionals all|<rule>,...] [--track oval|figure8]
//   SimRun probe [--races 200] [--field basic|advanced|detailed|optionals|all] [--every 10]

/// The auditor ties setup rolls to the 3.6 tables through this log.
struct RecordingDice: Dice {
    var base: SeededDice
    var log: [[Int]] = []

    mutating func next(below bound: Int) -> Int {
        let v = base.next(below: bound)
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
    var bots: [String: String]
    var setup: RaceSetup
    /// Three per chariot, in faction order: hits, team speed, endurance.
    var revealDice: [Int]
    var dice: [[Int]]
    var completed: Bool
    var error: String?
    var race: Race
}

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

/// Random seats draw from their own stream, so the race dice match the fixed field's for a seed.
func field(seed: UInt64, random: Bool) -> [BotKind] {
    guard random else { return BotKind.presets + BotKind.presets }
    var pick = SeededDice(seed: seed &+ 0x5EA7_5EA7)
    return (0..<8).map { _ in BotKind.presets[pick.next(below: BotKind.presets.count)] }
}

func simulate(seed: UInt64, random: Bool, ruleset: Ruleset, optionals: Set<OptionalRule>, track: Track = Tracks.oval) -> SimRecord {
    let kinds = field(seed: seed, random: random)
    var dice = RecordingDice(base: SeededDice(seed: seed))
    let players = kinds.indices.map { "p\($0)" }
    let kind: @Sendable (String) -> BotKind = { kinds[Int($0.dropFirst())!] }
    var setup = try! RaceSetup(track: track, players: players, share: .byTheBook, detailed: optionals.contains(.detailedSpec),
                               weapons: optionals.contains(.specialWeapons), dice: &dice)
    for e in setup.entrants { try! setup.submit(kind(e.owner).driver.prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
    let before = dice.log.count
    setup.revealIfComplete(dice: &dice)
    let reveal = Array(before..<dice.log.count)
    var race = Race(setup: setup, track: track)
    race.ruleset = ruleset
    race.optionals = optionals
    let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, kind($0.owner).driver) })
    var failure: String?
    do { try race.play(bots: bots, dice: &dice, limit: 20_000) } catch { failure = String(describing: error) }
    return SimRecord(seed: seed, ruleset: ruleset.rawValue, track: track.id, optionals: optionals.map(\.rawValue).sorted(), share: "byTheBook",
                     bots: Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction.rawValue, kind($0.owner).rawValue) }),
                     setup: setup, revealDice: reveal, dice: dice.log, completed: race.stage == .over, error: failure, race: race)
}

func audit(races: Int, first: UInt64, out: URL, every: Int, random: Bool, ruleset: Ruleset, optionals: Set<OptionalRule>,
           track: Track) throws {
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    try JSONEncoder.sorted.encode(track).write(to: out.appendingPathComponent("track-\(track.id).json"))
    let tally = Tally(races, every: every, label: "audit race")
    let failed = Failures()
    DispatchQueue.concurrentPerform(iterations: races) { i in
        let seed = first + UInt64(i)
        let record = simulate(seed: seed, random: random, ruleset: ruleset, optionals: optionals, track: track)
        do {
            try JSONEncoder.sorted.encode(record).write(to: out.appendingPathComponent("race-\(seed).json"))
        } catch { failed.add("seed \(seed): \(error)") }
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
func probe(_ name: String, ruleset: Ruleset, optionals: Set<OptionalRule>, races: Int, every: Int) {
    let kinds = BotKind.presets + BotKind.presets
    let kind: @Sendable (String) -> BotKind = { kinds[Int($0.dropFirst())!] }
    let tally = Tally(races, every: every, label: "probe \(name)")
    let slots = Slots(races)
    DispatchQueue.concurrentPerform(iterations: races) { i in
        defer { tally.tick() }
        var dice = SeededDice(seed: UInt64(1000 + i))
        let players = kinds.indices.map { "p\($0)" }
        guard var setup = try? RaceSetup(track: Tracks.oval, players: players, share: .oneEach,
                                         detailed: optionals.contains(.detailedSpec), dice: &dice) else { return }
        for e in setup.entrants { try? setup.submit(kind(e.owner).driver.prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: Tracks.oval)
        race.ruleset = ruleset
        race.optionals = optionals
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, kind($0.owner).driver) })
        let ok = (try? race.play(bots: bots, dice: &dice, limit: 20_000)) != nil && race.stage == .over
        slots.set(i, ok ? race : nil)
    }
    var won: [BotKind: Int] = [:], finished: [BotKind: Int] = [:], wrecked: [BotKind: Int] = [:], laps: [BotKind: Int] = [:]
    var causes: [BotKind: [String: Int]] = [:]
    var stuck = 0, turns = 0, played = 0
    for race in slots.all {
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
    fflush(stdout)
}

let fields: [(key: String, name: String, ruleset: Ruleset, optionals: Set<OptionalRule>)] = [
    ("basic", "basic", .standard, []),
    ("advanced", "advanced", .advanced, []),
    ("detailed", "advanced + detailed spec", .advanced, [.detailedSpec]),
    ("optionals", "advanced + all optionals", .advanced, Set(OptionalRule.allCases)),
]

var args = Array(CommandLine.arguments.dropFirst())
let command = args.isEmpty ? "" : args.removeFirst()
var opts: [String: String] = [:]
while args.count >= 2, args[0].hasPrefix("--") { opts[String(args.removeFirst().dropFirst(2))] = args.removeFirst() }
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
    try audit(races: Int(opts["races"] ?? "") ?? 20, first: UInt64(opts["seed"] ?? "") ?? 1,
              out: URL(fileURLWithPath: opts["out"] ?? "qa/runs"), every: Int(opts["every"] ?? "") ?? 5,
              random: opts["bots"] == "random", ruleset: Ruleset(rawValue: opts["ruleset"] ?? "standard") ?? .standard,
              optionals: optionals, track: track)
case "probe":
    let key = opts["field"] ?? "basic"
    let chosen = key == "all" ? fields : fields.filter { $0.key == key }
    guard !chosen.isEmpty else { say("unknown field \(key): basic, advanced, detailed, optionals or all"); exit(2) }
    for f in chosen {
        probe(f.name, ruleset: f.ruleset, optionals: f.optionals, races: Int(opts["races"] ?? "") ?? 200, every: Int(opts["every"] ?? "") ?? 10)
    }
default:
    say("usage: SimRun audit [--races 20] [--seed 1] [--out qa/runs] [--every 5] [--bots random] [--ruleset standard|advanced] [--optionals all|<rule>,...] [--track oval|figure8]")
    say("       SimRun probe [--races 200] [--field basic|advanced|detailed|optionals|all] [--every 10]")
    exit(2)
}
