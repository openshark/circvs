@testable import App
import Crypto
import Fluent
import Foundation
import JWT
import RaceEngine
import Testing
import VaporTesting
import WebAuthn

/// A platform authenticator holding one ES256 passkey, with "none" attestation.
struct FakeAuthenticator {
    let key = P256.Signing.PrivateKey()
    let credentialID: [UInt8]

    init(credentialID: [UInt8]? = nil) {
        self.credentialID = credentialID ?? (0..<16).map { _ in UInt8.random(in: 0...255) }
    }
    let origin = "http://localhost:8080"

    private func authData(rpID: String, flags: UInt8, extra: [UInt8] = []) -> [UInt8] {
        Array(SHA256.hash(data: Data(rpID.utf8))) + [flags, 0, 0, 0, 0] + extra
    }

    private func clientData(_ type: String, _ challenge: [UInt8]) -> [UInt8] {
        Array(#"{"type":"\#(type)","challenge":"\#(challenge.base64URLEncodedString().asString())","origin":"\#(origin)"}"#.utf8)
    }

    func create(_ options: PublicKeyCredentialCreationOptions) -> RegistrationCredential {
        let xy = Array(key.publicKey.rawRepresentation)
        let cose: [UInt8] = [0xA5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20] + xy[..<32] + [0x22, 0x58, 0x20] + xy[32...]
        let attested = [UInt8](repeating: 0, count: 16) + [0, UInt8(credentialID.count)] + credentialID + cose
        let data = authData(rpID: options.relyingParty.id, flags: 0x45, extra: attested)
        let object: [UInt8] = [0xA3] + text("fmt") + text("none") + text("attStmt") + [0xA0] + text("authData") + bytes(data)
        let id = credentialID.base64URLEncodedString()
        return RegistrationCredential(id: id, type: .publicKey, rawID: credentialID, attestationResponse: AuthenticatorAttestationResponse(
            clientDataJSON: clientData("webauthn.create", options.challenge), attestationObject: object))
    }

    func get(_ options: PublicKeyCredentialRequestOptions, user: [UInt8]?) throws -> AuthenticationCredential {
        let data = authData(rpID: options.relyingPartyID, flags: 0x05)
        let client = clientData("webauthn.get", options.challenge)
        let signature = try key.signature(for: data + Array(SHA256.hash(data: client))).derRepresentation
        return AuthenticationCredential(
            id: credentialID.base64URLEncodedString(), rawID: credentialID,
            response: AuthenticatorAssertionResponse(clientDataJSON: client, authenticatorData: data, signature: Array(signature),
                                                     userHandle: user, attestationObject: nil),
            authenticatorAttachment: .platform, type: .publicKey)
    }

    private func text(_ s: String) -> [UInt8] { [0x60 + UInt8(s.utf8.count)] + Array(s.utf8) }
    private func bytes(_ b: [UInt8]) -> [UInt8] { (b.count < 256 ? [0x58, UInt8(b.count)] : [0x59, UInt8(b.count >> 8), UInt8(b.count & 0xFF)]) + b }
}

@Suite struct AccountTests {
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

    private func addPasskey(_ client: Client, _ authenticator: FakeAuthenticator) async throws -> MeResponse {
        let options = try #require(try await client.call(.POST, "api/passkeys/register", Empty(), as: PublicKeyCredentialCreationOptions.self))
        #expect(options.authenticatorSelection?.residentKey == .required)
        return try #require(try await client.call(.POST, "api/passkeys/register/finish", authenticator.create(options), as: MeResponse.self))
    }

    private func signIn(_ client: Client, _ authenticator: FakeAuthenticator, status: HTTPStatus = .ok) async throws -> MeResponse? {
        let options = try #require(try await client.call(.POST, "api/passkeys/signin", Empty(), as: PublicKeyCredentialRequestOptions.self))
        return try await client.call(.POST, "api/passkeys/signin/finish", authenticator.get(options, user: nil), as: MeResponse.self, status: status)
    }

    // MARK: Recovery links

    private func link(_ admin: Client, _ player: String, removePasskeys: Bool = false) async throws -> String {
        try #require(try await admin.call(.POST, "api/admin/users/\(player)/recovery", NewRecoveryLink(removePasskeys: removePasskeys), as: MadeRecoveryLink.self)).token
    }

