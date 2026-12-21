import Fluent
import RaceEngine
import Vapor

/// The Campaign Game's racing season (20): races run one after another by the same entrants.
final class Season: Model, @unchecked Sendable {
    static let schema = "seasons"
    /// 20.2
    static let bookLength = 10

    enum Status: String, Codable {
        case forming, running, finished
    }

    @ID(key: .id) var id: UUID?
    @Field(key: "host_id") var host: UUID
    @Field(key: "name") var name: String
    @Field(key: "status") var status: Status
    @Field(key: "races_planned") var racesPlanned: Int
    /// Bot rivals the host asked for; as many as there is room for join with the first race.
    @Field(key: "bots") var bots: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    /// Issue 294: left out of season lists, its races out of the lobby; players join only with the invite link.
    @OptionalField(key: "private") var isPrivate: Bool?
    /// A private season's invite token: the link is /s/<id>?invite=<token>.
    @OptionalField(key: "invite") var invite: String?

    init() {}

    init(host: UUID, name: String, racesPlanned: Int, bots: Int = 0, isPrivate: Bool = false) {
        self.host = host
        self.name = name
        status = .forming
        self.racesPlanned = racesPlanned
        self.bots = bots
        self.isPrivate = isPrivate ? true : nil
        invite = isPrivate ? Room.newInvite() : nil
    }

    var privateSeason: Bool { isPrivate == true }
}

struct AddSeasonPrivacy: AsyncMigration {
    func prepare(on db: Database) async throws {
        // SQLite adds one column per ALTER.
        try await db.schema(Season.schema).field("private", .bool).update()
        try await db.schema(Season.schema).field("invite", .string).update()
    }

    func revert(on db: Database) async throws {
        for field: FieldKey in ["private", "invite"] { try await db.schema(Season.schema).deleteField(field).update() }
    }
}

final class SeasonEntrant: Model, @unchecked Sendable {
    static let schema = "season_entrants"

    @ID(key: .id) var id: UUID?
    @Field(key: "season_id") var season: UUID
    @Field(key: "player_id") var player: UUID
    /// 26.5: bets with a purse but races no chariots.
    @Field(key: "bettor") var bettor: Bool
    /// 21.2: out of the season after defaulting on a loan.
    @Field(key: "bankrupt") var bankrupt: Bool
    @Timestamp(key: "joined_at", on: .create) var joinedAt: Date?

    init() {}

    init(season: UUID, player: UUID, bettor: Bool = false) {
        self.season = season
        self.player = player
        self.bettor = bettor
        bankrupt = false
    }
}

final class SeasonRace: Model, @unchecked Sendable {
    static let schema = "season_races"

    @ID(key: .id) var id: UUID?
    @Field(key: "season_id") var season: UUID
    @Field(key: "number") var number: Int
    @Field(key: "race_id") var race: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(season: UUID, number: Int, race: String) {
        self.season = season
        self.number = number
        self.race = race
    }
}

struct CreateSeasons: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Season.schema)
            .id()
            .field("host_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("status", .string, .required)
            .field("races_planned", .int, .required)
            .field("created_at", .datetime)
            .create()
        try await db.schema(SeasonEntrant.schema)
            .id()
            .field("season_id", .uuid, .required, .references(Season.schema, .id, onDelete: .cascade))
            .field("player_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("joined_at", .datetime)
            .unique(on: "season_id", "player_id")
            .create()
        try await db.schema(SeasonRace.schema)
            .id()
            .field("season_id", .uuid, .required, .references(Season.schema, .id, onDelete: .cascade))
            .field("number", .int, .required)
            .field("race_id", .string, .required, .references(RaceRecord.schema, "id"))
            .field("created_at", .datetime)
            .unique(on: "season_id", "number")
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(SeasonRace.schema).delete()
        try await db.schema(SeasonEntrant.schema).delete()
        try await db.schema(Season.schema).delete()
    }
}

struct AddSeasonBettors: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(SeasonEntrant.schema).field("bettor", .bool, .required, .sql(.default(false))).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(SeasonEntrant.schema).deleteField("bettor").update()
    }
}

struct JoinSeasonRequest: Content {
    var bettor: Bool?
    /// A private season's invite token, from the invite link.
    var invite: String?
}

struct RemoveEntrantRequest: Content {
    var player: UUID
}

