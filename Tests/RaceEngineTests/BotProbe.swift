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
}

/// Four of `a` against four of `b`; distance in half laps, wins and wrecks for each side.
private func duel(_ a: any BotDriver, _ b: any BotDriver, seeds: Range<UInt64>) -> String {
    var dist = [0, 0], wins = [0, 0], wrecks = [0, 0]
    for seed in seeds {
        var dice = SeededDice(seed: seed)
        let players = (0..<8).map { "p\($0)" }
        let side = { (owner: String) in Int(owner.dropFirst())! % 2 }
        let driverFor = { (owner: String) -> any BotDriver in side(owner) == 0 ? a : b }
        guard var setup = try? RaceSetup(track: Tracks.oval, players: players, share: .oneEach, detailed: false, dice: &dice) else { continue }
        for e in setup.entrants { try? setup.submit(driverFor(e.owner).prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: Tracks.oval)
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

    func field(_ over: [BotKind: any BotDriver]) {
        let kinds = BotKind.presets + BotKind.presets
        var tally: [BotKind: [String: Int]] = [:]
        for seed in UInt64(100)..<130 {
            var dice = SeededDice(seed: seed)
            let players = kinds.indices.map { "p\($0)" }
            guard var setup = try? RaceSetup(track: Tracks.oval, players: players, share: .oneEach, detailed: false, dice: &dice) else { continue }
            let kind = { (o: String) in kinds[Int(o.dropFirst())!] }
            for e in setup.entrants { try? setup.submit((over[kind(e.owner)] ?? kind(e.owner).driver).prepare(setup, for: e.faction), for: e.faction, by: e.owner) }
            setup.revealIfComplete(dice: &dice)
            var race = Race(setup: setup, track: Tracks.oval)
            let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, over[kind($0.owner)] ?? kind($0.owner).driver) })
            guard (try? race.play(bots: bots, dice: &dice, limit: 20_000)) != nil else { continue }
            for c in race.chariots {
                let k = kind(c.owner)
                if race.standings.first == c.faction { tally[k, default: [:]]["won", default: 0] += 1 }
                if c.status != .racing && c.status != .finished { tally[k, default: [:]]["wrecked", default: 0] += 1 }
                tally[k, default: [:]]["halfLaps", default: 0] += c.cornersEntered
            }
        }
        for k in BotKind.presets { print("PROBE field \(k.name): won \(tally[k]?["won"] ?? 0), wrecked \(tally[k]?["wrecked"] ?? 0) of 60, half laps \(Double(tally[k]?["halfLaps"] ?? 0) / 60)") }
    }
}
