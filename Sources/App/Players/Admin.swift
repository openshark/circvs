import Fluent
import FluentSQL
import Vapor

/// Who may use the admin page: a player with the admin role and a login. A new login with a verified email at
/// ADMIN_EMAIL_DOMAIN gives the role, once; empty means no domain does.
enum Admins {
    static let defaultDomain = "openshark.com"

    /// The domain of an email its provider vouches for, else nil.
    static func domain(of email: String?, verified: Bool) -> String? {
        guard verified, let email, let at = email.lastIndex(of: "@"), at != email.startIndex else { return nil }
        let domain = email[email.index(after: at)...].lowercased()
        return domain.isEmpty ? nil : domain
    }

    /// As above, for a Google login. A personal Google account can carry an address at the admin domain that it no longer
    /// owns, so there only an account in the domain's own Workspace (`hosted`) counts.
    static func googleDomain(of email: String?, verified: Bool, hosted: String?, adminDomain: String) -> String? {
        let domain = Self.domain(of: email, verified: verified)
        return domain == adminDomain && hosted?.lowercased() != adminDomain ? nil : domain
    }

    static func isAdmin(_ player: Player, on db: any Database) async throws -> Bool {
        guard player.role == .admin else { return false }
        return try await isClaimed(player.requireID(), on: db)
    }

    /// Whether a login being added makes its player an admin. `others` are the player's logins so far: one at the domain
    /// already had its chance, and the role may have been taken away since.
    static func seeds(_ domain: String?, others: [Identity], at adminDomain: String) -> Bool {
        !adminDomain.isEmpty && domain == adminDomain && !others.contains { $0.verifiedDomain == adminDomain }
    }

    /// Runs `body` with every admin's row held, so two admins can't each remove the other and leave none.
    static func locking<T: Sendable>(_ player: UUID, on db: any Database,
                                     _ body: @escaping @Sendable (any Database) async throws -> T) async throws -> T {
        let admins = try await Player.query(on: db).filter(\.$role == .admin).all().compactMap(\.id)
        return try await Ledger.locking(Set(admins + [player]), on: db, body)
    }

    static func requireAnother(than player: Player, on db: any Database) async throws {
        guard try await isAdmin(player, on: db) else { return }
        guard try await Player.query(on: db).filter(\.$role == .admin).filter(\.$id != player.requireID())
            .filter(.sql(embed: "\(hasLogin)")).count() > 0 else {
            throw Abort(.conflict, reason: "That would leave circvs with no admin. Make another player an admin first.")
        }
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

/// Once: until now the domain alone made an admin, with no role saved.
struct SeedDomainAdmins: AsyncMigration {
    let domain: String

    func prepare(on db: Database) async throws {
        guard !domain.isEmpty else { return }
        let players = try await Identity.query(on: db).filter(\.$kind != .guest).filter(\.$verifiedDomain == domain).all().map(\.$player.id)
        try await Player.query(on: db).filter(\.$id ~~ players).set(\.$role, to: .admin).update()
    }

    func revert(on db: Database) async throws {}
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

extension Request {
    var isAdmin: Bool {
        get async throws { try await Admins.isAdmin(player, on: db) }
    }
}

/// After GuestMiddleware, which finds the player.
struct AdminMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard try await req.isAdmin else { throw Abort(.forbidden, reason: "This page is for admins. Sign in with an admin's account.") }
        return try await next.respond(to: req)
    }
}
