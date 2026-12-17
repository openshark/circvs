import Crypto
import Vapor

struct AdminRace: Content {
    var summary: RaceSummary
    var waitingOn: String
    var version: Int
    var updated: Date
}

/// Operator pages are off unless ADMIN_TOKEN is set; requests carry it in X-Admin-Token.
struct AdminMiddleware: AsyncMiddleware {
    let token: String?

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard let token, !token.isEmpty else { throw Abort(.notFound) }
        let given = req.headers.first(name: "X-Admin-Token") ?? ""
        let failures = req.application.limits.adminFailures, address = req.clientAddress
        // Only wrong tokens count: the admin page asks every few seconds.
        try failures.spend(address, "Too many wrong admin tokens.", spending: false)
        guard SHA256.hash(data: Data(given.utf8)) == SHA256.hash(data: Data(token.utf8)) else {
            _ = failures.take(address)
            throw Abort(.unauthorized, reason: "Wrong admin token")
        }
        return try await next.respond(to: req)
    }
}

func adminRoutes(_ app: Application, registry: RoomRegistry, token: String? = Environment.get("ADMIN_TOKEN")) {
    let admin = app.grouped("api", "admin").grouped(AdminMiddleware(token: token))
    admin.get("errors") { _ in RecentErrors.shared.view }
    admin.get("races") { _ in await registry.adminList() }
    admin.post("races", ":code", "stop") { req -> HTTPStatus in
        let code = req.parameters.get("code") ?? ""
        try await registry.stop(code, by: nil)
        req.logger.notice("Admin ended race \(code.uppercased())")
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
}
