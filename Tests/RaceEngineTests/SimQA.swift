import Foundation
import Testing
@testable import RaceEngine

private let env = ProcessInfo.processInfo.environment

/// The auditor ties setup rolls to the 3.6 tables through this log.
private struct RecordingDice: Dice {
    var base: SeededDice
    var log: [[Int]] = []

    mutating func next(below bound: Int) -> Int {
        let v = base.next(below: bound)
        log.append([bound, v])
        return v
    }
}

private struct SimRecord: Encodable {
    var seed: UInt64
    var ruleset: String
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

private func simulate(seed: UInt64) -> SimRecord {
    let kinds = BotKind.presets + BotKind.presets
    var dice = RecordingDice(base: SeededDice(seed: seed))
    let players = kinds.indices.map { "p\($0)" }
    let kind = { (o: String) in kinds[Int(o.dropFirst())!] }
    var setup = try! RaceSetup(track: Tracks.oval, players: players, share: .byTheBook, dice: &dice)
    for e in setup.entrants { try! setup.submit(kind(e.owner).driver.prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
    let before = dice.log.count
    setup.revealIfComplete(dice: &dice)
    let reveal = Array(before..<dice.log.count)
    var race = Race(setup: setup, track: Tracks.oval)
    race.ruleset = .standard
    let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, kind($0.owner).driver) })
    var failure: String?
    do { try race.play(bots: bots, dice: &dice, limit: 20_000) } catch { failure = String(describing: error) }
    return SimRecord(seed: seed, ruleset: "standard", share: "byTheBook",
                     bots: Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction.rawValue, kind($0.owner).rawValue) }),
                     setup: setup, revealDice: reveal, dice: dice.log, completed: race.stage == .over, error: failure, race: race)
}

@Suite(.enabled(if: env["SIM_QA"] != nil, "SIM_QA=20 swift test --filter SimQA")) struct SimQA {
    @Test func basicByTheBook() throws {
        let count = Int(env["SIM_QA"] ?? "") ?? 20
        let first = UInt64(env["SIM_QA_SEED"] ?? "") ?? 1
        let out = URL(fileURLWithPath: env["SIM_QA_OUT"] ?? "qa/runs")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(Tracks.oval).write(to: out.appendingPathComponent("track-oval.json"))
        for seed in first..<(first + UInt64(count)) {
            let record = simulate(seed: seed)
            try encoder.encode(record).write(to: out.appendingPathComponent("race-\(seed).json"))
            print("SIMQA seed \(seed): turn \(record.race.turn), \(record.race.events.count) events, completed \(record.completed)\(record.error.map { ", error \($0)" } ?? "")")
            simProgress("audit race \(seed - first + 1)/\(count)")
        }
    }
}
