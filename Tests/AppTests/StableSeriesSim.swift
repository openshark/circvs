@testable import App
import Fluent
import Foundation
@testable import RaceEngine
import Testing
import Vapor

/// Standalone stable series through the app's own stable code, for qa/series.py.
/// Runs only with SERIES_OUT set: `make series`.
@Suite struct StableSeriesSim {
    struct Sheet: Encodable {
        var id: UUID
        var name: String
        var chariot: Chariot
        var races: Int
        var driverKilled: Bool
        var carLost: Bool
        var driverExperience: Int
        var teamExperience: Int
    }

    struct Purse: Encodable {
        var player: String
        var balance: Int
        var entries: [Sheet]
    }

    struct Action: Encodable {
        var player: String
        var entry: UUID
        var kind: String
        var detail: String
        var refused: String?
        var before: [Purse]
        var after: [Purse]
    }

    struct Leg: Encodable {
        var before: [Purse]
        var picks: [String: UUID]
        var factions: [String: String]
        var race: Race
        var placings: [Placing]
        var completed: Bool
        var after: [Purse]
        var actions: [Action]
    }

    struct Series: Encodable {
        var seed: UInt64
        var ruleset: String
        var track: String
        var optionals: [String]
        var legs: [Leg]
    }

    static let env = ProcessInfo.processInfo.environment

    @Test(.enabled(if: env["SERIES_OUT"] != nil))
    func run() async throws {
        let out = URL(fileURLWithPath: Self.env["SERIES_OUT"]!)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let count = Int(Self.env["SERIES_COUNT"] ?? "") ?? 4
        let first = UInt64(Self.env["SERIES_SEED"] ?? "") ?? 1
        let legs = Int(Self.env["SERIES_RACES"] ?? "") ?? 10
        let ruleset = Ruleset(rawValue: Self.env["SERIES_RULESET"] ?? "standard") ?? .standard
        let named = Self.env["SERIES_OPTIONALS"] ?? ""
        let optionals = named == "all" ? Set(OptionalRule.allCases) : Set(named.split(separator: ",").compactMap { OptionalRule(rawValue: String($0)) })
        let track = Tracks.track(id: Self.env["SERIES_TRACK"] ?? "oval")!
        try await withThrowingTaskGroup(of: Void.self) { group in
            for seed in first..<(first + UInt64(count)) {
                group.addTask {
                    let series = try await Self.series(seed: seed, legs: legs, ruleset: ruleset, optionals: optionals, track: track)
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = .sortedKeys
                    try encoder.encode(series).write(to: out.appendingPathComponent("series-\(seed).json"))
                }
            }
            try await group.waitForAll()
        }
        let names = (first..<(first + UInt64(count))).map { "series-\($0).json" }
        try JSONEncoder().encode(names).write(to: out.appendingPathComponent("index.json"))
    }

