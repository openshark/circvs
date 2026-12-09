import Fluent
import FluentSQL
import RaceEngine
import Vapor

final class RaceRecord: Model, @unchecked Sendable {
    static let schema = "races"

    @ID(custom: "id", generatedBy: .user) var id: String?
    @Field(key: "host_id") var host: UUID
    @Field(key: "status") var status: String
    @Field(key: "track") var track: String
    @Field(key: "seats") var seats: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @OptionalField(key: "started_at") var startedAt: Date?
    @OptionalField(key: "ended_at") var endedAt: Date?

    init() {}
}

final class RaceMembership: Model, @unchecked Sendable {
    static let schema = "race_members"

    @ID(key: .id) var id: UUID?
    @Field(key: "race_id") var race: String
    @Field(key: "player_id") var player: UUID
    @Field(key: "active") var active: Bool
    @Timestamp(key: "joined_at", on: .create) var joinedAt: Date?
    @OptionalField(key: "left_at") var leftAt: Date?

    init() {}

    init(race: String, player: UUID) {
        self.race = race
        self.player = player
        active = true
    }
}

struct CreateRaceRecords: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(RaceRecord.schema)
            .field("id", .string, .identifier(auto: false))
            .field("host_id", .uuid, .required, .references(Player.schema, .id))
            .field("status", .string, .required)
            .field("track", .string, .required)
            .field("seats", .int, .required)
            .field("created_at", .datetime)
            .field("started_at", .datetime)
            .field("ended_at", .datetime)
            .create()
        try await db.schema(RaceMembership.schema)
            .id()
            .field("race_id", .string, .required, .references(RaceRecord.schema, "id"))
            .field("player_id", .uuid, .required, .references(Player.schema, .id))
            .field("active", .bool, .required)
            .field("joined_at", .datetime)
            .field("left_at", .datetime)
            .create()
        // One race per player for now (lobby doc); multi-tabling later drops this index.
        try await (db as! any SQLDatabase)
            .raw("CREATE UNIQUE INDEX race_members_one_active ON race_members (player_id) WHERE active")
            .run()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceMembership.schema).delete()
        try await db.schema(RaceRecord.schema).delete()
    }
}

struct RaceSummary: Content, Equatable {
    var code: String
    var host: String
    var track: String
    var seats: Int
    var players: [String]
    var status: Room.Status
    var turn: Int?
    var created: Date
}

struct LobbyView: Content {
    var version: Int
    var yours: String?
    var open: [RaceSummary]
    var running: [RaceSummary]
}

/// Lobby rows and race membership in the database; the saved snapshot stays the source of truth for play.
struct RaceDirectory: Sendable {
    let db: any Database

    func current(_ player: PlayerID) async throws -> String? {
        guard let id = UUID(uuidString: player) else { return nil }
        return try await RaceMembership.query(on: db).filter(\.$player == id).filter(\.$active == true).first()?.race
    }

    func claim(_ player: PlayerID, race code: String) async throws {
        guard let id = UUID(uuidString: player) else { throw Abort(.badRequest) }
        if let other = try await current(player) {
            guard other == code else { throw Abort(.conflict, reason: "You're already in race \(other)") }
            return
        }
        do {
            try await RaceMembership(race: code, player: id).create(on: db)
        } catch let error as any DatabaseError where error.isConstraintFailure {
            throw Abort(.conflict, reason: "You're already in another race")
        }
    }

    func release(_ player: PlayerID, race code: String) async throws {
        guard let id = UUID(uuidString: player) else { return }
        try await RaceMembership.query(on: db).filter(\.$race == code).filter(\.$player == id).filter(\.$active == true)
            .set(\.$active, to: false).set(\.$leftAt, to: Date()).update()
    }

    func releaseAll(race code: String) async throws {
        try await RaceMembership.query(on: db).filter(\.$race == code).filter(\.$active == true)
            .set(\.$active, to: false).set(\.$leftAt, to: Date()).update()
    }

    func record(_ summary: RaceSummary, host: PlayerID) async throws {
        guard let hostID = UUID(uuidString: host) else { return }
        let row = try await RaceRecord.find(summary.code, on: db) ?? RaceRecord()
        row.id = summary.code
        row.host = hostID
        row.track = summary.track
        row.seats = summary.seats
        row.status = summary.status.rawValue
        if summary.status.started, row.startedAt == nil { row.startedAt = Date() }
        if summary.status.ended, row.endedAt == nil { row.endedAt = Date() }
        try await row.save(on: db)
    }
}
