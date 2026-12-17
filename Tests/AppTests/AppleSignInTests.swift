@testable import App
import Crypto
import Fluent
import Foundation
import JWT
import Testing
import VaporTesting

/// Apple's side: a signing key with its JWKS, and a circvs configuration that trusts it.
struct FakeApple {
    static let servicesID = "dev.circvs.web", teamID = "TEAM123456", keyID = "KEY1234567"
    let appleKey = P256.Signing.PrivateKey()
    let clientKey = P256.Signing.PrivateKey()

    func keyCollection(_ key: P256.Signing.PrivateKey) async throws -> JWTKeyCollection {
        let raw = key.publicKey.rawRepresentation
        let jwks = """
            {"keys":[{"kty":"EC","crv":"P-256","alg":"ES256","use":"sig","kid":"apple-1",\
            "x":"\([UInt8](raw.prefix(32)).base64URLEncoded)","y":"\([UInt8](raw.suffix(32)).base64URLEncoded)"}]}
            """
        return try await JWTKeyCollection().add(jwksJSON: jwks)
    }

    func token(subject: String = "ann", nonce: String?, issuer: String = AppleSignIn.issuer, audience: String = servicesID,
               expires: Date = Date().addingTimeInterval(300), email: String? = "x1@privaterelay.appleid.com", verified: Bool? = nil,
               signedBy key: P256.Signing.PrivateKey? = nil) async throws -> String {
        let payload = AppleIdentityToken(issuer: .init(value: issuer), audience: .init(value: [audience]), expires: .init(value: expires),
                                         issuedAt: .init(value: Date()), subject: .init(value: subject), nonce: nonce, email: email,
                                         emailVerified: verified.map { .init(value: $0) })
        return try await JWTKeyCollection().add(ecdsa: ES256PrivateKey(backing: key ?? appleKey), kid: "apple-1").sign(payload, kid: "apple-1")
    }

    func signIn() throws -> AppleSignIn {
        var apple = try AppleSignIn(teamID: Self.teamID, servicesID: Self.servicesID, keyID: Self.keyID, privateKey: clientKey.pemRepresentation)
        apple.keys = { _ in try await keyCollection(appleKey) }
        return apple
    }
}

/// Codes handed out by `FakeApple`, each worth one ID token.
private actor Codes {
    var tokens: [String: String] = [:]
    var redirects: [String] = []
    func issue(_ token: String) -> String {
        let code = "code-\(tokens.count)"
        tokens[code] = token
        return code
    }
    func redeem(_ code: String, _ redirect: String) throws -> String {
        redirects.append(redirect)
        guard let token = tokens.removeValue(forKey: code) else { throw Abort(.badGateway) }
        return token
    }
}

@Suite struct AppleSignInTests {
    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func withApple(_ test: (Application, FakeApple, Codes) async throws -> Void) async throws {
        try await withApp { app in
            let fake = FakeApple(), codes = Codes()
            var apple = try fake.signIn()
            apple.exchange = { _, _, code, redirect in try await codes.redeem(code, redirect) }
            app.appleSignIn = apple
            try await test(app, fake, codes)
        }
    }

    private struct Started {
        var state: String
        var nonce: String
        var url: URLComponents
    }

    private func query(_ url: URLComponents, _ name: String) -> String? { url.queryItems?.first { $0.name == name }?.value }

    private func get(_ client: Client, _ path: String) async throws -> String {
        var location = ""
        try await client.app.testing().test(.GET, path, beforeRequest: { req in
            if let cookie = client.cookie { req.headers.replaceOrAdd(name: .cookie, value: cookie) }
            req.headers.replaceOrAdd(name: .host, value: "circvs.test")
            req.headers.replaceOrAdd(name: "X-Forwarded-Proto", value: "https")
        }, afterResponse: { res async throws in
            if let set = res.headers.setCookie?[GuestMiddleware.cookie] { client.cookie = "\(GuestMiddleware.cookie)=\(set.string)" }
            #expect(res.status == .seeOther, "\(path): \(res.body.string)")
            location = res.headers.first(name: .location) ?? ""
        })
        return location
    }

