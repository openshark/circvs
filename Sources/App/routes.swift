import RaceEngine
import Vapor

extension Track: Content {}

func routes(_ app: Application) throws {
    app.get("health") { _ in "ok" }

    demoRoutes(app)
    demoRaceRoutes(app, demo: try DemoRace(seed: 1))
    roomRoutes(app, registry: RoomRegistry())

    let tracks = app.grouped("api", "tracks")
    tracks.get { _ in Tracks.all.map { TrackSummary(id: $0.id, name: $0.name) } }
    tracks.get(":id") { req -> Track in
        guard let track = Tracks.track(id: req.parameters.get("id") ?? "") else { throw Abort(.notFound) }
        return track
    }
}

struct TrackSummary: Content {
    var id: String
    var name: String
}
