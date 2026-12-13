import Fluent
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

    init() {}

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