    static func series(seed: UInt64, legs count: Int, ruleset: Ruleset, optionals: Set<OptionalRule>, track: Track) async throws -> Series {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let db = app.db
            var dice = SeededDice(seed: seed)
            var players: [Player] = []
            for n in 0..<8 {
                let player = Player(name: "p\(n)")
                try await player.create(on: db)
                _ = try await Stables.create(for: player, CreateStableRequest(), on: db)
                players.append(player)
            }
            let ids = players.map { $0.id!.uuidString }
            let kinds = Dictionary(uniqueKeysWithValues: ids.map { ($0, BotKind.presets[dice.next(below: BotKind.presets.count)]) })
            var legs: [Leg] = []
            for _ in 0..<count {
                let before = try await purses(players, on: db)
                var picks: [String: Room.StablePick] = [:]
                for player in players {
                    guard let fittest = try await Stables.fittest(1, of: player.id!, season: nil, on: db).first else { continue }
                    picks[player.id!.uuidString] = try await Stables.pick([fittest.id], of: player.id!, season: nil, on: db).first
                }
                var setup = try RaceSetup(track: track, players: ids, share: .oneEach, detailed: optionals.contains(.detailedSpec),
                                          weapons: optionals.isSuperset(of: [.detailedSpec, .specialWeapons]), dice: &dice)
                var stableFactions: [Faction: UUID] = [:]
                for e in setup.entrants {
                    if let pick = picks[e.owner] {
                        try setup.enter(pick.chariot.carriedOver, for: e.faction, by: e.owner)
                        stableFactions[e.faction] = pick.id
                    } else {
                        try setup.submit(kinds[e.owner]!.driver.prepare(setup, for: e.faction), for: e.faction, by: e.owner)
                    }
                }
                setup.revealIfComplete(dice: &dice)
                var race = Race(setup: setup, track: track)
                race.ruleset = ruleset
                race.optionals = optionals
                let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, kinds[$0.owner]!.driver) })
                try? race.play(bots: bots, dice: &dice, limit: 20_000)
                let completed = race.stage == .over
                // As Room.summary builds them for a finished race.
                let placings = race.outcomes.map { o in
                    Placing(entrant: stableFactions[o.faction].map { "stable:\($0.uuidString)" } ?? o.owner, player: o.owner,
                            name: o.owner, faction: o.faction, place: o.place, fate: o.fate, halfLaps: o.halfLaps, state: o.state, margin: o.margin)
                }
                if completed { try await Stables.writeBack(placings, on: db) }
                let after = try await purses(players, on: db)
                var actions: [Action] = []
                for player in players {
                    actions += try await manage(player, dice: &dice, on: db)
                }
                legs.append(Leg(before: before, picks: picks.mapValues(\.id),
                                factions: Dictionary(uniqueKeysWithValues: stableFactions.map { ($0.key.rawValue, $0.value.uuidString) }),
                                race: race, placings: placings, completed: completed, after: after, actions: actions))
            }
            try await app.asyncShutdown()
            return Series(seed: seed, ruleset: ruleset.rawValue, track: track.id, optionals: optionals.map(\.rawValue).sorted(), legs: legs)
        } catch {
            try? await app.asyncShutdown()
            throw error
        }
    }

    static func purses(_ players: [Player], season: UUID? = nil, on db: any Database) async throws -> [Purse] {
        var out: [Purse] = []
        for player in players {
            let stable = try await Stables.find(of: player.id!, season: season, on: db)!
            let entries = stable.entries.sorted { $0.name < $1.name }.map {
                Sheet(id: $0.id!, name: $0.name, chariot: $0.chariot, races: $0.races, driverKilled: $0.driverKilled, carLost: $0.carLost,
                      driverExperience: $0.driverExperience, teamExperience: $0.teamExperience)
            }
            out.append(Purse(player: player.id!.uuidString, balance: try await Ledger.balance(of: player.id!, season: season, on: db), entries: entries))
        }
        return out
    }

    /// What a player might do between races: replace what was lost, then spend experience.
    static func manage(_ player: Player, season: UUID? = nil, dice: inout SeededDice, on db: any Database) async throws -> [Action] {
        var actions: [Action] = []
        let stable = try await Stables.find(of: player.id!, season: season, on: db)!
        for row in stable.entries.sorted(by: { $0.name < $1.name }) {
            var requests: [(String, String, () async throws -> Void)] = []
            if row.carLost {
                requests.append(("buy", "car", { _ = try await Stables.buy(row.id!, BuyRequest(item: .car), of: player.id!, directory: nil, on: db) }))
            }
            if row.driverKilled || (row.chariot.driver.hitsTaken > 0 && dice.next(below: 4) == 0) {
                let modifier = dice.next(below: 3)
                requests.append(("buy", "driver \(modifier)", {
                    _ = try await Stables.buy(row.id!, BuyRequest(item: .driver, modifier: modifier), of: player.id!, directory: nil, on: db)
                }))
            }
            let team = row.chariot.team
            let slots = team.horses.indices.filter { team.horses[$0].isDead } + (team.horses.count..<max(team.horses.count, 4))
            for i in slots {
                let spend = Purchase.horseSpends[dice.next(below: Purchase.horseSpends.count)]
                requests.append(("buy", "horse \(i) \(spend)", {
                    _ = try await Stables.buy(row.id!, BuyRequest(item: .horse, horse: i, spend: spend), of: player.id!, directory: nil, on: db)
                }))
            }
            if dice.next(below: 40) == 0 {
                let spends = (0..<4).map { _ in Purchase.horseSpends[dice.next(below: 4)] }
                requests.append(("buy", "team \(spends.map(String.init).joined(separator: ","))", {
                    _ = try await Stables.buy(row.id!, BuyRequest(item: .team, spends: spends), of: player.id!, directory: nil, on: db)
                }))
            }
            if row.driverExperience >= Experience.driverCost, dice.next(below: 2) == 0 {
                requests.append(("train", "driver", { _ = try await Stables.train(row.id!, TrainRequest(target: .driver), of: player.id!, directory: nil, on: db) }))
            }
            if row.teamExperience >= Experience.teamCost, dice.next(below: 2) == 0 {
                if dice.next(below: 3) == 0 {
                    requests.append(("train", "endurance", {
                        _ = try await Stables.train(row.id!, TrainRequest(target: .endurance), of: player.id!, directory: nil, on: db)
                    }))
                } else {
                    let horse = dice.next(below: 4)
                    requests.append(("train", "horse \(horse)", {
                        _ = try await Stables.train(row.id!, TrainRequest(target: .horse, horse: horse), of: player.id!, directory: nil, on: db)
                    }))
                }
            }
            for (kind, detail, act) in requests {
                let before = try await purses([player], season: season, on: db)
                var refused: String?
                do { try await act() } catch let abort as Abort { refused = abort.reason }
                actions.append(Action(player: player.id!.uuidString, entry: row.id!, kind: kind, detail: detail, refused: refused,
                                      before: before, after: try await purses([player], season: season, on: db)))
            }
        }
        return actions
    }
}
