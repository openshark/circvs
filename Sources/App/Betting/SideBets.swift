import Fluent
import RaceEngine
import Vapor

/// 26.1: a wager between two players on terms they set; the house and the pool take no part.
struct SideBet: Content, Hashable {
    enum Proposition: String, Codable, Sendable {
        case wins
        case beats
    }

    enum State: String, Codable, Sendable { case offered, accepted, declined, withdrawn, lapsed }

    var id: UUID
    /// Backs the proposition.
    var from: PlayerID
    /// Nil: open to any player in the book.
    var to: PlayerID?
    /// Backs against it, once accepted.
    var taker: PlayerID?
    var proposition: Proposition
    var selections: [Faction]
    /// What `from` risks.
    var stake: Int
    /// What the taker risks.
    var against: Int
    var state: State
    /// The game turn it was offered in; optional so snapshots from before it still load.
    var turn: Int?

    /// True when the proposer wins, false when the taker does, nil when void.
    func outcome(standings: [Faction]) -> Bool? {
        switch proposition {
        case .wins:
            return standings.first == selections[0]
        case .beats:
            // Ruling: a finisher beats a non-finisher; with neither finishing the bet is void.
            switch (standings.firstIndex(of: selections[0]), standings.firstIndex(of: selections[1])) {
            case (nil, nil): return nil
            case (.some, nil): return true
            case (nil, .some): return false
            case let (a?, b?): return a < b
            }
        }
    }

    func held(by id: PlayerID) -> Int {
        switch state {
        case .offered: from == id ? stake : 0
        case .accepted: from == id ? stake : taker == id ? against : 0
        case .declined, .withdrawn, .lapsed: 0
        }
    }

    func involves(_ id: PlayerID) -> Bool { from == id || to == id || taker == id }
}

struct SideBetOffer: Content {
    var to: PlayerID?
    var proposition: SideBet.Proposition
    var selections: [Faction]
    var stake: Int
    var against: Int
}

extension Book {
    /// Ruling: per player and race, withdrawn ones included.
    static let sideOffers = 50

    var sideBets: [SideBet] {
        get { side ?? [] }
        set { side = newValue.isEmpty ? nil : newValue }
    }

    private func player(_ id: PlayerID) -> Bool { bettor(id) != nil && UUID(uuidString: id) != nil }

    mutating func offer(_ o: SideBetOffer, by id: PlayerID, field: Set<Faction>, turn: Int? = nil) throws -> SideBet {
        guard player(id) else { throw Abort(.forbidden, reason: "Only the season's players make side bets") }
        if let to = o.to {
            guard to != id else { throw Abort(.badRequest, reason: "Pick another player") }
            guard player(to) else { throw Abort(.badRequest, reason: "Side bets are between the season's players (26.1)") }
        }
        guard sideBets.filter({ $0.from == id }).count < Self.sideOffers else {
            throw Abort(.conflict, reason: "You've made your \(Self.sideOffers) side bet offers for this race")
        }
        let count = o.proposition == .wins ? 1 : 2
        guard o.selections.count == count, Set(o.selections).count == count, o.selections.allSatisfy(field.contains) else {
            throw Abort(.badRequest, reason: "Pick chariots in the race")
        }
        guard [o.stake, o.against].allSatisfy({ $0 > 0 && $0 % Self.increment == 0 }) else {
            throw Abort(.badRequest, reason: "Bets are in 100s (26.1)")
        }
        guard o.stake <= (bettor(id)?.purse ?? 0) - staked(by: id) else { throw Abort(.conflict, reason: "Not enough sesterces (21.3)") }
        let bet = SideBet(id: UUID(), from: id, to: o.to, proposition: o.proposition, selections: o.selections, stake: o.stake,
                          against: o.against, state: .offered, turn: turn)
        sideBets.append(bet)
        return bet
    }

