import Fluent
import SQLKit
import Vapor

/// Who may use the admin page: a player with a login and either the admin role or a verified email at one domain,
/// from ADMIN_EMAIL_DOMAIN; empty means no domain counts.
enum Admins {
    static let defaultDomain = "openshark.com"

    enum Source: String, Codable, Sendable { case role, domain }

    /// The domain of an email its provider vouches for, else nil.
    static func domain(of email: String?, verified: Bool) -> String? {
        guard verified, let email, let at = email.lastIndex(of: "@"), at != email.startIndex else { return nil }
        let domain = email[email.index(after: at)...].lowercased()
        return domain.isEmpty ? nil : domain
    }

    /// What makes this player an admin; nil if nothing does. `logins` are theirs, guest tokens ignored.
    static func source(_ player: Player, logins: [Identity], passkeys: Int, domain: String) -> Source? {
        let logins = logins.filter { $0.kind != .guest }
        if logins.contains(where: { $0.isAdmin(at: domain) }) { return .domain }
        return player.role == .admin && (passkeys > 0 || !logins.isEmpty) ? .role : nil
    }

    static func source(_ player: Player, domain: String, on db: any Database) async throws -> Source? {
        let id = try player.requireID()
        return source(player, logins: try await Identity.query(on: db).filter(\.$player.$id == id).filter(\.$kind != .guest).all(),
                      passkeys: try await Passkey.query(on: db).filter(\.$player.$id == id).count(), domain: domain)
    }
}

struct AddVerifiedDomains: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Identity.schema).field("verified_domain", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Identity.schema).deleteField("verified_domain").update()
    }
}

struct AddPlayerRole: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Player.schema).field("role", .string, .required, .sql(.default(Player.Role.regular.rawValue))).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Player.schema).deleteField("role").update()
    }
}

private struct AdminDomainKey: StorageKey {
    typealias Value = String
}

extension Application {
    var adminDomain: String {
        get { storage[AdminDomainKey.self] ?? (Environment.get("ADMIN_EMAIL_DOMAIN") ?? Admins.defaultDomain).lowercased() }
        set { storage[AdminDomainKey.self] = newValue }
    }
}

extension Identity {
    func isAdmin(at domain: String) -> Bool { !domain.isEmpty && verifiedDomain == domain }
}

extension Request {
    var isAdmin: Bool {
        get async throws { try await Admins.source(player, domain: application.adminDomain, on: db) != nil }
    }
}

/// After GuestMiddleware, which finds the player.
struct AdminMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard try await req.isAdmin else { throw Abort(.forbidden, reason: "This page is for admins. Sign in with an admin's account.") }
        return try await next.respond(to: req)
    }
}

struct AdminUser: Content {
    var id: UUID
    var name: String
    /// "Google", "Apple", "Passkey".
    var logins: [String]
    /// Only the verified part after the @ is kept.
    var emailDomain: String?
    var role: Player.Role
    /// What makes them an admin; nil for a regular player.
    var admin: Admins.Source?
    var you: Bool
}

struct AdminUsers: Content {
    var users: [AdminUser]
    /// Matches before the list was cut.
    var total: Int
}

struct RoleRequest: Content {
    var role: Player.Role
}

extension Admins {
    static let listed = 200

    /// Players with a login whose name contains `search`, admins first.
    static func users(matching search: String, for me: UUID, domain: String, on db: any Database) async throws -> AdminUsers {
        var logins: [UUID: [Identity]] = [:], passkeys: [UUID: Int] = [:], players: [UUID: Player] = [:]
        for login in try await Identity.query(on: db).filter(\.$kind != .guest).with(\.$player).all() {
            logins[login.$player.id, default: []].append(login)
            players[login.$player.id] = login.player
        }
        for key in try await Passkey.query(on: db).with(\.$player).all() {
            passkeys[key.$player.id, default: 0] += 1
            players[key.$player.id] = key.player
        }
        let found = players.filter { search.isEmpty || $0.value.name.localizedCaseInsensitiveContains(search) }.map { id, player in
            user(player, id: id, logins: logins[id] ?? [], passkeys: passkeys[id] ?? 0, me: me, domain: domain)
        }.sorted { a, b in
            if (a.admin != nil) != (b.admin != nil) { return a.admin != nil }
            return (a.name.lowercased(), a.id.uuidString) < (b.name.lowercased(), b.id.uuidString)
        }
        return AdminUsers(users: Array(found.prefix(listed)), total: found.count)
    }

    private static func user(_ player: Player, id: UUID, logins: [Identity], passkeys: Int, me: UUID, domain: String) -> AdminUser {
        AdminUser(id: id, name: player.name, logins: logins.map { $0.kind.rawValue.capitalized }.sorted() + (passkeys > 0 ? ["Passkey"] : []),
                  emailDomain: (logins.first { $0.isAdmin(at: domain) } ?? logins.first { $0.verifiedDomain != nil })?.verifiedDomain,
                  role: player.role, admin: source(player, logins: logins, passkeys: passkeys, domain: domain), you: id == me)
    }

    static func setRole(_ role: Player.Role, of id: UUID, by admin: Player, domain: String, on db: any Database, logger: Logger) async throws -> AdminUser {
        let me = try admin.requireID()
        guard id != me else { throw Abort(.conflict, reason: "You can't change your own role. Ask another admin.") }
        guard let player = try await Player.find(id, on: db) else { throw Abort(.notFound, reason: "No such player") }
        let logins = try await Identity.query(on: db).filter(\.$player.$id == id).filter(\.$kind != .guest).all()
        let passkeys = try await Passkey.query(on: db).filter(\.$player.$id == id).count()
        guard passkeys > 0 || !logins.isEmpty else { throw Abort(.conflict, reason: "\(player.name) is a guest. Only a player with a login can be an admin.") }
        guard source(player, logins: logins, passkeys: passkeys, domain: domain) != .domain else {
            throw Abort(.conflict, reason: "\(player.name) is an admin through their \(domain) email, so their role can't be changed here.")
        }
        if player.role != role {
            let old = player.role
            player.role = role
            try await player.update(on: db)
            logger.notice("Admin \(admin.name) (\(me)) changed the role of \(player.name) (\(id)) from \(old.rawValue) to \(role.rawValue)")
        }
        return user(player, id: id, logins: logins, passkeys: passkeys, me: me, domain: domain)
    }
}
