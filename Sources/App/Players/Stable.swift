import Fluent
import RaceEngine
import Vapor

/// A player's campaign stable (docs/rulings.md "Stables"): one standalone, plus one per season entered.
final class Stable: Model, @unchecked Sendable {
    static let schema = "stables"
    static let startingSize = 5
    static let startingCoins = 10_000

    @ID(key: .id) var id: UUID?
    @Field(key: "player_id") var player: UUID
    /// Nil for the standalone stable; nothing carries between seasons (ttt).
    @OptionalField(key: "season_id") var season: UUID?
    @Field(key: "name") var name: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Children(for: \.$stable) var entries: [StableEntry]

    init() {}

    init(player: UUID, season: UUID?, name: String) {
        self.player = player
        self.season = season
        self.name = name
    }
}

/// One driver, team and car: their parts are never interchanged (20.1, 21.7).
final class StableEntry: Model, @unchecked Sendable {
    static let schema = "stable_entries"

    @ID(key: .id) var id: UUID?
    @Parent(key: "stable_id") var stable: Stable
    @Field(key: "name") var name: String
    /// As it left its last race; `Chariot.carriedOver` gives the next start.
    @Field(key: "chariot") var chariot: Chariot
    @Field(key: "races") var races: Int
    /// Replaced only by buying a driver (21.5).
    @Field(key: "driver_killed") var driverKilled: Bool
    /// Wrecked in a race: lost for good until a car is bought (22.3, 21.6).
    @Field(key: "car_lost") var carLost: Bool
    /// 23.2: kept for driver and team separately; not earned yet.
    @Field(key: "driver_experience") var driverExperience: Int
    @Field(key: "team_experience") var teamExperience: Int
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(stable: UUID, name: String, chariot: Chariot) {
        $stable.id = stable
        self.name = name
        self.chariot = chariot
        races = 0
        driverKilled = false
        carLost = false
        driverExperience = 0
        teamExperience = 0
    }

    /// Needs a purchase before it can race again.
    var outOfAction: Bool { driverKilled || carLost || chariot.team.hasDeadHorse }

    /// Races under the stable's name for it unless the build named it.
    var racing: Chariot {
        var c = chariot
        if c.name == nil { c.name = name }
        return c
    }

    /// 22.4: unrepaired driver hits and horse damage.
    var injury: Int { chariot.driver.hitsTaken + chariot.team.horses.reduce(0) { $0 + $1.damage } }

    var entrant: String { "stable:\(id?.uuidString ?? "")" }

    static func id(fromEntrant entrant: String) -> UUID? {
        guard entrant.hasPrefix("stable:") else { return nil }
        return UUID(uuidString: String(entrant.dropFirst("stable:".count)))
    }
}

struct CreateStables: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Stable.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("coins", .int, .required)
            .field("created_at", .datetime)
            .unique(on: "player_id")
            .create()
        try await db.schema(StableEntry.schema)
            .id()
            .field("stable_id", .uuid, .required, .references(Stable.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("chariot", .json, .required)
            .field("races", .int, .required)
            .field("driver_killed", .bool, .required)
            .field("car_lost", .bool, .required)
            .field("driver_experience", .int, .required)
            .field("team_experience", .int, .required)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(StableEntry.schema).delete()
        try await db.schema(Stable.schema).delete()
    }
}

