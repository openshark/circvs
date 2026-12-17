@testable import App
@testable import RaceEngine
import Fluent
import FluentPostgresDriver
import FluentSQL
import Foundation
import Testing
import VaporTesting

/// On Postgres where there is one: only it enforces every reference to a player.
@Suite(.serialized) struct AccountDeletionTests {
    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            if let url = Environment.get("TEST_DATABASE_URL") {
                // Its own schema: another suite migrating the same empty database at once would fail.
                var postgres = try SQLPostgresConfiguration(url: url)
                postgres.searchPath = ["account_deletion"]
                app.databases.use(.postgres(configuration: postgres), as: .psql, isDefault: true)
                try await (app.db as! any SQLDatabase).raw("CREATE SCHEMA IF NOT EXISTS account_deletion").run()
            }
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func id(_ client: Client) async throws -> UUID {
        let me = try #require(try await client.call(.GET, "api/me", as: MeResponse.self))
        return try #require(UUID(uuidString: me.id))
    }

    @Test func deletingRemovesTheLoginsAndSignsOutEveryDevice() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), phone = Client(app), player = try await id(ann), token = UUID().uuidString
            try await Identity(playerID: player, kind: .guest, secretHash: GuestMiddleware.hash(token)).create(on: app.db)
            phone.cookie = "\(GuestMiddleware.cookie)=\(token)"
            let google = Identity(playerID: player, kind: .google, secretHash: token)
            google.verifiedDomain = "example.com"
            try await google.create(on: app.db)
            #expect(try await id(phone) == player)
            try await ann.call(.POST, "api/stable", CreateStableRequest(name: "Home"), as: StableView.self)
            try await Passkey(id: token, playerID: player, publicKey: [1], signCount: 0).create(on: app.db)

            try await ann.call(.DELETE, "api/me", as: String.self, status: .noContent)
            #expect(try await id(ann) == Player.visitorID)
            #expect(try await id(phone) == Player.visitorID)
            #expect(try await Player.find(player, on: app.db)?.name == "Deleted player")
            #expect(try await Identity.query(on: app.db).filter(\.$player.$id == player).count() == 0)
            #expect(try await Identity.query(on: app.db).filter(\.$verifiedDomain == "example.com").count() == 0)
            #expect(try await Passkey.query(on: app.db).filter(\.$player.$id == player).count() == 0)
            #expect(try await Stable.query(on: app.db).filter(\.$player == player).count() == 0)
            #expect(try await CoinTransaction.query(on: app.db).filter(\.$player == player).count() == 0)
        }
    }

    @Test func aVisitorHasNothingToDeleteAndMakesNoPlayer() async throws {
        try await withApp { app in
            let visitor = Client(app)
            try await visitor.call(.DELETE, "api/me", as: String.self, status: .notFound)
            #expect(visitor.cookie == nil)
        }
    }

    @Test func aPlayerInALiveRaceCannotDelete() async throws {
        try await withApp { app in
            let ann = Client(app)
            try await ann.saved("Ann")
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await ann.call(.DELETE, "api/me", as: String.self, status: .conflict)
            #expect(try await ann.call(.GET, "api/me", as: MeResponse.self)?.name == "Ann")
            try await ann.call(.POST, "api/rooms/\(room.code)/cancel", Empty(), as: String.self, status: .noContent)
            try await ann.call(.DELETE, "api/me", as: String.self, status: .noContent)
        }
    }

    @Test func finishedRacesStayWithoutTheName() async throws {
        try await withApp { app in
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let ann = Player(name: "Ann"), bo = Player(name: "Bo")
            for p in [ann, bo] { try await p.create(on: app.db) }
            let annID = ann.id!.uuidString, boID = bo.id!.uuidString
            let first = RoomRegistry(store: store, directory: directory)
            let room = try await first.create(track: Tracks.oval, host: Member(id: annID, name: "Ann"), seats: 2, rules: RaceRules(teams: .oneEach))
            try await first.join(room, Member(id: boID, name: "Bo"))
            try await room.start(by: annID)
            for e in try #require(await room.view(for: annID, since: nil).setup).entrants {
                try await room.prepare(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: e.faction, by: e.owner)
            }
            await store.flush()
            let code = await room.code
            var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(code)))
            guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            try race.play(bots: Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, BotKind.steady.driver) }), dice: &saved.dice, limit: 20_000)
            saved.phase = .racing(race)
            saved.pauses = [Pause(by: annID, name: "Ann", at: Date(), turn: 1, resumed: Date(), resumedBy: "Ann")]
            try await directory.waitUntilRacing(code)
            try await directory.record(await Room(saved, store: nil).summary, host: annID)
            try await directory.releaseAll(race: code)
            try await SavedRace.query(on: app.db).filter(\.$id == code).set(\.$state, to: JSONEncoder().encode(saved)).update()

            let after = RaceStore(db: app.db)
            try await AccountDeletion.delete(ann, registry: RoomRegistry(store: after, directory: directory), on: app.db)
            await after.flush()
            let state = try #require(try await SavedRace.find(code, on: app.db)?.state)
            #expect(!String(decoding: state, as: UTF8.self).contains("\"Ann\""))
            #expect(String(decoding: state, as: UTF8.self).contains("\"Bo\""))
            let results = try await RaceResult.query(on: app.db).filter(\.$race == code).all()
            #expect(Set(results.map(\.name)) == ["Deleted player", "Bo"])
            #expect(try await directory.recent().first { $0.code == code }?.players.sorted() == ["Bo", "Deleted player"])
            #expect(try await stats(for: bo.id!, on: app.db).races == 1)
        }
    }

    @Test func aFormingSeasonPassesToTheNextPlayer() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), boID = try await id(bo)
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            let alone = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await ann.call(.POST, "api/seasons/\(season.id)/loans",
                               LoanRequest(with: boID, lend: true, principal: 100, repay: 100, dueAfter: 1), as: [LoanView].self)

            try await ann.call(.DELETE, "api/me", as: String.self, status: .noContent)
            let left = try #require(try await bo.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(left.host == boID && left.standings.map(\.player) == [boID] && left.name == "Deleted player's season")
            #expect(try await bo.call(.GET, "api/seasons/\(season.id)/loans", as: [LoanView].self)?.map(\.state) == [.withdrawn])
            #expect(try await Season.find(alone.id, on: app.db) == nil)
            #expect(try await bo.call(.POST, "api/seasons/\(season.id)/next", Empty())?.members.contains { $0.id == boID.uuidString } == true)
        }
    }

    @Test func aRunningSeasonStillCollectsWhatTheyOwed() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let annID = try await id(ann), boID = try await id(bo)
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await Season.query(on: app.db).filter(\.$id == season.id).set(\.$status, to: .running).update()
            let loan = Loan(season: season.id, lender: annID, borrower: boID, proposedBy: annID, principal: 1_000, repay: 1_200, dueAfter: 1)
            loan.state = .active
            try await loan.create(on: app.db)

            try await bo.call(.DELETE, "api/me", as: String.self, status: .noContent)
            try await Loans.collect(season: season.id, upTo: 1, on: app.db)
            #expect(try await Loan.find(loan.id, on: app.db)?.state == .repaid)
            let view = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(view.status == .running && view.standings.map(\.player) == [annID] && view.standings[0].coins == 11_200)
        }
    }

    @Test func aSeasonLeftToItsBotsIsOver() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(), as: SeasonView.self))
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(lobby.code)/cancel", Empty(), as: String.self, status: .noContent)
            try await ann.call(.DELETE, "api/me", as: String.self, status: .noContent)
            let left = try #require(try await bo.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(left.status == .finished && left.standings.count == 7)
        }
    }
}
