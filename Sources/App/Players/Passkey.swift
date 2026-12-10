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
    @Field(key: "player_id") var player: UUID
    @Field(key: "faction") var faction: String
    @OptionalField(key: "place") var place: Int?

    init() {}

    init(race: String, player: UUID, faction: Faction, place: Int?) {
        self.race = race
        self.player = player
        self.faction = faction.rawValue
        self.place = place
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
