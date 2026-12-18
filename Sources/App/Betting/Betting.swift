import Fluent
import RaceEngine
import Vapor

/// When a bet was made (26.2, 26.3).
enum BetTiming: String, Codable, Sendable {
    case pre, lap1, lap2
}

/// One wager as a bettor asked for it.
struct BetSlip: Content, Hashable {
    var market = WinMarket.id
    /// Ordered, for markets where order matters.
    var selections: [Faction]
    var stake: Int
}

struct PlacedBet: Codable, Sendable, Hashable {
    var id: UUID
    /// A player, or a bot member's id; not necessarily racing (26.5).
    var bettor: PlayerID
    var market: String
    var selections: [Faction]
    var stake: Int
    var timing: BetTiming
    /// Fixed once the pre-race bets are revealed (26.2).
    var odds: Int?
}

/// A kind of bet. New markets (place, show, exacta, …) are added here without touching the book.
protocol BettingMarket: Sendable {
    static var id: String { get }
    func validate(_ selections: [Faction], field: Set<Faction>) -> Bool
    /// Odds per selection key, from the pre-race pool.
    func odds(_ pool: [PlacedBet]) -> [String: Int]
    /// The odds key a bet is priced at.
    func key(_ selections: [Faction]) -> String
    /// What each winning bet is owed before any shortfall (26.4.1), from the finishing order.
    func owed(_ bet: PlacedBet, standings: [Faction]) -> Int
}

/// 26: win bets only; odds are the race total over the total on the chariot, rounded down.
struct WinMarket: BettingMarket {
    static let id = "win"

    func validate(_ selections: [Faction], field: Set<Faction>) -> Bool {
        selections.count == 1 && field.contains(selections[0])
    }

    func key(_ selections: [Faction]) -> String { selections.first?.rawValue ?? "" }

    func odds(_ pool: [PlacedBet]) -> [String: Int] {
        let total = pool.reduce(0) { $0 + $1.stake }
        var on: [String: Int] = [:]
        for bet in pool { on[key(bet.selections), default: 0] += bet.stake }
        return on.mapValues { total / $0 }
    }

    /// 26.4: odds times the stake; the stake itself is not returned (ttt).
    func owed(_ bet: PlacedBet, standings: [Faction]) -> Int {
        guard let winner = standings.first, bet.selections == [winner] else { return 0 }
        return (bet.odds ?? 0) * bet.stake
    }
}

enum Markets {
    static let all: [String: any BettingMarket] = [WinMarket.id: WinMarket()]
}

/// A season race's betting, kept by the room (26).
struct Book: Codable, Sendable {
    enum Window: String, Codable, Sendable { case pre, lap1, lap2 }

    static let increment = 100
    /// Ruling: a bot from outside the season stakes this, from no purse; a bot rival keeps as much back when it shops.
    static let botStake = 1_000
    /// Ruling: a racer who lets the timer run out stakes this on each of their chariots, if they can.
    static let defaultStake = 100
    static let timerTurns = 3

    struct Bettor: Codable, Sendable, Hashable {
        var id: PlayerID
        var name: String
        /// Sesterces at the start; bets settle after the race.
        var purse: Int
        /// Bets without a chariot in the race (26.5).
        var bettorOnly: Bool
        /// Optional so snapshots from before season bots still load.
        var bot: Bool?
    }

    var bettors: [Bettor]
    var window: Window?
    /// A lap window closes when this game turn is over.
    var windowTurn: Int?
    var lapsOffered = 0
    /// Secret until everyone required has bet (26.2).
    var sealed: [PlayerID: [PlacedBet]] = [:]
    var bets: [PlacedBet] = []
    /// By market, then selection key.
    var odds: [String: [String: Int]]?
    /// Side bets between players (26.1); optional so snapshots from before them still load.
    var side: [SideBet]?
    /// 24, 25: each player's secret plan; optional so snapshots from before it still load.
    var plots: [PlayerID: Plot]?
    /// Each bot rival's own opinion of the field, in log odds.
    var hunches: [PlayerID: [Faction: Double]]?
    /// The last game turn bot rivals looked at the betting.
    var botsTurn: Int?

