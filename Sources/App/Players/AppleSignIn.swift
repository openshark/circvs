import Fluent
import Foundation
import JWT
import Vapor

struct AppleProfile: Sendable, Equatable {
    var subject: String
    /// May be a private relay address.
    var email: String?
    var verifiedDomain: String?
}

struct AppleSignIn: Sendable {
    static let issuer = "https://appleid.apple.com"

    struct ClientSecret: JWTPayload {
        var iss: IssuerClaim
        var iat: IssuedAtClaim
        var exp: ExpirationClaim
        var aud: String
        var sub: SubjectClaim

        func verify(using _: some JWTAlgorithm) throws { try exp.verifyNotExpired() }
    }

    struct TokenRequest: Content {
        static let defaultContentType = HTTPMediaType.urlEncodedForm

        var client_id: String
        var client_secret: String
        var code: String
        var grant_type = "authorization_code"
        var redirect_uri: String
    }

    private struct TokenResponse: Decodable { var id_token: String }
    private struct TokenError: Decodable { var error: String }

    var teamID: String
    /// Apple's client ID for web sign-in.
    var servicesID: String
    var keyID: String
    private var key: ES256PrivateKey
    /// Trades a code and its redirect URI for an ID token. Tests swap in their own, and their own `keys`.
    var exchange: @Sendable (Request, AppleSignIn, String, String) async throws -> String = { try await $1.askApple($0, code: $2, redirectURI: $3) }
    var keys: @Sendable (Request) async throws -> JWTKeyCollection = { try await $0.application.jwt.apple.keys(on: $0) }

    init(teamID: String, servicesID: String, keyID: String, privateKey: String) throws {
        self.teamID = teamID
        self.servicesID = servicesID
        self.keyID = keyID
        // Some secret stores and .env files flatten the .p8 to one line.
        key = try ES256PrivateKey(pem: privateKey.replacingOccurrences(of: "\\n", with: "\n"))
    }

    /// nil unless all four settings are there.
    init?(environment get: (String) -> String?) throws {
        let values = ["APPLE_TEAM_ID", "APPLE_SERVICES_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY"]
            .compactMap(get).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard values.count == 4 else { return nil }
        try self.init(teamID: values[0], servicesID: values[1], keyID: values[2], privateKey: values[3])
    }

    func authorizeURL(state: String, nonce: String, redirectURI: String) -> String {
        var url = URLComponents(string: "\(Self.issuer)/auth/authorize")!
        url.queryItems = [
            .init(name: "response_type", value: "code"), .init(name: "response_mode", value: "form_post"),
            .init(name: "scope", value: "name email"), .init(name: "client_id", value: servicesID),
            .init(name: "redirect_uri", value: redirectURI), .init(name: "state", value: state), .init(name: "nonce", value: nonce),
        ]
        return url.string!
    }

    func clientSecret(now: Date = Date()) async throws -> String {
        let kid = JWKIdentifier(string: keyID)
        return try await JWTKeyCollection().add(ecdsa: key, kid: kid).sign(
            ClientSecret(iss: .init(value: teamID), iat: .init(value: now), exp: .init(value: now.addingTimeInterval(300)),
                         aud: Self.issuer, sub: .init(value: servicesID)),
            kid: kid)
    }

    func verify(_ token: String, nonce: String, on req: Request) async throws -> AppleProfile {
        let token = try await keys(req).verify(token, as: AppleIdentityToken.self, expectedAudiences: [servicesID])
        guard token.nonce == nonce else {
            throw JWTError.generic(identifier: "nonce", reason: "Token was issued for another request")
        }
        return AppleProfile(subject: token.subject.value, email: token.email,
                            verifiedDomain: Admins.domain(of: token.email, verified: token.emailVerified?.value == true))
    }

    private func askApple(_ req: Request, code: String, redirectURI: String) async throws -> String {
        let body = TokenRequest(client_id: servicesID, client_secret: try await clientSecret(), code: code, redirect_uri: redirectURI)
        let res = try await req.client.post("\(Self.issuer)/auth/token") {
            $0.timeout = .seconds(10)
            try $0.content.encode(body)
        }
        guard res.status == .ok else {
            let error = (try? res.content.decode(TokenError.self))?.error ?? "no error code"
            throw Abort(.badGateway, reason: "Apple refused the sign-in code: \(res.status.code) \(error)")
        }
        return try res.content.decode(TokenResponse.self).id_token
    }
}

private struct AppleSignInKey: StorageKey {
    typealias Value = AppleSignIn
}

extension Application {
    var appleSignIn: AppleSignIn? {
        get { storage[AppleSignInKey.self] }
        set { storage[AppleSignInKey.self] = newValue }
    }
}

