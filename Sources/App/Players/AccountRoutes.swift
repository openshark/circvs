import Fluent
import JWT
import RaceEngine
import Vapor
import WebAuthn

extension PublicKeyCredentialCreationOptions: @retroactive Content {}
extension PublicKeyCredentialRequestOptions: @retroactive Content {}

struct ProfileStats: Content, Equatable {
    var races: Int
    var wins: Int
    /// Mean of the best place per race, over races with a chariot that finished.
    var averageFinish: Double?
    /// The theme raced most; nil when every race was without one.
    var favouriteTheme: ThemeTag?
    /// Nothing on the record, but a race finished with a mulligan: the player isn't new.
    var uncounted: Bool? = nil
}

/// Ceremony challenges live in memory for a few minutes, keyed by the asking guest.
actor PasskeyChallenges {
    enum Purpose { case register, signIn }

    private var pending: [String: (challenge: [UInt8], expires: Date)] = [:]

    func put(_ challenge: [UInt8], _ purpose: Purpose, for player: UUID) {
        let now = Date()
        pending = pending.filter { $0.value.expires > now }
        pending["\(purpose):\(player)"] = (challenge, now.addingTimeInterval(300))
    }

    func take(_ purpose: Purpose, for player: UUID) throws -> [UInt8] {
        guard let entry = pending.removeValue(forKey: "\(purpose):\(player)"), entry.expires > Date() else {
            throw Abort(.badRequest, reason: "That passkey request expired. Try again.")
        }
        return entry.challenge
    }
}

struct GoogleProfile: Sendable {
    var subject: String
    var picture: String?
    var verifiedDomain: String?
}

struct GoogleSignIn: Sendable {
    var clientID: String
    /// Tests swap in their own.
    var verify: @Sendable (Request, String) async throws -> GoogleProfile

    init(clientID: String, verify: (@Sendable (Request, String) async throws -> GoogleProfile)? = nil) {
        self.clientID = clientID
        self.verify = verify ?? { req, token in
            let token = try await req.jwt.google.verify(token, applicationIdentifier: clientID)
            return GoogleProfile(subject: token.subject.value, picture: token.picture,
                                 verifiedDomain: Admins.googleDomain(of: token.email, verified: token.emailVerified?.value == true,
                                                                     hosted: token.hostedDomain?.value, adminDomain: req.application.adminDomain))
        }
    }
}

struct GoogleSignInRequest: Content {
    var credential: String
}

private struct GoogleSignInKey: StorageKey {
    typealias Value = GoogleSignIn
}

extension Application {
    var googleSignIn: GoogleSignIn? {
        get { storage[GoogleSignInKey.self] }
        set { storage[GoogleSignInKey.self] = newValue }
    }
}

extension MeResponse {
    init(_ player: Player, on req: Request, directory: RaceDirectory?) async throws {
        let id = try player.requireID()
        let logins = try await Identity.query(on: req.db).filter(\.$player.$id == id).filter(\.$kind != .guest).all()
        let google = logins.first { $0.kind == .google }
        let races = try await directory?.races(of: id.uuidString) ?? []
        let passkeys = try await Passkey.query(on: req.db).filter(\.$player.$id == id).count()
        self.init(id: id.uuidString, name: player.name, theme: Themes[player.theme]?.tag, chariotName: player.chariotName, race: races.first, races: races,
                  passkeys: passkeys,
                  google: google != nil, googleClientID: req.application.googleSignIn?.clientID,
                  googlePicture: google?.picture.flatMap(Logos.googleURL)?.string,
                  apple: logins.contains { $0.kind == .apple }, appleSignIn: req.application.appleSignIn != nil,
                  admin: player.role == .admin && (passkeys > 0 || !logins.isEmpty))
    }
}