    private func start(_ client: Client, from: String = "/seasons") async throws -> Started {
        let url = try #require(URLComponents(string: try await get(client, "api/apple/start?from=\(from)")))
        return Started(state: try #require(query(url, "state")), nonce: try #require(query(url, "nonce")), url: url)
    }

    /// Apple's cross-site form post: no cookies go with it, and none may come back.
    private func post(_ app: Application, _ form: [String: String]) async throws -> String {
        var location = ""
        try await app.testing().test(.POST, "api/apple/callback", beforeRequest: { req in
            try req.content.encode(form, as: .urlEncodedForm)
        }, afterResponse: { res async throws in
            #expect(res.status == .seeOther)
            #expect(res.headers.setCookie == nil)
            location = res.headers.first(name: .location) ?? ""
        })
        return String(location.drop { $0 == "/" })
    }

    private func signIn(_ client: Client, _ subject: String, _ fake: FakeApple, _ codes: Codes, user: String? = nil) async throws -> String {
        let begun = try await start(client)
        var form = ["state": begun.state, "code": await codes.issue(try await fake.token(subject: subject, nonce: begun.nonce))]
        form["user"] = user
        return try await get(client, try await post(client.app, form))
    }

    private func me(_ client: Client) async throws -> MeResponse {
        try #require(try await client.call(.GET, "api/me", as: MeResponse.self))
    }

    // MARK: Configuration and client secret

    @Test func allFourSettingsAreNeeded() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        let full = ["APPLE_TEAM_ID": "T", "APPLE_SERVICES_ID": "S", "APPLE_KEY_ID": "K", "APPLE_PRIVATE_KEY": pem]
        #expect(try AppleSignIn(environment: { full[$0] })?.servicesID == "S")
        for missing in full.keys {
            #expect(try AppleSignIn(environment: { $0 == missing ? nil : full[$0] }) == nil)
            #expect(try AppleSignIn(environment: { $0 == missing ? " " : full[$0] }) == nil)
        }
        #expect(try AppleSignIn(environment: { $0 == "APPLE_PRIVATE_KEY" ? pem.replacingOccurrences(of: "\n", with: "\\n") : full[$0] }) != nil)
        #expect(throws: (any Error).self) { try AppleSignIn(environment: { $0 == "APPLE_PRIVATE_KEY" ? "junk" : full[$0] }) }
    }

    @Test func theClientSecretIsWhatAppleAsksFor() async throws {
        let fake = FakeApple(), now = Date()
        let secret = try await fake.signIn().clientSecret(now: now)
        let parts = secret.split(separator: ".").map(String.init)
        func json(_ part: String) throws -> [String: Any] {
            var b64 = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while b64.count % 4 != 0 { b64 += "=" }
            let data = try #require(Data(base64Encoded: b64))
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let header = try json(parts[0]), body = try json(parts[1])
        #expect(header["alg"] as? String == "ES256" && header["kid"] as? String == FakeApple.keyID)
        #expect(body["iss"] as? String == FakeApple.teamID && body["sub"] as? String == FakeApple.servicesID)
        #expect(body["aud"] as? String == "https://appleid.apple.com")
        let issued = try #require(body["iat"] as? Double), expires = try #require(body["exp"] as? Double)
        #expect(abs(issued - now.timeIntervalSince1970) < 1 && abs(expires - issued - 300) < 1)

        let keys = try await JWTKeyCollection().add(ecdsa: ES256PublicKey(backing: fake.clientKey.publicKey))
        _ = try await keys.verify(secret, as: AppleSignIn.ClientSecret.self)
        let others = try await JWTKeyCollection().add(ecdsa: ES256PublicKey(backing: fake.appleKey.publicKey))
        await #expect(throws: (any Error).self) { try await others.verify(secret, as: AppleSignIn.ClientSecret.self) }
    }

    // MARK: ID token

    @Test func onlyAFreshTokenFromAppleForThisSiteAndRequestPasses() async throws {
        try await withApp { app in
            let fake = FakeApple(), apple = try fake.signIn()
            let req = Request(application: app, on: app.eventLoopGroup.any())
            #expect(try await apple.verify(fake.token(nonce: "n"), nonce: "n", on: req)
                == AppleProfile(subject: "ann", email: "x1@privaterelay.appleid.com"))
            for (verified, domain) in [(true, "openshark.com"), (false, nil), (nil, nil)] as [(Bool?, String?)] {
                let token = try await fake.token(nonce: "n", email: "ann@openshark.com", verified: verified)
                #expect(try await apple.verify(token, nonce: "n", on: req).verifiedDomain == domain)
            }
            let bad = [
                "nonce": try await fake.token(nonce: "other"),
                "no nonce": try await fake.token(nonce: nil),
                "issuer": try await fake.token(nonce: "n", issuer: "https://example.com"),
                "audience": try await fake.token(nonce: "n", audience: "someone.else"),
                "expired": try await fake.token(nonce: "n", expires: Date().addingTimeInterval(-60)),
                "signature": try await fake.token(nonce: "n", signedBy: P256.Signing.PrivateKey()),
                "junk": "not.a.token",
            ]
            for (what, token) in bad {
                await #expect(throws: (any Error).self, "\(what)") { try await apple.verify(token, nonce: "n", on: req) }
            }
        }
    }

