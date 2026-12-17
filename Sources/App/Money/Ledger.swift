import Fluent
import FluentSQL
import RaceEngine
import Vapor

/// Every sesterce a player gains or spends (21.1: each player keeps a ledger); the balance is their sum.
/// Keyed by player, not stable, so bettors without a stable (26.5, spectators) hold money too.
final class CoinTransaction: Model, @unchecked Sendable {
    static let schema = "coin_transactions"

    /// Open-ended so betting markets, purchases, loans and skullduggery add kinds without a migration.
    struct Kind: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
        var rawValue: String
        init(rawValue: String) { self.rawValue = rawValue }
        init(stringLiteral value: String) { rawValue = value }

        /// 20.1
        static let starting: Kind = "starting"
        /// 21.4–21.6
        static let purchase: Kind = "purchase"
        /// Ruling on 21.3's "sale of material"
        static let sale: Kind = "sale"
        /// 26.1
        static let bet: Kind = "bet"
        /// 26.4
        static let payout: Kind = "payout"
    }

    @ID(key: .id) var id: UUID?
    @Field(key: "player_id") var player: UUID
    @OptionalField(key: "stable_id") var stable: UUID?
    @Field(key: "kind") var kind: Kind
    /// Signed: money in is positive.
    @Field(key: "amount") var amount: Int
    @OptionalField(key: "season_id") var season: UUID?
    @OptionalField(key: "race_id") var race: String?
    /// What the transaction belongs to, such as a bet's ID.
    @OptionalField(key: "reference") var reference: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(player: UUID, stable: UUID?, kind: Kind, amount: Int, season: UUID? = nil, race: String? = nil, reference: String? = nil) {
        self.player = player
        self.stable = stable
        self.kind = kind
        self.amount = amount
        self.season = season
        self.race = race
        self.reference = reference
    }
}

struct CreateCoinLedger: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(CoinTransaction.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("stable_id", .uuid, .references(Stable.schema, .id, onDelete: .setNull))
            .field("kind", .string, .required)
            .field("amount", .int, .required)
            .field("season_id", .uuid)
            .field("race_id", .string)
            .field("reference", .string)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(CoinTransaction.schema).delete()
    }
}

enum Ledger {
    /// Runs `body` in a transaction that holds these players' purses, so no two requests check and spend the same one at once.
    /// Read whatever the spend depends on inside `body`, through its `db`: another connection could wait on the pool forever.
    static func locking<T: Sendable>(_ players: Set<UUID>, on db: any Database,
                                     _ body: @escaping @Sendable (any Database) async throws -> T) async throws -> T {
        try await db.transaction { db in
            if let sql = db as? any SQLDatabase {
                if sql.dialect.name == "postgresql" {
                    // In one order, so two requests can't deadlock. NO KEY, so inserts that reference a player don't wait.
                    try await sql.raw("SELECT id FROM players WHERE id IN (\(binds: Array(players))) ORDER BY id FOR NO KEY UPDATE").run()
                } else {
                    // SQLite refuses one of two transactions that read first and then write: take its write lock now.
                    try await sql.raw("UPDATE players SET id = id WHERE 0").run()
                }
            }
            return try await body(db)
        }
    }

    /// Each season keeps its own purse; nil is money outside any season.
    static func balance(of player: UUID, season: UUID?, on db: any Database) async throws -> Int {
        // Summed here, not with SQL SUM: Postgres returns NUMERIC for a bigint sum, which won't decode as Int.
        try await CoinTransaction.query(on: db).filter(\.$player == player).filter(\.$season == season).all(\.$amount).reduce(0, +)
    }

    static func post(_ kind: CoinTransaction.Kind, _ amount: Int, to player: UUID, stable: UUID? = nil, season: UUID? = nil,
                     race: String? = nil, reference: String? = nil, on db: any Database) async throws {
        try await CoinTransaction(player: player, stable: stable, kind: kind, amount: amount, season: season, race: race,
                                  reference: reference).create(on: db)
    }

    /// Account wins: per season, a guest's money is dropped (cascades with the guest) when the account already has some.
    static func move(from guest: UUID, to account: UUID, on db: any Database) async throws {
        let taken = Set(try await CoinTransaction.query(on: db).filter(\.$player == account).all().map(\.season))
        for row in try await CoinTransaction.query(on: db).filter(\.$player == guest).all() where !taken.contains(row.season) {
            row.player = account
            try await row.update(on: db)
        }
    }
}

struct LedgerView: Content, Equatable {
    struct Row: Content, Equatable {
        var at: Date?
        var kind: String
        var amount: Int
        var balance: Int
        var race: String?
        var raceNumber: Int?
        var faction: Faction?
        var timing: BetTiming?
        var odds: Int?
        var stake: Int?
        var item: String?
        var entry: String?
        /// Side bets (26.1): what was bet, with whom, and whether this player backed it.
        var proposition: SideBet.Proposition?
        var selections: [Faction]?
        var counterparty: String?
        var backed: Bool?
    }

