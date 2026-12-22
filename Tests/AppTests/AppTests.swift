@testable import App
@testable import RaceEngine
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
                let view = try res.content.decode(TrackView.self)
                #expect(view.track.squares.count == Tracks.oval.squares.count)
                #expect(view.finishMFs == Tracks.oval.finishMFs)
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

    /// Turn 2, after a still first turn: everyone writes 2 and the first `movers` have gone.
    private func secondTurn(after movers: Int) async throws -> (demo: DemoRace, view: RaceView) {
        let demo = try DemoRace(seed: 2)
        let names = await demo.view.chariots.map(\.faction.rawValue)
        _ = try await demo.orders(Dictionary(uniqueKeysWithValues: names.map { ($0, 0) }))
        for _ in names { _ = try await demo.begin(strain: false) }
        _ = try await demo.orders(Dictionary(uniqueKeysWithValues: names.map { ($0, 2) }))
        for _ in 0..<movers {
            _ = try await demo.begin(strain: false)
            _ = try await demo.commit([.brake(2)])
        }
        return (demo, try await demo.begin(strain: false))
    }

    @Test func aFullyPlottedMoveHidesTheNextDraw() async throws {
        let (demo, start) = try await secondTurn(after: 0)
        let mover = try #require(start.stage.faction)
        let preview = try await demo.preview([.brake(2)])
        #expect(preview.stage.kind == "plotted")
        #expect(preview.stage.faction == mover)
        #expect(preview.order == [mover])
        #expect(Array(preview.written.keys) == [mover.rawValue])
        #expect(preview.events.last == .phaseEnded(mover))
        let done = try await demo.commit([.brake(2)])
        #expect(done.order.count == 2)
        #expect(done.written.count == 2)
        #expect(done.stage.faction != mover)
    }

    @Test func theTurnsLastMovePlottedStaysInItsTurn() async throws {
        let (demo, start) = try await secondTurn(after: 7)
        let preview = try await demo.preview([.brake(2)])
        #expect(preview.stage.kind == "plotted")
        #expect(preview.stage.faction == start.stage.faction)
        #expect(preview.turn == 2)
        #expect(preview.order == start.order)
        #expect(preview.written == start.written)
        #expect(preview.awaitingOrders.isEmpty)
        #expect(try await demo.commit([.brake(2)]).turn == 3)
    }

    @Test func exhaustionShowsInAPlottedLastMoveButTheNewTurnsRecoveryDoesNot() throws {
        var dice = SeededDice(seed: 3)
        var race = Race(setup: try demoSetup(seed: 2), track: Tracks.oval)
        for speed in [0, 2] {
            for c in race.chariots { try race.submitTurnSpeed(speed, for: c.faction, by: c.owner) }
            race.startTurnIfReady(dice: &dice)
            for _ in race.chariots.dropLast(speed == 2 ? 1 : 0) {
                try race.beginMove(strain: false, dice: &dice)
                if speed == 2 { try race.commit([.brake(2)], dice: &dice) }
            }
        }
        try race.beginMove(strain: false, dice: &dice)
        let mover = try #require(race.currentPhase?.faction)
        let i = try #require(race.chariots.firstIndex { $0.faction == mover })
        let other = try #require(race.chariots.firstIndex { $0.faction != mover })
        race.chariots[i].stats.team.endurance = 2
        race.chariots[other].stats.driver.currentModifier -= 1
        let before = race.chariots
        let trial = try race.preview([.brake(2)])
        #expect(trial.turn == 3)
        #expect(trial.chariots[other].stats.driver.currentModifier == before[other].stats.driver.currentModifier + 1)
        let view = try RaceView(previewing: [.brake(2)], in: race)
        #expect(view.chariots[i].exhausted)
        #expect(view.chariots[i].stats.driver.currentModifier == before[i].stats.driver.currentModifier - 1)
        #expect(view.chariots[i].stats.team.fatigue == before[i].stats.team.fatigue)
        #expect(view.chariots[other].stats.driver.currentModifier == before[other].stats.driver.currentModifier)
    }

    @Test func aMoveStillBeingPlottedKeepsItsOptions() async throws {
        let (demo, start) = try await secondTurn(after: 0)
        let preview = try await demo.preview([.brake(1)])
        #expect(preview.stage.kind == "moving")
        #expect(preview.stage.faction == start.stage.faction)
        #expect(preview.phase?.remaining == 1)
        #expect(!preview.options.isEmpty)
    }
}
