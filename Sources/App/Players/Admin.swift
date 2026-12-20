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
