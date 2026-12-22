import FluentSQL
import RaceEngine
import Vapor

extension Track: Content {}

func routes(_ app: Application) async throws {
    let version = SiteVersion(directory: app.directory)
    app.logger.notice("circvs \(version)")
    app.get("health") { _ in "ok \(version)" }
    app.get("api", "version") { _ in version }
    // Not part of /health: Fly takes a machine that fails that out of service, and a database hiccup would end every live connection.
    app.get("api", "health") { req -> String in
        do {
            try await (req.db as! any SQLDatabase).raw("SELECT 1").run()
        } catch {
            req.logger.error("The database doesn't answer: \(error)")
            throw Abort(.serviceUnavailable, reason: "The database doesn't answer")
        }
        return "ok \(version)"
    }

    demoRoutes(app)
    let store = RaceStore(db: app.db)
    // Made before any request: two first sockets at once could each make one.
    _ = app.liveSockets
    let runs = ServerRuns(db: app.db)
    let lastStop = try await runs.start(version: version.description)
    if case .unclean(let started, let before) = lastStop {
        app.logger.warning("The run before this one (\(before), started \(started)) didn't stop cleanly")
    }
    app.lifecycle.use(CleanStop(store: store, runs: runs))
    if let alerts = app.alerts {
        Task { await alerts.started(version.description, after: lastStop) }
    }
    let demos = DemoRaces(store: store), registry = RoomRegistry(store: store, directory: RaceDirectory(db: app.db), clock: app.turnClock,
                                                                  limits: app.limits.settings, settings: app.siteSettings)
    let restored = (rooms: try await registry.restore(), demos: try await demos.restore())
    app.logger.notice("Restored \(restored.rooms) rooms and \(restored.demos) demo races")
    demoRaceRoutes(app, demos: demos)
    roomRoutes(app, registry: registry)
    accountRoutes(app, directory: registry.directory)
    accountDeletionRoutes(app, registry: registry, demos: demos)
    recoveryRoutes(app, directory: registry.directory)
    appleRoutes(app, directory: registry.directory)
    logoRoutes(app)
    stableRoutes(app, directory: registry.directory)
    seasonRoutes(app, registry: registry)
    clientErrorRoutes(app)
    leaderboardRoutes(app)
    historyRoutes(app, registry: registry)
    adminRoutes(app, registry: registry, demos: demos)

    app.get("api", "tables") { _ in
        TablesView(lash: LashFactorChart.table, carRam: CarDamageTable.bands, wheel: WheelDamageChart.bands,
                   horse: HorseInjuryTable.bands,
                   corner: CornerStrainChart.rows.map { row in (1...9).map { CornerStrainChart.result(row: row, points: $0) } },
                   driverHits: SetupTables.driverHits, teamSpeed: SetupTables.teamSpeed, endurance: SetupTables.endurance,
                   cars: CarType.allCases.map {
                       .init(type: $0, cost: Preparation(driver: 0, car: $0, teamSpeed: 0, endurance: 0).carCost,
                             opponentDamageModifier: $0.opponentDamageModifier)
                   },
                   critical: (2...12).map(CriticalHitTable.result(roll:)),
                   wreckJump: (3...18).map(RunningOverWrecksChart.result(total:)),
                   criticalHorse: (2...12).map(CriticalHorseHitsTable.extra(roll:)),
                   dust: (2...12).map { Race.weaponResult(.dust, $0) }, knife: (2...12).map { Race.weaponResult(.knife, $0) },
                   spear: (2...12).map { Race.weaponResult(.spear, $0) })
    }

    app.get("api", "settings") { $0.application.siteSettings.values }

    let tracks = app.grouped("api", "tracks")
    tracks.get { _ in Tracks.all.map { TrackSummary(id: $0.id, name: $0.name) } }
    tracks.get(":id") { req -> TrackView in
        guard let track = Tracks.track(id: req.parameters.get("id") ?? "") else { throw Abort(.notFound) }
        return TrackView(track)
    }
}

/// The rulebook's charts, for the result cards and the charts panel.
struct TablesView: Content {
    struct CarRow: Content {
        var type: CarType
        var cost: Int
        var opponentDamageModifier: Int
    }

    var lash: [[LashResult]]
    var carRam: [Band<CarDamage>]
    var wheel: [Band<Int>]
    var horse: [Band<Int>]
    /// Strain points 1 to 20, columns 1 to 9.
    var corner: [[CornerStrainResult]]
    /// 3.6.1: index is d6 + driver points, 1 to 8.
    var driverHits: [Int]
    /// 3.6.3: [points][d6 - 1] → horse speeds.
    var teamSpeed: [[[Int]]]
    /// 3.6.4: [points][d6 - 1].
    var endurance: [[Int]]
    var cars: [CarRow]
    /// 13.1, rolls 2 to 12.
    var critical: [CriticalHit]
    /// 14.3, totals 3 to 18; the ends are open.
    var wreckJump: [WreckJumpResult]
    /// 27.4, rolls 2 to 12; null kills the horse.
    var criticalHorse: [Int?]
    /// 27.2, rolls 2 to 12.
    var dust: [WeaponResult]
    var knife: [WeaponResult]
    var spear: [WeaponResult]
}

/// The track plus its MF counts, which the page ranks chariots by.
struct TrackView: Content {
    var track: Track
    var finishMFs: [[Int]]

    private enum CodingKeys: String, CodingKey { case finishMFs }

    init(_ track: Track) { (self.track, finishMFs) = (track, track.finishMFs) }

    init(from decoder: Decoder) throws {
        track = try Track(from: decoder)
        finishMFs = try decoder.container(keyedBy: CodingKeys.self).decode([[Int]].self, forKey: .finishMFs)
    }

    func encode(to encoder: Encoder) throws {
        try track.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(finishMFs, forKey: .finishMFs)
    }
}

struct TrackSummary: Content {
    var id: String
    var name: String
}
