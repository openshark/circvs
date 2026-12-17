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
                #expect(res.body.string.hasPrefix("ok "))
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
        #expect(setup.preparations(visibleTo: "P1").values.allSatisfy { $0.isValid })
    }
}

@Suite struct DemoRaceTests {
    @Test func previewDoesNotMoveButCommitDoes() async throws {
        let demo = try DemoRace(seed: 2)
        let start = await demo.view
        let speeds = Dictionary(uniqueKeysWithValues: start.chariots.map { ($0.faction.rawValue, 0) })
        _ = try await demo.orders(speeds)
        // Turn 1, speed 0: every phase ends as soon as it begins.
        for _ in 0..<8 { _ = try await demo.begin(strain: false) }
        var next = speeds
        next["red"] = 2
        _ = try await demo.orders(next)
        var view = await demo.view
        while view.stage.faction != .red { view = try await demo.begin(strain: false) }
        view = try await demo.begin(strain: false)
        #expect(view.phase?.remaining == 2)
        let before = view.chariots.first { $0.faction == .red }!.team
        let preview = try await demo.preview([.forward])
        #expect(preview.chariots.first { $0.faction == .red }!.team != before)
        #expect(await demo.view.chariots.first { $0.faction == .red }!.team == before)
        let done = try await demo.commit([.forward, .forward])
        #expect(done.stage.faction != .red)
    }
}