/// Stables never reached production in their first shape, so they are rebuilt rather than altered:
/// SQLite can't drop the old unique constraint on player_id.
struct ScopeStablesBySeason: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(StableEntry.schema).delete()
        try await db.schema(Stable.schema).delete()
        try await db.schema(Stable.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("season_id", .uuid, .references(Season.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "player_id", "season_id")
            .create()
        try await db.schema(StableEntry.schema)
            .id()
            .field("stable_id", .uuid, .required, .references(Stable.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("chariot", .json, .required)
            .field("races", .int, .required)
            .field("driver_killed", .bool, .required)
            .field("car_lost", .bool, .required)
            .field("driver_experience", .int, .required)
            .field("team_experience", .int, .required)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(StableEntry.schema).delete()
        try await db.schema(Stable.schema).delete()
        try await CreateStables().prepare(on: db)
    }
}

struct StableView: Content, Equatable {
    struct Entry: Content, Equatable {
        var id: UUID
        var name: String
        var chariot: Chariot
        var races: Int
        var driverKilled: Bool
        var carLost: Bool
        var injury: Int
        var driverExperience: Int
        var teamExperience: Int
    }

    var id: UUID
    var name: String
    var coins: Int
    var entries: [Entry]
}

struct CreateStableRequest: Content {
    var name: String?
    /// One per entry, up to the starting size; the rest use the default build.
    var builds: [Preparation]?
}

struct EntryRequest: Content {
    /// None enters a freshly prepared chariot instead.
    var entries: [UUID]?
}

enum Stables {
    /// 20.1: five chariots made as in the Basic Game (3.6).
    static let defaultBuild = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
    static let entryNames = ["Aquila", "Fulmen", "Ventus", "Sagitta", "Procella"]

    /// The standalone stable when `season` is nil. A nil season_id is never equal in a unique index, so code keeps it to one.
    static func find(of player: UUID, season: UUID?, on db: any Database) async throws -> Stable? {
        try await Stable.query(on: db).filter(\.$player == player).filter(\.$season == season).with(\.$entries).first()
    }

    static func view(of player: UUID, season: UUID? = nil, on db: any Database) async throws -> StableView? {
        guard let stable = try await find(of: player, season: season, on: db) else { return nil }
        let entries = stable.entries.sorted { ($0.name, $0.id?.uuidString ?? "") < ($1.name, $1.id?.uuidString ?? "") }
        let coins = try await Ledger.balance(of: player, season: season, on: db)
        return StableView(id: try stable.requireID(), name: stable.name, coins: coins, entries: try entries.map {
            .init(id: try $0.requireID(), name: $0.name, chariot: $0.chariot, races: $0.races, driverKilled: $0.driverKilled,
                  carLost: $0.carLost, injury: $0.injury, driverExperience: $0.driverExperience, teamExperience: $0.teamExperience)
        })
    }

    static func create(for player: Player, season: UUID? = nil, _ request: CreateStableRequest, on db: any Database) async throws -> StableView {
        let id = try player.requireID()
        let builds = request.builds ?? []
        guard builds.count <= Stable.startingSize, builds.allSatisfy({ $0.isValid && $0.detail == nil }) else {
            throw Abort(.badRequest, reason: "Up to \(Stable.startingSize) builds of \(Preparation.totalPoints) Preparation Points")
        }
        let name = request.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard name.count <= 24 else { throw Abort(.badRequest, reason: "Stable names are up to 24 characters") }
        var dice = SeededDice(seed: .random(in: 1 ... .max))
        let chariots = (0..<Stable.startingSize).map { i in
            let build = i < builds.count ? builds[i] : defaultBuild
            return (build.name ?? entryNames[i], build.roll(for: .yellow, dice: &dice))
        }
        try await db.transaction { db in
            guard try await Stable.query(on: db).filter(\.$player == id).filter(\.$season == season).count() == 0 else {
                throw Abort(.conflict, reason: "You already have a stable")
            }
            let stable = Stable(player: id, season: season, name: name.isEmpty ? "\(player.name)'s stable" : name)
            try await stable.create(on: db)
            try await Ledger.post(.starting, Stable.startingCoins, to: id, stable: stable.requireID(), season: season, on: db)
            for (entryName, chariot) in chariots {
                try await StableEntry(stable: try stable.requireID(), name: entryName, chariot: chariot).create(on: db)
            }
        }
        return try await view(of: id, season: season, on: db)!
    }

    /// The chariots `player` may enter from their stable, in the order given.
    static func pick(_ ids: [UUID], of player: UUID, season: UUID?, on db: any Database) async throws -> [Room.StablePick] {
        guard Set(ids).count == ids.count else { throw Abort(.badRequest, reason: "Pick each chariot once") }
        guard let stable = try await find(of: player, season: season, on: db) else {
            throw Abort(.notFound, reason: "No stable yet")
        }
        let ready = stable.entries.filter { !$0.outOfAction }
        let left = ready.filter { !ids.contains($0.id!) }
        return try ids.map { id in
            guard let row = stable.entries.first(where: { $0.id == id }) else { throw Abort(.notFound, reason: "No such chariot in your stable") }
            guard !row.driverKilled else { throw Abort(.conflict, reason: "\(row.name)'s driver was killed") }
            guard !row.carLost else { throw Abort(.conflict, reason: "\(row.name)'s car was wrecked") }
            guard !row.chariot.team.hasDeadHorse else { throw Abort(.conflict, reason: "\(row.name)'s team lost a horse") }
            // 22.4: an injured chariot races only when no fitter one is left out.
            if let fitter = left.map(\.injury).min(), row.injury > fitter {
                throw Abort(.conflict, reason: "\(row.name) is still injured; race a healthier chariot (22.4)")
            }
            return Room.StablePick(id: id, chariot: row.racing)
        }
    }

    /// 22.4: the fittest chariots that can race, up to `count`.
    static func fittest(_ count: Int, of player: UUID, season: UUID?, on db: any Database) async throws -> [Room.StablePick] {
        guard let stable = try await find(of: player, season: season, on: db) else { return [] }
        return stable.entries.filter { !$0.outOfAction }
            .sorted { ($0.injury, $0.name) < ($1.injury, $1.name) }
            .prefix(count).map { Room.StablePick(id: $0.id!, chariot: $0.racing) }
    }

    /// After a finished race: the end state goes back to each stable chariot that raced.
    static func writeBack(_ results: [Placing], on db: any Database) async throws {
        for placing in results {
            guard let id = StableEntry.id(fromEntrant: placing.entrant), let row = try await StableEntry.find(id, on: db) else { continue }
            var chariot = placing.state.chariot
            chariot.faction = row.chariot.faction
            row.races += 1
            if placing.fate == .driverKilled { row.driverKilled = true }
            // 22.3: a car still running is fully repaired; a wrecked one is lost.
            if [.flipped, .wrecked, .driverKilled].contains(placing.fate) {
                row.carLost = true
            } else {
                chariot.car.leftWheelDamage = 0
                chariot.car.rightWheelDamage = 0
            }
            row.chariot = chariot
            try await row.update(on: db)
        }
    }

    /// A guest signing in brings each stable along unless the account has one for the same season (ttt: account wins).
    static func move(from guest: UUID, to account: UUID, on db: any Database) async throws {
        let taken = Set(try await Stable.query(on: db).filter(\.$player == account).all().map(\.season))
        for stable in try await Stable.query(on: db).filter(\.$player == guest).all() where !taken.contains(stable.season) {
            stable.player = account
            try await stable.update(on: db)
        }
    }
}

func stableRoutes(_ app: Application) {
    let api = app.grouped("api", "stable").grouped(GuestMiddleware())
    api.get { req -> StableView in
        let season = try req.query.get(UUID?.self, at: "season")
        guard let view = try await Stables.view(of: try req.player.requireID(), season: season, on: req.db) else {
            throw Abort(.notFound, reason: "No stable yet")
        }
        return view
    }
    api.post { req -> StableView in
        try await Stables.create(for: try req.player, try req.content.decode(CreateStableRequest.self), on: req.db)
    }
}
