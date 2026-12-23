import Foundation
import Testing
@testable import RaceEngine

private struct Built: BotDriver {
    var base: StyleBot
    var prep: Preparation
    func prepare(_ setup: RaceSetup, for faction: Faction) -> Preparation { prep }
    func turnSpeed(_ race: Race, for faction: Faction) -> (speed: Int, strain: Bool) { base.turnSpeed(race, for: faction) }
    func start(_ race: Race, for faction: Faction) -> (strain: Bool, boost: Bool) { base.start(race, for: faction) }
    func move(_ race: Race, for faction: Faction) -> BotMove { base.move(race, for: faction) }
    func defend(_ race: Race, for faction: Faction) -> Defence { base.defend(race, for: faction) }
    func courage(_ race: Race, for faction: Faction) -> Int { base.courage(race, for: faction) }
}

/// Four of `a` against four of `b`; distance in half laps, wins and wrecks for each side.
private func duel(_ a: any BotDriver, _ b: any BotDriver, seeds: Range<UInt64>, ruleset: Ruleset = .standard, optionals: Set<OptionalRule> = []) -> String {
    var dist = [0, 0], wins = [0, 0], wrecks = [0, 0]
    for seed in seeds {
        var dice = SeededDice(seed: seed)
        let players = (0..<8).map { "p\($0)" }
        let side = { (owner: String) in Int(owner.dropFirst())! % 2 }
        let driverFor = { (owner: String) -> any BotDriver in side(owner) == 0 ? a : b }
        guard var setup = try? RaceSetup(track: Tracks.oval, players: players, share: .oneEach, detailed: optionals.contains(.detailedSpec), dice: &dice) else { continue }
        for e in setup.entrants { try? setup.submit(driverFor(e.owner).prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: Tracks.oval)
        race.ruleset = ruleset
        race.optionals = optionals
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, driverFor($0.owner)) })
        guard (try? race.play(bots: bots, dice: &dice, limit: 20_000)) != nil else { continue }
        for c in race.chariots {
            let s = side(c.owner)
            dist[s] += c.cornersEntered
            if c.status != .racing && c.status != .finished { wrecks[s] += 1 }
            if race.standings.first == c.faction { wins[s] += 1 }
        }
    }
    let n = Double(seeds.count * 4)
    return String(format: "dist %.2f vs %.2f · wins %d vs %d · wrecked %d vs %d", Double(dist[0]) / n, Double(dist[1]) / n, wins[0], wins[1], wrecks[0], wrecks[1])
}

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["BOT_PROBE"] != nil, "Minutes long: BOT_PROBE=1 swift test --filter BotProbe")) struct BotProbe {
    @Test func field() throws {
        field([:])
    }

    @Test func detailedBuilds() throws {
        let builds: [(String, Spec)] = [
            ("fast 7667, wheels 2", Spec(horses: [7, 6, 6, 7], driver: 1, hits: 2, whip: .regular, leftWheel: 2, rightWheel: 2, endurance: 35)),
            ("6556 no whip", Spec(horses: [6, 5, 5, 6], driver: 1, hits: 6, whip: .none, leftWheel: 8, rightWheel: 8, endurance: 25)),
            ("5445 endurance 45", Spec(horses: [5, 4, 4, 5], driver: 1, hits: 6, whip: .regular, leftWheel: 6, rightWheel: 6, endurance: 45)),
            ("driver 2", Spec(horses: [5, 4, 3, 4], driver: 2, hits: 4, whip: .regular, leftWheel: 6, rightWheel: 6, endurance: 35)),
        ]
        let opts: Set<OptionalRule> = [.detailedSpec]
        for (style, base) in [("steady", BotKind.steady.driver as! StyleBot), ("daredevil", BotKind.daredevil.driver as! StyleBot)] {
            for (name, spec) in builds {
                #expect(spec.isValid, "\(name)")
                let b = Built(base: base, prep: Preparation(detail: spec))
                print("PROBE advanced \(style): default build vs \(name): \(duel(base, b, seeds: 1..<16, ruleset: .advanced, optionals: opts))")
            }
        }
    }

    @Test func advancedField() throws {
        print("PROBE with detailed builds")
        field([:], ruleset: .advanced, optionals: [.detailedSpec])
        print("PROBE with the shared default build")
        let old = Spec(horses: [6, 5, 4, 5], driver: 1, hits: 6, whip: .regular, leftWheel: 8, rightWheel: 8, endurance: 25)
        let shared = Dictionary(uniqueKeysWithValues: BotKind.presets.map { k -> (BotKind, any BotDriver) in
            var s = k.driver as! StyleBot
            s.spec = old
            return (k, s)
        })
        field(shared, ruleset: .advanced, optionals: [.detailedSpec])
    }

    func field(_ over: [BotKind: any BotDriver], ruleset: Ruleset = .standard, optionals: Set<OptionalRule> = []) {
        let kinds = BotKind.presets + BotKind.presets
        var tally: [BotKind: [String: Int]] = [:]
        for seed in UInt64(100)..<130 {
            var dice = SeededDice(seed: seed)
            let players = kinds.indices.map { "p\($0)" }
            guard var setup = try? RaceSetup(track: Tracks.oval, players: players, share: .oneEach, detailed: optionals.contains(.detailedSpec), dice: &dice) else { continue }
            let kind = { (o: String) in kinds[Int(o.dropFirst())!] }
            for e in setup.entrants { try? setup.submit((over[kind(e.owner)] ?? kind(e.owner).driver).prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
            setup.revealIfComplete(dice: &dice)
            var race = Race(setup: setup, track: Tracks.oval)
            race.ruleset = ruleset
            race.optionals = optionals
            let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, over[kind($0.owner)] ?? kind($0.owner).driver) })
            guard (try? race.play(bots: bots, dice: &dice, limit: 20_000)) != nil else { print("PROBE stuck", seed); continue }
            for c in race.chariots {
                let k = kind(c.owner)
                tally[k, default: [:]]["\(c.status)", default: 0] += 1
                if race.standings.first == c.faction { tally[k, default: [:]]["won", default: 0] += 1 }
                if c.status != .racing && c.status != .finished { tally[k, default: [:]]["wrecked", default: 0] += 1 }
                tally[k, default: [:]]["halfLaps", default: 0] += c.cornersEntered
            }
        }
        for k in BotKind.presets { print("PROBE field \(k.name): won \(tally[k]?["won"] ?? 0), wrecked \(tally[k]?["wrecked"] ?? 0) of 60, half laps \(Double(tally[k]?["halfLaps"] ?? 0) / 60), \((tally[k] ?? [:]).filter { !["won", "wrecked", "halfLaps"].contains($0.key) }.sorted { $0.key < $1.key })") }
    }
}