struct SeasonView: Content, Equatable {
    struct Standing: Content, Equatable {
        var player: UUID
        var name: String
        var bot: BotKind?
        var temper: BotTemper?
        var theme: ThemeTag?
        var stable: String
        var bettor: Bool
        var bankrupt: Bool
        var coins: Int
        /// Chariots fit to race now.
        var ready: Int
        var starts: Int
        var wins: Int
        /// 2nd to 4th (20.4).
        var placed: Int
        var points: Int
    }

    struct Race: Content, Equatable {
        enum Status: String, Content { case live, finished, void }
        var number: Int
        var code: String
        var status: Status
        var winner: String?
    }

    var id: UUID
    var name: String
    var host: UUID
    var hostName: String
    var status: Season.Status
    var racesPlanned: Int
    var racesRun: Int
    var bots: Int
    /// Ranked: coins, then points, then wins; the disqualified last (21.2).
    var standings: [Standing]
    var schedule: [Race]
    var joined: Bool
    var live: String?
    /// Seconds until any player in the season may start the next race, 0 once they may; nil when there's none to start.
    var othersStartIn: Double?
    var isPrivate: Bool = false
    /// A private season's invite token, for its host and entrants only.
    var invite: String? = nil
}

struct SeasonHostRequest: Content {
    var to: UUID
}

struct SeasonSummary: Content, Equatable {
    var id: UUID
    var name: String
    var hostName: String
    var status: Season.Status
    var entrants: Int
    var racesPlanned: Int
    var racesRun: Int
    /// The asking player is an entrant (with a stable or as a bettor).
    var joined: Bool
    var hosting: Bool
    /// Code of the season race that is on now, if any.
    var live: String?
    var isPrivate: Bool = false
}

struct CreateSeasonRequest: Content {
    var name: String?
    var races: Int?
    /// Bot rivals; nil fills the lanes.
    var bots: Int?
    /// Invite only, fixed at creation.
    var isPrivate: Bool?
}

enum Seasons {
    /// Standings points, the tie-break on coins: the place values of the Experience Point Chart (23.1).
    static let placePoints = [1: 14, 2: 8, 3: 4, 4: 1]

    static func find(_ id: UUID?, on db: any Database) async throws -> Season {
        guard let id, let season = try await Season.find(id, on: db) else { throw Abort(.notFound, reason: "No such season") }
        return season
    }

    static func defaultName(host: String) -> String { "\(host)'s season" }

    static func create(by player: Player, _ request: CreateSeasonRequest, forming: Int = 0, on db: any Database) async throws -> Season {
        let name = request.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard name.fits(40) else { throw Abort(.badRequest, reason: "Season names are up to 40 characters") }
        let races = request.races ?? Season.bookLength
        guard (1...Season.bookLength).contains(races) else { throw Abort(.badRequest, reason: "1 to \(Season.bookLength) races") }
        let bots = request.bots ?? SeasonBots.most
        guard (0...SeasonBots.most).contains(bots) else { throw Abort(.badRequest, reason: "Up to \(SeasonBots.most) bots") }
        if forming > 0, try await Season.query(on: db).filter(\.$host == player.requireID()).filter(\.$status == .forming).count() >= forming {
            throw Abort(.conflict, reason: "You already host \(forming) seasons that haven't started. Start one first.")
        }
        let season = Season(host: try player.requireID(), name: name.isEmpty ? defaultName(host: player.name) : name, racesPlanned: races, bots: bots,
                            isPrivate: request.isPrivate ?? false)
        try await season.create(on: db)
        try await join(season, player, on: db)
        return season
    }

    /// Entrants join before the first race, each with a fresh stable and purse for this season (20.1);
    /// a bettor gets the purse alone (26.5).
    static func join(_ season: Season, _ player: Player, bettor: Bool = false, stable: CreateStableRequest = .init(),
                     on db: any Database) async throws {
        let id = try player.requireID(), seasonID = try season.requireID()
        try await Ledger.locking([id], on: db) { db in
            guard try await SeasonEntrant.query(on: db).filter(\.$season == seasonID).filter(\.$player == id).count() == 0 else { return }
            guard season.status == .forming else { throw Abort(.conflict, reason: "This season has already started") }
            try await SeasonEntrant(season: seasonID, player: id, bettor: bettor).create(on: db)
            if bettor {
                try await Ledger.post(.starting, Stable.startingCoins, to: id, season: seasonID, reference: "bettor", on: db)
            } else {
                _ = try await Stables.create(for: player, season: seasonID, stable, on: db)
            }
        }
    }

