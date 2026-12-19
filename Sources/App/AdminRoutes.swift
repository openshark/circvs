import Vapor

struct AdminRace: Content {
    var summary: RaceSummary
    var waitingOn: String
    var version: Int
    var updated: Date
}

func adminRoutes(_ app: Application, registry: RoomRegistry) {
    app.get("admin") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "admin/index.html") }
    // Never saves a player: a stranger's request is refused and leaves nothing behind.
    let admin = app.grouped("api", "admin").grouped(GuestMiddleware(saving: .never), AdminMiddleware())
    admin.get("errors") { _ in RecentErrors.shared.view }
    admin.get("races") { _ in await registry.adminList() }
    admin.post("races", ":code", "stop") { req -> HTTPStatus in
        let code = req.parameters.get("code") ?? ""
        try await registry.stop(code, by: nil)
        let me = try req.player.requireID()
        req.logger.notice("Admin \(me) ended race \(code.uppercased())")
        return .noContent
    }
    admin.post("races", ":code", "pause") { req -> HTTPStatus in
        try await registry.room(req.parameters.get("code") ?? "").pause(by: nil)
        return .noContent
    }
    admin.post("races", ":code", "resume") { req -> HTTPStatus in
        try await registry.room(req.parameters.get("code") ?? "").resume(by: nil)
        return .noContent
    }

    admin.get("settings") { req in try await req.application.siteSettings.view(on: req.db) }
    admin.put("settings") { req in
        let settings = req.application.siteSettings
        try await settings.change(try req.content.decode(SettingsChange.self).changes, by: try req.player, on: req.db, logger: req.logger)
        return try await settings.view(on: req.db)
    }

    admin.get("users") { req in
        let search = (req.query[String.self, at: "name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return try await Admins.users(matching: search, for: try req.player.requireID(), domain: req.application.adminDomain, on: req.db)
    }
    admin.put("users", ":id", "role") { req in
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.notFound, reason: "No such player") }
        return try await Admins.setRole(try req.content.decode(RoleRequest.self).role, of: id, by: try req.player,
                                        domain: req.application.adminDomain, on: req.db, logger: req.logger)
    }
}
