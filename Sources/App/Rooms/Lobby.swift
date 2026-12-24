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
    /// Each member's player ID, or "bot:<preset>", as in race_results.
    @OptionalField(key: "players") var players: [String]?
    /// The winning chariot's owner, in the form of `players`.
    @OptionalField(key: "winner") var winner: String?
    @OptionalField(key: "last_turn") var lastTurn: Int?
    @OptionalField(key: "end_reason") var endReason: RaceEndReason?
    /// A private race: left out of the lobby's recent races.
    @OptionalField(key: "private") var isPrivate: Bool?
    /// The kind of race, for the lobby's recent results; nil on races from before these were recorded.
    @OptionalField(key: "ruleset") var ruleset: Ruleset?
    @OptionalField(key: "optionals") var optionals: [String]?
    @OptionalField(key: "by_the_book") var byTheBook: Bool?
    /// A mulligan was taken: the race has no result rows and is left out of the lobby's recent races.
    @OptionalField(key: "mulligan") var mulligan: Bool?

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
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceMembership.schema).delete()
        try await db.schema(RaceRecord.schema).delete()
    }
}

/// Players may be in several races at once.
struct DropOneRacePerPlayer: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await (db as! any SQLDatabase).raw("DROP INDEX IF EXISTS race_members_one_active").run()
    }

    func revert(on db: Database) async throws {}
}

struct AddRaceResults: AsyncMigration {
    func prepare(on db: Database) async throws {
        // SQLite adds one column per ALTER.
        try await db.schema(RaceRecord.schema).field("players", .array(of: .string)).update()
        try await db.schema(RaceRecord.schema).field("winner", .string).update()
        try await db.schema(RaceRecord.schema).field("last_turn", .int).update()
    }

    func revert(on db: Database) async throws {
        for field: FieldKey in ["players", "winner", "last_turn"] { try await db.schema(RaceRecord.schema).deleteField(field).update() }
    }
}

enum RaceEndReason: String, Codable {
    case serverUpdate
}

struct AddRaceEndReason: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(RaceRecord.schema).field("end_reason", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceRecord.schema).deleteField("end_reason").update()
    }
}

struct AddRacePrivacy: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(RaceRecord.schema).field("private", .bool).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceRecord.schema).deleteField("private").update()
    }
}

struct AddRaceKind: AsyncMigration {
    func prepare(on db: Database) async throws {
        // SQLite adds one column per ALTER.
        try await db.schema(RaceRecord.schema).field("ruleset", .string).update()
        try await db.schema(RaceRecord.schema).field("optionals", .array(of: .string)).update()
        try await db.schema(RaceRecord.schema).field("by_the_book", .bool).update()
    }

    func revert(on db: Database) async throws {
        for field: FieldKey in ["ruleset", "optionals", "by_the_book"] { try await db.schema(RaceRecord.schema).deleteField(field).update() }
    }
}

struct AddRaceMulligan: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(RaceRecord.schema).field("mulligan", .bool).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceRecord.schema).deleteField("mulligan").update()
    }
}

struct RaceSummary: Content, Equatable {
    var code: String
    var host: String
    var track: String
    var trackID: String? = nil
    var seats: Int
    var players: [String]
    var entrants: [String]
    var status: Room.Status
    var turn: Int?
    var created: Date
    var winner: String?
    var winnerEntrant: String?
    var rules: RaceRules
    /// Set once the race is finished.
    var results: [Placing]? = nil
    var bets: [PlacedBet]? = nil
    var sideBets: [SideBet]? = nil
    var plots: [PlayerID: Plot]? = nil
    var paused: Bool? = nil
    /// Mulligans taken; with any, the race doesn't count.
    var mulligans: Int? = nil
}

struct Placing: Content, Equatable {
    var entrant: String
    /// nil for bots.
    var player: PlayerID?
    var name: String
    var faction: Faction
    var place: Int?
    var fate: ChariotOutcome.Fate
    var halfLaps: Int
    var state: ChariotOutcome.State
    var margin: Int?
    /// What the chariot was built from: its own preparation, or the one its stable entry was bought with.
    var preparation: Preparation? = nil
    /// A bot driving for itself, not one standing in for a player who left.
    var bot: BotKind? = nil
    var theme: String? = nil
    /// Fewest MFs still needed to finish, for a chariot running at the end.
    var mfToFinish: Int? = nil
    /// Position in the final order, running chariots after the finishers; only `place` scores.
    var finalOrder: Int? = nil
}

struct PastRace: Content {
    var code: String
    var players: [String]
    var entrants: [String]
    var status: Room.Status
    var winner: String?
    var turn: Int?
    var ended: Date?
    var track: String
    /// nil when it wasn't recorded: an older race that was stopped.
    var ruleset: Ruleset?
    /// Optional rules in play, sorted; nil when they weren't recorded.
    var optionals: [String]?
    var byTheBook: Bool?
}

