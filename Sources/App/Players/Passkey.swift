import Fluent
import FluentSQL
import Foundation
import RaceEngine

final class Passkey: Model, @unchecked Sendable {
    static let schema = "passkeys"

    /// The credential ID, base64url, as the browser reports it.
    @ID(custom: "id", generatedBy: .user) var id: String?
    @Parent(key: "player_id") var player: Player
    @Field(key: "public_key") var publicKey: Data
    @Field(key: "sign_count") var signCount: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @OptionalField(key: "last_used_at") var lastUsedAt: Date?

    init() {}

    init(id: String, playerID: UUID, publicKey: [UInt8], signCount: UInt32) {
        self.id = id
        $player.id = playerID
        self.publicKey = Data(publicKey)
        self.signCount = Int(signCount)
    }
}

/// One row per chariot in a finished race.
final class RaceResult: Model, @unchecked Sendable {
    static let schema = "race_results"

    @ID(key: .id) var id: UUID?
    @Field(key: "race_id") var race: String
    /// A player's ID, or "bot:<preset>" for a bot.
    @Field(key: "entrant") var entrant: String
    /// nil for bots.
    @OptionalField(key: "player_id") var player: UUID?
    @Field(key: "name") var name: String
    @Field(key: "faction") var faction: String
    @OptionalField(key: "place") var place: Int?
    @Field(key: "fate") var fate: ChariotOutcome.Fate
    @Field(key: "half_laps") var halfLaps: Int
    @Field(key: "state") var state: ChariotOutcome.State
    /// docs/build-codes.md; nil when the chariot's build isn't known.
    @OptionalField(key: "build_code") var buildCode: String?
    @OptionalField(key: "build_class") var buildClass: String?
    @OptionalField(key: "preparation") var preparation: Preparation?
    /// The preset of a bot racing for itself, season bots included.
    @OptionalField(key: "bot") var bot: BotKind?
    /// A preset's ID.
    @OptionalField(key: "theme") var theme: String?
    @OptionalField(key: "track_id") var trackID: String?
    @OptionalField(key: "ruleset") var ruleset: Ruleset?
    @OptionalField(key: "by_the_book") var byTheBook: Bool?
    @OptionalField(key: "season_id") var season: UUID?
    /// The player's net from the race's bets, side bets and plots; season races only, and on one of the player's rows per race.
    @OptionalField(key: "money") var money: Int?
    @OptionalField(key: "ended_at") var endedAt: Date?
    /// Fewest MFs still needed to finish; only for a chariot running at the end.
    @OptionalField(key: "mf_to_finish") var mfToFinish: Int?
    /// Finishers by place, then the running by MFs still needed; nil for a chariot that went out.
    @OptionalField(key: "final_order") var finalOrder: Int?

    init() {}

    convenience init(_ summary: RaceSummary, placing: Placing, ended: Date?) {
        self.init(race: summary.code, placing: placing)
        trackID = summary.trackID
        ruleset = summary.rules.ruleset
        byTheBook = summary.rules.byTheBook
        season = summary.rules.season
        endedAt = ended
    }

    init(race: String, placing: Placing) {
        self.race = race
        entrant = placing.entrant
        player = placing.player.flatMap(UUID.init(uuidString:))
        name = placing.name
        faction = placing.faction.rawValue
        place = placing.place
        fate = placing.fate
        halfLaps = placing.halfLaps
        state = placing.state
        preparation = placing.preparation
        buildCode = placing.preparation?.buildCode
        buildClass = placing.preparation?.buildClass
        bot = placing.bot
        theme = placing.theme
        mfToFinish = placing.mfToFinish
        finalOrder = placing.finalOrder
    }
}

/// How far short of the finish a running chariot was. Rows from earlier races stay empty.
struct AddUnfinishedOrder: AsyncMigration {
    func prepare(on db: Database) async throws {
        for key: FieldKey in ["mf_to_finish", "final_order"] { try await db.schema(RaceResult.schema).field(key, .int).update() }
    }