/// Sign-ins under way, in memory for a few minutes. Apple's reply is a cross-site POST, which arrives without the
/// SameSite=Lax guest cookie, so it only parks its result here for the same-site step that follows.
actor AppleAttempts {
    enum Reply { case code(String, name: String?), cancelled, failed }

    struct Attempt {
        var player: UUID
        var nonce: String
        var redirectURI: String
        var returnTo: String
        var expires: Date
        var reply: Reply?
    }

    private var pending: [String: Attempt] = [:]

    func start(for player: UUID, redirectURI: String, returnTo: String, now: Date = Date()) -> (state: String, nonce: String) {
        pending = pending.filter { $0.value.expires > now }
        let state = [UInt8].random(count: 32).base64URLEncoded, nonce = [UInt8].random(count: 32).base64URLEncoded
        pending[state] = Attempt(player: player, nonce: nonce, redirectURI: redirectURI, returnTo: returnTo, expires: now.addingTimeInterval(900))
        return (state, nonce)
    }

    /// The first reply counts.
    func park(_ reply: Reply, for state: String) {
        if pending[state]?.reply == nil { pending[state]?.reply = reply }
    }

    /// Works once, and only in the browser that started it: otherwise a stranger's link could sign you in as them.
    func take(_ state: String, for player: UUID, now: Date = Date()) -> (attempt: Attempt, reply: Reply)? {
        guard let attempt = pending[state], attempt.player == player, let reply = attempt.reply else { return nil }
        pending[state] = nil
        return attempt.expires > now ? (attempt, reply) : nil
    }
}

struct AppleCallback: Content {
    /// Sent only the first time someone approves this site.
    struct User: Decodable {
        struct Name: Decodable { var firstName: String?, lastName: String? }
        var name: Name?
    }

    var state: String?
    var code: String?
    var error: String?
    /// JSON inside the form field.
    var user: String?

    var name: String? {
        guard let user, let name = (try? JSONDecoder().decode(User.self, from: Data(user.utf8)))?.name else { return nil }
        let full = [name.firstName, name.lastName].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? nil : String(full.prefix(100))
    }

    var reply: AppleAttempts.Reply {
        if let code, error == nil { return .code(code, name: name) }
        return error == "user_cancelled_authorize" ? .cancelled : .failed
    }
}

/// Where to go after signing in: a path on this site, whatever the link asked for.
func localPath(_ asked: String?) -> String {
    guard let asked, asked.hasPrefix("/"), !asked.hasPrefix("//"), !asked.hasPrefix("/api"), !asked.contains("\\"),
          let url = URLComponents(string: asked), url.host == nil, let path = url.string, !path.hasPrefix("//") else { return "/" }
    return path
}

func appleRoutes(_ app: Application, directory: RaceDirectory?) {
    let attempts = AppleAttempts()
    let api = app.grouped("api", "apple"), known = api.grouped(GuestMiddleware())
    // The attempt is tied to this browser's player, so one has to exist before leaving for Apple.
    let starting = api.grouped(RouteLimitMiddleware.signIns, GuestMiddleware(saving: .always))

    func go(_ location: String, problem: String? = nil) -> Response {
        var to = location
        if let problem, var url = URLComponents(string: location) {
            url.queryItems = (url.queryItems ?? []) + [.init(name: "signin", value: problem)]
            to = url.string ?? "/?signin=\(problem)"
        }
        return Response(status: .seeOther, headers: ["Location": to, "Cache-Control": "no-store"])
    }

    starting.get("start") { req -> Response in
        guard let apple = req.application.appleSignIn else { throw Abort(.notFound, reason: "Apple sign-in isn't set up here.") }
        let redirectURI = "\(req.siteOrigin)/api/apple/callback"
        let (state, nonce) = await attempts.start(for: try req.player.requireID(), redirectURI: redirectURI, returnTo: localPath(req.query["from"]))
        return go(apple.authorizeURL(state: state, nonce: nonce, redirectURI: redirectURI))
    }

    // Outside GuestMiddleware: without the cookie it would make a new guest and overwrite the player's cookie.
    api.post("callback") { req -> Response in
        guard let body = try? req.content.decode(AppleCallback.self), let state = body.state else { return go("/", problem: "expired") }
        if let error = body.error { req.logger.notice("Apple sign-in came back with \(String(error.prefix(60)).debugDescription)") }
        await attempts.park(body.reply, for: state)
        var finish = URLComponents()
        finish.path = "/api/apple/finish"
        finish.queryItems = [.init(name: "state", value: state)]
        return go(finish.string ?? "/")
    }

    known.get("finish") { req -> Response in
        guard let apple = req.application.appleSignIn, let state = req.query[String.self, at: "state"],
              let (attempt, reply) = await attempts.take(state, for: try req.player.requireID()) else { return go("/", problem: "expired") }
        switch reply {
        case .cancelled: return go(attempt.returnTo)
        case .failed: return go(attempt.returnTo, problem: "failed")
        case .code(let code, let name):
            do {
                let token = try await apple.exchange(req, apple, code, attempt.redirectURI)
                let profile = try await apple.verify(token, nonce: attempt.nonce, on: req)
                _ = try await signIn(with: .init(kind: .apple, subject: profile.subject, email: profile.email, verifiedDomain: profile.verifiedDomain, name: name), on: req, directory: directory)
                return go(attempt.returnTo)
            } catch let conflict as SignInConflict {
                return go(attempt.returnTo, problem: conflict.code)
            } catch {
                req.logger.report(error: error)
                return go(attempt.returnTo, problem: "failed")
            }
        }
    }
}