    /// 26.1: once accepted it can't be taken back.
    mutating func answer(_ betID: UUID, by id: PlayerID, accept: Bool) throws {
        guard let i = sideBets.firstIndex(where: { $0.id == betID }), sideBets[i].state == .offered else {
            throw Abort(.conflict, reason: "That offer is no longer open")
        }
        let bet = sideBets[i]
        guard bet.from != id, bet.to == nil || bet.to == id, player(id) else { throw Abort(.forbidden, reason: "That offer isn't yours to answer") }
        if accept {
            guard bet.against <= (bettor(id)?.purse ?? 0) - staked(by: id) else { throw Abort(.conflict, reason: "Not enough sesterces (21.3)") }
            sideBets[i].taker = id
            sideBets[i].state = .accepted
        } else {
            guard bet.to == id else { throw Abort(.conflict, reason: "An open offer stays open until its maker withdraws it") }
            sideBets[i].state = .declined
        }
    }

    mutating func withdraw(_ betID: UUID, by id: PlayerID) throws {
        guard let i = sideBets.firstIndex(where: { $0.id == betID }), sideBets[i].from == id else {
            throw Abort(.notFound, reason: "No such offer")
        }
        guard sideBets[i].state == .offered else { throw Abort(.conflict, reason: "Accepted side bets can't be taken back (26.1)") }
        sideBets[i].state = .withdrawn
    }

    mutating func lapseSideOffers() {
        guard side != nil else { return }
        for i in sideBets.indices where sideBets[i].state == .offered { sideBets[i].state = .lapsed }
    }

    var acceptedSideBets: [SideBet] { sideBets.filter { $0.state == .accepted } }
}

final class SideBetRecord: Model, @unchecked Sendable {
    static let schema = "side_bets"

    @ID(key: .id) var id: UUID?
    @Field(key: "race_id") var race: String
    @OptionalField(key: "season_id") var season: UUID?
    @Field(key: "proposer") var proposer: String
    @Field(key: "taker") var taker: String
    @Field(key: "proposition") var proposition: String
    @Field(key: "selections") var selections: [String]
    @Field(key: "stake") var stake: Int
    @Field(key: "against") var against: Int
    /// "proposer", "taker" or "void".
    @Field(key: "result") var result: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(_ bet: SideBet, race: String, season: UUID?, outcome: Bool?) {
        id = bet.id
        self.race = race
        self.season = season
        proposer = bet.from
        taker = bet.taker ?? ""
        proposition = bet.proposition.rawValue
        selections = bet.selections.map(\.rawValue)
        stake = bet.stake
        against = bet.against
        result = outcome.map { $0 ? "proposer" : "taker" } ?? "void"
    }
}

struct CreateSideBets: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(SideBetRecord.schema)
            .id()
            .field("race_id", .string, .required)
            .field("season_id", .uuid)
            .field("proposer", .string, .required)
            .field("taker", .string, .required)
            .field("proposition", .string, .required)
            .field("selections", .array(of: .string), .required)
            .field("stake", .int, .required)
            .field("against", .int, .required)
            .field("result", .string, .required)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(SideBetRecord.schema).delete()
    }
}

extension CoinTransaction.Kind {
    /// 26.1
    static let sideBet: Self = "sideBet"
    static let sideBetWon: Self = "sideBetWon"
}

enum SideBook {
    /// Once per finished race: the loser pays the winner what they risked; a void bet moves nothing.
    static func record(_ bets: [SideBet], race: String, season: UUID?, standings: [Faction], on db: any Database) async throws {
        guard !bets.isEmpty, try await SideBetRecord.query(on: db).filter(\.$race == race).count() == 0 else { return }
        for bet in bets {
            let outcome = bet.outcome(standings: standings)
            try await SideBetRecord(bet, race: race, season: season, outcome: outcome).create(on: db)
            guard let outcome, let taker = bet.taker else { continue }
            let (winner, loser, amount) = outcome ? (bet.from, taker, bet.against) : (taker, bet.from, bet.stake)
            if let w = UUID(uuidString: winner) {
                try await Ledger.post(.sideBetWon, amount, to: w, season: season, race: race, reference: bet.id.uuidString, on: db)
            }
            if let l = UUID(uuidString: loser) {
                try await Ledger.post(.sideBet, -amount, to: l, season: season, race: race, reference: bet.id.uuidString, on: db)
            }
        }
    }
}