    func revert(on db: Database) async throws {
        for key: FieldKey in ["mf_to_finish", "final_order"] { try await db.schema(RaceResult.schema).deleteField(key).update() }
    }
}

/// Columns for record-keeping by build, track, rules and money (docs/build-codes.md). Old rows are filled where the data allows.
struct AddResultRecords: AsyncMigration {
    func prepare(on db: Database) async throws {
        // SQLite adds one column per ALTER.
        let fields: [(FieldKey, DatabaseSchema.DataType)] = [
            ("build_code", .string), ("build_class", .string), ("preparation", .json), ("bot", .string), ("track_id", .string),
            ("ruleset", .string), ("by_the_book", .bool), ("season_id", .uuid), ("money", .int), ("ended_at", .datetime),
        ]
        for (key, type) in fields { try await db.schema(RaceResult.schema).field(key, type).update() }
        try await db.schema(StableEntry.schema).field("preparation", .json).update()
        let sql = db as! any SQLDatabase
        try await sql.raw("""
            UPDATE race_results SET ended_at = (SELECT ended_at FROM races WHERE races.id = race_results.race_id),
                season_id = (SELECT season_id FROM season_races WHERE season_races.race_id = race_results.race_id)
            """).run()
        try await sql.raw("UPDATE race_results SET bot = SUBSTR(entrant, 5) WHERE entrant LIKE 'bot:%'").run()
        try await sql.raw("""
            UPDATE race_results SET bot = (SELECT bot FROM players WHERE players.id = race_results.player_id)
            WHERE player_id IN (SELECT id FROM players WHERE bot IS NOT NULL)
            """).run()
        for (name, column) in [("race_results_player", "player_id"), ("race_results_build", "build_code"), ("race_results_ended", "ended_at")] {
            try await sql.raw("CREATE INDEX IF NOT EXISTS \(unsafeRaw: name) ON race_results (\(unsafeRaw: column))").run()
        }
    }

    func revert(on db: Database) async throws {
        for key: FieldKey in ["build_code", "build_class", "preparation", "bot", "track_id", "ruleset", "by_the_book", "season_id", "money", "ended_at"] {
            try await db.schema(RaceResult.schema).deleteField(key).update()
        }
        try await db.schema(StableEntry.schema).deleteField("preparation").update()
    }
}

/// Recreates race_results with entrants, fates and end-of-race state; earlier result rows are dropped (dev data).
struct RecreateRaceResults: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(RaceResult.schema).delete()
        try await db.schema(RaceResult.schema)
            .id()
            .field("race_id", .string, .required, .references(RaceRecord.schema, "id"))
            .field("entrant", .string, .required)
            .field("player_id", .uuid, .references(Player.schema, .id))
            .field("name", .string, .required)
            .field("faction", .string, .required)
            .field("place", .int)
            .field("fate", .string, .required)
            .field("half_laps", .int, .required)
            .field("state", .json, .required)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceResult.schema).delete()
        try await db.schema(RaceResult.schema)
            .id()
            .field("race_id", .string, .required, .references(RaceRecord.schema, "id"))
            .field("player_id", .uuid, .required, .references(Player.schema, .id))
            .field("faction", .string, .required)
            .field("place", .int)
            .create()
    }
}

struct CreateAccounts: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Passkey.schema)
            .field("id", .string, .identifier(auto: false))
            .field("player_id", .uuid, .required, .references(Player.schema, "id", onDelete: .cascade))
            .field("public_key", .data, .required)
            .field("sign_count", .int, .required)
            .field("created_at", .datetime)
            .field("last_used_at", .datetime)
            .create()
        try await db.schema(RaceResult.schema)
            .id()
            .field("race_id", .string, .required, .references(RaceRecord.schema, "id"))
            .field("player_id", .uuid, .required, .references(Player.schema, .id))
            .field("faction", .string, .required)
            .field("place", .int)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceResult.schema).delete()
        try await db.schema(Passkey.schema).delete()
    }
}
