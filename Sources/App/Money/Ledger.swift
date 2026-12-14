import Fluent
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
