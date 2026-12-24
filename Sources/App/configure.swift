import Fluent
import FluentPostgresDriver
import FluentSQLiteDriver
import RaceEngine
import Vapor

public func configure(_ app: Application) async throws {
    for track in Tracks.all {
        let problems = TrackValidator.problems(in: track)
        guard problems.isEmpty else {
            throw Abort(.internalServerError, reason: "Track \(track.id) is invalid: \(problems.joined(separator: "; "))")
        }
    }

    try Themes.check()

    // Linux otherwise emits object keys in varying order.
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    encoder.dateEncodingStrategy = .iso8601
    ContentConfiguration.global.use(encoder: encoder, for: .json)

    if let url = try app.databaseURL() {
        try app.databases.use(.postgres(url: url), as: .psql)
    } else if app.environment == .testing {
        app.databases.use(.sqlite(.memory), as: .sqlite)
    } else {
        let path = Environment.get("SQLITE_PATH") ?? app.directory.workingDirectory + "circvs.sqlite"
        app.databases.use(.sqlite(.file(path)), as: .sqlite)
    }
    app.migrations.add(CreatePlayers())
    app.migrations.add(CreateSavedRaces())
    app.migrations.add(CreateRaceRecords())
    app.migrations.add(AddRaceResults())
    app.migrations.add(CreateAccounts())
    app.migrations.add(AddGoogleIdentities())
    app.migrations.add(AddRaceEndReason())
    app.migrations.add(RecreateRaceResults())
    app.migrations.add(CreateStables())
    app.migrations.add(CreateSeasons())
    app.migrations.add(ScopeStablesBySeason())
    app.migrations.add(CreateCoinLedger())
    app.migrations.add(CreateBets())
    app.migrations.add(AddSeasonBettors())
    app.migrations.add(CreateSideBets())
    app.migrations.add(CreateLoans())
    app.migrations.add(CreateLogos())
    app.migrations.add(DropOneRacePerPlayer())
    app.migrations.add(AddAppleIdentities())
    app.migrations.add(AddVerifiedDomains())
    app.migrations.add(AddSeasonBots())
    app.migrations.add(AddResultRecords())
    app.migrations.add(AddStableSales())
    app.migrations.add(AddPlayerTheme())
    app.migrations.add(AddChosenThemes())
    app.migrations.add(AddPlayerRole())
    app.migrations.add(CreateSiteSettings())
    app.migrations.add(SeedDomainAdmins(domain: app.adminDomain))
    app.migrations.add(CreateRecoveryLinks())
    app.migrations.add(CreateAdminActions())
    app.migrations.add(CreateServerRuns())
    app.migrations.add(AddBotTempers())
    app.migrations.add(AddRacePrivacy())
    app.migrations.add(AddSeasonPrivacy())
    app.migrations.add(AddUnfinishedOrder())
    app.migrations.add(AddRaceKind())
    app.migrations.add(AddPlayerChariotName())
    app.migrations.add(AddRaceMulligan())
    if let clientID = Environment.get("GOOGLE_CLIENT_ID") { app.googleSignIn = GoogleSignIn(clientID: clientID) }
    do {
        app.appleSignIn = try AppleSignIn(environment: Environment.get)
    } catch {
        // A bad key shouldn't keep races offline.
        app.logger.error("Apple sign-in is off: APPLE_PRIVATE_KEY isn't a readable .p8 key")
    }
    try await app.autoMigrate()
    let settings = SiteSettings()
    try await settings.load(on: app.db, logger: app.logger)
    app.siteSettings = settings
    app.http.server.configuration.shutdownTimeout = .seconds(3)

    try app.readPublicOrigin()
    if let channel = AlertChannel(url: Environment.get("ALERT_URL"), email: Environment.get("ALERT_EMAIL"),
                                  link: app.publicOrigin.map { "\($0)/admin#errors" }) {
        app.useAlerts(channel)
        app.logger.notice("Alerts go to \(channel.kind.rawValue)\(channel.email == nil ? "" : " and email")")
    } else if Environment.get("ALERT_URL") != nil {
        app.logger.warning("ALERT_URL isn't an https address, so alerts are off")
    }
    // Outside the error middleware, so error responses carry the headers too.
    app.middleware.use(SecurityHeadersMiddleware(origin: app.publicOrigin, production: app.environment == .production), at: .beginning)
    app.middleware.use(ServerErrorMiddleware())
    app.middleware.use(PublicHostMiddleware())
    app.middleware.use(OriginCheckMiddleware())
    app.middleware.use(RevalidateMiddleware())
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory, defaultFile: "index.html"))
    app.middleware.use(RateLimitMiddleware())
    try await routes(app)
}

extension Application {
    /// The local SQLite fallback starts empty, and the health checks would pass on it.
    func databaseURL(_ value: String? = Environment.get("DATABASE_URL")) throws -> String? {
        guard environment != .production || value?.isEmpty == false else {
            throw Abort(.internalServerError, reason: "DATABASE_URL is not set. Refusing to start in production on an empty local database.")
        }
        return value
    }
}

/// Browsers otherwise reuse cached modules after a deploy, mixing old and new scripts.
struct RevalidateMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let res = try await next.respond(to: req)
        if !req.url.path.hasPrefix("/api/") { res.headers.replaceOrAdd(name: .cacheControl, value: "no-cache") }
        return res
    }
}