/// One of the viewer's own races, and what it waits on from them.
struct YourRace: Content, Equatable {
    enum Need: String, Codable { case build, bets, orders, move, next }
    var code: String
    var track: String
    var hosting: Bool
    var status: Room.Status
    var turn: Int?
    var need: Need?
    var paused: Bool?
    /// Ended from the season's page, not by the race's own host.
    var season: Bool?
    var rules: RaceRules
}

struct LobbyView: Content {
    var version: Int
    var yours: [YourRace]
    var open: [RaceSummary]
    var running: [RaceSummary]
    var recent: [PastRace]
}

/// Lobby rows and race membership in the database; the saved snapshot stays the source of truth for play.
struct RaceDirectory: Sendable {
    let db: any Database

    /// The player's live races, oldest first.
    func races(of player: PlayerID) async throws -> [String] {
        guard let id = UUID(uuidString: player) else { return [] }
        return try await RaceMembership.query(on: db).filter(\.$player == id).filter(\.$active == true)
            .sort(\.$joinedAt).all().map(\.race)
    }

    func current(_ player: PlayerID) async throws -> String? {
        try await races(of: player).first
    }

    func isIn(_ player: PlayerID, race code: String) async throws -> Bool {
        try await races(of: player).contains(code)
    }

    func claim(_ player: PlayerID, race code: String) async throws {
        guard let id = UUID(uuidString: player) else { throw Abort(.badRequest) }
        guard try await !isIn(player, race: code) else { return }
        try await RaceMembership(race: code, player: id).create(on: db)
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

    func markStopped(race code: String) async throws {
        try await RaceRecord.query(on: db).filter(\.$id == code)
            .set(\.$status, to: Room.Status.stopped.rawValue).set(\.$endedAt, to: Date()).update()
    }

    func recent(limit: Int = 10) async throws -> [PastRace] {
        let ended = [Room.Status.finished, .stopped].map(\.rawValue)
        let rows = try await RaceRecord.query(on: db).filter(\.$status ~~ ended)
            .group(.or) { $0.filter(\.$isPrivate == nil).filter(\.$isPrivate == false) }
            .group(.or) { $0.filter(\.$mulligan == nil).filter(\.$mulligan == false) }
            .sort(\.$endedAt, .descending).limit(limit).all()
        let names = try await names(of: Set(rows.flatMap { $0.players ?? [] }))
        let winners = try await winners(of: rows.compactMap { $0.winner == nil ? nil : $0.id })
        let raced = try await botNames(of: rows.compactMap(\.id))
        let older = try await kinds(of: rows.filter { $0.ruleset == nil }.compactMap(\.id))
        return rows.map { row in
            var bots = row.id.flatMap { raced[$0] } ?? [:]
            let players = (row.players ?? []).map { entrant in
                bots[entrant]?.isEmpty == false ? bots[entrant]!.removeFirst() : names[entrant] ?? "?"
            }
            return PastRace(code: row.id ?? "", players: players,
                     entrants: row.players ?? [], status: Room.Status(rawValue: row.status) ?? .stopped,
                     winner: row.id.flatMap { winners[$0] } ?? row.winner.map { names[$0] ?? "?" }, turn: row.lastTurn, ended: row.endedAt,
                     track: row.track, ruleset: row.ruleset ?? row.id.flatMap { older[$0]?.ruleset }, optionals: row.optionals,
                     byTheBook: row.byTheBook ?? row.id.flatMap { older[$0]?.byTheBook })
        }
    }

    /// Display names for entrant IDs: a player's current name, or the bot preset's.
    func names(of entrants: Set<String>) async throws -> [String: String] {
        var names: [String: String] = [:]
        for entrant in entrants where entrant.hasPrefix("bot:") {
            names[entrant] = BotKind(rawValue: String(entrant.dropFirst(4))).map { "\($0.name) bot" }
        }
        let ids = entrants.compactMap(UUID.init(uuidString:))
        if !ids.isEmpty {
            for player in try await Player.query(on: db).filter(\.$id ~~ ids).all() { names[player.id!.uuidString] = player.name }
        }
        return names
    }

    /// By race and entrant: two bots of a type share an entrant.
    private func botNames(of races: [String]) async throws -> [String: [String: [String]]] {
        guard !races.isEmpty else { return [:] }
        var found: [String: [String: [String]]] = [:]
        for row in try await RaceResult.query(on: db).filter(\.$race ~~ races).filter(\.$bot != nil).all() where row.entrant.hasPrefix("bot:") {
            if found[row.race]?[row.entrant]?.contains(row.name) != true { found[row.race, default: [:]][row.entrant, default: []].append(row.name) }
        }
        return found
    }

    /// What race_results say about races recorded before the race's own row kept its kind.
    private func kinds(of races: [String]) async throws -> [String: RaceResult] {
        guard !races.isEmpty else { return [:] }
        let rows = try await RaceResult.query(on: db).filter(\.$race ~~ races).all()
        return Dictionary(rows.map { ($0.race, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// The winning chariot of each finished race, as "name (faction)".
    func winners(of races: [String]) async throws -> [String: String] {
        guard !races.isEmpty else { return [:] }
        let rows = try await RaceResult.query(on: db).filter(\.$race ~~ races).filter(\.$place == 1).all()
        return Dictionary(rows.map { ($0.race, "\($0.name) (\($0.faction))") }, uniquingKeysWith: { a, _ in a })
    }

    /// Stopped races, and races a server update ended, stay saved for inspection but are never reloaded.
    func notRestorable() async throws -> Set<String> {
        let rows = try await RaceRecord.query(on: db).group(.or) {
            $0.filter(\.$status == Room.Status.stopped.rawValue).filter(\.$endReason != nil)
        }.all()
        return Set(rows.compactMap(\.id))
    }

    /// A finished race keeps its result; anything still running is stopped.
    func endByUpdate(race code: String) async throws {
        if let row = try await RaceRecord.find(code, on: db) {
            row.endReason = .serverUpdate
            if !(Room.Status(rawValue: row.status)?.ended ?? false) { row.status = Room.Status.stopped.rawValue }
            if row.endedAt == nil { row.endedAt = Date() }
            try await row.update(on: db)
        }
        try await releaseAll(race: code)
    }

    func endedByUpdate(race code: String) async throws -> Bool {
        try await RaceRecord.find(code, on: db)?.endReason == .serverUpdate
    }

    /// Each player's net from the race's ledger, on their first row only, so a sum over rows counts it once.
    private func recordMoney(_ rows: [RaceResult], race code: String) async throws {
        var net: [UUID: Int] = [:]
        for t in try await CoinTransaction.query(on: db).filter(\.$race == code).all() { net[t.player, default: 0] += t.amount }
        var done: Set<UUID> = []
        for row in rows {
            guard let player = row.player, done.insert(player).inserted else { continue }
            row.money = net[player] ?? 0
            try await row.update(on: db)
        }
    }

    func record(_ summary: RaceSummary, host: PlayerID) async throws {
        guard let hostID = UUID(uuidString: host) else { return }
        let row = try await RaceRecord.find(summary.code, on: db) ?? RaceRecord()
        let old = row.$status.value.flatMap(Room.Status.init(rawValue:))
        // A summary written late (queued before the race ended) must not reopen it. `endedAt` is set before the status.
        if old?.ended == true || row.endedAt != nil, !summary.status.ended { return }
        row.id = summary.code
        row.host = hostID
        row.track = summary.track
        row.seats = summary.seats
        row.isPrivate = summary.rules.isPrivate ? true : nil
        row.ruleset = summary.rules.ruleset
        row.optionals = summary.rules.optionals.map(\.rawValue).sorted()
        row.byTheBook = summary.rules.byTheBook
        // ttt (2026-12-24): a race with a mulligan stays out of history and standings, which are read from the result rows.
        let counts = summary.mulligans == nil
        row.mulligan = counts ? nil : true
        let settling = counts && summary.status == .finished && old != .finished
        row.status = (settling ? Room.Status.racing : summary.status).rawValue
        row.players = summary.entrants
        row.winner = summary.winnerEntrant
        row.lastTurn = summary.turn
        if summary.status.started, row.startedAt == nil { row.startedAt = Date() }
        if summary.status.ended, row.endedAt == nil { row.endedAt = Date() }
        try await row.save(on: db)
        if counts, summary.status == .finished, let results = summary.results {
            // A finished race is recorded again when its summary changes; its chariots raced once.
            if try await RaceResult.query(on: db).filter(\.$race == summary.code).count() == 0 {
                try await Stables.writeBack(results, on: db)
            }
            try await RaceResult.query(on: db).filter(\.$race == summary.code).delete()
            let rows = results.map { RaceResult(summary, placing: $0, ended: row.endedAt) }
            for result in rows { try await result.create(on: db) }
            let standings = results.filter { $0.place != nil }.sorted { $0.place! < $1.place! }.map(\.faction)
            try await Bookmaker.record(summary.bets ?? [], race: summary.code, season: summary.rules.season, standings: standings, on: db)
            try await SideBook.record(summary.sideBets ?? [], race: summary.code, season: summary.rules.season, standings: standings, on: db)
            try await Plots.record(summary.plots ?? [:], race: summary.code, season: summary.rules.season, on: db)
            if summary.rules.season != nil { try await recordMoney(rows, race: summary.code) }
            if let season = summary.rules.season, let number = try await SeasonRace.query(on: db).filter(\.$race == summary.code).first()?.number {
                try await Loans.collect(season: season, upTo: number, on: db)
            }
            // Last: an ended race reopens purchases and loans, which must not spend stakes still to be posted.
            if settling {
                row.status = summary.status.rawValue
                try await row.update(on: db)
            }
        }
    }
}