    func bettor(_ id: PlayerID) -> Bettor? { bettors.first { $0.id == id } }

    func staked(by id: PlayerID) -> Int {
        (bets + (sealed[id] ?? [])).filter { $0.bettor == id }.reduce(0) { $0 + $1.stake }
            + sideBets.reduce(0) { $0 + $1.held(by: id) } + (plots?[id]?.cost ?? 0)
    }

    /// Racers must bet; bettor-only players may (26.5).
    func waitingFor(racers: Set<PlayerID>) -> Set<PlayerID> {
        racers.subtracting(sealed.keys)
    }

    /// 26.1, 26.3: checks a bettor's slips for the open window.
    func check(_ slips: [BetSlip], by id: PlayerID, own: Set<Faction>, field: Set<Faction>) throws {
        guard let window else { throw Abort(.conflict, reason: "Betting is closed") }
        guard !slips.isEmpty else { throw Abort(.badRequest, reason: "Place at least one bet") }
        guard Set(slips.map { [$0.market] + $0.selections.map(\.rawValue) }).count == slips.count else {
            throw Abort(.badRequest, reason: "One bet per chariot")
        }
        for slip in slips {
            guard let market = Markets.all[slip.market] else { throw Abort(.badRequest, reason: "Unknown bet \(slip.market)") }
            guard market.validate(slip.selections, field: field) else { throw Abort(.badRequest, reason: "Pick a chariot in the race") }
            guard slip.stake > 0, slip.stake % Self.increment == 0 else { throw Abort(.badRequest, reason: "Bets are in 100s") }
        }
        // Each alone first: the total must stay within Int.
        guard let purse = bettor(id)?.purse, slips.allSatisfy({ $0.stake <= purse }),
              slips.reduce(0, { $0 + $1.stake }) <= purse - staked(by: id) else {
            throw Abort(.conflict, reason: "Not enough sesterces")
        }
        let on = Dictionary(grouping: slips) { $0.selections.first! }.mapValues { $0.reduce(0) { $0 + $1.stake } }
        switch window {
        case .pre:
            guard sealed[id] == nil else { throw Abort(.conflict, reason: "Bets can't be changed once placed") }
            if !own.isEmpty {
                guard own.allSatisfy({ (on[$0] ?? 0) > 0 }) else { throw Abort(.badRequest, reason: "Bet on your own chariot") }
                let others = on.filter { !own.contains($0.key) }.values.reduce(0, +)
                guard others <= own.map({ on[$0] ?? 0 }).reduce(0, +) else {
                    throw Abort(.badRequest, reason: "Bets on other chariots can't exceed your bets on your own")
                }
            }
        case .lap1, .lap2:
            let timing = BetTiming(rawValue: window.rawValue)!
            guard !bets.contains(where: { $0.bettor == id && $0.timing == timing }) else {
                throw Abort(.conflict, reason: "One round of bets per lap")
            }
            let before = Dictionary(grouping: bets.filter { $0.bettor == id && $0.timing == .pre }) { $0.selections.first! }
                .mapValues { $0.reduce(0) { $0 + $1.stake } }
            guard on.allSatisfy({ $0.value <= before[$0.key] ?? 0 }) else {
                throw Abort(.badRequest, reason: "A bet during the race can't exceed your bet before it on that chariot")
            }
        }
    }

    mutating func place(_ slips: [BetSlip], by id: PlayerID) -> [PlacedBet] {
        let timing = BetTiming(rawValue: window!.rawValue)!
        var placed = slips.map { PlacedBet(id: UUID(), bettor: id, market: $0.market, selections: $0.selections, stake: $0.stake, timing: timing) }
        if timing == .pre {
            sealed[id] = placed
        } else {
            // 26.3: bets during the race keep the pre-race odds.
            for i in placed.indices {
                placed[i].odds = odds?[placed[i].market]?[Markets.all[placed[i].market]!.key(placed[i].selections)]
            }
            bets += placed
        }
        return placed
    }