/// A player with a passkey, Google or Apple login can be signed back into; a bare guest can't.
func isClaimed(_ player: UUID, on db: any Database) async throws -> Bool {
    if try await Passkey.query(on: db).filter(\.$player.$id == player).count() > 0 { return true }
    return try await Identity.query(on: db).filter(\.$player.$id == player).filter(\.$kind != .guest).count() > 0
}

extension Request {
    /// Seasons and stables outlast a browser, so a guest who could lose its cookie can't hold them.
    var account: Player {
        get async throws {
            let me = try player
            guard try await isClaimed(me.requireID(), on: db) else { throw Abort(.forbidden, reason: "Sign in to play seasons and keep a stable.") }
            return me
        }
    }
}

enum SignInConflict: AbortError {
    case inRace(String)
    case otherLogin(Identity.Kind)

    var status: HTTPResponseStatus { .conflict }
    var reason: String {
        switch self {
        case .inRace(let race): "Finish or leave race \(race) on this device before signing in."
        case .otherLogin(let kind): "This player already has a different \(kind.rawValue.capitalized) account."
        }
    }
    var code: String {
        switch self {
        case .inRace: "in-race"
        case .otherLogin: "other-account"
        }
    }
}

/// An account at Google or Apple, already verified.
struct ExternalLogin {
    var kind: Identity.Kind
    var subject: String
    var picture: String?
    var email: String?
    var verifiedDomain: String?
    var name: String?
}

/// A known login signs in to its player; a new one is added to this player.
func signIn(with login: ExternalLogin, on req: Request, directory: RaceDirectory?) async throws -> Player {
    let hash = GuestMiddleware.hash("\(login.kind.rawValue):\(login.subject)")
    if let known = try await Identity.query(on: req.db).filter(\.$kind == login.kind).filter(\.$secretHash == hash).with(\.$player).first() {
        known.picture = login.picture
        known.email = login.email ?? known.email
        known.name = login.name ?? known.name
        known.verifiedDomain = login.verifiedDomain
        try await known.update(on: req.db)
        try await signIn(to: known.player, on: req, directory: directory)
        return known.player
    }
    let player = try req.player
    let id = try player.requireID(), others = try await Identity.query(on: req.db).filter(\.$player.$id == id).filter(\.$kind != .guest).all()
    guard !others.contains(where: { $0.kind == login.kind }) else {
        throw SignInConflict.otherLogin(login.kind)
    }
    let identity = Identity(playerID: id, kind: login.kind, secretHash: hash, picture: login.picture)
    identity.email = login.email
    identity.name = login.name
    identity.verifiedDomain = login.verifiedDomain
    let seeds = Admins.seeds(login.verifiedDomain, others: others, at: req.application.adminDomain)
    try await req.db.transaction { db in
        try await identity.create(on: db)
        guard seeds, player.role != .admin else { return }
        player.role = .admin
        try await player.update(on: db)
    }
    try await RecoveryLink.loginAdded(to: id, on: req.db)
    if seeds { req.logger.notice("\(player.name) (\(id)) starts as an admin: a new login at \(req.application.adminDomain)") }
    return player
}

/// Points this device at `account`.
func signIn(to account: Player, on req: Request, directory: RaceDirectory?) async throws {
    let device = try req.player
    guard try account.requireID() != device.requireID() else { return }
    try await absorb(device, into: account, on: req, directory: directory)
    try await GuestMiddleware.signOut(req)
    try await GuestMiddleware.issueToken(for: account, on: req)
}

/// The site's address is the relying party.
private func webAuthn(_ req: Request) -> WebAuthnManager {
    let site = req.siteOrigin
    return WebAuthnManager(configuration: .init(
        relyingPartyID: site.name, relyingPartyName: "circvs", relyingPartyOrigin: site.description))
}

