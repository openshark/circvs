import Vapor

struct AdminRace: Content {
    var summary: RaceSummary
    var waitingOn: String
    var version: Int
    var updated: Date
}

struct AlertsView: Content {
    /// ntfy, discord or slack; nil when alerts are off.
    var channel: String?
    var email: Bool
}

func adminRoutes(_ app: Application, registry: RoomRegistry, demos: DemoRaces) {
    app.get("admin") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "admin/index.html") }
    // Never saves a player: a stranger's request is refused and leaves nothing behind.
    let admin = app.grouped("api", "admin").grouped(GuestMiddleware(saving: .never), AdminMiddleware())
    admin.get("errors") { _ in RecentErrors.shared.view }
    admin.get("alerts") { req in AlertsView(channel: req.application.alertChannel?.kind.rawValue, email: req.application.alertChannel?.email != nil) }
    admin.post("alerts", "test") { req -> HTTPStatus in
        guard let alerts = req.application.alerts else { throw Abort(.conflict, reason: "Alerts are off: ALERT_URL isn't set.") }
        do {
            try await alerts.test(by: try req.player.name)
        } catch {
            req.logger.warning("Test alert failed: \(String(reflecting: error))")
            // Under 500, so a broken channel doesn't also raise an alert.
            throw Abort(.failedDependency, reason: "The alert didn't go through. The server log has why.")
        }
        try req.noteAdmin("sent a test alert")
        return .noContent
    }
    admin.get("races") { _ in await registry.adminList() }
    admin.post("races", ":code", "stop") { req -> HTTPStatus in
        let code = req.parameters.get("code") ?? ""
        try await registry.stop(code, by: nil)
        try req.noteAdmin("ended race \(code.uppercased())")
        return .noContent
    }
    admin.post("races", ":code", "pause") { req -> HTTPStatus in
        let code = req.parameters.get("code") ?? ""
        try await registry.room(code).pause(by: nil)
        try req.noteAdmin("paused race \(code.uppercased())")
        return .noContent
    }
    admin.post("races", ":code", "resume") { req -> HTTPStatus in
        let code = req.parameters.get("code") ?? ""
        try await registry.room(code).resume(by: nil)
        try req.noteAdmin("resumed race \(code.uppercased())")
        return .noContent
    }

    admin.get("settings") { req in try await req.application.siteSettings.view(on: req.db) }
    admin.put("settings") { req in
        let settings = req.application.siteSettings
        let changes = try req.content.decode(SettingsChange.self).changes
        try await settings.change(changes, by: try req.player, on: req.db, logger: req.logger)
        // Logged by `change`, with the values.
        if !changes.isEmpty { req.application.adminActions.add("changed \(changes.keys.sorted().joined(separator: ", "))", by: try req.player) }
        return try await settings.view(on: req.db)
    }

    admin.get("actions") { $0.application.adminActions.recent }

    @Sendable func target(_ req: Request) throws -> UUID {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Admins.noSuchPlayer }
        return id
    }
    admin.get("users") { try await Admins.users(try $0.query.decode(AdminUserQuery.self), for: $0) }
    let user = admin.grouped("users", ":id")
    user.get { try await Admins.details(of: try target($0), for: $0) }
    user.put("role") { try await Admins.setRole(try $0.content.decode(RoleRequest.self).role, of: try target($0), by: $0) }
    user.put("name") { try await Admins.rename(try target($0), to: try $0.content.decode(RenameRequest.self).name, by: $0) }
    user.post("signout") { try await Admins.signOutEverywhere(try target($0), by: $0) }
    user.post("recovery") { try await Admins.makeRecoveryLink(for: try target($0), removePasskeys: try $0.content.decode(NewRecoveryLink.self).removePasskeys, by: $0) }
    user.delete("recovery") { try await Admins.cancelRecoveryLink(for: try target($0), by: $0) }
    user.delete("logins", ":login") { try await Admins.removeLogin($0.parameters.get("login") ?? "", of: try target($0), by: $0) }
    user.delete { req -> HTTPStatus in
        // The typed name, so a slip on the wrong row deletes nobody.
        try await Admins.delete(try target(req), typed: try req.content.decode(RenameRequest.self).name, by: req, registry: registry, demos: demos)
        return .noContent
    }
}