    /// 26.2: reveal everything and fix the odds.
    mutating func reveal() {
        bets = sealed.values.flatMap { $0 }.sorted { ($0.bettor, $0.id.uuidString) < ($1.bettor, $1.id.uuidString) }
        sealed = [:]
        var all: [String: [String: Int]] = [:]
        for (id, market) in Markets.all { all[id] = market.odds(bets.filter { $0.market == id }) }
        odds = all
        for i in bets.indices { bets[i].odds = all[bets[i].market]?[Markets.all[bets[i].market]!.key(bets[i].selections)] }
        window = nil
    }

    /// 26.3: a lap window opens when the leader completes lap one or two, and stays open through the next game turn.
    mutating func follow(_ race: Race) {
        let over = if case .over = race.stage { true } else { false }
        follow(laps: (LapMarkers.total - race.markers.eggs - race.markers.dolphins) / 2, turn: race.turn, over: over)
    }

    mutating func follow(laps: Int, turn: Int, over: Bool) {
        guard window != .pre else { return }
        if over { window = nil; lapseSideOffers(); return }
        if let opened = windowTurn, window != nil, turn > opened + 1 { window = nil }
        if window == nil, lapsOffered < 2, laps > lapsOffered {
            lapsOffered += 1
            window = lapsOffered == 1 ? .lap1 : .lap2
            windowTurn = turn
        }
    }
}

enum Bookmaker {
    /// 26.4: what each bet pays. Payoffs come from the money bet; when short, the player owed least is cut first
    /// (26.4.1); anything left goes to the money-changers (26.4.2).
    static func settle(_ bets: [PlacedBet], standings: [Faction]) -> [UUID: Int] {
        var pool = bets.reduce(0) { $0 + $1.stake }
        var owed = bets.compactMap { bet -> (UUID, Int, String)? in
            let n = Markets.all[bet.market]?.owed(bet, standings: standings) ?? 0
            return n > 0 ? (bet.id, n, bet.bettor) : nil
        }
        let total = owed.reduce(into: [String: Int]()) { $0[$1.2, default: 0] += $1.1 }
        // Biggest first, so whatever runs short falls on the smallest.
        owed.sort { (total[$0.2]!, $0.2, $0.1) > (total[$1.2]!, $1.2, $1.1) }
        var paid: [UUID: Int] = [:]
        for (id, n, _) in owed {
            let pay = min(n, pool)
            paid[id] = pay
            pool -= pay
        }
        return paid
    }
}

/// A settled bet, kept for the record.
final class BetRecord: Model, @unchecked Sendable {
    static let schema = "bets"

    @ID(key: .id) var id: UUID?
    @Field(key: "race_id") var race: String
    @OptionalField(key: "season_id") var season: UUID?
    /// A player id, or a bot's member id.
    @Field(key: "bettor") var bettor: String
    @Field(key: "market") var market: String
    @Field(key: "selections") var selections: [String]
    @Field(key: "stake") var stake: Int
    @Field(key: "timing") var timing: String
    @OptionalField(key: "odds") var odds: Int?
    @Field(key: "payout") var payout: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(_ bet: PlacedBet, race: String, season: UUID?, payout: Int) {
        id = bet.id
        self.race = race
        self.season = season
        bettor = bet.bettor
        market = bet.market
        selections = bet.selections.map(\.rawValue)
        stake = bet.stake
        timing = bet.timing.rawValue
        odds = bet.odds
        self.payout = payout
    }
}

