import Fluent
import Vapor

/// 21.2: a loan between two players of a season, on terms they agree.
final class Loan: Model, @unchecked Sendable {
    static let schema = "loans"

    enum State: String, Codable { case offered, active, repaid, defaulted, declined, withdrawn }

    @ID(key: .id) var id: UUID?
    @Field(key: "season_id") var season: UUID
    @Field(key: "lender") var lender: UUID
    @Field(key: "borrower") var borrower: UUID
    @Field(key: "proposed_by") var proposedBy: UUID
    @Field(key: "principal") var principal: Int
    /// Principal and interest together.
    @Field(key: "repay") var repay: Int
    /// Due when this season race finishes.
    @Field(key: "due_after") var dueAfter: Int
    @Field(key: "state") var state: State
    @Field(key: "paid") var paid: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(season: UUID, lender: UUID, borrower: UUID, proposedBy: UUID, principal: Int, repay: Int, dueAfter: Int) {
        self.season = season
        self.lender = lender
        self.borrower = borrower
        self.proposedBy = proposedBy
        self.principal = principal
        self.repay = repay
        self.dueAfter = dueAfter
        state = .offered
        paid = 0
    }
}

struct CreateLoans: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Loan.schema)
            .id()
            .field("season_id", .uuid, .required)
            .field("lender", .uuid, .required)
            .field("borrower", .uuid, .required)
            .field("proposed_by", .uuid, .required)
            .field("principal", .int, .required)
            .field("repay", .int, .required)
            .field("due_after", .int, .required)
            .field("state", .string, .required)
            .field("paid", .int, .required)
            .field("created_at", .datetime)
            .create()
        try await db.schema(SeasonEntrant.schema).field("bankrupt", .bool, .required, .sql(.default(false))).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(SeasonEntrant.schema).deleteField("bankrupt").update()
        try await db.schema(Loan.schema).delete()
    }
}

extension CoinTransaction.Kind {
    static let loan: Self = "loan"
    static let repayment: Self = "repayment"
}

struct LoanRequest: Content {
    var with: UUID
    /// True when the proposer is the lender.
    var lend: Bool
    var principal: Int
    var repay: Int
    var dueAfter: Int
}

struct LoanView: Content, Equatable {
    var id: UUID
    var lender: UUID
    var lenderName: String
    var borrower: UUID
    var borrowerName: String
    var proposedBy: UUID
    var principal: Int
    var repay: Int
    var dueAfter: Int
    var state: Loan.State
    var paid: Int
}

enum Loans {
    /// Ruling: per player and season.
    static let openOffers = 20

    static func list(season: UUID, for player: UUID, on db: any Database) async throws -> [LoanView] {
        let loans = try await Loan.query(on: db).filter(\.$season == season)
            .group(.or) { $0.filter(\.$lender == player).filter(\.$borrower == player) }.sort(\.$createdAt).all()
        let ids = Set(loans.flatMap { [$0.lender, $0.borrower] })
        let names = Dictionary(try await Player.query(on: db).filter(\.$id ~~ ids).all().map { ($0.id!, $0.name) }, uniquingKeysWith: { a, _ in a })
        return loans.map {
            LoanView(id: $0.id!, lender: $0.lender, lenderName: names[$0.lender] ?? "?", borrower: $0.borrower,
                     borrowerName: names[$0.borrower] ?? "?", proposedBy: $0.proposedBy, principal: $0.principal, repay: $0.repay,
                     dueAfter: $0.dueAfter, state: $0.state, paid: $0.paid)
        }
    }

    private static let raceOn = "Loans are made and repaid between races"

    /// Ruling: money changes hands between races only, since a race reads purses when it opens.
    private static func betweenRaces(_ season: Season, on db: any Database) async throws -> SeasonView {
        let view = try await Seasons.view(season, for: season.host, on: db)
        if view.live != nil { throw Abort(.conflict, reason: raceOn) }
        guard view.status != .finished else { throw Abort(.conflict, reason: "The season is over") }
        return view
    }

    private static func solvent(_ player: UUID, season: UUID, on db: any Database) async throws -> Bool {
        guard let entrant = try await SeasonEntrant.query(on: db).filter(\.$season == season).filter(\.$player == player).first() else { return false }
        return !entrant.bankrupt
    }

    static func propose(_ request: LoanRequest, in season: Season, by me: UUID, on db: any Database) async throws {
        let id = try season.requireID()
        let view = try await betweenRaces(season, on: db)
        guard request.with != me else { throw Abort(.badRequest, reason: "Pick another player") }
        guard try await solvent(me, season: id, on: db), try await solvent(request.with, season: id, on: db) else {
            throw Abort(.forbidden, reason: "Loans are between the season's players (21.2)")
        }
        guard view.standings.first(where: { $0.player == request.with })?.bot == nil else { throw Abort(.forbidden, reason: "Bots neither lend nor borrow") }
        guard request.principal > 0, request.principal % Book.increment == 0, request.repay % Book.increment == 0 else {
            throw Abort(.badRequest, reason: "Sums are in 100s")
        }
        guard request.repay >= request.principal else { throw Abort(.badRequest, reason: "The repayment can't be less than the loan") }
        guard request.dueAfter > view.schedule.count, request.dueAfter <= view.racesPlanned else {
            throw Abort(.badRequest, reason: "Due after one of the races still to run")
        }
        guard try await Loan.query(on: db).filter(\.$season == id).filter(\.$proposedBy == me).filter(\.$state == .offered).count() < openOffers else {
            throw Abort(.conflict, reason: "You have \(openOffers) open offers. Withdraw one first.")
        }
        try await Loan(season: id, lender: request.lend ? me : request.with, borrower: request.lend ? request.with : me, proposedBy: me,
                       principal: request.principal, repay: request.repay, dueAfter: request.dueAfter).create(on: db)
    }