    var rows: [Row]
    var starting: Int
    var staked: Int
    var won: Int
    var purchases: Int
    var sales: Int
    var side: Int
    /// Skullduggery and security (24, 25).
    var plotted: Int
    /// Borrowed less lent, then repayments (21.2).
    var loans: Int
    var balance: Int
}

extension Ledger {
    static func view(of player: UUID, season: UUID, on db: any Database) async throws -> LedgerView {
        // Each race's stakes before its payouts when their timestamps tie.
        let rank: [CoinTransaction.Kind: Int] = [.starting: 0, .purchase: 1, .sale: 1, .skullduggery: 2, .security: 2, .bet: 2, .payout: 3, .sideBet: 4, .sideBetWon: 4]
        let all = try await CoinTransaction.query(on: db).filter(\.$player == player).filter(\.$season == season).all()
            .sorted { ($0.createdAt ?? .distantPast, rank[$0.kind] ?? 9) < ($1.createdAt ?? .distantPast, rank[$1.kind] ?? 9) }
        let numbers = Dictionary(try await SeasonRace.query(on: db).filter(\.$season == season).all().map { ($0.race, $0.number) },
                                 uniquingKeysWith: { a, _ in a })
        let betIDs = all.compactMap { $0.reference.flatMap(UUID.init(uuidString:)) }
        let bets = Dictionary(try await BetRecord.query(on: db).filter(\.$id ~~ betIDs).all().map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a })
        let entryIDs = all.filter { $0.kind == .purchase || $0.kind == .sale }.compactMap { $0.reference?.split(separator: ":").last.flatMap { UUID(uuidString: String($0)) } }
        let sides = Dictionary(try await SideBetRecord.query(on: db).filter(\.$id ~~ betIDs).all().map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a })
        let loans = Dictionary(try await Loan.query(on: db).filter(\.$id ~~ betIDs).all().map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a })
        let parties = Set(sides.values.flatMap { [$0.proposer, $0.taker] }.compactMap(UUID.init(uuidString:)))
            .union(loans.values.flatMap { [$0.lender, $0.borrower] })
        let playerNames = Dictionary(try await Player.query(on: db).filter(\.$id ~~ parties).all().map { ($0.id!.uuidString, $0.name) },
                                     uniquingKeysWith: { a, _ in a })
        let names = Dictionary(try await StableEntry.query(on: db).filter(\.$id ~~ entryIDs).all().map { ($0.id!, $0.name) }, uniquingKeysWith: { a, _ in a })
        var balance = 0
        let rows = all.map { t -> LedgerView.Row in
            balance += t.amount
            var row = LedgerView.Row(at: t.createdAt, kind: t.kind.rawValue, amount: t.amount, balance: balance, race: t.race,
                                     raceNumber: t.race.flatMap { numbers[$0] })
            if let bet = t.reference.flatMap(UUID.init(uuidString:)).flatMap({ bets[$0] }) {
                row.faction = bet.selections.first.flatMap(Faction.init(rawValue:))
                row.timing = BetTiming(rawValue: bet.timing)
                row.odds = bet.odds
                row.stake = bet.stake
            }
            if let side = t.reference.flatMap(UUID.init(uuidString:)).flatMap({ sides[$0] }) {
                let backed = side.proposer == player.uuidString
                row.proposition = SideBet.Proposition(rawValue: side.proposition)
                row.selections = side.selections.compactMap(Faction.init(rawValue:))
                row.counterparty = playerNames[backed ? side.taker : side.proposer]
                row.backed = backed
            }
            if let loan = t.reference.flatMap(UUID.init(uuidString:)).flatMap({ loans[$0] }) {
                row.counterparty = playerNames[(loan.lender == player ? loan.borrower : loan.lender).uuidString]
            }
            if t.kind == .skullduggery { row.faction = t.reference.flatMap(Faction.init(rawValue:)) }
            if t.kind == .purchase || t.kind == .sale, let parts = t.reference?.split(separator: ":"), parts.count == 2 {
                row.item = String(parts[0])
                row.entry = UUID(uuidString: String(parts[1])).flatMap { names[$0] }
            }
            return row
        }
        let sum = { (kind: CoinTransaction.Kind) in all.filter { $0.kind == kind }.reduce(0) { $0 + $1.amount } }
        return LedgerView(rows: rows, starting: sum(.starting), staked: -sum(.bet), won: sum(.payout), purchases: -sum(.purchase), sales: sum(.sale),
                          side: sum(.sideBet) + sum(.sideBetWon), plotted: -sum(.skullduggery) - sum(.security),
                          loans: sum(.loan) + sum(.repayment), balance: balance)
    }
}