struct CreateBets: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(BetRecord.schema)
            .id()
            .field("race_id", .string, .required)
            .field("season_id", .uuid)
            .field("bettor", .string, .required)
            .field("market", .string, .required)
            .field("selections", .array(of: .string), .required)
            .field("stake", .int, .required)
            .field("timing", .string, .required)
            .field("odds", .int)
            .field("payout", .int, .required)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(BetRecord.schema).delete()
    }
}

extension Bookmaker {
    /// Once per finished race: every player's stakes and payoffs go to their purse in that race's season.
    static func record(_ bets: [PlacedBet], race: String, season: UUID?, standings: [Faction], on db: any Database) async throws {
        guard !bets.isEmpty, try await BetRecord.query(on: db).filter(\.$race == race).count() == 0 else { return }
        let paid = settle(bets, standings: standings)
        for bet in bets {
            let payout = paid[bet.id] ?? 0
            try await BetRecord(bet, race: race, season: season, payout: payout).create(on: db)
            guard let player = UUID(uuidString: bet.bettor) else { continue }
            try await Ledger.post(.bet, -bet.stake, to: player, season: season, race: race, reference: bet.id.uuidString, on: db)
            if payout > 0 { try await Ledger.post(.payout, payout, to: player, season: season, race: race, reference: bet.id.uuidString, on: db) }
        }
    }
}

/// The book as one player sees it: others' pre-race bets stay hidden until the reveal (26.2).
struct BookView: Content {
    var window: Book.Window?
    var bettor: Bool
    var bettorOnly: Bool
    /// What you can still stake.
    var purse: Int
    var placed: Bool
    var waitingFor: [PlayerID]
    var yours: [PlacedBet]
    var bets: [PlacedBet]
    var odds: [String: [String: Int]]?
    var pool: Int
    var names: [PlayerID: String]
    /// Before the reveal: how many have bet and the sealed total, but not on what (26.2).
    var betsIn: Int
    var sealedPool: Int
    /// After the finish: the winner and what the book paid out (26.4).
    var winner: Faction?
    var paid: Int?
    var settlement: Settlement?
    /// Yours, and open offers anyone may take; others' side bets stay between them.
    var sideBets: [SideBet]
    var plot: Plot?

    init(_ book: Book, for player: PlayerID, racers: Set<PlayerID>, standings: [Faction]? = nil, field: [Faction] = [],
         members: [PlayerID: String] = [:], foulPlay: [FoulPlay] = []) {
        window = book.window
        let me = book.bettor(player)
        bettor = me != nil
        bettorOnly = me?.bettorOnly ?? false
        purse = (me?.purse ?? 0) - book.staked(by: player)
        let timing = book.window.flatMap { BetTiming(rawValue: $0.rawValue) }
        placed = book.sealed[player] != nil || book.bets.contains { $0.bettor == player && $0.timing == timing }
        waitingFor = book.window == .pre ? book.waitingFor(racers: racers).sorted() : []
        yours = (book.sealed[player] ?? []) + book.bets.filter { $0.bettor == player }
        bets = book.bets
        odds = book.odds
        pool = book.bets.reduce(0) { $0 + $1.stake }
        names = Dictionary(book.bettors.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        sideBets = book.sideBets.filter { $0.involves(player) || ($0.to == nil && $0.state == .offered) }
        plot = book.plots?[player]
        betsIn = book.sealed.count
        sealedPool = book.sealed.values.joined().reduce(0) { $0 + $1.stake }
        if let standings {
            winner = standings.first
            paid = Bookmaker.settle(book.bets, standings: standings).values.reduce(0, +)
            settlement = Settlement(book, field: field, standings: standings, names: members, foulPlay: foulPlay)
        }
    }
}

/// 26.4. Built on `Bookmaker.settle`, so it matches the payouts recorded.
struct Settlement: Content, Equatable {
    struct Line: Content, Equatable {
        var faction: Faction
        var odds: Int?
        var staked: Int
    }

