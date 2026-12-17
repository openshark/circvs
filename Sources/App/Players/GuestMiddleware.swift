import Crypto
import Fluent
import Vapor

extension Request {
    var player: Player {
        get throws {
            guard let player = storage[PlayerKey.self] else { throw Abort(.unauthorized) }
            return player
        }
    }
}

extension Request {
    /// False for a visitor who has only looked so far.
    var hasSavedPlayer: Bool { storage[PlayerKey.self]?.id != Player.visitorID }
}

private struct PlayerKey: StorageKey {
    typealias Value = Player
}

struct GuestIdentityKey: StorageKey {
    typealias Value = Identity
}

/// Every API visitor is a player (plan: guest-first). One is saved, and its cookie issued, when a visitor first does
/// something; until then a visitor reads as `Player.visitor`, so crawlers and link previews leave no rows behind.
struct GuestMiddleware: AsyncMiddleware {
    enum Saving { case onWrite, always, never }

    static let cookie = "circvs_guest"

    var saving = Saving.onWrite

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        if let token = req.cookies[Self.cookie]?.string, let identity = try await Self.identity(for: token, on: req.db) {
            req.storage[PlayerKey.self] = identity.player
            req.storage[GuestIdentityKey.self] = identity
        } else if saving == .never || saving == .onWrite && [.GET, .HEAD].contains(req.method) {
            req.storage[PlayerKey.self] = .visitor
        } else {
            try req.application.limits.guests.spend(req.clientAddress, "Too many new players from your network.")
            let player = Player(name: "P\(Int.random(in: 10_000...99_999))")
            try await player.save(on: req.db)
            try await Self.issueToken(for: player, on: req)
        }
        let response = try await next.respond(to: req)
        if let issued = req.storage[IssuedTokenKey.self] {
            response.cookies[Self.cookie] = Self.cookie(issued, maxAge: 60 * 60 * 24 * 365, on: req)
        } else if req.storage[GuestIdentityKey.self] == nil, req.cookies[Self.cookie] != nil {
            response.cookies[Self.cookie] = Self.cookie("", maxAge: 0, on: req)
        }
        return response
    }

    private static func cookie(_ token: String, maxAge: Int, on req: Request) -> HTTPCookies.Value {
        .init(string: token, expires: maxAge == 0 ? Date(timeIntervalSince1970: 0) : nil, maxAge: maxAge, path: "/",
              isSecure: req.application.environment == .production, isHTTPOnly: true, sameSite: .lax)
    }

    /// Points this browser at `player` from now on; the cookie is set on the way out.
    @discardableResult
    static func issueToken(for player: Player, on req: Request) async throws -> String {
        let token = [UInt8].random(count: 32).base64URLEncoded
        let identity = Identity(playerID: try player.requireID(), kind: .guest, secretHash: hash(token))
        try await identity.save(on: req.db)
        identity.$player.value = player
        req.storage[PlayerKey.self] = player
        req.storage[GuestIdentityKey.self] = identity
        req.storage[IssuedTokenKey.self] = token
        return token
    }

    /// Forgets this browser's token; the response clears the cookie.
    static func signOut(_ req: Request) async throws {
        try await req.storage[GuestIdentityKey.self]?.delete(on: req.db)
        req.storage[GuestIdentityKey.self] = nil
        req.storage[IssuedTokenKey.self] = nil
    }

    static func identity(for token: String, on db: Database) async throws -> Identity? {
        try await Identity.query(on: db)
            .filter(\.$kind == .guest).filter(\.$secretHash == hash(token))
            .with(\.$player).first()
    }

    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).hex
    }
}

private struct IssuedTokenKey: StorageKey {
    typealias Value = String
}

extension [UInt8] {
    static func random(count: Int) -> [UInt8] {
        var g = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &g) }
    }

    var base64URLEncoded: String {
        Data(self).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
