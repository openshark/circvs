import Fluent
import Vapor

/// One thing an admin did, kept in the database so a deploy doesn't lose it. Players are kept by ID and named when the
/// log is read, so a deleted player shows as "Deleted player" and a renamed one under the new name.
final class AdminAction: Model, @unchecked Sendable {
    static let schema = "admin_actions"

    enum Kind: String, Codable, CaseIterable, Sendable {
        case role, rename, signOut, recoveryLink, cancelRecoveryLink, removeLogin, deletePlayer, usedRecoveryLink
        case endRace, pauseRace, resumeRace, handOver
        case setting, testAlert

        /// For the log's filter.
        var group: Group {
            switch self {
            case .role, .rename, .signOut, .recoveryLink, .cancelRecoveryLink, .removeLogin, .deletePlayer, .usedRecoveryLink: .players
            case .endRace, .pauseRace, .resumeRace, .handOver: .races
            case .setting, .testAlert: .settings
            }
        }
    }

    enum Group: String, Codable, CaseIterable, Sendable { case players, races, settings }

    @ID(key: .id) var id: UUID?
    @Timestamp(key: "at", on: .create) var at: Date?
    /// Who did it: an admin, or for `usedRecoveryLink` the player who came back.
    @Field(key: "admin_id") var admin: UUID
    @Field(key: "kind") var kind: Kind
    @OptionalField(key: "target_id") var target: UUID?
    @OptionalField(key: "race") var race: String?
    /// The rest, in words: "regular to admin", a login's kind, a setting's change, a rename's old and new names (which
    /// deleting the player removes).
    @OptionalField(key: "detail") var detail: String?

    init() {}

    init(admin: UUID, kind: Kind, target: UUID? = nil, race: String? = nil, detail: String? = nil) {
        self.admin = admin
        self.kind = kind
        self.target = target
        self.race = race
        self.detail = detail
    }

    /// Never fails the action it records, which has already happened. The server log has the line either way.
    static func record(_ kind: Kind, by admin: Player, target: UUID? = nil, race: String? = nil, detail: String? = nil,
                       on db: any Database, logger: Logger) async {
        do {
            try await AdminAction(admin: try admin.requireID(), kind: kind, target: target, race: race, detail: detail).create(on: db)
        } catch {
            logger.error("Admin action log: couldn't record \(kind.rawValue) by \(admin.id?.uuidString ?? "?"): \(String(reflecting: error))")
        }
    }

    /// Takes a deleted player's old names out of the log. The rest stays, by ID.
    static func forget(_ player: UUID, on db: any Database) async throws {
        try await query(on: db).filter(\.$target == player).filter(\.$kind == .rename).set(\.$detail, to: nil).update()
    }
}

struct CreateAdminActions: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(AdminAction.schema)
            .id()
            .field("at", .datetime, .required)
            .field("admin_id", .uuid, .required)
            .field("kind", .string, .required)
            .field("target_id", .uuid)
            .field("race", .string)
            .field("detail", .string)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(AdminAction.schema).delete()
    }
}

/// A page of the log, newest first.
struct AdminLogPage: Content {
    struct Entry: Content, Equatable {
        var id: String
        var at: Date
        var by: String
        var byID: String
        var kind: AdminAction.Kind
        /// What they did, in words, naming players as they are now.
        var did: String
        var targetID: String?
        var race: String?
    }

    var actions: [Entry]
    /// Pass as `before` for the next page; nil on the last.
    var next: String?
}

struct AdminLogQuery: Content {
    var group: AdminAction.Group?
    /// Actions by or on this player.
    var player: UUID?
    /// An entry's ID: the page starts after it.
    var before: UUID?
    var limit: Int?
}

enum AdminLog {
    static let pageSize = 50

    static func page(_ query: AdminLogQuery, on db: any Database) async throws -> AdminLogPage {
        let limit = min(max(query.limit ?? pageSize, 1), 200)
        let rows = AdminAction.query(on: db)
        if let group = query.group { rows.filter(\.$kind ~~ AdminAction.Kind.allCases.filter { $0.group == group }) }
        if let player = query.player { rows.group(.or) { $0.filter(\.$admin == player).filter(\.$target == player) } }
        if let before = query.before, let last = try await AdminAction.find(before, on: db), let at = last.at {
            // SQLite rounds times as it reads them, so the entry can count as older than itself.
            rows.filter(\.$id != before)
            rows.group(.or) { or in
                or.filter(\.$at < at)
                or.group(.and) { $0.filter(\.$at == at).filter(\.$id < before) }
            }
        }
        let found = try await rows.sort(\.$at, .descending).sort(\.$id, .descending).limit(limit + 1).all()
        let shown = Array(found.prefix(limit))
        let ids = Set(shown.flatMap { [$0.admin] + ($0.target.map { [$0] } ?? []) })
        let players = try await Player.query(on: db).filter(\.$id ~~ ids).all()
        let names = Dictionary(players.compactMap { p in p.id.map { ($0, p.name) } }, uniquingKeysWith: { a, _ in a })
        let name = { (id: UUID?) in id.flatMap { names[$0] } ?? AccountDeletion.name }
        return AdminLogPage(actions: try shown.map { row in
            AdminLogPage.Entry(id: try row.requireID().uuidString, at: row.at ?? Date(), by: name(row.admin), byID: row.admin.uuidString,
                               kind: row.kind, did: did(row, target: name(row.target)), targetID: row.target?.uuidString, race: row.race)
        }, next: found.count > limit ? shown.last?.id?.uuidString : nil)
    }

    static func did(_ row: AdminAction, target: String) -> String {
        let race = row.race ?? "?", detail = row.detail
        switch row.kind {
        case .role: return "changed \(target)'s role" + (detail.map { " from \($0)" } ?? "")
        case .rename: return detail.map { "renamed \($0)" } ?? "renamed \(target)"
        case .signOut: return "signed \(target) out everywhere"
        case .recoveryLink: return "made a recovery link for \(target)" + (detail.map { ", which \($0)" } ?? "")
        case .cancelRecoveryLink: return "cancelled the recovery link for \(target)"
        case .removeLogin: return "removed \(detail.map { "a \($0)" } ?? "a") login from \(target)"
        case .deletePlayer: return "deleted a player"
        case .usedRecoveryLink: return "used a recovery link"
        case .endRace: return "ended race \(race)"
        case .pauseRace: return "paused race \(race)"
        case .resumeRace: return "resumed race \(race)"
        case .handOver: return "handed \(target)'s chariots to a bot in race \(race)"
        case .testAlert: return "sent a test alert"
        case .setting: return "changed \(detail ?? "a setting")"
        }
    }
}

extension Request {
    /// Records what this request's admin did, in the server log and the admin action log.
    func noteAdmin(_ kind: AdminAction.Kind, target: UUID? = nil, race: String? = nil, detail: String? = nil) async throws {
        let admin = try player, id = try admin.requireID()
        // A deleted player is logged by ID alone.
        var named = target?.uuidString ?? "?"
        if let target, kind != .deletePlayer, let player = try await Player.find(target, on: db) { named = "\(player.name) (\(target))" }
        let line = AdminLog.did(AdminAction(admin: id, kind: kind, target: target, race: race, detail: detail), target: named)
        logger.notice("Admin \(admin.name) (\(id)) \(line)")
        await AdminAction.record(kind, by: admin, target: target, race: race, detail: detail, on: db, logger: logger)
    }
}
