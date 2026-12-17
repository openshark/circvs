import Fluent
import Foundation
import NIOConcurrencyHelpers

final class SavedRace: Model, @unchecked Sendable {
    static let schema = "saved_races"

    enum Kind: String, Codable {
        case room, demo
    }

    /// Room code, or the player ID for a demo race.
    @ID(custom: "id", generatedBy: .user) var id: String?
    @Enum(key: "kind") var kind: Kind
    @Field(key: "state") var state: Data
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(id: String, kind: Kind, state: Data) {
        self.id = id
        self.kind = kind
        self.state = state
    }
}

struct CreateSavedRaces: AsyncMigration {
    func prepare(on db: Database) async throws {
        let kind = try await db.enum("saved_race_kind").case("room").case("demo").create()
        try await db.schema(SavedRace.schema)
            .field("id", .string, .identifier(auto: false))
            .field("kind", kind, .required)
            .field("state", .data, .required)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(SavedRace.schema).delete()
        try await db.enum("saved_race_kind").delete()
    }
}

/// Races live in memory and are written behind after every change, so a restart or deploy
/// resumes them. Writes are queued and drained one at a time: only the latest state per race lands.
actor RaceStore {
    private let db: Database
    /// nil data deletes the row.
    private var pending: [String: (SavedRace.Kind, Data?)] = [:]
    /// Save tasks can start out of order; an older version never replaces a newer one.
    private var latest: [String: Int] = [:]
    private var draining = false
    /// Saves are handed over in unstructured tasks; flush waits for those not yet enqueued too.
    private nonisolated let handing = NIOLockedValueBox(0)

    init(db: Database) {
        self.db = db
    }

    nonisolated func save(_ id: String, kind: SavedRace.Kind, version: Int, state: some Encodable & Sendable) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        hand { await self.enqueue(id, kind: kind, version: version, data: data) }
    }

    nonisolated func delete(_ id: String) {
        hand { await self.enqueue(id, kind: .room, version: .max, data: nil) }
    }

    private nonisolated func hand(_ body: @escaping @Sendable () async -> Void) {
        handing.withLockedValue { $0 += 1 }
        Task {
            await body()
            handing.withLockedValue { $0 -= 1 }
        }
    }

    private func enqueue(_ id: String, kind: SavedRace.Kind, version: Int, data: Data?) async {
        guard version > latest[id, default: -1] else { return }
        latest[id] = version
        pending[id] = (kind, data)
        guard !draining else { return }
        draining = true
        while let (id, (kind, data)) = pending.first {
            pending[id] = nil
            do {
                guard let data else {
                    try await SavedRace.query(on: db).filter(\.$id == id).delete()
                    continue
                }
                if let row = try await SavedRace.find(id, on: db) {
                    row.state = data
                    try await row.update(on: db)
                } else {
                    try await SavedRace(id: id, kind: kind, state: data).create(on: db)
                }
            } catch {
                db.logger.error("Saving race \(id) failed: \(error)")
            }
        }
        draining = false
    }

    /// Ensures every queued write has landed (tests, shutdown). With a limit, gives up after it.
    func flush(within limit: Duration? = nil) async {
        let deadline = limit.map { ContinuousClock.now + $0 }
        while draining || !pending.isEmpty || handing.withLockedValue({ $0 }) > 0 {
            if let deadline, ContinuousClock.now >= deadline {
                db.logger.error("Stopped waiting for race saves")
                return
            }
            await Task.yield()
        }
    }

    func load(_ id: String) async throws -> Data? {
        if let (_, data) = pending[id] { return data }
        return try await SavedRace.find(id, on: db)?.state
    }

    func load(_ kind: SavedRace.Kind) async throws -> [(String, Data)] {
        try await SavedRace.query(on: db).filter(\.$kind == kind).all().compactMap { row in row.id.map { ($0, row.state) } }
    }
}
