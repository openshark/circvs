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

private struct PlayerKey: StorageKey {
    typealias Value = Player
}

/// Every API visitor is a player: a guest cookie is issued on first contact (plan: guest-first).
struct GuestMiddleware: AsyncMiddleware {
    static let cookie = "circvs_guest"

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        var issued: String?
        if let token = req.cookies[Self.cookie]?.string, let player = try await Self.player(for: token, on: req.db) {
            req.storage[PlayerKey.self] = player
        } else {
            let token = [UInt8].random(count: 32).base64URLEncoded
            let count = try await Player.query(on: req.db).count()
            let player = Player(name: "Player \(count + 1)")
            try await player.save(on: req.db)
            try await Identity(playerID: player.requireID(), kind: .guest, secretHash: Self.hash(token)).save(on: req.db)
            req.storage[PlayerKey.self] = player
            issued = token
        }
        let response = try await next.respond(to: req)
        if let issued {
            response.cookies[Self.cookie] = HTTPCookies.Value(
                string: issued, maxAge: 60 * 60 * 24 * 365, path: "/",
                isSecure: req.application.environment == .production, isHTTPOnly: true, sameSite: .lax)
        }
        return response
    }

    static func player(for token: String, on db: Database) async throws -> Player? {
        try await Identity.query(on: db)
            .filter(\.$kind == .guest).filter(\.$secretHash == hash(token))
            .with(\.$player).first()?.player
    }

    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).hex
    }
}

private extension [UInt8] {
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
