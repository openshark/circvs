@testable import App
@testable import RaceEngine
import Fluent
import FluentPostgresDriver
import FluentSQL
import Foundation
import Testing
import VaporTesting

/// Only Postgres lets two transactions read the same purse, so SQLite can't show these failures.
@Suite(.enabled(if: Environment.get("TEST_DATABASE_URL") != nil), .serialized)
struct SpendLockTests {
    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try app.databases.use(.postgres(url: #require(Environment.get("TEST_DATABASE_URL"))), as: .psql, isDefault: true)
            try await configure(app)
            try #require((app.db as? any SQLDatabase)?.dialect.name == "postgresql")
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    /// How many succeeded; only an `Abort` counts as a refusal. Calls on one event loop would share a connection and take turns.
    private func together(_ count: Int, _ app: Application, _ call: @escaping @Sendable (Int, any Database) async throws -> Void) async throws -> Int {
        let loops = Array(app.eventLoopGroup.makeIterator())
        try #require(loops.count > 1)
        let dbs = (0..<count).map { app.databases.database(logger: app.logger, on: loops[$0 % loops.count])! }
        return try await withThrowingTaskGroup(of: Bool.self) { group in
            for i in 0..<count {
                group.addTask {
                    do { try await call(i, dbs[i]) } catch is Abort { return false }
                    return true
                }
            }
            return try await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
    }

    private func player(_ app: Application) async throws -> Player {
        let player = Player(name: "P\(UUID().uuidString.prefix(8))")
        try await player.create(on: app.db)
        return player
    }

    @Test func purchasesAtOnceNeverOverdraw() async throws {
        try await withApp { app in
            for _ in 0..<5 {
                let ann = try await player(app), id = try ann.requireID()
                let stable = try await Stables.create(for: ann, CreateStableRequest(), on: app.db)
                for entry in stable.entries {
                    let row = try #require(try await StableEntry.find(entry.id, on: app.db))
                    row.driverKilled = true
                    try await row.update(on: app.db)
                }
                let ids = stable.entries.map(\.id), db = app.db
                // 4,000 each from 10,000.
                let bought = try await together(ids.count, app) { i, db in
                    _ = try await Stables.buy(ids[i], BuyRequest(item: .driver, modifier: 2), of: id, directory: RaceDirectory(db: db), on: db)
                }
                #expect(bought == 2)
                #expect(try await Ledger.balance(of: id, season: nil, on: db) == 2_000)
            }
        }
    }

    @Test func oneLossIsReplacedOnce() async throws {
        try await withApp { app in
            let ann = try await player(app), id = try ann.requireID(), db = app.db
            let entry = try await Stables.create(for: ann, CreateStableRequest(), on: db).entries[0]
            let row = try #require(try await StableEntry.find(entry.id, on: db))
            row.carLost = true
            try await row.update(on: db)
            #expect(try await together(6, app) { _, db in
                _ = try await Stables.buy(entry.id, BuyRequest(item: .car), of: id, directory: RaceDirectory(db: db), on: db)
            } == 1)
            #expect(try await Ledger.balance(of: id, season: nil, on: db) == Stable.startingCoins - Purchase.car)
        }
    }

    @Test func aStableStartsWithOnePurse() async throws {
        try await withApp { app in
            let ann = try await player(app), db = app.db
            #expect(try await together(6, app) { _, db in _ = try await Stables.create(for: ann, CreateStableRequest(), on: db) } == 1)
            #expect(try await Ledger.balance(of: ann.requireID(), season: nil, on: db) == Stable.startingCoins)
        }
    }

    @Test func aLoanIsPaidOutAndRepaidOnce() async throws {
        try await withApp { app in
            let ann = try await player(app), bo = try await player(app), db = app.db
            let a = try ann.requireID(), b = try bo.requireID()
            let season = try await Seasons.create(by: ann, CreateSeasonRequest(races: 3, bots: 0), on: db), id = try season.requireID()
            try await Seasons.join(season, bo, on: db)
            // Both ways at once: each call locks both players.
            for (lender, borrower) in [(a, b), (b, a)] {
                try await Loans.propose(LoanRequest(with: borrower, lend: true, principal: 2_000, repay: 2_500, dueAfter: 1), in: season, by: lender, on: db)
            }
            let loans = try await Loan.query(on: db).filter(\.$season == id).all().map { (id: $0.id!, borrower: $0.borrower) }
            #expect(try await together(8, app) { i, db in
                try await Loans.act(.accept, loan: loans[i % 2].id, in: season, by: loans[i % 2].borrower, on: db)
            } == 2)
            #expect(try await Ledger.balance(of: a, season: id, on: db) == 10_000)
            #expect(try await Ledger.view(of: a, season: id, on: db).rows.filter { $0.kind == "loan" }.count == 2)

            #expect(try await together(4, app) { _, db in try await Loans.act(.repay, loan: loans[0].id, in: season, by: loans[0].borrower, on: db) } == 1)
            #expect(try await Ledger.balance(of: loans[0].borrower, season: id, on: db) == 7_500)
            // Everyone who opens a season at its end collects what is due.
            #expect(try await together(6, app) { _, db in try await Loans.collect(season: id, upTo: .max, on: db) } == 6)
            #expect(try await Ledger.balance(of: a, season: id, on: db) == 10_000)
            #expect(try await Ledger.balance(of: b, season: id, on: db) == 10_000)
        }
    }

    @Test func aPurseOnTheBookCannotBeSpentElsewhere() async throws {
        try await withApp { app in
            let db = app.db
            for _ in 0..<10 {
                let ann = try await player(app), bo = try await player(app), b = try bo.requireID()
                let season = try await Seasons.create(by: ann, CreateSeasonRequest(races: 1, bots: 0), on: db), id = try season.requireID()
                try await Seasons.join(season, bo, on: db)
                // Their purses are read after bo's, which leaves bo time to spend.
                for _ in 0..<4 { try await Seasons.join(season, player(app), on: db) }
                // No chariot fit to race, so bo only bets and holds no seat.
                let stable = try #require(try await Stables.find(of: b, season: id, on: db))
                for row in stable.entries {
                    row.driverKilled = true
                    try await row.update(on: db)
                }
                let ids = stable.entries.compactMap(\.id)
                let registry = RoomRegistry(store: RaceStore(db: db), directory: RaceDirectory(db: db))
                async let opened = Seasons.next(season, by: ann, registry: registry, on: db)
                _ = try await together(ids.count, app) { i, db in
                    try await Task.sleep(for: .milliseconds(15 * i + .random(in: 0..<15)))
                    _ = try await Stables.buy(ids[i], BuyRequest(item: .driver), of: b, directory: RaceDirectory(db: db), on: db)
                }
                let purse = try await opened.snapshot.book?.bettors.first { $0.id == b.uuidString }?.purse
                #expect(try await Ledger.balance(of: b, season: id, on: db) == purse)
            }
        }
    }

    @Test func twoAdminsLeavingAtOnceLeaveOne() async throws {
        try await withApp { app in
            for _ in 0..<5 {
                try await Player.query(on: app.db).set(\.$role, to: .regular).update()
                var admins: [Player] = []
                for _ in 0..<2 {
                    let admin = try await player(app)
                    admin.role = .admin
                    try await admin.update(on: app.db)
                    try await Identity(playerID: admin.requireID(), kind: .google, secretHash: UUID().uuidString).create(on: app.db)
                    admins.append(admin)
                }
                let leaving = admins
                #expect(try await together(2, app) { i, db in
                    try await AccountDeletion.delete(leaving[i], registry: RoomRegistry(store: RaceStore(db: db), directory: RaceDirectory(db: db)), on: db)
                } == 1)
                #expect(try await Player.query(on: app.db).filter(\.$role == .admin).count() == 1)
            }
        }
    }
}