    // MARK: The round trip

    @Test func theButtonIsOfferedOnlyWhenConfigured() async throws {
        try await withApp { app in
            let ann = Client(app)
            app.appleSignIn = nil
            #expect(try await me(ann).appleSignIn == false)
            try await ann.call(.GET, "api/apple/start", as: String.self, status: .notFound)
            app.appleSignIn = try FakeApple().signIn()
            #expect(try await me(ann).appleSignIn)
        }
    }

    @Test func startSendsTheBrowserToApple() async throws {
        try await withApple { app, _, _ in
            let begun = try await start(Client(app))
            #expect(begun.url.string?.hasPrefix("https://appleid.apple.com/auth/authorize?") == true)
            #expect(begun.url.percentEncodedQuery?.contains("scope=name%20email") == true)
            #expect(query(begun.url, "response_type") == "code" && query(begun.url, "response_mode") == "form_post")
            #expect(query(begun.url, "client_id") == FakeApple.servicesID)
            #expect(query(begun.url, "redirect_uri") == "https://circvs.test/api/apple/callback")
            #expect(begun.state != begun.nonce && begun.state.count >= 43)
        }
    }

    @Test func aGuestKeepsTheirPlayerAndSignsInElsewhere() async throws {
        try await withApple { app, fake, codes in
            let laptop = Client(app), phone = Client(app)
            let ann = try await laptop.saved(), guest = try await phone.saved()
            let user = #"{"name":{"firstName":"Ann","lastName":"Lee"},"email":"x1@privaterelay.appleid.com"}"#
            #expect(try await signIn(laptop, "ann", fake, codes, user: user) == "/seasons")
            let claimed = try await me(laptop)
            #expect(claimed.id == ann.id && claimed.name == ann.name && claimed.apple && !claimed.google)

            #expect(try await signIn(phone, "ann", fake, codes) == "/seasons")
            #expect(try await me(phone).id == ann.id)
            #expect(try await Player.find(UUID(uuidString: guest.id), on: app.db) == nil)
            #expect(await codes.redirects == Array(repeating: "https://circvs.test/api/apple/callback", count: 2))

            let identities = try await Identity.query(on: app.db).filter(\.$kind == .apple).all()
            #expect(identities.count == 1)
            #expect(identities.first?.name == "Ann Lee" && identities.first?.email == "x1@privaterelay.appleid.com")

            try await phone.call(.POST, "api/signout", Empty(), as: String.self, status: .noContent)
            #expect(try await me(phone).id != ann.id)
            #expect(try await me(laptop).id == ann.id)
        }
    }

