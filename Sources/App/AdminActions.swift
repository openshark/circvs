import NIOConcurrencyHelpers
import Vapor

/// What admins did since the server started. Held in memory, so a deleted player's name doesn't outlive the next restart.
final class AdminActions: Sendable {
    struct Entry: Content, Equatable {
        var at: Date
        var admin: String
        var did: String
    }

    private let keep: Int
    private let entries = NIOLockedValueBox([Entry]())

    init(keep: Int = 50) { self.keep = keep }

    func add(_ did: String, by admin: Player, at now: Date = Date()) {
        entries.withLockedValue {
            $0.insert(Entry(at: now, admin: admin.name, did: did), at: 0)
            if $0.count > keep { $0.removeLast() }
        }
    }

    /// Newest first.
    var recent: [Entry] { entries.withLockedValue { $0 } }
}

private struct AdminActionsKey: StorageKey {
    typealias Value = AdminActions
}

extension Application {
    var adminActions: AdminActions {
        if let actions = storage[AdminActionsKey.self] { return actions }
        let actions = AdminActions()
        storage[AdminActionsKey.self] = actions
        return actions
    }
}

extension Request {
    /// Logs what this request's admin did, and lists it on the admin page.
    func noteAdmin(_ did: String) throws {
        let admin = try player, id = try admin.requireID()
        logger.notice("Admin \(admin.name) (\(id)) \(did)")
        application.adminActions.add(did, by: admin)
    }
}
