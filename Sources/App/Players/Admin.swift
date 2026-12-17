import Fluent
import Vapor

/// Admins are players signed in with a verified email at one domain, from ADMIN_EMAIL_DOMAIN; empty means nobody.
enum Admins {
    static let defaultDomain = "openshark.com"

    /// The domain of an email its provider vouches for, else nil.
    static func domain(of email: String?, verified: Bool) -> String? {
        guard verified, let email, let at = email.lastIndex(of: "@"), at != email.startIndex else { return nil }
        let domain = email[email.index(after: at)...].lowercased()
        return domain.isEmpty ? nil : domain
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
        get async throws {
            let domain = application.adminDomain
            return try await Identity.query(on: db).filter(\.$player.$id == player.requireID()).filter(\.$kind != .guest).all()
                .contains { $0.isAdmin(at: domain) }
        }
    }
}
