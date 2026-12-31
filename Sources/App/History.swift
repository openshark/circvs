import Fluent
import RaceEngine
import Vapor

/// One player's finished races, bets and seasons for /history. The page works out tallies itself so its filters apply to them.
struct HistoryView: Content, Equatable {
    struct Chariot: Content, Equatable {
        var name: String
        var faction: String
        var theme: ThemeTag?
        var place: Int?
        var fate: ChariotOutcome.Fate
        var buildCode: String?
        var mfToFinish: Int?
        var finalOrder: Int?
    }

    struct Bets: Content, Equatable {
        var placed: Int
        var won: Int
        var staked: Int
        var returned: Int
        /// Side bets this player made or took, and how many they won.
        var sideBets: Int
        var sideBetsWon: Int
    }

    struct Race: Content, Equatable {
        var code: String
        var ended: Date?
        var trackID: String?
        var track: String
        var ruleset: Ruleset?
        var byTheBook: Bool
        var season: UUID?
        var seasonName: String?
        /// The race's number in its season.
        var seasonRace: Int?
        /// Every chariot that started.
        var field: Int
        var turns: Int?
        var mine: [Chariot]
        /// Best place of this player's chariots.
        var place: Int?
        var won: Bool
        var winner: String?
        /// Season races only: net from bets, side bets and plots.
        var money: Int?
        var bets: Bets?
    }

    struct SeasonEntry: Content, Equatable {
        var id: UUID
        var name: String
        var status: Season.Status
        var stable: String
        var bettor: Bool
        var bankrupt: Bool
        var rank: Int
        var of: Int
        var coins: Int
        var starts: Int
        var wins: Int
        var racesRun: Int
        var racesPlanned: Int
    }

    /// nil for a visitor who has no player yet.
    var name: String?
    var guest: Bool
    var races: [Race]
    var seasons: [SeasonEntry]
}

enum History {
    static func view(for me: UUID, settings: SiteSettings = SiteSettings(), on db: any Database) async throws -> HistoryView {
        let player = try await Player.find(me, on: db)
        let identities = try await Identity.query(on: db).filter(\.$player.$id == me).filter(\.$kind != .guest).count()
        let passkeys = try await Passkey.query(on: db).filter(\.$player.$id == me).count()
        let claimed = identities + passkeys > 0

        let mine = try await RaceResult.query(on: db).filter(\.$player == me).all()
        let codes = Array(Set(mine.map(\.race)))
        let everyone = codes.isEmpty ? [] : try await RaceResult.query(on: db).filter(\.$race ~~ codes).all()
        let fields = Dictionary(grouping: everyone, by: \.race)
        let records = codes.isEmpty ? [:] : Dictionary(try await RaceRecord.query(on: db).filter(\.$id ~~ codes).all().map { ($0.id!, $0) },
                                                       uniquingKeysWith: { a, _ in a })
        let seasonRaces = codes.isEmpty ? [] : try await SeasonRace.query(on: db).filter(\.$race ~~ codes).all()
        let numbers = Dictionary(seasonRaces.map { ($0.race, $0.number) }, uniquingKeysWith: { a, _ in a })

        let id = me.uuidString
        let bets = codes.isEmpty ? [] : try await BetRecord.query(on: db).filter(\.$race ~~ codes).filter(\.$bettor == id).all()
        let sides = codes.isEmpty ? [] : try await SideBetRecord.query(on: db).filter(\.$race ~~ codes).group(.or) {
            $0.filter(\.$proposer == id).filter(\.$taker == id)
        }.all()
        let betsByRace = Dictionary(grouping: bets, by: \.race), sidesByRace = Dictionary(grouping: sides, by: \.race)

        let entries = try await SeasonEntrant.query(on: db).filter(\.$player == me).all()
        let seasonIDs = Set(entries.map(\.season)).union(mine.compactMap(\.season))
        let seasons = seasonIDs.isEmpty ? [] : try await Season.query(on: db).filter(\.$id ~~ Array(seasonIDs)).all()
        let seasonNames = Dictionary(seasons.map { ($0.id!, $0.name) }, uniquingKeysWith: { a, _ in a })

        let races = Dictionary(grouping: mine, by: \.race).map { code, rows -> HistoryView.Race in
            let field = fields[code] ?? rows
            let record = records[code]
            let first = rows[0]
            let place = rows.compactMap(\.place).min()
            let winner = field.first { $0.place == 1 }
            var betLine: HistoryView.Bets?
            let placed = betsByRace[code] ?? [], side = sidesByRace[code] ?? []
            if !placed.isEmpty || !side.isEmpty {
                let settled = side.filter { $0.result != "void" }
                betLine = .init(placed: placed.count, won: placed.filter { $0.payout > 0 }.count,
                                staked: placed.reduce(0) { $0 + $1.stake }, returned: placed.reduce(0) { $0 + $1.payout },
                                sideBets: settled.count,
                                sideBetsWon: settled.filter { $0.result == "proposer" ? $0.proposer == id : $0.taker == id }.count)
            }
            return HistoryView.Race(
                code: code, ended: first.endedAt ?? record?.endedAt, trackID: first.trackID,
                track: record?.track ?? first.trackID ?? "?", ruleset: first.ruleset, byTheBook: first.byTheBook ?? false,
                season: first.season, seasonName: first.season.flatMap { seasonNames[$0] }, seasonRace: numbers[code],
                field: field.count, turns: record?.lastTurn,
                mine: rows.sorted { ($0.place ?? .max, $0.name) < ($1.place ?? .max, $1.name) }
                    .map { .init(name: $0.name, faction: $0.faction, theme: Themes[$0.theme]?.tag, place: $0.place, fate: $0.fate, buildCode: $0.buildCode,
                                 mfToFinish: $0.mfToFinish, finalOrder: $0.finalOrder) },
                place: place, won: place == 1,
                winner: winner?.name,
                money: rows.compactMap(\.money).first, bets: betLine)
        }.sorted { ($0.ended ?? .distantPast, $0.code) > ($1.ended ?? .distantPast, $1.code) }

        var entered: [HistoryView.SeasonEntry] = []
        for season in seasons.sorted(by: { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) })
        where entries.contains(where: { $0.season == season.id }) {
            let view = try await Seasons.view(season, for: me, settings: settings, on: db)
            guard let at = view.standings.firstIndex(where: { $0.player == me }) else { continue }
            let standing = view.standings[at]
            entered.append(.init(id: view.id, name: view.name, status: view.status, stable: standing.stable, bettor: standing.bettor,
                                 bankrupt: standing.bankrupt, rank: at + 1, of: view.standings.count, coins: standing.coins,
                                 starts: standing.starts, wins: standing.wins, racesRun: view.racesRun, racesPlanned: view.racesPlanned))
        }
        return HistoryView(name: player?.name, guest: !claimed, races: races, seasons: entered)
    }
}

func historyRoutes(_ app: Application, registry: RoomRegistry) {
    app.grouped("api").grouped(GuestMiddleware()).get("me", "history") { req -> HistoryView in
        try await History.view(for: try req.player.requireID(), settings: registry.settings, on: req.db)
    }
    app.get("history") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "history.html") }
}
