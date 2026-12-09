import RaceEngine
import Vapor

extension Track: Content {}

func routes(_ app: Application) async throws {
    app.get("health") { _ in "ok" }

    demoRoutes(app)
    let store = RaceStore(db: app.db)
    let demos = DemoRaces(store: store), registry = RoomRegistry(store: store, directory: RaceDirectory(db: app.db))
    let restored = (rooms: try await registry.restore(), demos: try await demos.restore())
    app.logger.notice("Restored \(restored.rooms) rooms and \(restored.demos) demo races")
    demoRaceRoutes(app, demos: demos)
    roomRoutes(app, registry: registry)

    app.get("api", "tables") { _ in
        CombatTablesView(lash: LashFactorChart.table, carRam: CarDamageTable.bands, wheel: WheelDamageChart.bands,
                         horse: HorseInjuryTable.bands,
                         corner: (1...20).map { points in (1...9).map { CornerStrainChart.result(points: points, column: $0) } })
    }

    let tracks = app.grouped("api", "tracks")
    tracks.get { _ in Tracks.all.map { TrackSummary(id: $0.id, name: $0.name) } }
    tracks.get(":id") { req -> Track in
        guard let track = Tracks.track(id: req.parameters.get("id") ?? "") else { throw Abort(.notFound) }
        return track
    }
}

/// The charts a roll is read against, so the client can show the row that was hit.
struct CombatTablesView: Content {
    var lash: [[LashResult]]
    var carRam: [Band<CarDamage>]
    var wheel: [Band<Int>]
    var horse: [Band<Int>]
    /// Strain points 1 to 20, columns 1 to 9.
    var corner: [[CornerStrainResult]]
}

struct TrackSummary: Content {
    var id: String
    var name: String
}