    struct Bet: Content, Equatable {
        var bettor: PlayerID
        var name: String
        var timing: BetTiming
        var faction: Faction
        var stake: Int
        var odds: Int?
        var owed: Int
        /// Less than `owed` when the pool ran short (26.4.1).
        var paid: Int
    }

    struct Purse: Content, Equatable {
        var bettor: PlayerID
        var name: String
        var staked: Int
        var won: Int
        /// Net of side bets (26.1).
        var side: Int
        /// On skullduggery and security (24, 25).
        var plotted: Int
        /// Nil for a bot outside the season, who keeps no purse.
        var before: Int?
        var after: Int?
    }

    var pool: Int
    var field: [Line]
    var winner: Faction?
    var bets: [Bet]
    var purses: [Purse]
    /// Left in the pool once every payoff is made (26.4.2).
    var moneyChangers: Int
    var sideBets: [Side]

    struct Side: Content, Equatable {
        var proposer: String
        var taker: String
        var proposition: SideBet.Proposition
        var selections: [Faction]
        var stake: Int
        var against: Int
        /// The winner's name; nil when void.
        var winner: String?
        var amount: Int
    }

    /// Revealed attempts (24), in race order.
    var foulPlay: [FoulPlay]

    init(_ book: Book, field factions: [Faction], standings: [Faction], names: [PlayerID: String], foulPlay: [FoulPlay] = []) {
        self.foulPlay = foulPlay
        let wins = book.bets.filter { $0.market == WinMarket.id }
        let paid = Bookmaker.settle(book.bets, standings: standings)
        pool = book.bets.reduce(0) { $0 + $1.stake }
        winner = standings.first
        field = factions.map { f in
            .init(faction: f, odds: book.odds?[WinMarket.id]?[f.rawValue], staked: wins.filter { $0.selections == [f] }.reduce(0) { $0 + $1.stake })
        }
        let name = { (id: PlayerID) in book.bettor(id)?.name ?? names[id] ?? id }
        let timings: [BetTiming] = [.pre, .lap1, .lap2]
        bets = wins.map { b in
            .init(bettor: b.bettor, name: name(b.bettor), timing: b.timing, faction: b.selections[0], stake: b.stake, odds: b.odds,
                  owed: WinMarket().owed(b, standings: standings), paid: paid[b.id] ?? 0)
        }.sorted { (timings.firstIndex(of: $0.timing)!, $0.name, $0.faction.rawValue) < (timings.firstIndex(of: $1.timing)!, $1.name, $1.faction.rawValue) }
        var order = book.bettors.map(\.id)
        for b in book.bets where !order.contains(b.bettor) { order.append(b.bettor) }
        purses = order.map { id in
            let mine = book.bets.filter { $0.bettor == id }
            let staked = mine.reduce(0) { $0 + $1.stake }, won = mine.reduce(0) { $0 + (paid[$1.id] ?? 0) }
            let before = book.bettor(id)?.purse
            let side = book.acceptedSideBets.reduce(0) { n, b in
                switch (b.outcome(standings: standings), b.from == id, b.taker == id) {
                case (true?, true, _): n + b.against
                case (false?, true, _): n - b.stake
                case (true?, _, true): n - b.against
                case (false?, _, true): n + b.stake
                default: n
                }
            }
            let plotted = book.plots?[id]?.cost ?? 0
            return .init(bettor: id, name: name(id), staked: staked, won: won, side: side, plotted: plotted, before: before,
                         after: before.map { $0 - staked + won + side - plotted })
        }
        moneyChangers = pool - paid.values.reduce(0, +)
        sideBets = book.acceptedSideBets.map { b in
            let outcome = b.outcome(standings: standings)
            let taker = b.taker.map(name) ?? ""
            return .init(proposer: name(b.from), taker: taker, proposition: b.proposition, selections: b.selections, stake: b.stake,
                         against: b.against, winner: outcome.map { $0 ? name(b.from) : taker },
                         amount: outcome.map { $0 ? b.against : b.stake } ?? 0)
        }
    }
}
