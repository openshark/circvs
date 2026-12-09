import RaceEngine
import Vapor

public func configure(_ app: Application) async throws {
    for track in Tracks.all {
        let problems = TrackValidator.problems(in: track)
        guard problems.isEmpty else {
            throw Abort(.internalServerError, reason: "Track \(track.id) is invalid: \(problems.joined(separator: "; "))")
        }
    }

    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory, defaultFile: "index.html"))
    try routes(app)
}