    @Test func conflictsFollowGoogle() async throws {
        try await withApple { app, fake, codes in
            let laptop = Client(app), phone = Client(app), tablet = Client(app)
            #expect(try await signIn(laptop, "ann", fake, codes) == "/seasons")
            let ann = try await me(laptop)
            #expect(try await signIn(laptop, "other", fake, codes) == "/seasons?signin=other-account")
            #expect(try await me(laptop).id == ann.id)

            // A claimed player that signs in to someone else's Apple login switches to it and stays as it was.
            let bo = try await me(try await tablet.signedUp())
            #expect(try await signIn(tablet, "ann", fake, codes) == "/seasons")
            #expect(try await me(tablet).id == ann.id)
            #expect(try await Player.find(UUID(uuidString: bo.id), on: app.db) != nil)

            let room = try #require(try await phone.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            #expect(try await signIn(phone, "ann", fake, codes) == "/seasons?signin=in-race")
            #expect(try await me(phone).id != ann.id)
            try await phone.call(.POST, "api/rooms/\(room.code)/cancel", Empty(), as: String.self, status: .noContent)
            #expect(try await signIn(phone, "ann", fake, codes) == "/seasons")
            #expect(try await me(phone).id == ann.id)
        }
    }

    @Test func aReplyWorksOnceAndOnlyWhereItStarted() async throws {
        try await withApple { app, fake, codes in
            let mallory = Client(app), victim = Client(app)
            let before = try await me(victim)
            let begun = try await start(mallory)
            let code = await codes.issue(try await fake.token(subject: "mallory", nonce: begun.nonce))
            #expect(try await get(mallory, "api/apple/finish?state=\(begun.state)") == "/?signin=expired")
            let finish = try await post(app, ["state": begun.state, "code": code])
            #expect(try await get(victim, finish) == "/?signin=expired")
            #expect(try await me(victim).id == before.id)
            #expect(try await me(victim).apple == false)

            _ = try await post(app, ["state": begun.state, "code": "swapped"])
            #expect(try await get(mallory, finish) == "/seasons")
            #expect(try await get(mallory, finish) == "/?signin=expired")

            #expect(try await get(victim, try await post(app, ["state": "made-up", "code": "x"])) == "/?signin=expired")
            #expect(try await post(app, ["code": "x"]) == "?signin=expired")
        }
    }

    @Test func aWrongNonceCancelOrErrorSignsNobodyIn() async throws {
        try await withApple { app, fake, codes in
            let ann = Client(app)
            var begun = try await start(ann)
            let code = await codes.issue(try await fake.token(nonce: "from another request"))
            #expect(try await get(ann, try await post(app, ["state": begun.state, "code": code])) == "/seasons?signin=failed")
            begun = try await start(ann)
            #expect(try await get(ann, try await post(app, ["state": begun.state, "code": "unknown"])) == "/seasons?signin=failed")
            begun = try await start(ann)
            #expect(try await get(ann, try await post(app, ["state": begun.state, "error": "user_cancelled_authorize"])) == "/seasons")
            begun = try await start(ann)
            #expect(try await get(ann, try await post(app, ["state": begun.state, "error": "invalid_request"])) == "/seasons?signin=failed")
            #expect(try await me(ann).apple == false)
            #expect(try await Identity.query(on: app.db).filter(\.$kind == .apple).count() == 0)
        }
    }

    @Test func attemptsExpire() async {
        let attempts = AppleAttempts(), player = UUID(), now = Date()
        let (state, _) = await attempts.start(for: player, redirectURI: "", returnTo: "/", now: now)
        await attempts.park(.cancelled, for: state)
        #expect(await attempts.take(state, for: player, now: now.addingTimeInterval(901)) == nil)
    }

    @Test(arguments: [
        ("/r/ABCDEF?tote", "/r/ABCDEF?tote"), ("/s/1", "/s/1"), (nil, "/"), ("", "/"), ("https://evil.example", "/"),
        ("//evil.example", "/"), ("/\\evil.example", "/"), ("evil", "/"), ("/api/signout", "/"),
    ] as [(String?, String)])
    func signingInReturnsToThisSite(asked: String?, path: String) {
        #expect(localPath(asked) == path)
    }
}
