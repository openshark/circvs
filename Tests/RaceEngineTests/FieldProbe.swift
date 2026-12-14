import Foundation
import Testing
@testable import RaceEngine

private let env = ProcessInfo.processInfo.environment

/// `swift test` holds stdout until the run ends, so live progress goes to a file.
func simProgress(_ line: String) {
    guard let path = env["SIM_PROGRESS"], let data = "\(line)\n".data(using: .utf8) else { return }
    if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
    guard let file = FileHandle(forWritingAtPath: path) else { return }
    file.seekToEndOfFile()
    file.write(data)
    try? file.close()
}

/// A field of two of each preset, `races` times; per preset: wins, finishes, wrecks by cause.
private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var races: [Race?]
    init(_ n: Int) { races = Array(repeating: nil, count: n) }
    private var done = 0
    func set(_ i: Int, _ race: Race?) {
        lock.lock(); defer { lock.unlock() }
        races[i] = race
        done += 1
        if done % 10 == 0 { simProgress("probe \(done)/\(races.count)") }
    }
    var all: [Race?] { lock.lock(); defer { lock.unlock() }; return races }
}

func probeField(_ name: String, ruleset: Ruleset, optionals: Set<OptionalRule>, races: Int, over: [BotKind: any BotDriver] = [:]) {
    let kinds = BotKind.presets + BotKind.presets
    var won: [BotKind: Int] = [:], finished: [BotKind: Int] = [:], wrecked: [BotKind: Int] = [:], laps: [BotKind: Int] = [:]
    var causes: [BotKind: [String: Int]] = [:]
    var stuck = 0, turns = 0, played = 0
    let start = Date()
    let results = Results(races)
    DispatchQueue.concurrentPerform(iterations: races) { i in
        let seed = UInt64(1000 + i)
        var dice = SeededDice(seed: seed)
        let players = kinds.indices.map { "p\($0)" }
        guard var setup = try? RaceSetup(track: Tracks.oval, players: players, share: .oneEach, detailed: optionals.contains(.detailedSpec), dice: &dice) else { return }
        let kind = { (o: String) in kinds[Int(o.dropFirst())!] }
        let driver = { (o: String) in over[kind(o)] ?? kind(o).driver }
        for e in setup.entrants { try? setup.submit(driver(e.owner).prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: Tracks.oval)
        race.ruleset = ruleset
        race.optionals = optionals
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, driver($0.owner)) })
        let ok = (try? race.play(bots: bots, dice: &dice, limit: 20_000)) != nil && race.stage == .over
        results.set(i, ok ? race : nil)
    }
    let kind = { (o: String) in kinds[Int(o.dropFirst())!] }
    for race in results.all {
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
    print("FIELD \(name): \(played) races, \(stuck) stuck, \(String(format: "%.1f", Double(turns) / Double(max(played, 1)))) turns avg, \(Int(Date().timeIntervalSince(start)))s")
    print("FIELD | Bot | Wins | Win % | Finished % | Wrecked % | Half laps | Wreck causes |")
    for k in BotKind.presets {
        let pct = { (x: Int?, of: Int) in String(format: "%.0f%%", 100 * Double(x ?? 0) / Double(max(of, 1))) }
        let why = (causes[k] ?? [:]).sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        print("FIELD | \(k.name) | \(won[k] ?? 0) | \(pct(won[k], played)) | \(pct(finished[k], n)) | \(pct(wrecked[k], n)) | \(String(format: "%.1f", Double(laps[k] ?? 0) / Double(max(n, 1)))) | \(why) |")
    }
}

@Suite(.serialized, .enabled(if: env["FIELD_PROBE"] != nil, "FIELD_PROBE=200 swift test --filter FieldProbe")) struct FieldProbe {
    var races: Int { Int(env["FIELD_PROBE"] ?? "") ?? 200 }

    @Test func basic() { probeField("basic", ruleset: .standard, optionals: [], races: races) }
    @Test func advanced() { probeField("advanced", ruleset: .advanced, optionals: [], races: races) }
    @Test func advancedDetailed() { probeField("advanced + detailed spec", ruleset: .advanced, optionals: [.detailedSpec], races: races) }
    @Test func advancedAllOptionals() { probeField("advanced + all optionals", ruleset: .advanced, optionals: Set(OptionalRule.allCases), races: races) }
}