func accountRoutes(_ app: Application, directory: RaceDirectory?) {
    let api = app.grouped("api").grouped(GuestMiddleware())
    // The first request of a sign-in counts; the second needs the challenge the first gave out.
    let signingIn = app.grouped("api").grouped(RouteLimitMiddleware.signIns, GuestMiddleware())
    let challenges = PasskeyChallenges()

    api.get("me", "stats") { req in try await stats(for: try req.player.requireID(), on: req.db) }

    signingIn.post("passkeys", "register") { req -> PublicKeyCredentialCreationOptions in
        let player = try req.player, id = try player.requireID()
        let options = webAuthn(req).beginRegistration(
            user: .init(id: Array(withUnsafeBytes(of: id.uuid) { Data($0) }), name: player.name, displayName: player.name),
            authenticatorSelection: .init(residentKey: .required, userVerification: .preferred))
        await challenges.put(options.challenge, .register, for: id)
        return options
    }
    api.post("passkeys", "register", "finish") { req -> MeResponse in
        let player = try req.player, id = try player.requireID()
        let body = try req.content.decode(RegistrationCredential.self)
        let challenge = try await challenges.take(.register, for: id)
        let credential: Credential
        do {
            credential = try await webAuthn(req).finishRegistration(challenge: challenge, credentialCreationData: body) { _ in
                try await Passkey.find(body.id.asString(), on: req.db) == nil
            }
        } catch let error as WebAuthnError {
            throw Abort(.badRequest, reason: "The passkey couldn't be added (\(error)).")
        }
        try await Passkey(id: body.id.asString(), playerID: id, publicKey: credential.publicKey, signCount: credential.signCount)
            .create(on: req.db)
        try await RecoveryLink.loginAdded(to: id, on: req.db)
        return try await MeResponse(player, on: req, directory: directory)
    }

    signingIn.post("passkeys", "signin") { req -> PublicKeyCredentialRequestOptions in
        let options = webAuthn(req).beginAuthentication()
        await challenges.put(options.challenge, .signIn, for: try req.player.requireID())
        return options
    }
    api.post("passkeys", "signin", "finish") { req -> MeResponse in
        let body = try req.content.decode(AuthenticationCredential.self)
        let challenge = try await challenges.take(.signIn, for: try req.player.requireID())
        guard let key = try await Passkey.query(on: req.db).filter(\.$id == body.id.asString()).with(\.$player).first() else {
            throw Abort(.notFound, reason: "This passkey isn't registered here. It may belong to a player that was removed.")
        }
        let verified: VerifiedAuthentication
        do {
            verified = try webAuthn(req).finishAuthentication(
                credential: body, expectedChallenge: challenge, credentialPublicKey: Array(key.publicKey),
                credentialCurrentSignCount: UInt32(key.signCount))
        } catch let error as WebAuthnError {
            throw Abort(.unauthorized, reason: "The passkey didn't check out (\(error)).")
        }
        key.signCount = Int(verified.newSignCount)
        key.lastUsedAt = Date()
        try await key.update(on: req.db)
        try await signIn(to: key.player, on: req, directory: directory)
        return try await MeResponse(key.player, on: req, directory: directory)
    }

    signingIn.post("google") { req -> MeResponse in
        guard let google = req.application.googleSignIn else { throw Abort(.notFound, reason: "Google sign-in isn't set up here.") }
        let profile: GoogleProfile
        do {
            profile = try await google.verify(req, try req.content.decode(GoogleSignInRequest.self).credential)
        } catch let error as JWTError {
            throw Abort(.unauthorized, reason: "Google sign-in didn't check out (\(error.reason ?? "invalid token")).")
        }
        let player = try await signIn(with: .init(kind: .google, subject: profile.subject, picture: profile.picture,
                                                  verifiedDomain: profile.verifiedDomain), on: req, directory: directory)
        return try await MeResponse(player, on: req, directory: directory)
    }

    api.post("signout") { req -> HTTPStatus in
        let id = try req.player.requireID()
        guard try await isClaimed(id, on: req.db) else {
            throw Abort(.conflict, reason: "Add a login first, or this player is lost when you sign out.")
        }
        try await GuestMiddleware.signOut(req)
        return .noContent
    }
}

