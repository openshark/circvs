@testable import App
import RaceEngine
import Testing
import VaporTesting

@Suite struct AppTests {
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

    @Test func health() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "health") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string == "ok")
            }
        }
    }

    @Test func servesTrack() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "api/tracks/oval") { res async throws in
                #expect(res.status == .ok)
                let track = try res.content.decode(Track.self)
                #expect(track.squares.count == Tracks.oval.squares.count)
            }
        }
    }

    @Test func unknownTrackIsNotFound() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "api/tracks/nope") { res async in
                #expect(res.status == .notFound)
            }
        }
    }
}

@Suite struct DemoSetupTests {
    @Test func demoSetupIsRolledAndReady() throws {
        let setup = try demoSetup(seed: 5)
        #expect(setup.phase == .ready)
        #expect(setup.entrants.allSatisfy { $0.chariot != nil })
        #expect(setup.preparations(visibleTo: "Player 1").values.allSatisfy { $0.isValid })
    }
}
