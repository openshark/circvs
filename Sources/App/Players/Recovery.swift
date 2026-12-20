import Fluent
import Vapor

/// A one-time way back into a player whose logins are lost. An admin makes it and hands it over.
final class RecoveryLink: Model, @unchecked Sendable {
    static let schema = "recovery_links"
    static let lasts: TimeInterval = 24 * 60 * 60

    @ID(key: .id) var id: UUID?
    @Parent(key: "player_id") var player: Player
    /// SHA-256: only the admin who made the link ever sees the token.
    @Field(key: "token_hash") var tokenHash: String
    /// Stays true after the link is used until the old passkeys are gone.
    @Field(key: "remove_passkeys") var removePasskeys: Bool
    @Field(key: "expires_at") var expiresAt: Date
    @OptionalField(key: "used_at") var usedAt: Date?

    init() {}

    init(player: UUID, token: String, removePasskeys: Bool) {
        $player.id = player
        tokenHash = GuestMiddleware.hash(token)
        self.removePasskeys = removePasskeys
        expiresAt = Date().addingTimeInterval(Self.lasts)
    }

    static func open(for player: UUID, on db: any Database) async throws -> RecoveryLink? {
        try await query(on: db).filter(\.$player.$id == player).filter(\.$usedAt == nil).filter(\.$expiresAt > Date()).first()
    }

    static func open(_ token: String, on db: any Database) async throws -> RecoveryLink {
        guard let link = try await query(on: db).filter(\.$tokenHash == GuestMiddleware.hash(token)).filter(\.$usedAt == nil)
            .filter(\.$expiresAt > Date()).with(\.$player).first() else {
            throw Abort(.gone, reason: "This recovery link has expired, was cancelled or has already been used.")
        }
        return link
    }

    /// Call after adding a login. Until then the old passkeys stay: without them the player could be left with no login.
    static func loginAdded(to player: UUID, on db: any Database) async throws {
        try await Ledger.locking([player], on: db) { db in
            for link in try await query(on: db).filter(\.$player.$id == player).filter(\.$removePasskeys == true).filter(\.$usedAt != nil).all() {
                try await link.dropOldPasskeys(on: db)
            }
        }
    }

    private func dropOldPasskeys(on db: any Database) async throws {
        guard let usedAt else { return }
        try await Passkey.query(on: db).filter(\.$player.$id == $player.id).filter(\.$createdAt < usedAt).delete()
        removePasskeys = false
        try await update(on: db)
    }

    /// Spends the link, once even if two browsers open it together.
    static func use(_ token: String, on db: any Database) async throws -> Player {
        let player = try await open(token, on: db).$player.id
        return try await Ledger.locking([player], on: db) { db in
            let link = try await open(token, on: db)
            link.usedAt = Date()
            try await link.update(on: db)
            if link.removePasskeys, try await Identity.query(on: db).filter(\.$player.$id == player).filter(\.$kind != .guest).count() > 0 {
                try await link.dropOldPasskeys(on: db)
            }
            return link.player
        }
    }
}

struct CreateRecoveryLinks: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(RecoveryLink.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, "id", onDelete: .cascade))
            .field("token_hash", .string, .required)
            .field("remove_passkeys", .bool, .required)
            .field("expires_at", .datetime, .required)
            .field("used_at", .datetime)
            .unique(on: "token_hash")
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RecoveryLink.schema).delete()
    }
}

struct RecoveryRequest: Content {
    var token: String
}

struct RecoveryView: Content {
    var id: String
    var name: String
}

/// The token travels after a # in the link and in request bodies, so it stays out of the server's log.
func recoveryRoutes(_ app: Application, directory: RaceDirectory?) {
    app.get("recover") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "recover.html") }
    let api = app.grouped("api", "recover").grouped(RouteLimitMiddleware.signIns, GuestMiddleware(saving: .never))
    // Looking doesn't spend it: the page asks first.
    api.post("check") { req -> RecoveryView in
        let player = try await RecoveryLink.open(try req.content.decode(RecoveryRequest.self).token, on: req.db).player
        return .init(id: try player.requireID().uuidString, name: player.name)
    }
    api.post { req -> MeResponse in
        let token = try req.content.decode(RecoveryRequest.self).token
        let account = try await RecoveryLink.open(token, on: req.db).player
        if req.hasSavedPlayer { try await requireCanSignIn(to: account, on: req, directory: directory) }
        let player = try await RecoveryLink.use(token, on: req.db), id = try player.requireID()
        if req.hasSavedPlayer {
            try await signIn(to: player, on: req, directory: directory)
        } else {
            try await GuestMiddleware.issueToken(for: player, on: req)
        }
        req.logger.notice("\(player.name) (\(id)) used a recovery link")
        await AdminAction.record(.usedRecoveryLink, by: player, on: req.db, logger: req.logger)
        return try await MeResponse(player, on: req, directory: directory)
    }
}
