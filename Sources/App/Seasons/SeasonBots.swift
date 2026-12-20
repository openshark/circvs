import Fluent
import RaceEngine
import Vapor

/// Issue 131: bots that enter a season as rivals, each with a stable, a purse and a place in the standings.
enum SeasonBots {
    static let fieldSize = 8
    /// The host always races, so this many fill every lane.
    static let most = fieldSize - 1

    /// Ruling: chariots fit to race that a bot pays to keep.
    static let wantedReady = 3
    static let horseSpend = 1_000

    /// Called once the first race is open. People come first: bots take only the lanes they leave.
    static func join(_ season: Season, racers: Int, on db: any Database) async throws {
        let count = min(season.bots, fieldSize - racers)
        guard count > 0 else { return }
        var dice = SeededDice(seed: .random(in: 1 ... .max)), taken: Set<String> = [], dealt: [(BotKind, BotTemper?)] = []
        for _ in 0..<count {
            // ttt (2026-12-20): every type before any repeats, and every temper of a type before any repeats.
            let kind = BotKind.deal(after: dealt.map(\.0), dice: &dice)
            guard let pick = Themes.pick(kind, taken: taken, dice: &dice) else { throw Abort(.internalServerError, reason: "No theme left for a bot rival") }
            let temper = kind.temper(after: dealt, dice: &dice)
            dealt.append((kind, temper))
            taken.insert(pick.theme.id)
            let build = pick.kind.build(temper)
            let builds = pick.theme.chariotNames(for: pick.kind, owner: pick.name, dice: &dice).prefix(Stable.startingSize).map { name in
                Preparation(driver: build.driver, car: build.car, teamSpeed: build.teamSpeed, endurance: build.endurance, name: name)
            }
            let player = Player(name: pick.name)
            player.bot = pick.kind
            player.botTemper = temper
            player.theme = pick.theme.id
            try await player.create(on: db)
            try await Seasons.join(season, player, stable: CreateStableRequest(name: pick.theme.title, builds: builds), on: db)
        }
    }

    /// Between races: spends experience as it comes, and buys back lost chariots, cheapest first, while too few are fit to race.
    static func manage(_ bot: UUID, season: UUID, on db: any Database) async throws {
        guard let stable = try await Stables.find(of: bot, season: season, on: db) else { return }
        for row in stable.entries { try await train(row, of: bot, on: db) }

        var ready = stable.entries.filter { !$0.outOfAction }.count
        var purse = try await Ledger.balance(of: bot, season: season, on: db)
        let lost = stable.entries.filter(\.outOfAction).map { (row: $0, needs: needs($0)) }
            .sorted { (cost($0.needs), $0.row.name) < (cost($1.needs), $1.row.name) }
        for (row, needs) in lost where ready < wantedReady {
            // With a chariot still to race, it keeps its next stake.
            guard cost(needs) <= purse - (ready == 0 ? 0 : Book.botStake) else { break }
            for need in needs { _ = try await Stables.buy(row.requireID(), need, of: bot, directory: nil, on: db) }
            purse -= cost(needs)
            ready += 1
        }
        // Ruling: short of a stake, it sells chariots it can't race, dearest first.
        let idle = try await Stables.find(of: bot, season: season, on: db)?.entries.filter(\.outOfAction)
            .sorted { value($0) > value($1) } ?? []
        for row in idle where purse < Book.botStake {
            guard (try? await Stables.sell(row.requireID(), of: bot, directory: nil, on: db)) != nil else { break }
            purse += value(row)
        }
    }

    private static func value(_ row: StableEntry) -> Int { row.chariot.saleValue(driverKilled: row.driverKilled, carLost: row.carLost) }

    private static func train(_ row: StableEntry, of bot: UUID, on db: any Database) async throws {
        let id = try row.requireID()
        if !row.driverKilled {
            for _ in 0..<(row.driverExperience / Experience.driverCost) {
                _ = try await Stables.train(id, TrainRequest(target: .driver), of: bot, directory: nil, on: db)
            }
        }
        var horses = row.chariot.team.horses
        for _ in 0..<(row.teamExperience / Experience.teamCost) {
            let slowest = horses.indices.filter { !horses[$0].isDead && horses[$0].speed < 10 }.min { horses[$0].speed < horses[$1].speed }
            // 23.5: none above 8 until every horse, dead ones too, is 6 or more.
            if let slowest, horses[slowest].speed < 8 || horses.allSatisfy({ $0.speed >= 6 }) {
                _ = try await Stables.train(id, TrainRequest(target: .horse, horse: slowest), of: bot, directory: nil, on: db)
                horses[slowest].speed += 1
            } else {
                _ = try await Stables.train(id, TrainRequest(target: .endurance), of: bot, directory: nil, on: db)
            }
        }
    }

    private static func needs(_ row: StableEntry) -> [BuyRequest] {
        let horses = row.chariot.team.horses
        let places = horses.indices.filter { horses[$0].isDead } + Array(horses.count..<max(horses.count, 4))
        return (row.carLost ? [BuyRequest(item: .car)] : [])
            + (row.driverKilled ? [BuyRequest(item: .driver, modifier: 0)] : [])
            + places.map { BuyRequest(item: .horse, horse: $0, spend: horseSpend) }
    }

    private static func cost(_ needs: [BuyRequest]) -> Int {
        needs.reduce(0) { sum, need in
            sum + (need.item == .car ? Purchase.car : need.item == .driver ? Purchase.drivers[need.modifier ?? 0]! : need.spend ?? 0)
        }
    }
}

struct AddBotTempers: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Player.schema).field("bot_temper", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Player.schema).deleteField("bot_temper").update()
    }
}

struct AddSeasonBots: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Player.schema).field("bot", .string).update()
        try await db.schema(Season.schema).field("bots", .int, .required, .sql(.default(0))).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Season.schema).deleteField("bots").update()
        try await db.schema(Player.schema).deleteField("bot").update()
    }
}