/// Live race state names players by ID; moving it between players isn't supported.
func requireCanSignIn(to account: Player, on req: Request, directory: RaceDirectory?) async throws {
    let device = try req.player.requireID()
    guard try device != account.requireID(), try await !isClaimed(device, on: req.db) else { return }
    if let race = try await directory?.current(device.uuidString) { throw SignInConflict.inRace(race) }
}

/// A guest signing in on this device: an unclaimed guest's finished races move to the account and the guest
/// is removed. A claimed player stays as it is, to sign back into later.
private func absorb(_ guest: Player, into account: Player, on req: Request, directory: RaceDirectory?) async throws {
    let from = try guest.requireID(), to = try account.requireID()
    guard try await !isClaimed(from, on: req.db) else { return }
    try await requireCanSignIn(to: account, on: req, directory: directory)
    try await Ledger.locking([from, to], on: req.db) { db in
        let raceIDs = try await RaceMembership.query(on: db).filter(\.$player == from).all().map(\.race)
            + RaceResult.query(on: db).filter(\.$player == from).all().map(\.race)
        try await RaceMembership.query(on: db).filter(\.$player == from).set(\.$player, to: to).update()
        try await Stables.move(from: from, to: to, on: db)
        try await Logos.move(from: from, to: to, on: db)
        if account.theme == nil, let theme = guest.theme {
            account.theme = theme
            try await account.update(on: db)
        }
        try await Ledger.move(from: from, to: to, on: db)
        try await Seasons.move(from: from, to: to, on: db)
        try await RaceRecord.query(on: db).filter(\.$host == from).set(\.$host, to: to).update()
        try await RaceResult.query(on: db).filter(\.$player == from).set(\.$player, to: to).set(\.$entrant, to: to.uuidString).update()
        for race in try await RaceRecord.query(on: db).filter(\.$id ~~ raceIDs).all() {
            race.players = race.players?.map { $0 == from.uuidString ? to.uuidString : $0 }
            if race.winner == from.uuidString { race.winner = to.uuidString }
            try await race.update(on: db)
        }
        try await guest.delete(on: db)
    }
    try await SavedRace.query(on: req.db).filter(\.$id == from.uuidString).filter(\.$kind == .demo).delete()
}

private func finishedWithMulligan(_ player: UUID, on db: any Database) async throws -> Bool {
    let races = try await RaceMembership.query(on: db).filter(\.$player == player).all().map(\.race)
    guard !races.isEmpty else { return false }
    // Someone who left before the start keeps a membership but isn't among the players.
    return try await RaceRecord.query(on: db).filter(\.$id ~~ races).filter(\.$mulligan == true)
        .filter(\.$status == Room.Status.finished.rawValue).all()
        .contains { $0.players?.contains(player.uuidString) == true }
}

func stats(for player: UUID, on db: any Database) async throws -> ProfileStats {
    let rows = try await RaceResult.query(on: db).filter(\.$player == player).all()
    let byRace = Dictionary(grouping: rows, by: \.race)
    let best = byRace.values.compactMap { $0.compactMap(\.place).min() }
    // Once per race, however many chariots ran in it.
    let themes = Dictionary(grouping: byRace.values.flatMap { Set($0.compactMap { Themes[$0.theme]?.tag }) }, by: { $0 }).mapValues(\.count)
    let uncounted = byRace.isEmpty ? try await finishedWithMulligan(player, on: db) : false
    return ProfileStats(
        races: byRace.count, wins: best.filter { $0 == 1 }.count,
        averageFinish: best.isEmpty ? nil : Double(best.reduce(0, +)) / Double(best.count),
        favouriteTheme: themes.max { a, b in a.value != b.value ? a.value < b.value : a.key.title > b.key.title }?.key,
        uncounted: uncounted ? true : nil)
}
