import Fluent
import RaceEngine
import Vapor

/// Game data hangs off `Player`; login methods are `Identity` rows, so adding one never
/// touches game data (plan: Players and accounts).
final class Player: Model, Content, @unchecked Sendable {
    static let schema = "players"

    enum Role: String, Codable, Sendable {
        case regular, admin
    }

    @ID(key: .id) var id: UUID?
    @Field(key: "name") var name: String
    /// A season's bot rival, with no login.
    @OptionalField(key: "bot") var bot: BotKind?
    @OptionalField(key: "bot_temper") var botTemper: BotTemper?
    @OptionalField(key: "theme") var theme: String?
    /// Their default, for the first chariot in each new race or stable.
    @OptionalField(key: "chariot_name") var chariotName: String?
    /// Counts only with a login: ask `Admins.isAdmin`, not this.
    @Field(key: "role") var role: Role
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Children(for: \.$player) var identities: [Identity]

    init() {}

    init(name: String) {
        self.name = name
        role = .regular
    }

    static func checkedName(_ typed: String) throws -> String {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.fits(24) else { throw Abort(.badRequest, reason: "Names are 1 to 24 characters") }
        try Theme.requireUnmarked(name)
        return name
    }

    /// Blank clears the default.
    static func checkedChariotName(_ typed: String?) throws -> String? {
        guard let name = typed?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        guard name.fits(Preparation.maxNameLength) else { throw Abort(.badRequest, reason: "Chariot names are up to \(Preparation.maxNameLength) characters") }
        try Theme.requireUnmarked(name)
        return name
    }

    static let visitorID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Stands in for someone with no player yet; never saved.
    static var visitor: Player {
        let player = Player(name: "Guest")
        player.id = visitorID
        return player
    }
}

final class Identity: Model, @unchecked Sendable {
    static let schema = "identities"

    enum Kind: String, Codable {
        case guest, google, apple
    }

    @ID(key: .id) var id: UUID?
    @Parent(key: "player_id") var player: Player
    @Enum(key: "kind") var kind: Kind
    /// SHA-256 of the guest token (only the cookie holds the token), or of "<kind>:<subject>".
    @Field(key: "secret_hash") var secretHash: String
    /// Google's address for the account picture, as of the last sign-in.
    @OptionalField(key: "picture") var picture: String?
    @OptionalField(key: "email") var email: String?
    /// The domain of the email Google or Apple vouched for at the last sign-in.
    @OptionalField(key: "verified_domain") var verifiedDomain: String?
    /// Apple sends it only with the first approval.
    @OptionalField(key: "name") var name: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(playerID: UUID, kind: Kind, secretHash: String, picture: String? = nil) {
        $player.id = playerID
        self.kind = kind
        self.secretHash = secretHash
        self.picture = picture
    }
}

struct CreatePlayers: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Player.schema)
            .id()
            .field("name", .string, .required)
            .field("created_at", .datetime)
            .create()
        let kind = try await db.enum("identity_kind").case("guest").create()
        try await db.schema(Identity.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, "id", onDelete: .cascade))
            .field("kind", kind, .required)
            .field("secret_hash", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "secret_hash")
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Identity.schema).delete()
        try await db.enum("identity_kind").delete()
        try await db.schema(Player.schema).delete()
    }
}

struct AddPlayerChariotName: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Player.schema).field("chariot_name", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Player.schema).deleteField("chariot_name").update()
    }
}

struct AddGoogleIdentities: AsyncMigration {
    func prepare(on db: Database) async throws {
        _ = try await db.enum("identity_kind").case("google").update()
    }

    func revert(on db: Database) async throws {
        _ = try await db.enum("identity_kind").deleteCase("google").update()
    }
}

struct AddAppleIdentities: AsyncMigration {
    func prepare(on db: Database) async throws {
        _ = try await db.enum("identity_kind").case("apple").update()
        // SQLite adds one column per statement.
        try await db.schema(Identity.schema).field("email", .string).update()
        try await db.schema(Identity.schema).field("name", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Identity.schema).deleteField("name").update()
        try await db.schema(Identity.schema).deleteField("email").update()
        _ = try await db.enum("identity_kind").deleteCase("apple").update()
    }
}
