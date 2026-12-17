import Vapor

/// Where players reach the site. From PUBLIC_ORIGIN, never a request in production: passkeys and Apple's return
/// address must not follow a forged Host header.
struct SiteOrigin: Equatable, Sendable, CustomStringConvertible {
    var scheme: String
    /// With the port, when there is one.
    var host: String

    var description: String { "\(scheme)://\(host)" }
    var name: String { String(host.split(separator: ":").first ?? "localhost") }

    init(scheme: String, host: String) {
        self.scheme = scheme.lowercased()
        self.host = host.lowercased()
    }

    /// nil unless it is a bare http(s) origin; one trailing slash is let off.
    init?(_ string: String) {
        guard let url = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty, ["", "/"].contains(url.path),
              url.query == nil, url.fragment == nil, url.user == nil else { return nil }
        self.init(scheme: scheme, host: url.port.map { "\(host):\($0)" } ?? host)
    }
}

private struct SiteOriginKey: StorageKey {
    typealias Value = SiteOrigin
}

extension Application {
    var publicOrigin: SiteOrigin? {
        get { storage[SiteOriginKey.self] }
        set { storage[SiteOriginKey.self] = newValue }
    }

    /// A wrong or missing address in production stops the server: every sign-in would fail, or trust the request.
    func readPublicOrigin(_ value: String? = Environment.get("PUBLIC_ORIGIN")) throws {
        if let value, !value.isEmpty {
            guard let origin = SiteOrigin(value) else {
                throw Abort(.internalServerError, reason: "PUBLIC_ORIGIN must look like https://example.com, not \(value)")
            }
            publicOrigin = origin
        } else if environment == .production {
            throw Abort(.internalServerError, reason: "Set PUBLIC_ORIGIN to the site's address, such as https://example.com")
        }
    }
}

extension Request {
    var siteOrigin: SiteOrigin {
        application.publicOrigin ?? SiteOrigin(scheme: headers.first(name: "X-Forwarded-Proto") ?? "http",
                                               host: headers.first(name: .host) ?? "localhost:8080")
    }
}

/// The release in the VERSION file, and the commit scripts/deploy.sh built.
struct SiteVersion: Content, CustomStringConvertible {
    var version: String
    var build: String

    var description: String { "\(version) (\(build))" }

    init(directory: DirectoryConfiguration, build: String? = Environment.get("GIT_SHA")) {
        let file = try? String(contentsOfFile: directory.workingDirectory + "VERSION", encoding: .utf8)
        version = file?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        self.build = build.flatMap { $0.isEmpty ? nil : $0 } ?? "dev"
    }
}

struct SecurityHeadersMiddleware: AsyncMiddleware {
    private let headers: [(HTTPHeaders.Name, String)]

    init(origin: SiteOrigin?, production: Bool) {
        // Older Safari doesn't count wss: to this host as 'self'.
        let sockets = origin.map { " \($0.scheme == "https" ? "wss" : "ws")://\($0.host)" } ?? ""
        let google = "https://accounts.google.com/gsi/"
        let policy = [
            "default-src 'self'",
            "script-src 'self' \(google)client",
            // The board and cards set sizes and colours in style attributes; Google's button adds a style element.
            "style-src 'self' 'unsafe-inline' \(google)style",
            "img-src 'self' data: https://*.googleusercontent.com",
            "connect-src 'self'\(sockets) \(google)",
            "frame-src \(google)",
            "object-src 'none'",
            "base-uri 'self'",
            "form-action 'self'",
            "frame-ancestors 'none'",
        ].joined(separator: "; ")
        headers = [
            (.init("Content-Security-Policy"), policy), (.init("X-Frame-Options"), "DENY"),
            (.init("X-Content-Type-Options"), "nosniff"), (.init("Referrer-Policy"), "strict-origin-when-cross-origin"),
        ] + (production ? [(.init("Strict-Transport-Security"), "max-age=31536000")] : [])
    }

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let res = try await next.respond(to: req)
        for (name, value) in headers { res.headers.replaceOrAdd(name: name, value: value) }
        return res
    }
}

/// Pages asked for at another address (circvs.fly.dev) move to the public one, where the player's cookie and passkeys are.
struct PublicHostMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let path = req.url.path
        // Fly checks /health by IP address. API calls keep working for pages opened before the move.
        guard let origin = req.application.publicOrigin, [.GET, .HEAD].contains(req.method), path != "/health",
              req.route?.path.first?.description != "api", req.headers.first(name: .host)?.lowercased() != origin.host else {
            return try await next.respond(to: req)
        }
        let target = (path.hasPrefix("/") ? path : "/" + path) + (req.url.query.map { "?\($0)" } ?? "")
        return Response(status: .movedPermanently, headers: ["Location": "\(origin)\(target)"])
    }
}

/// Other openshark.com sites count as same-site, so SameSite=Lax alone lets their pages act with a player's cookie.
struct OriginCheckMiddleware: AsyncMiddleware {
    /// Apple posts its answer here from its own site; it carries no cookie and only parks a code.
    private static let crossSite = ["api", "apple", "callback"]

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        // The matched route, not the path: "//api/x" reaches the same handler.
        let path = (req.route?.path ?? []).map(\.description)
        // Browsers let any site open a WebSocket, and its handshake is a GET.
        let acts = ![.GET, .HEAD, .OPTIONS].contains(req.method) || req.headers.contains(name: .upgrade)
        if path.first == "api", path != Self.crossSite, acts,
           let origin = req.headers.first(name: .origin), origin.lowercased() != req.siteOrigin.description {
            throw Abort(.forbidden, reason: "This page isn't at circvs's own address. Open \(req.siteOrigin) and try again.")
        }
        return try await next.respond(to: req)
    }
}
