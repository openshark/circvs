import Fluent
import FluentSQL
import RaceEngine
import Vapor

struct LeaderboardView: Content, Equatable {
    struct Row: Content, Equatable {
        /// A player's ID, or "bot:<preset>".
        var entrant: String
        var name: String
        var bot: Bool
        var you: Bool
        var races: Int
        var wins: Int
        var losses: Int
        var winRate: Double
        /// Season races only; nil with none.
        var money: Int?
    }

    var build: String?
    /// Every build code recorded so far.
    var builds: [String]
    var rows: [Row]
}

enum Leaderboard {
    private struct Line: Decodable {
        var pid: UUID?
        var bot: String?
        var races: Int
        var wins: Int
        var money: Int?
    }

    /// Signed-in players and bot presets; a guest sees their own row too. A race counts once per player, won if any of their chariots won.
    static func view(build: String?, for me: UUID, on db: any Database) async throws -> LeaderboardView {
        let sql = db as! any SQLDatabase
        let filter: SQLQueryString = build.map { " WHERE build_code = \(bind: $0)" } ?? ""
        let key = "CASE WHEN bot IS NULL THEN player_id END"
        // Postgres sums BIGINT columns to NUMERIC, which won't decode as Int.
        let query: SQLQueryString = """
            SELECT pid, bot, COUNT(*) AS races, CAST(SUM(won) AS BIGINT) AS wins, CAST(SUM(money) AS BIGINT) AS money
            FROM (SELECT race_id, \(unsafeRaw: key) AS pid, bot, MAX(CASE WHEN place = 1 THEN 1 ELSE 0 END) AS won,
                         CAST(SUM(money) AS BIGINT) AS money
                  FROM race_results
            """ + filter + """
             GROUP BY race_id, \(unsafeRaw: key), bot) AS per_race
            GROUP BY pid, bot
            """
        let lines = try await sql.raw(query).all(decoding: Line.self)
        let builds = try await sql.raw("SELECT DISTINCT build_code FROM race_results WHERE build_code IS NOT NULL ORDER BY build_code")
            .all().map { try $0.decode(column: "build_code", as: String.self) }

        let ids = lines.compactMap(\.pid)
        let names = Dictionary(try await Player.query(on: db).filter(\.$id ~~ ids).all().map { ($0.id!, $0.name) }, uniquingKeysWith: { a, _ in a })
        let claimed = Set(try await Identity.query(on: db).filter(\.$player.$id ~~ ids).filter(\.$kind != .guest).all().map(\.$player.id))
            .union(try await Passkey.query(on: db).filter(\.$player.$id ~~ ids).all().map(\.$player.id))
        let rows = lines.compactMap { line -> LeaderboardView.Row? in
            let row = { (entrant: String, name: String, bot: Bool, you: Bool) in
                LeaderboardView.Row(entrant: entrant, name: name, bot: bot, you: you, races: line.races, wins: line.wins,
                                    losses: line.races - line.wins, winRate: line.races == 0 ? 0 : Double(line.wins) / Double(line.races),
                                    money: line.money)
            }
            if let bot = line.bot.flatMap(BotKind.init(rawValue:)) { return row("bot:\(bot.rawValue)", "\(bot.name) bot", true, false) }
            guard let pid = line.pid, claimed.contains(pid) || pid == me else { return nil }
            return row(pid.uuidString, names[pid] ?? "?", false, pid == me)
        }
        return LeaderboardView(build: build, builds: builds, rows: rows.sorted {
            ($1.wins, $1.winRate, $1.races, $0.name) < ($0.wins, $0.winRate, $0.races, $1.name)
        })
    }
}

func leaderboardRoutes(_ app: Application) {
    app.grouped("api").grouped(GuestMiddleware()).get("leaderboard") { req -> LeaderboardView in
        let build = try req.query.get(String?.self, at: "build").flatMap { $0.isEmpty ? nil : $0 }
        if let build, Preparation(buildCode: build) == nil { throw Abort(.badRequest, reason: "No such build code") }
        return try await Leaderboard.view(build: build, for: try req.player.requireID(), on: req.db)
    }
    app.get("leaderboard") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "leaderboard.html") }
}