    enum Action: String { case accept, decline, withdraw, repay }

    static func act(_ action: Action, loan id: UUID, in season: Season, by me: UUID, on db: any Database) async throws {
        let seasonID = try season.requireID()
        guard let loan = try await Loan.find(id, on: db), loan.season == seasonID, [loan.lender, loan.borrower].contains(me) else {
            throw Abort(.notFound)
        }
        let view = try await betweenRaces(season, on: db)
        try await Ledger.locking([loan.lender, loan.borrower], on: db) { db in
            guard let loan = try await Loan.find(id, on: db) else { throw Abort(.notFound) }
            if try await Seasons.live(seasonID, on: db) != nil { throw Abort(.conflict, reason: raceOn) }
            switch action {
            case .withdraw:
                guard loan.state == .offered, loan.proposedBy == me else { throw Abort(.conflict, reason: "Only an open offer of yours can be withdrawn") }
                loan.state = .withdrawn
                try await loan.update(on: db)
            case .decline:
                guard loan.state == .offered, loan.proposedBy != me else { throw Abort(.conflict, reason: "That offer is no longer open") }
                loan.state = .declined
                try await loan.update(on: db)
            case .accept:
                guard loan.state == .offered, loan.proposedBy != me else { throw Abort(.conflict, reason: "That offer is no longer open") }
                // Either may have gone bankrupt, or the due race been run, since the offer.
                guard loan.dueAfter > view.schedule.count, try await solvent(loan.lender, season: seasonID, on: db),
                      try await solvent(loan.borrower, season: seasonID, on: db) else {
                    throw Abort(.conflict, reason: "That offer is out of date")
                }
                guard try await Ledger.balance(of: loan.lender, season: seasonID, on: db) >= loan.principal else {
                    throw Abort(.conflict, reason: "The lender hasn't the sesterces (21.3)")
                }
                try await Ledger.post(.loan, -loan.principal, to: loan.lender, season: seasonID, reference: id.uuidString, on: db)
                try await Ledger.post(.loan, loan.principal, to: loan.borrower, season: seasonID, reference: id.uuidString, on: db)
                loan.state = .active
                try await loan.update(on: db)
            case .repay:
                guard loan.state == .active, loan.borrower == me else { throw Abort(.conflict, reason: "No loan of yours to repay") }
                guard try await Ledger.balance(of: me, season: seasonID, on: db) >= loan.repay else {
                    throw Abort(.conflict, reason: "Not enough sesterces (21.3)")
                }
                try await settle(loan, amount: loan.repay, on: db)
            }
        }
    }

    private static func settle(_ loan: Loan, amount: Int, on db: any Database) async throws {
        let ref = try loan.requireID().uuidString
        if amount > 0 {
            try await Ledger.post(.repayment, -amount, to: loan.borrower, season: loan.season, reference: ref, on: db)
            try await Ledger.post(.repayment, amount, to: loan.lender, season: loan.season, reference: ref, on: db)
        }
        loan.paid = amount
        loan.state = amount >= loan.repay ? .repaid : .defaulted
        try await loan.update(on: db)
    }

    /// 21.2: due the moment its race is over. A borrower who can't pay in full hands over all they have and is bankrupt.
    /// Ruling: no auction, so the rest of the debt is lost to the lender and the bankrupt races no more.
    static func collect(season: UUID, upTo number: Int, on db: any Database) async throws {
        let found = try await Loan.query(on: db).filter(\.$season == season).filter(\.$state == .active).filter(\.$dueAfter <= number).all()
        guard !found.isEmpty else { return }
        let ids = try found.map { try $0.requireID() }
        try await Ledger.locking(Set(found.flatMap { [$0.lender, $0.borrower] }), on: db) { db in
            let due = try await Loan.query(on: db).filter(\.$id ~~ ids).filter(\.$state == .active).sort(\.$createdAt).all()
            for loan in due {
                let balance = max(try await Ledger.balance(of: loan.borrower, season: season, on: db), 0)
                try await settle(loan, amount: min(balance, loan.repay), on: db)
                guard loan.state == .defaulted else { continue }
                try await SeasonEntrant.query(on: db).filter(\.$season == season).filter(\.$player == loan.borrower)
                    .set(\.$bankrupt, to: true).update()
                // Bankrupt: every other loan to them falls due now, from nothing.
                for other in try await Loan.query(on: db).filter(\.$season == season).filter(\.$borrower == loan.borrower)
                    .filter(\.$state == .active).all() {
                    try await settle(other, amount: 0, on: db)
                }
            }
        }
    }
}
