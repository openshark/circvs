import Fluent
import FluentSQL
import Vapor

struct AdminUser: Content {
    var id: UUID
    var name: String
    /// "Google", "Apple", "2 passkeys"; empty for a guest.
    var logins: [String]
    /// Only the verified part after the @ is kept.
    var emailDomain: String?
    var role: Player.Role
    var created: Date?
    var you: Bool
}

struct AdminUsers: Content {
    var users: [AdminUser]
    var total: Int
    var page: Int
    var pages: Int
}

struct AdminUserQuery: Content {
    enum Kind: String, Codable { case signedIn, guests, all }
    var name: String?
    var kind: Kind?
    var page: Int?
}

struct AdminUserDetails: Content {
    struct Login: Content {
        var id: String
        var kind: String
        var emailDomain: String?
        var added: Date?
        /// Known for passkeys only.
        var lastUsed: Date?
    }

    var user: AdminUser
    var logins: [Login]
    /// Browsers holding this player's cookie.
    var devices: Int
    /// When the newest of those was signed in.
    var lastSignIn: Date?
    var races: [String]
    var seasons: [String]
    var stables: Int
    /// The open recovery link, if any. Its token isn't known.
    var recovery: Recovery?

    struct Recovery: Content {
        var expires: Date
        var removePasskeys: Bool
    }
}

struct NewRecoveryLink: Content {
    var removePasskeys: Bool
}

struct MadeRecoveryLink: Content {
    /// The only time it is shown.
    var token: String
    var details: AdminUserDetails
}

struct RoleRequest: Content {
    var role: Player.Role
}

extension Admins {
    static let pageSize = 50
    static let noSuchPlayer = Abort(.notFound, reason: "No such player")

    static let hasLogin: SQLQueryString = """
        (EXISTS (SELECT 1 FROM identities WHERE identities.player_id = players.id AND identities.kind <> 'guest')
            OR EXISTS (SELECT 1 FROM passkeys WHERE passkeys.player_id = players.id))
        """
    private static let isGuest: SQLQueryString = """
        (EXISTS (SELECT 1 FROM identities WHERE identities.player_id = players.id) AND NOT \(hasLogin))
        """