    /// A private season takes new entrants only with its invite token; anyone already in may come back.
    static func admits(_ season: Season, _ player: UUID, invite token: String?, on db: any Database) async throws -> Bool {
        guard season.privateSeason, season.host != player else { return true }
        if try await SeasonEntrant.query(on: db).filter(\.$season == season.requireID()).filter(\.$player == player).count() > 0 { return true }
        guard let invite = season.invite, let token else { return false }
        let a = Array(invite.utf8), b = Array(token.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// The host replaces a private season's invite link; the old one stops working, and everyone in stays.
    static func resetInvite(_ season: Season, by player: UUID, on db: any Database) async throws {
        guard season.privateSeason else { throw Abort(.conflict, reason: "Only a private season has an invite link") }
        guard season.host == player else { throw Abort(.forbidden, reason: "Only the host can make a new invite link") }
        guard season.status != .finished else { throw Abort(.conflict, reason: "The season is over") }
        season.invite = Room.newInvite()
        try await season.update(on: db)
    }

    /// Before the first race, the host takes a player out: their stable, purse and open loan offers go with them.
    /// They could join again with the invite link unless the host makes a new one.
    static func remove(_ player: UUID, from season: Season, by host: UUID, on db: any Database) async throws {
        let id = try season.requireID()
        guard season.host == host else { throw Abort(.forbidden, reason: "Only the host can remove a player") }
        guard player != host else { throw Abort(.badRequest, reason: "Hand the season over before leaving it") }
        guard season.status == .forming else { throw Abort(.conflict, reason: "Players can only be removed before the first race") }
        try await Ledger.locking([player], on: db) { db in
            guard try await SeasonEntrant.query(on: db).filter(\.$season == id).filter(\.$player == player).count() > 0 else {
                throw Abort(.notFound, reason: "Not a player in this season")
            }
            let loans = try await Loan.query(on: db).filter(\.$season == id).filter(\.$state ~~ [.active, .repaid, .defaulted])
                .group(.or) { $0.filter(\.$lender == player).filter(\.$borrower == player) }.count()
            guard loans == 0 else { throw Abort(.conflict, reason: "They have a loan in this season, so they can't be removed") }
            try await Loan.query(on: db).filter(\.$season == id).filter(\.$state == .offered)
                .group(.or) { $0.filter(\.$lender == player).filter(\.$borrower == player) }.set(\.$state, to: .withdrawn).update()
            try await CoinTransaction.query(on: db).filter(\.$player == player).filter(\.$season == id).delete()
            let stables = try await Stable.query(on: db).filter(\.$player == player).filter(\.$season == id).all().compactMap(\.id)
            try await StableEntry.query(on: db).filter(\.$stable.$id ~~ stables).delete()
            try await Logo.query(on: db).filter(\.$stable ~~ stables).delete()
            try await Stable.query(on: db).filter(\.$id ~~ stables).delete()
            try await SeasonEntrant.query(on: db).filter(\.$season == id).filter(\.$player == player).delete()
        }
    }

    static func view(_ season: Season, for me: UUID, settings: SiteSettings = SiteSettings(), on db: any Database) async throws -> SeasonView {
        let seasonID = try season.requireID()
        let entrants = try await SeasonEntrant.query(on: db).filter(\.$season == seasonID).sort(\.$joinedAt).all()
        let ids: [UUID] = entrants.map(\.player) + [season.host]
        let players = try await Player.query(on: db).filter(\.$id ~~ ids).all()
        var names: [UUID: String] = [:]
        for p in players { if let id = p.id { names[id] = p.name } }
        let bots = Dictionary(players.compactMap { p in p.bot.flatMap { bot in p.id.map { ($0, bot) } } }, uniquingKeysWith: { a, _ in a })
        let tempers = Dictionary(players.compactMap { p in p.botTemper.flatMap { t in p.id.map { ($0, t) } } }, uniquingKeysWith: { a, _ in a })
        let themes = Dictionary(players.compactMap { p in p.theme.flatMap { theme in p.id.map { ($0, theme) } } }, uniquingKeysWith: { a, _ in a })
        let races = try await SeasonRace.query(on: db).filter(\.$season == seasonID).sort(\.$number).all()
        let records = try await RaceRecord.query(on: db).filter(\.$id ~~ races.map(\.race)).all()
        let byCode = Dictionary(records.compactMap { r in r.id.map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
        let winners = try await RaceDirectory(db: db).winners(of: records.filter { $0.status == Room.Status.finished.rawValue }.compactMap(\.id))
        let schedule = races.map { race -> SeasonView.Race in
            let record = byCode[race.race]
            let status: SeasonView.Race.Status = switch record.flatMap({ Room.Status(rawValue: $0.status) }) {
            case .finished: .finished
            case .open, .setup, .racing: .live
            default: .void
            }
            return .init(number: race.number, code: race.race, status: status, winner: status == .finished ? winners[race.race] : nil)
        }
        let counted = schedule.filter { $0.status == .finished }.map(\.code)
        let results = counted.isEmpty ? [] : try await RaceResult.query(on: db).filter(\.$race ~~ counted).all()

        var standings: [SeasonView.Standing] = []
        for entrant in entrants {
            let stable = try await Stables.find(of: entrant.player, season: seasonID, on: db)
            let coins = try await Ledger.balance(of: entrant.player, season: seasonID, on: db)
            let mine = results.filter { $0.player == entrant.player }
            let places: [Int] = mine.compactMap(\.place)
            let ready: Int = stable?.entries.filter { !$0.outOfAction }.count ?? 0
            let points: Int = places.map { placePoints[$0] ?? 0 }.reduce(0, +)
            standings.append(SeasonView.Standing(
                player: entrant.player, name: names[entrant.player] ?? "?", bot: bots[entrant.player], temper: tempers[entrant.player], theme: stable.flatMap { Themes[$0.theme ?? themes[entrant.player]]?.tag }, stable: stable?.name ?? "", bettor: entrant.bettor, bankrupt: entrant.bankrupt, coins: coins,
                ready: ready, starts: mine.count, wins: places.filter { $0 == 1 }.count,
                placed: places.filter { (2...4).contains($0) }.count, points: points))
        }
        standings.sort { a, b in
            if a.bankrupt != b.bankrupt { return !a.bankrupt }
            if a.coins != b.coins { return a.coins > b.coins }
            if a.points != b.points { return a.points > b.points }
            if a.wins != b.wins { return a.wins > b.wins }
            return a.name < b.name
        }

        let live = schedule.last { $0.status == .live }?.code
        if season.status != .finished, counted.count >= season.racesPlanned, live == nil {
            try await Loans.collect(season: seasonID, upTo: .max, on: db)
            season.status = .finished
            try await season.update(on: db)
        }
        let now = Date()
        var othersStartIn: Double?
        if season.status != .finished, live == nil {
            let from = races.last.map { (byCode[$0.race]?.endedAt ?? $0.createdAt ?? now).addingTimeInterval(settings.seconds(.hostGrace)) }
                ?? (season.createdAt ?? now).addingTimeInterval(settings.seconds(.firstRaceGrace))
            othersStartIn = max(from.timeIntervalSince(now), 0)
        }
        return SeasonView(id: seasonID, name: season.name, host: season.host, hostName: names[season.host] ?? "?",
                          status: season.status, racesPlanned: season.racesPlanned, racesRun: counted.count, bots: season.bots,
                          standings: standings, schedule: schedule, joined: entrants.contains { $0.player == me }, live: live,
                          othersStartIn: othersStartIn, isPrivate: season.privateSeason,
                          invite: season.host == me || entrants.contains { $0.player == me } ? season.invite : nil)
    }

    static func host(ofRace code: String, on db: any Database) async throws -> UUID? {
        guard let race = try await SeasonRace.query(on: db).filter(\.$race == code).first() else { return nil }
        return try await Season.find(race.season, on: db)?.host
    }

    static func live(_ season: UUID, on db: any Database) async throws -> String? {
        let codes = try await SeasonRace.query(on: db).filter(\.$season == season).all().map(\.race)
        let on = [Room.Status.open, .setup, .racing].map(\.rawValue)
        return try await RaceRecord.query(on: db).filter(\.$id ~~ codes).filter(\.$status ~~ on).first()?.id
    }

    static func handOver(_ season: Season, by player: UUID, to next: UUID, on db: any Database) async throws {
        guard season.host == player else { throw Abort(.forbidden, reason: "Only the host can hand the season over") }
        guard season.status != .finished else { throw Abort(.conflict, reason: "The season is over") }
        let there = try await SeasonEntrant.query(on: db).filter(\.$season == season.requireID()).filter(\.$player == next)
            .filter(\.$bankrupt == false).count() > 0
        guard there, next != player, try await Player.find(next, on: db)?.bot == nil else { throw Abort(.badRequest, reason: "Pick another player in the season") }
        season.host = next
        try await season.update(on: db)
    }

    /// The host, or anyone in the season after the host's grace, opens the next race: every entrant with a chariot
    /// fit to race is seated with their fittest (22.4), and may switch it or add a second (20.2.2) before the start. Bots fill the empty lanes.
    static func next(_ season: Season, by opener: Player, registry: RoomRegistry, on db: any Database) async throws -> Room {
        let openerID = try opener.requireID(), seasonID = try season.requireID()
        let view = try await view(season, for: openerID, settings: registry.settings, on: db)
        if season.host != openerID {
            guard let me = view.standings.first(where: { $0.player == openerID }), !me.bankrupt else {
                throw Abort(.forbidden, reason: "Only players in the season can start its races")
            }
            if let wait = view.othersStartIn, wait > 0 {
                throw Abort(.forbidden, reason: "Only the host can start this race for now")
            }
        }
        guard view.status != .finished else { throw Abort(.conflict, reason: "The season is over") }
        if let live = view.live { throw Abort(.conflict, reason: "Race \(live) is still on") }
        guard view.joined else { throw Abort(.forbidden, reason: "The host is not in this season") }

        try await Loans.collect(season: seasonID, upTo: view.schedule.count, on: db)
        // Two players may open the race at once; a bot the other request is already managing must not stop this one.
        for rival in view.standings where rival.bot != nil { try? await SeasonBots.manage(rival.player, season: seasonID, on: db) }
        let (people, _) = try await solvent(season, on: db)
        var canRace: Set<UUID> = []
        for (entrant, _) in people where !entrant.bettor {
            if try await !Stables.fittest(1, of: entrant.player, season: seasonID, on: db).isEmpty { canRace.insert(entrant.player) }
        }

        let rules = RaceRules(teams: .oneEach, ruleset: .advanced, walkAway: .bot, fillLanes: true, turnTimer: registry.settings.defaultTurnTimer,
                              stableEntries: true, chariotsEach: 2, season: seasonID, roundPause: registry.settings.int(.roundPause),
                              isPrivate: season.privateSeason)
        // A room's host must race in it. The season's host comes last when someone else opens: they may be away.
        let others = people.map(\.player).filter { $0.id != openerID }
        let order = [opener] + others.filter { $0.id != season.host } + others.filter { $0.id == season.host }
        var room: Room?
        for player in order where try canRace.contains(player.requireID()) {
            let open = { try await registry.create(track: Tracks.oval, host: player.member(in: rules, on: db), seats: 8, rules: rules) }
            // The opener hears why they can't host (too many races, say); anyone else is passed over.
            room = player.id == openerID ? try await open() : try? await open()
            if room != nil { break }
        }
        guard let room else { throw Abort(.conflict, reason: "No one has a chariot fit to race") }
        // Before purses are read: from here on purchases and loans are refused, so what they show can't be spent elsewhere.
        do {
            try await SeasonRace(season: seasonID, number: view.schedule.count + 1, race: room.code).create(on: db)
        } catch {
            // Two players started it at once: the race number is unique, so only one room stays.
            try? await registry.cancel(room, by: room.host)
            if let error = error as? any DatabaseError, error.isConstraintFailure {
                throw Abort(.conflict, reason: "Another player has just started this race")
            }
            throw error
        }
        if season.status == .forming, !view.standings.contains(where: { $0.bot != nil }) {
            try await SeasonBots.join(season, racers: people.filter { !$0.entrant.bettor }.count, on: db)
        }
        let (late, bots) = try await solvent(season, on: db)
        // People first, so bots never take a seat from one who joined at the last moment.
        let entrants = late + bots
        // Waits out any spend that began before that.
        try await Ledger.locking(Set(entrants.map(\.entrant.player)), on: db) { _ in }

        var bettors: [Book.Bettor] = []
        for (entrant, player) in entrants {
            let id = entrant.player
            let fit = entrant.bettor ? [] : try await Stables.fittest(1, of: id, season: seasonID, on: db)
            let purse = try await Ledger.balance(of: id, season: seasonID, on: db)
            var seated = false
            // No chariot fit to race: this one is sat out (20.2.1), betting only.
            if !fit.isEmpty {
                if await !room.isMember(id.uuidString) { try? await registry.join(room, player.member(in: room.rules, on: db)) }
                seated = await room.isMember(id.uuidString)
                if seated { try await room.enter(fit, by: id.uuidString) }
            }
            // A bot bets only on the chariot it drives.
            if seated || player.bot == nil {
                bettors.append(.init(id: id.uuidString, name: player.name, purse: purse, bettorOnly: !seated, bot: player.bot == nil ? nil : true))
            }
        }
        try await room.openBook(bettors)
        if season.status == .forming {
            season.status = .running
            try await season.update(on: db)
        }
        return room
    }

    /// Everyone still in the season in joining order, people and bots apart.
    private static func solvent(_ season: Season, on db: any Database) async throws
        -> (people: [(entrant: SeasonEntrant, player: Player)], bots: [(entrant: SeasonEntrant, player: Player)]) {
        let entrants = try await SeasonEntrant.query(on: db).filter(\.$season == season.requireID()).filter(\.$bankrupt == false).sort(\.$joinedAt).all()
        let found = try await Player.query(on: db).filter(\.$id ~~ entrants.map(\.player)).all()
        let all = entrants.compactMap { e in found.first { $0.id == e.player }.map { (entrant: e, player: $0) } }
        return (all.filter { $0.player.bot == nil }, all.filter { $0.player.bot != nil })
    }

    /// A guest signing in keeps their seasons, except one the account is already in (ttt: account wins).
    static func move(from guest: UUID, to account: UUID, on db: any Database) async throws {
        try await Season.query(on: db).filter(\.$host == guest).set(\.$host, to: account).update()
        let taken = Set(try await SeasonEntrant.query(on: db).filter(\.$player == account).all().map(\.season))
        for entrant in try await SeasonEntrant.query(on: db).filter(\.$player == guest).all() where !taken.contains(entrant.season) {
            entrant.player = account
            try await entrant.update(on: db)
        }
    }

    /// The 20 newest seasons, plus any older one the player is in that isn't over, so the home page can always offer it.
    static func list(for me: UUID, on db: any Database) async throws -> [SeasonSummary] {
        let mine = Set(try await SeasonEntrant.query(on: db).filter(\.$player == me).all().map(\.season))
        // Private seasons are listed only to their own players.
        var seasons = try await Season.query(on: db)
            .group(.or) { $0.filter(\.$isPrivate == nil).filter(\.$isPrivate == false).filter(\.$host == me) }
            .sort(\.$createdAt, .descending).limit(20).all()
        let shown = Set(seasons.compactMap(\.id))
        let missing = mine.subtracting(shown)
        if !missing.isEmpty {
            seasons += try await Season.query(on: db).filter(\.$id ~~ Array(missing)).filter(\.$status != .finished)
                .sort(\.$createdAt, .descending).all()
        }
        let hosts = try await Player.query(on: db).filter(\.$id ~~ seasons.map(\.host)).all()
        let ids = seasons.compactMap(\.id)
        let entrants = try await SeasonEntrant.query(on: db).filter(\.$season ~~ ids).all()
        let races = try await SeasonRace.query(on: db).filter(\.$season ~~ ids).sort(\.$number).all()
        let records = try await RaceRecord.query(on: db).filter(\.$id ~~ races.map(\.race)).all()
        var status: [String: String] = [:]
        for r in records { if let id = r.id { status[id] = r.status } }
        let on = Set([Room.Status.open, .setup, .racing].map(\.rawValue))
        var out: [SeasonSummary] = []
        for s in seasons {
            let id = try s.requireID()
            let own = races.filter { $0.season == id }
            let run = own.filter { status[$0.race] == Room.Status.finished.rawValue }.count
            let live = own.last { status[$0.race].map(on.contains) ?? false }?.race
            // The season is marked over the next time someone opens it; show it as over already.
            let over = s.status == .finished || (run >= s.racesPlanned && live == nil)
            out.append(.init(id: id, name: s.name, hostName: hosts.first { $0.id == s.host }?.name ?? "?",
                             status: over ? .finished : s.status, entrants: entrants.filter { $0.season == id }.count, racesPlanned: s.racesPlanned,
                             racesRun: run, joined: mine.contains(id), hosting: s.host == me, live: live, isPrivate: s.privateSeason))
        }
        return out
    }
}

func seasonRoutes(_ app: Application, registry: RoomRegistry) {
    let api = app.grouped("api", "seasons").grouped(GuestMiddleware())
    api.get { req in try await Seasons.list(for: try req.player.requireID(), on: req.db) }
    app.grouped("api", "seasons").grouped(RouteLimitMiddleware.creates, GuestMiddleware()).post { req -> SeasonView in
        let me = try await req.account
        let season = try await Seasons.create(by: me, try req.content.decode(CreateSeasonRequest.self),
                                              forming: req.application.limits.settings.hostedSeasons, on: req.db)
        return try await Seasons.view(season, for: try me.requireID(), settings: registry.settings, on: req.db)
    }
    let one = api.grouped(":id")
    one.get { req -> SeasonView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        return try await Seasons.view(season, for: try req.player.requireID(), settings: registry.settings, on: req.db)
    }
    one.get("ledger") { req -> LedgerView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        return try await Ledger.view(of: try req.player.requireID(), season: try season.requireID(), on: req.db)
    }
    one.post("join") { req -> SeasonView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        let body = try? req.content.decode(JoinSeasonRequest.self)
        let me = try await req.account
        guard try await Seasons.admits(season, try me.requireID(), invite: body?.invite, on: req.db) else {
            throw Abort(.forbidden, reason: "This is a private season. Ask one of its players for the invite link. You can still watch its races.")
        }
        try await Seasons.join(season, me, bettor: body?.bettor ?? false, on: req.db)
        return try await Seasons.view(season, for: try req.player.requireID(), settings: registry.settings, on: req.db)
    }
    one.get("loans") { req -> [LoanView] in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        return try await Loans.list(season: try season.requireID(), for: try req.player.requireID(), on: req.db)
    }
    one.post("loans") { req -> [LoanView] in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        let me = try await req.account.requireID()
        try await Loans.propose(try req.content.decode(LoanRequest.self), in: season, by: me, on: req.db)
        return try await Loans.list(season: try season.requireID(), for: me, on: req.db)
    }
    for action in [Loans.Action.accept, .decline, .withdraw, .repay] {
        one.post("loans", ":loan", PathComponent(stringLiteral: action.rawValue)) { req -> [LoanView] in
            let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
            let me = try await req.account.requireID()
            guard let loan = req.parameters.get("loan", as: UUID.self) else { throw Abort(.badRequest) }
            try await Loans.act(action, loan: loan, in: season, by: me, on: req.db)
            return try await Loans.list(season: try season.requireID(), for: me, on: req.db)
        }
    }
    one.post("next") { req -> RoomView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        let me = try await req.account
        let room = try await Seasons.next(season, by: me, registry: registry, on: req.db)
        return await room.view(for: try me.requireID().uuidString, since: nil)
    }

    one.post("invite", "reset") { req -> SeasonView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        let me = try await req.account.requireID()
        try await Seasons.resetInvite(season, by: me, on: req.db)
        return try await Seasons.view(season, for: me, settings: registry.settings, on: req.db)
    }
    one.post("remove") { req -> SeasonView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        let me = try await req.account.requireID()
        try await Seasons.remove(try req.content.decode(RemoveEntrantRequest.self).player, from: season, by: me, on: req.db)
        return try await Seasons.view(season, for: me, settings: registry.settings, on: req.db)
    }

    one.post("host") { req -> SeasonView in
        let season = try await Seasons.find(req.parameters.get("id", as: UUID.self), on: req.db)
        let me = try await req.account.requireID()
        try await Seasons.handOver(season, by: me, to: try req.content.decode(SeasonHostRequest.self).to, on: req.db)
        return try await Seasons.view(season, for: me, settings: registry.settings, on: req.db)
    }

    let index = app.directory.publicDirectory + "index.html"
    app.get("seasons") { req in try await req.fileio.asyncStreamFile(at: index) }
    app.get("s", ":id") { req in try await req.fileio.asyncStreamFile(at: index) }
}