    private func recover(_ client: Client, _ token: String, status: HTTPStatus = .ok) async throws -> MeResponse? {
        try await client.call(.POST, "api/recover", RecoveryRequest(token: token), as: MeResponse.self, status: status)
    }

    @Test func aRecoveryLinkSignsInOnce() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), ann = try await addPasskey(Client(app), FakeAuthenticator()), laptop = Client(app)
            let token = try await link(staff, ann.id)
            #expect(try await RecoveryLink.query(on: app.db).first()?.tokenHash == GuestMiddleware.hash(token))
            // Looking spends nothing and makes no player.
            let players = try await Player.query(on: app.db).count()
            for _ in 0..<2 {
                #expect(try await laptop.call(.POST, "api/recover/check", RecoveryRequest(token: token), as: RecoveryView.self)?.name == ann.name)
            }
            _ = try await recover(laptop, "wrong", status: .gone)
            #expect(try await recover(laptop, token)?.id == ann.id)
            #expect(try await laptop.call(.GET, "api/me", as: MeResponse.self)?.id == ann.id)
            #expect(try await Player.query(on: app.db).count() == players)
            _ = try await recover(Client(app), token, status: .gone)
            try await Client(app).call(.POST, "api/recover/check", RecoveryRequest(token: token), as: String.self, status: .gone)
            #expect(try await AdminAction.query(on: app.db).sort(\.$at, .descending).first()?.kind == .usedRecoveryLink)
        }
    }

    @Test func aRecoveryLinkExpiresAndANewOneOrACancelEndsIt() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), ann = try await addPasskey(Client(app), FakeAuthenticator()), path = "api/admin/users/\(ann.id)/recovery"
            let first = try await link(staff, ann.id), second = try await link(staff, ann.id)
            _ = try await recover(Client(app), first, status: .gone)
            let open = try #require(try await staff.call(.GET, "api/admin/users/\(ann.id)", as: AdminUserDetails.self)?.recovery)
            #expect(abs(open.expires.timeIntervalSinceNow - 24 * 60 * 60) < 60)

            try await RecoveryLink.query(on: app.db).set(\.$expiresAt, to: Date().addingTimeInterval(-1)).update()
            _ = try await recover(Client(app), second, status: .gone)
            #expect(try await staff.call(.GET, "api/admin/users/\(ann.id)", as: AdminUserDetails.self)?.recovery == nil)

            let third = try await link(staff, ann.id)
            #expect(try #require(try await staff.call(.DELETE, path, as: AdminUserDetails.self)).recovery == nil)
            _ = try await recover(Client(app), third, status: .gone)
            try await staff.call(.DELETE, path, as: String.self, status: .notFound)
        }
    }

    @Test func recoveryRemovesOldPasskeysOnlyOnceThereIsAnotherLogin() async throws {
        try await withApp { app in
            app.googleSignIn = GoogleSignIn(clientID: "test") { _, token in GoogleProfile(subject: token) }
            let staff = try await Client(app).admin(), old = FakeAuthenticator(), ann = try await addPasskey(Client(app), old)
            func passkeys(_ client: Client) async throws -> Int? { try await client.call(.GET, "api/me", as: MeResponse.self)?.passkeys }

            let kept = Client(app)
            _ = try await recover(kept, try await link(staff, ann.id))
            #expect(try await addPasskey(kept, FakeAuthenticator()).passkeys == 2, "not asked to remove any")

            let laptop = Client(app)
            #expect(try await recover(laptop, try await link(staff, ann.id, removePasskeys: true))?.passkeys == 2, "they are the only logins")
            let new = FakeAuthenticator()
            #expect(try await addPasskey(laptop, new).passkeys == 1)
            _ = try await signIn(Client(app), old, status: .notFound)
            #expect(try await signIn(Client(app), new)?.id == ann.id)
            #expect(try await addPasskey(laptop, FakeAuthenticator()).passkeys == 2, "only once")

            // With Google there, at once.
            #expect(try await laptop.call(.POST, "api/google", GoogleSignInRequest(credential: "ann"), as: MeResponse.self)?.passkeys == 2)
            #expect(try await recover(Client(app), try await link(staff, ann.id, removePasskeys: true))?.passkeys == 0)
            #expect(try await passkeys(laptop) == 0)
        }
    }

    @Test func recoveryLinksAreNotForGuestsYourselfOrTheDeleted() async throws {
        try await withApp { app in
            let staff = try await Client(app).admin(), ann = Client(app), me = try await addPasskey(ann, FakeAuthenticator()), guest = try await Client(app).saved()
            let own = try #require(try await staff.call(.GET, "api/me", as: MeResponse.self)).id
            for id in [guest.id, own] {
                try await staff.call(.POST, "api/admin/users/\(id)/recovery", NewRecoveryLink(removePasskeys: false), as: String.self, status: .conflict)
            }
            let token = try await link(staff, me.id)
            // A guest in a race keeps the link for later.
            let phone = Client(app)
            let room = try #require(try await phone.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            _ = try await recover(phone, token, status: .conflict)
            try await phone.call(.POST, "api/rooms/\(room.code)/cancel", Empty(), as: String.self, status: .noContent)
            #expect(try await recover(phone, token)?.id == me.id)

            let last = try await link(staff, me.id)
            try await ann.call(.DELETE, "api/me", as: String.self, status: .noContent)
            _ = try await recover(Client(app), last, status: .gone)
        }
    }

    private func finish(_ app: Application, race code: String, host: UUID, themes: [String: String] = [:],
                        _ placings: [(String, Faction, Int?)]) async throws {
        var dice = SeededDice(seed: 1)
        let results = placings.map { entrant, faction, place in
            let chariot = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1).roll(for: faction, dice: &dice)
            return Placing(entrant: entrant, player: UUID(uuidString: entrant)?.uuidString, name: entrant, faction: faction, place: place,
                           fate: place == nil ? .flipped : .finished, halfLaps: place == nil ? 2 : 6,
                           state: .init(chariot: chariot, attacksMade: 0, attacksReceived: 0), theme: themes[entrant])
        }
        let entrants = Array(Set(placings.map(\.0))).sorted()
        let summary = RaceSummary(code: code, host: "", track: "Oval", seats: 2, players: entrants, entrants: entrants, status: .finished,
                                  turn: 9, created: Date(), winner: nil, winnerEntrant: results.first { $0.place == 1 }?.entrant,
                                  rules: RaceRules(), results: results)
        try await RaceDirectory(db: app.db).record(summary, host: host.uuidString)
    }

    @Test func aPasskeyBringsThePlayerToAnotherDevice() async throws {
        try await withApp { app in
            let laptop = Client(app), phone = Client(app), passkey = FakeAuthenticator()
            let ann = try #require(try await laptop.call(.PATCH, "api/me", RenameRequest(name: "Ann"), as: MeResponse.self))
            #expect(ann.passkeys == 0)
            #expect(try await addPasskey(laptop, passkey).passkeys == 1)

            let guest = try await phone.saved()
            let me = try #require(try await signIn(phone, passkey))
            #expect(me.id == ann.id && me.name == "Ann" && me.passkeys == 1)
            #expect(try await phone.call(.GET, "api/me", as: MeResponse.self)?.id == ann.id)
            #expect(try await Player.find(UUID(uuidString: guest.id), on: app.db) == nil)
            #expect(try await laptop.call(.GET, "api/me", as: MeResponse.self)?.id == ann.id)

            try await phone.call(.POST, "api/signout", Empty(), as: String.self, status: .noContent)
            #expect(try await phone.call(.GET, "api/me", as: MeResponse.self)?.id != ann.id)
            #expect(try await laptop.call(.GET, "api/me", as: MeResponse.self)?.id == ann.id)
        }
    }

    @Test func aGuestCannotSignOutOrReplayAChallenge() async throws {
        try await withApp { app in
            let laptop = Client(app), phone = Client(app), passkey = FakeAuthenticator()
            try await laptop.call(.POST, "api/signout", Empty(), as: String.self, status: .conflict)
            _ = try await addPasskey(laptop, passkey)
            let options = try #require(try await phone.call(.POST, "api/passkeys/signin", Empty(), as: PublicKeyCredentialRequestOptions.self))
            let assertion = try passkey.get(options, user: nil)
            try await phone.call(.POST, "api/passkeys/signin/finish", assertion, as: MeResponse.self)
            try await phone.call(.POST, "api/passkeys/signin/finish", assertion, as: MeResponse.self, status: .badRequest)
            try await Client(app).call(.POST, "api/passkeys/signin/finish", assertion, as: MeResponse.self, status: .badRequest)
        }
    }

    @Test func anUnknownOrForgedPasskeyIsRefused() async throws {
        try await withApp { app in
            let laptop = Client(app), phone = Client(app), passkey = FakeAuthenticator()
            _ = try await signIn(phone, passkey, status: .notFound)
            _ = try await addPasskey(laptop, passkey)
            let options = try #require(try await phone.call(.POST, "api/passkeys/signin", Empty(), as: PublicKeyCredentialRequestOptions.self))
            let forged = FakeAuthenticator(credentialID: passkey.credentialID)
            try await phone.call(.POST, "api/passkeys/signin/finish", forged.get(options, user: nil), as: MeResponse.self, status: .unauthorized)
        }
    }

    @Test func signingInBringsTheGuestsFinishedRacesAlong() async throws {
        try await withApp { app in
            let laptop = Client(app), phone = Client(app), passkey = FakeAuthenticator()
            let ann = try #require(UUID(uuidString: try await addPasskey(laptop, passkey).id))
            let guestMe = try await phone.saved()
            let guest = try #require(UUID(uuidString: guestMe.id))
            try await finish(app, race: "AAAAAA", host: ann, themes: [ann.uuidString: "sharks", guest.uuidString: "the-coven"],
                             [(ann.uuidString, .red, 1), (ann.uuidString, .blue, 4), (guest.uuidString, .green, 2)])
            try await finish(app, race: "BBBBBB", host: guest, themes: [guest.uuidString: "the-coven"],
                             [("bot:steady", .yellow, 1), (guest.uuidString, .red, 3), (ann.uuidString, .white, nil)])

            let coven = try #require(Themes["the-coven"]).tag
            #expect(try await phone.call(.GET, "api/me/stats", as: ProfileStats.self)
                == ProfileStats(races: 2, wins: 0, averageFinish: 2.5, favouriteTheme: coven))
            _ = try await signIn(phone, passkey)
            #expect(try await phone.call(.GET, "api/me/stats", as: ProfileStats.self)
                == ProfileStats(races: 2, wins: 1, averageFinish: 2, favouriteTheme: coven), "two chariots in one race count its theme once")
            let raced = try await History.view(for: ann, on: app.db).races.first { $0.code == "BBBBBB" }?.mine
            #expect(raced?.map(\.theme) == [coven, nil])
            let bbb = try #require(try await RaceRecord.find("BBBBBB", on: app.db))
            #expect(bbb.host == ann && bbb.players?.contains(guest.uuidString) == false && bbb.players?.contains(ann.uuidString) == true)
            #expect(try await RaceResult.query(on: app.db).filter(\.$entrant == guest.uuidString).count() == 0)
        }
    }

    @Test func aGuestInALiveRaceFinishesItBeforeSigningIn() async throws {
        try await withApp { app in
            let laptop = Client(app), phone = Client(app), passkey = FakeAuthenticator()
            let ann = try await addPasskey(laptop, passkey)
            let room = try #require(try await phone.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            _ = try await signIn(phone, passkey, status: .conflict)
            #expect(try await phone.call(.GET, "api/me", as: MeResponse.self)?.id != ann.id)
            try await phone.call(.POST, "api/rooms/\(room.code)/cancel", Empty(), as: String.self, status: .noContent)
            #expect(try await signIn(phone, passkey)?.id == ann.id)
        }
    }

    @Test func onlyAVerifiedEmailAtTheExactDomainCounts() {
        #expect(Admins.domain(of: "Ann@OpenShark.com", verified: true) == "openshark.com")
        #expect(Admins.domain(of: "\"a@openshark.com\"@evil.com", verified: true) == "evil.com")
        for bad in ["ann@openshark.com.evil.com", "ann@evilopenshark.com", "ann@mail.openshark.com", "ann@openshark.com ", "@openshark.com", "openshark.com", "ann@"] {
            #expect(Admins.domain(of: bad, verified: true) != "openshark.com", "\(bad)")
        }
        #expect(Admins.domain(of: "ann@openshark.com", verified: false) == nil)
        #expect(Admins.domain(of: nil, verified: true) == nil)
        let login = Identity(playerID: UUID(), kind: .google, secretHash: "x")
        #expect(Admins.seeds("openshark.com", others: [login], at: "openshark.com"))
        for (domain, at) in [(nil, "openshark.com"), ("example.com", "openshark.com"), (nil, ""), ("", "")] as [(String?, String)] {
            #expect(!Admins.seeds(domain, others: [], at: at))
        }
        login.verifiedDomain = "openshark.com"
        #expect(!Admins.seeds("openshark.com", others: [login], at: "openshark.com"), "a second login there doesn't undo a demotion")
    }

    @Test func aGoogleAccountOutsideTheWorkspaceNeverCountsAsTheAdminDomain() {
        func domain(_ email: String, _ hosted: String?, verified: Bool = true) -> String? {
            Admins.googleDomain(of: email, verified: verified, hosted: hosted, adminDomain: "openshark.com")
        }
        #expect(domain("ann@openshark.com", "openshark.com") == "openshark.com")
        #expect(domain("ann@openshark.com", nil) == nil)
        #expect(domain("ann@openshark.com", "example.com") == nil)
        #expect(domain("ann@openshark.com", "openshark.com", verified: false) == nil)
        #expect(domain("ann@example.com", "openshark.com") == "example.com")
        #expect(domain("ann@gmail.com", nil) == "gmail.com")
    }

    @Test func aNewLoginAtTheDomainMakesAnAdminOnlyOnce() async throws {
        try await withApp { app in
            // The credential stands for the Google account, then the domain Google vouches for.
            app.googleSignIn = GoogleSignIn(clientID: "test") { _, token in
                let parts = token.split(separator: " ").map(String.init)
                return GoogleProfile(subject: parts[0], verifiedDomain: parts.count > 1 ? parts[1] : nil)
            }
            func google(_ client: Client, _ credential: String) async throws -> MeResponse {
                try #require(try await client.call(.POST, "api/google", GoogleSignInRequest(credential: credential), as: MeResponse.self))
            }
            let ann = Client(app), bo = Client(app), cy = Client(app)
            #expect(try await ann.saved().admin == false)
            let me = try await google(ann, "ann openshark.com"), id = try #require(UUID(uuidString: me.id))
            #expect(me.admin)
            try await ann.call(.GET, "api/admin/races", as: [AdminRace].self)
            #expect(try await google(ann, "ann").admin, "the role stays without the domain")

            #expect(try await google(bo, "bo example.com").admin == false)
            #expect(try await google(bo, "bo openshark.com").admin == false, "only a new login counts")
            #expect(try await google(cy, "cy").admin == false)

            // Demoted, then signed in again, here and on a new device.
            try await Player.query(on: app.db).filter(\.$id == id).set(\.$role, to: .regular).update()
            #expect(try await google(ann, "ann openshark.com").admin == false)
            let phone = try await google(Client(app), "ann openshark.com")
            #expect(phone.id == me.id && !phone.admin)
        }
    }

    @Test func googleSignsInAndOutLikeAPasskey() async throws {
        try await withApp { app in
            let laptop = Client(app), phone = Client(app)
            #expect(try await laptop.call(.GET, "api/me", as: MeResponse.self)?.googleClientID == nil)
            try await laptop.call(.POST, "api/google", GoogleSignInRequest(credential: "ok:ann"), as: MeResponse.self, status: .notFound)

            app.googleSignIn = GoogleSignIn(clientID: "test-client") { _, token in
                guard token.hasPrefix("ok:") else { throw JWTError.signatureVerificationFailed }
                return GoogleProfile(subject: String(token.dropFirst(3)))
            }
            let ann = try #require(try await laptop.call(.POST, "api/google", GoogleSignInRequest(credential: "ok:ann"), as: MeResponse.self))
            #expect(ann.google && ann.passkeys == 0 && ann.googleClientID == "test-client")
            try await laptop.call(.POST, "api/google", GoogleSignInRequest(credential: "ok:other"), as: MeResponse.self, status: .conflict)

            try await phone.call(.POST, "api/google", GoogleSignInRequest(credential: "forged"), as: MeResponse.self, status: .unauthorized)
            #expect(try await phone.call(.POST, "api/google", GoogleSignInRequest(credential: "ok:ann"), as: MeResponse.self)?.id == ann.id)
            try await phone.call(.POST, "api/signout", Empty(), as: String.self, status: .noContent)
            #expect(try await phone.call(.GET, "api/me", as: MeResponse.self)?.id != ann.id)
            #expect(try await laptop.call(.GET, "api/me", as: MeResponse.self)?.id == ann.id)
        }
    }
}
