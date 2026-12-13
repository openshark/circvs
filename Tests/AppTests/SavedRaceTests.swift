@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite struct SavedRaceTests {
    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")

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

    /// A race some way in, under every rule, so the snapshot holds as much engine state as possible.
    private func raceUnderWay(_ app: Application) async throws -> (Room.Snapshot, RaceStore) {
        let store = RaceStore(db: app.db)
        let rules = RaceRules(teams: .oneEach, ruleset: .advanced, optionals: Set(OptionalRule.allCases), fillLanes: true)
        let room = try await RoomRegistry(store: store).create(track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 2, rules: rules)
        try await room.start(by: "ann")
        await store.flush()
        let setup = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(.room).first).1)
        guard case .setup(let raceSetup) = setup.phase else { throw Abort(.internalServerError, reason: "not in setup") }
        for e in raceSetup.entrants where e.owner == "ann" {
            try await room.prepare(BotKind.veteran.driver.prepare(raceSetup, for: e.faction), for: e.faction, by: "ann")
        }
        await store.flush()
        var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(.room).first).1)
        guard case .racing(var race) = saved.phase else { throw Abort(.internalServerError, reason: "not racing") }
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.enumerated().map {
            ($1.faction, BotKind.presets[$0 % BotKind.presets.count].driver)
        })
        try race.play(bots: bots, dice: &saved.dice, limit: 600)
        saved.phase = .racing(race)
        return (saved, store)
    }

    @Test func aSnapshotRoundTrips() async throws {
        try await withApp { app in
            let (saved, _) = try await raceUnderWay(app)
            let back = try SnapshotFormat.decode(Room.Snapshot.self, from: JSONEncoder().encode(saved))
            #expect(back.schema == SnapshotFormat.current && back.members == saved.members && back.version == saved.version)
            guard case .racing(let race) = back.phase, case .racing(let before) = saved.phase else { Issue.record("not racing"); return }
            #expect(race.turn == before.turn && race.events.count == before.events.count && race.chariots == before.chariots)
            let room = try Room(back, store: nil)
            let original = try Room(saved, store: nil)
            #expect(await room.summary == original.summary)
        }
    }

    @Test func aSnapshotFromBeforeNewerFieldsStillLoads() async throws {
        try await withApp { app in
            let (saved, _) = try await raceUnderWay(app)
            var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
            for key in ["schema", "rules", "rematch", "updated"] { json[key] = nil }
            let back = try SnapshotFormat.decode(Room.Snapshot.self, from: JSONSerialization.data(withJSONObject: json))
            #expect(back.schema == SnapshotFormat.current && back.rules == nil && back.updated == nil)
            let room = try Room(back, store: nil)
            #expect(await room.rules == RaceRules())
            #expect(await room.version == saved.version)
        }
    }

    @Test func upgradesRunInOrderFromTheSavedSchema() throws {
        let old = Data(#"{"schema": 1, "a": 1}"#.utf8)
        struct Doc: Decodable { var a: Int?; var b: Int; var c: Int; var schema: Int }
        let doc = try SnapshotFormat.decode(Doc.self, from: old, current: 3, upgrades: [
            1: { $0["b"] = ($0["a"] as? Int ?? 0) + 1; $0["a"] = nil },
            2: { $0["c"] = ($0["b"] as? Int ?? 0) * 10 },
        ])
        #expect(doc.a == nil && doc.b == 2 && doc.c == 20 && doc.schema == 3)
        #expect(throws: SnapshotFormat.Failure.self) { try SnapshotFormat.decode(Doc.self, from: old, current: 3, upgrades: [:]) }
        #expect(throws: SnapshotFormat.Failure.self) { try SnapshotFormat.decode(Doc.self, from: old, current: 0) }
    }

    /// Every schema ever shipped must keep loading: commit a fixture whenever the schema is bumped.
    @Test func everyShippedSchemaStillLoads() async throws {
        let current = Self.fixtures.appending(path: "room-snapshot-v\(SnapshotFormat.current).json")
        if ProcessInfo.processInfo.environment["WRITE_SNAPSHOT_FIXTURE"] != nil, !FileManager.default.fileExists(atPath: current.path) {
            try await withApp { app in
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                try FileManager.default.createDirectory(at: Self.fixtures, withIntermediateDirectories: true)
                try encoder.encode(try await raceUnderWay(app).0).write(to: current)
            }
        }
        let files = try FileManager.default.contentsOfDirectory(at: Self.fixtures, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("room-snapshot-v") }
        #expect(files.contains(current), "Missing fixture for schema \(SnapshotFormat.current); run with WRITE_SNAPSHOT_FIXTURE=1")
        for file in files {
            let saved = try SnapshotFormat.decode(Room.Snapshot.self, from: Data(contentsOf: file))
            let room = try Room(saved, store: nil)
            #expect(await room.status == .racing, "\(file.lastPathComponent)")
        }
    }

    @Test func aRaceThatNoLongerLoadsEndsCleanlyAndFreesItsPlayers() async throws {
        try await withApp { app in
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let players = [Player(name: "Ann"), Player(name: "Bo")]
            for p in players { try await p.create(on: app.db) }
            let ann = players[0].id!.uuidString, bo = players[1].id!.uuidString
            let registry = RoomRegistry(store: store, directory: directory)
            let room = try await registry.create(track: Tracks.oval, host: Member(id: ann, name: "Ann"), seats: 2)
            try await registry.join(room, Member(id: bo, name: "Bo"))
            try await room.start(by: ann)
            let code = await room.code
            await store.flush()

            let broken = Data(#"{"code": "\#(code)", "phase": {"warp": {}}}"#.utf8)
            try await SavedRace.query(on: app.db).filter(\.$id == code).set(\.$state, to: broken).update()

            #expect(try await RoomRegistry(store: store, directory: directory).restore() == 0)
            let record = try #require(try await RaceRecord.find(code, on: app.db))
            #expect(record.status == Room.Status.stopped.rawValue && record.endReason == .serverUpdate && record.endedAt != nil)
            #expect(try await directory.current(ann) == nil)
            #expect(try await directory.current(bo) == nil)
            #expect(try await SavedRace.find(code, on: app.db)?.state == broken)

            let after = RoomRegistry(store: store, directory: directory)
            #expect(try await after.restore() == 0)
            await #expect(throws: Abort.self) { try await after.room(code) }
            do {
                _ = try await after.room(code)
            } catch let error as Abort {
                #expect(error.status == .gone && error.reason.hasSuffix("was ended by a server update"))
            }
        }
    }

    @Test func aFinishedRaceThatNoLongerLoadsKeepsItsResult() async throws {
        try await withApp { app in
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let ann = Player(name: "Ann")
            try await ann.create(on: app.db)
            let room = try await RoomRegistry(store: store, directory: directory)
                .create(track: Tracks.oval, host: Member(id: ann.id!.uuidString, name: "Ann"), seats: 2)
            await store.flush()
            let code = await room.code
            try await RaceRecord.query(on: app.db).filter(\.$id == code).set(\.$status, to: Room.Status.finished.rawValue).update()
            try await SavedRace.query(on: app.db).filter(\.$id == code).set(\.$state, to: Data("[]".utf8)).update()

            #expect(try await RoomRegistry(store: store, directory: directory).restore() == 0)
            let record = try #require(try await RaceRecord.find(code, on: app.db))
            #expect(record.status == Room.Status.finished.rawValue && record.endReason == .serverUpdate)
        }
    }
}