    /// Admins first, then the newest. Bots and deleted players have nothing to sign in with, so they match no kind.
    static func users(_ query: AdminUserQuery, for req: Request) async throws -> AdminUsers {
        let me = try req.player.requireID()
        let found = Player.query(on: req.db)
        switch query.kind ?? .signedIn {
        case .signedIn: found.filter(.sql(embed: "\(hasLogin)"))
        case .guests: found.filter(.sql(embed: "\(isGuest)"))
        case .all: found.filter(.sql(embed: "(\(hasLogin) OR \(isGuest))"))
        }
        let search = (query.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !search.isEmpty {
            let pattern = "%" + search.map { "%_!".contains($0) ? "!\($0)" : String($0) }.joined() + "%"
            found.filter(.sql(embed: "LOWER(players.name) LIKE LOWER(\(bind: pattern)) ESCAPE '!'"))
        }
        found.sort(.sql(embed: "CASE WHEN players.role = 'admin' THEN 0 ELSE 1 END")).sort(\.$createdAt, .descending).sort(\.$id)
        let page = try await found.page(withIndex: max(1, query.page ?? 1), size: pageSize)

        let ids = try page.items.map { try $0.requireID() }
        let logins = Dictionary(grouping: try await Identity.query(on: req.db).filter(\.$player.$id ~~ ids).filter(\.$kind != .guest).all(), by: \.$player.id)
        let passkeys = Dictionary(grouping: try await Passkey.query(on: req.db).filter(\.$player.$id ~~ ids).all(), by: \.$player.id)
        return AdminUsers(users: zip(ids, page.items).map { id, player in
            Account(id: id, player: player, logins: logins[id] ?? [], passkeys: passkeys[id] ?? []).user(for: me)
        }, total: page.metadata.total, page: page.metadata.page, pages: max(1, page.metadata.pageCount))
    }

    private struct Account {
        var id: UUID
        var player: Player
        /// Google and Apple.
        var logins: [Identity]
        var passkeys: [Passkey]

        var isGuest: Bool { logins.isEmpty && passkeys.isEmpty }

        func user(for me: UUID) -> AdminUser {
            let keys = passkeys.isEmpty ? [] : [passkeys.count == 1 ? "Passkey" : "\(passkeys.count) passkeys"]
            return AdminUser(id: id, name: player.name, logins: logins.map { $0.kind.rawValue.capitalized }.sorted() + keys,
                             emailDomain: logins.compactMap(\.verifiedDomain).first,
                             role: player.role, created: player.createdAt, you: id == me)
        }
    }

    /// Not a bot and not deleted: those have nothing to sign in with.
    private static func account(_ id: UUID, on db: any Database) async throws -> Account {
        guard let player = try await Player.find(id, on: db) else { throw noSuchPlayer }
        let identities = try await Identity.query(on: db).filter(\.$player.$id == id).all()
        let passkeys = try await Passkey.query(on: db).filter(\.$player.$id == id).sort(\.$createdAt).all()
        guard !identities.isEmpty || !passkeys.isEmpty else { throw noSuchPlayer }
        return Account(id: id, player: player, logins: identities.filter { $0.kind != .guest }, passkeys: passkeys)
    }

    static func details(of id: UUID, for req: Request) async throws -> AdminUserDetails {
        let account = try await account(id, on: req.db), db = req.db
        let devices = try await Identity.query(on: db).filter(\.$player.$id == id).filter(\.$kind == .guest).all()
        let entered = try await SeasonEntrant.query(on: db).filter(\.$player == id).all().map(\.season)
        return AdminUserDetails(
            user: account.user(for: try req.player.requireID()),
            logins: try account.logins.map {
                .init(id: try $0.requireID().uuidString, kind: $0.kind.rawValue.capitalized, emailDomain: $0.verifiedDomain, added: $0.createdAt)
            } + account.passkeys.map { .init(id: try $0.requireID(), kind: "Passkey", added: $0.createdAt, lastUsed: $0.lastUsedAt) },
            devices: devices.count, lastSignIn: devices.compactMap(\.createdAt).max(),
            races: try await RaceMembership.query(on: db).filter(\.$player == id).filter(\.$active == true).sort(\.$joinedAt).all().map(\.race),
            seasons: try await Season.query(on: db).filter(\.$id ~~ entered).filter(\.$status != .finished).all().map(\.name).sorted(),
            stables: try await Stable.query(on: db).filter(\.$player == id).count(),
            recovery: try await RecoveryLink.open(for: id, on: db).map { .init(expires: $0.expiresAt, removePasskeys: $0.removePasskeys) })
    }

    static func setRole(_ role: Player.Role, of id: UUID, by req: Request) async throws -> AdminUserDetails {
        guard try id != req.player.requireID() else { throw Abort(.conflict, reason: "You can't change your own role. Ask another admin.") }
        let (name, old) = try await locking(id, on: req.db) { db in
            let account = try await account(id, on: db), player = account.player, old = player.role
            guard !account.isGuest else { throw Abort(.conflict, reason: "\(player.name) is a guest. Only a player with a login can be an admin.") }
            if role == .regular { try await requireAnother(than: player, on: db) }
            player.role = role
            try await player.update(on: db)
            return (player.name, old)
        }
        if old != role { try req.noteAdmin("changed the role of \(name) (\(id)) from \(old.rawValue) to \(role.rawValue)") }
        return try await details(of: id, for: req)
    }

    static func rename(_ id: UUID, to typed: String, by req: Request) async throws -> AdminUserDetails {
        let player = try await account(id, on: req.db).player, name = try Player.checkedName(typed), old = player.name
        if name != old {
            player.name = name
            try await player.update(on: req.db)
            try req.noteAdmin("renamed \(old) (\(id)) to \(name)")
        }
        return try await details(of: id, for: req)
    }

    static func signOutEverywhere(_ id: UUID, by req: Request) async throws -> AdminUserDetails {
        let player = try await Ledger.locking([id], on: req.db) { db in
            let account = try await account(id, on: db)
            guard !account.isGuest else {
                throw Abort(.conflict, reason: "\(account.player.name) is a guest with no login, so signing them out would lose the player for good.")
            }
            try await Identity.query(on: db).filter(\.$player.$id == id).filter(\.$kind == .guest).delete()
            return account.player
        }
        req.application.liveSockets.close(player: id)
        try req.noteAdmin("signed out \(player.name) (\(id)) everywhere")
        return try await details(of: id, for: req)
    }

    static func makeRecoveryLink(for id: UUID, removePasskeys: Bool, by req: Request) async throws -> MadeRecoveryLink {
        guard try id != req.player.requireID() else { throw Abort(.conflict, reason: "You're signed in, so you don't need a recovery link. Add a login from your player menu.") }
        let token = [UInt8].random(count: 32).base64URLEncoded
        let name = try await Ledger.locking([id], on: req.db) { db in
            let account = try await account(id, on: db), name = account.player.name
            guard !account.isGuest else { throw Abort(.conflict, reason: "\(name) is a guest with no login, so there is nothing to recover.") }
            try await RecoveryLink.query(on: db).filter(\.$player.$id == id).delete()
            try await RecoveryLink(player: id, token: token, removePasskeys: removePasskeys).create(on: db)
            return name
        }
        try req.noteAdmin("made a recovery link for \(name) (\(id))\(removePasskeys ? ", which removes their old passkeys" : "")")
        return MadeRecoveryLink(token: token, details: try await details(of: id, for: req))
    }

    static func cancelRecoveryLink(for id: UUID, by req: Request) async throws -> AdminUserDetails {
        let name = try await Ledger.locking([id], on: req.db) { db in
            guard let link = try await RecoveryLink.open(for: id, on: db) else { throw Abort(.notFound, reason: "There is no open recovery link to cancel") }
            try await link.delete(on: db)
            return try await account(id, on: db).player.name
        }
        try req.noteAdmin("cancelled the recovery link for \(name) (\(id))")
        return try await details(of: id, for: req)
    }

    static func removeLogin(_ login: String, of id: UUID, by req: Request) async throws -> AdminUserDetails {
        let (name, kind) = try await Ledger.locking([id], on: req.db) { db in
            let account = try await account(id, on: db), name = account.player.name
            let identity = account.logins.first { $0.id?.uuidString == login }, passkey = account.passkeys.first { $0.id == login }
            guard identity != nil || passkey != nil else { throw Abort(.notFound, reason: "\(name) has no such login") }
            guard account.logins.count + account.passkeys.count > 1 else {
                throw Abort(.conflict, reason: "That is \(name)'s only login. Without it they couldn't sign in again.")
            }
            try await identity?.delete(on: db)
            try await passkey?.delete(on: db)
            return (name, identity?.kind.rawValue.capitalized ?? "passkey")
        }
        try req.noteAdmin("removed a \(kind) login from \(name) (\(id))")
        return try await details(of: id, for: req)
    }

    static func delete(_ id: UUID, typed: String, by req: Request, registry: RoomRegistry, demos: DemoRaces) async throws {
        guard try id != req.player.requireID() else { throw Abort(.conflict, reason: "You can't delete yourself here. Use your player menu.") }
        let account = try await account(id, on: req.db), name = account.player.name
        guard typed.trimmingCharacters(in: .whitespacesAndNewlines) == name else {
            throw Abort(.badRequest, reason: "That isn't this player's name. Type \(name) to delete them.")
        }
        try await AccountDeletion.delete(account.player, byAdmin: true, registry: registry, on: req.db)
        await demos.drop(id.uuidString)
        req.application.liveSockets.close(player: id)
        // No name: deleting takes it out of everything else.
        try req.noteAdmin("deleted player \(id)")
    }
}
