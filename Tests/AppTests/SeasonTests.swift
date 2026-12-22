@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite struct SeasonTests {
    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    /// Saves are queued, so an earlier one may be all there is yet.
    private func saved(_ app: Application, _ code: String) async throws -> Room.Snapshot {
        let version = try #require(try await Client(app).call(.GET, "api/rooms/\(code)")).version
        for _ in 0..<200 {
            if let row = try await SavedRace.find(code, on: app.db),
               let snapshot = try? SnapshotFormat.decode(Room.Snapshot.self, from: row.state), case .racing = snapshot.phase,
               snapshot.version >= version {
                return snapshot
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw Abort(.internalServerError, reason: "race \(code) never started")
    }

    /// Ends the race with `order` finishing in that order and every other chariot flipped, as the server records it.
    @discardableResult
    private func finish(_ app: Application, _ code: String, order: [Faction], team: (inout Team) -> Void = { _ in }) async throws -> Room {
        var snapshot = try await saved(app, code)
        guard case .racing(var race) = snapshot.phase else { throw Abort(.conflict, reason: "race \(code) is not racing") }
        for i in race.chariots.indices {
            team(&race.chariots[i].stats.team)
            if let place = order.firstIndex(of: race.chariots[i].faction) {
                race.chariots[i].status = .finished
                race.chariots[i].finishRemaining = 10 - place
            } else {
                race.chariots[i].status = .flipped
            }
        }
        race.stage = .over
        snapshot.phase = .racing(race)
        let room = try Room(snapshot, store: nil)
        let summary = await room.summary
        let directory = RaceDirectory(db: app.db)
        try await directory.waitUntilRacing(code)
        try await directory.record(summary, host: snapshot.host)
        try await directory.releaseAll(race: code)
        return room
    }

    @Test func playersFormASeasonWithStables() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(name: "Ludi Romani", bots: 0), as: SeasonView.self))
            #expect(season.status == .forming && season.racesPlanned == 10 && season.joined && season.standings.count == 1)
            #expect(season.standings[0].coins == 10_000 && season.standings[0].ready == 5)
            let joined = try #require(try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self))
            #expect(joined.joined && joined.standings.count == 2)
            #expect(try await bo.call(.GET, "api/stable?season=\(season.id)", as: StableView.self)?.entries.count == 5)
            try await bo.call(.GET, "api/stable", as: StableView.self, status: .notFound)
            #expect(try await bo.call(.GET, "api/seasons", as: [SeasonSummary].self)?.first?.entrants == 2)
            try await bo.call(.POST, "api/seasons/\(season.id)/next", Empty(), status: .forbidden)
            try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 11, bots: 0), as: SeasonView.self, status: .badRequest)
        }
    }

    /// The home page's Seasons panel sorts seasons into yours, open to join and the rest from these flags.
    @Test func seasonListTellsEachPlayerWhereTheyStand() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(name: "Ludi", races: 2, bots: 0), as: SeasonView.self))
            let host = try #require(try await ann.call(.GET, "api/seasons", as: [SeasonSummary].self)?.first { $0.id == season.id })
            #expect(host.joined && host.hosting && host.racesRun == 0 && host.live == nil && host.status == .forming)
            let other = try #require(try await bo.call(.GET, "api/seasons", as: [SeasonSummary].self)?.first { $0.id == season.id })
            #expect(!other.joined && !other.hosting)

            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            let racing = try #require(try await bo.call(.GET, "api/seasons", as: [SeasonSummary].self)?.first { $0.id == season.id })
            #expect(racing.joined && !racing.hosting && racing.live == lobby.code)
        }
    }

    @Test func eachSeasonStartsAFreshStableAndPurse() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let own = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(name: "Home"), as: StableView.self))
            let me = try #require(try await StableEntry.find(own.entries[0].id, on: app.db))
            try await Ledger.post("purchase", -2_500, to: try await me.$stable.get(on: app.db).player, on: app.db)

            let one = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            let two = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            let first = try #require(try await ann.call(.GET, "api/stable?season=\(one.id)", as: StableView.self))
            let second = try #require(try await ann.call(.GET, "api/stable?season=\(two.id)", as: StableView.self))
            #expect(Set([own.id, first.id, second.id]).count == 3)
            #expect(first.coins == 10_000 && second.coins == 10_000 && one.standings[0].coins == 10_000)
            #expect(try await ann.call(.GET, "api/stable", as: StableView.self)?.coins == 7_500)
        }
    }

    @Test func aPlayerWhoStepsAwayBeforeBettingGetsTheLateBet() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let base = "api/rooms/\(try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty())).code)"
            try await ann.call(.POST, "\(base)/start", Empty())
            let room = try #require(try await bo.call(.POST, "\(base)/away", BotRequest(kind: .steady)))
            #expect(room.book?.window == .pre && room.book?.waitingFor == [room.host])
            let annFaction = try #require(room.race?.chariots.first { $0.owner == room.host }).faction
            let open = try #require(try await ann.call(.POST, "\(base)/bets", BetsRequest(bets: [.init(selections: [annFaction], stake: 1_000)])))
            #expect(open.book?.window == nil && open.book?.bets.contains { $0.bettor == room.you && $0.stake == Book.defaultStake } == true)
            #expect(open.race?.awaitingOrders == [annFaction])
        }
    }

    @Test func everyoneBetsBeforeTheRaceAndTheWinnerPays() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), cy = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await cy.call(.POST, "api/seasons/\(season.id)/join", JoinSeasonRequest(bettor: true), as: SeasonView.self)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(lobby.members.count == 2)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/start", Empty())

            let room = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)"))
            let book = try #require(room.book)
            #expect(book.window == .pre && Set(book.waitingFor) == Set([room.host, room.members[1].id]) && book.purse == 10_000)
            let race = try #require(room.race)
            let annFaction = try #require(race.chariots.first { $0.owner == room.host }).faction
            let boID = room.members[1].id
            let boFaction = try #require(race.chariots.first { $0.owner == boID }).faction
            try await ann.call(.POST, "api/rooms/\(lobby.code)/orders", OrdersRequest(speeds: [annFaction.rawValue: 1]), status: .conflict)

            try await ann.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: [.init(selections: [annFaction], stake: 2_000)]))
            try await cy.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: [.init(selections: [boFaction], stake: 1_000)]))
            let hidden = try #require(try await bo.call(.GET, "api/rooms/\(lobby.code)")?.book)
            #expect(hidden.bets.isEmpty && hidden.waitingFor == [boID] && hidden.yours.isEmpty)
            try await bo.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: [.init(selections: [boFaction], stake: 1_000)]))

            let open = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)")?.book)
            let bots = (race.chariots.count - 2) * Book.botStake
            let pool = 4_000 + bots
            #expect(open.window == nil && open.pool == pool && open.odds?["win"]?[annFaction.rawValue] == pool / 2_000)

            let over = try await finish(app, lobby.code, order: [annFaction, boFaction])
            let done = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            let coins = Dictionary(uniqueKeysWithValues: done.standings.map { ($0.name, $0.coins) })
            let annName = try #require(room.members.first { $0.id == room.host }).name
            let settled = try #require(await over.view(for: room.members[1].id, since: nil).book?.settlement)
            #expect(settled.pool == pool && settled.winner == annFaction && settled.bets.count == 3 + race.chariots.count - 2)
            #expect(settled.purses.first { $0.name == annName }?.after == coins[annName])
            #expect(settled.purses.first { $0.after == 9_000 } != nil)
            #expect(settled.moneyChangers == pool - settled.bets.reduce(0) { $0 + $1.paid })

            let ledger = try #require(try await ann.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(ledger.rows.map(\.kind) == ["starting", "bet", "payout"] && ledger.balance == coins[annName])
            #expect(ledger.rows[1].faction == annFaction && ledger.rows[1].timing == .pre && ledger.rows[1].raceNumber == 1 && ledger.rows[1].amount == -2_000)
            #expect(ledger.rows.map(\.balance) == [10_000, 8_000, ledger.balance] && ledger.staked == 2_000 && ledger.won == ledger.balance - 8_000)
            let purse = try #require(try await cy.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(purse.balance == 9_000 && purse.rows.map(\.amount) == [10_000, -1_000])
            #expect(coins[annName] == 10_000 - 2_000 + min(pool / 2_000 * 2_000, pool))
            #expect(done.standings.first { $0.bettor }?.coins == 9_000)
            #expect(try await BetRecord.query(on: app.db).filter(\.$race == lobby.code).count() == 3 + race.chariots.count - 2)
        }
    }

    @Test func sideBetsPassBetweenPlayersAtTheFinish() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(lobby.code)/sidebets", SideBetOffer(proposition: .wins, selections: [.red], stake: 100, against: 100), status: .conflict)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/start", Empty())
            let room = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)"))
            let race = try #require(room.race)
            let boID = room.members[1].id
            let annFaction = try #require(race.chariots.first { $0.owner == room.host }).faction
            let boFaction = try #require(race.chariots.first { $0.owner == boID }).faction

            let offered = try #require(try await ann.call(.POST, "api/rooms/\(lobby.code)/sidebets",
                                                          SideBetOffer(to: boID, proposition: .beats, selections: [annFaction, boFaction], stake: 1_000, against: 500))?.book)
            let bet = try #require(offered.sideBets.first)
            #expect(bet.state == .offered && offered.purse == 9_000)
            let seen = try #require(try await bo.call(.GET, "api/rooms/\(lobby.code)")?.book)
            #expect(seen.sideBets.map(\.id) == [bet.id])
            try await ann.call(.POST, "api/rooms/\(lobby.code)/sidebets/\(bet.id)/accept", Empty(), status: .forbidden)
            try await bo.call(.POST, "api/rooms/\(lobby.code)/sidebets/\(bet.id)/accept", Empty())

            try await ann.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: [.init(selections: [annFaction], stake: 1_000)]))
            try await bo.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: [.init(selections: [boFaction], stake: 1_000)]))
            let over = try await finish(app, lobby.code, order: [annFaction, boFaction])
            let settled = try #require(await over.view(for: room.host, since: nil).book?.settlement)
            #expect(settled.sideBets.count == 1 && settled.sideBets[0].amount == 500)

            let boLedger = try #require(try await bo.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            let lost = try #require(boLedger.rows.last)
            #expect(lost.kind == "sideBet" && lost.amount == -500 && lost.backed == false && lost.proposition == .beats && boLedger.side == -500)
            let annLedger = try #require(try await ann.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(annLedger.rows.last?.kind == "sideBetWon" && annLedger.side == 500 && annLedger.rows.last?.counterparty != nil)
            #expect(try await SideBetRecord.query(on: app.db).filter(\.$race == lobby.code).first()?.result == "proposer")
        }
    }

    @Test func skullduggeryIsPlannedWithTheBetsAndPaidAtTheFinish() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(lobby.code)/start", Empty())
            let room = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)"))
            let race = try #require(room.race)
            let boID = room.members[1].id
            let annFaction = try #require(race.chariots.first { $0.owner == room.host }).faction
            let boFaction = try #require(race.chariots.first { $0.owner == boID }).faction
            let bet = [BetSlip(selections: [annFaction], stake: 1_000)]

            let own = Plot(target: annFaction, drug: 500, drugHorses: [0])
            try await ann.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: bet, plot: own), status: .badRequest)
            let plot = Plot(target: boFaction, bribe: .slow, bribeAmount: 3_000, drug: 2_000, drugHorses: [0, 1, 2, 3],
                            security: .init(bribery: 500))
            try await ann.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: bet, plot: plot))
            #expect(try await ann.call(.GET, "api/rooms/\(lobby.code)")?.book?.purse == 10_000 - 1_000 - 5_500)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/bribe", Empty(), status: .conflict)
            try await bo.call(.POST, "api/rooms/\(lobby.code)/bets",
                              BetsRequest(bets: [.init(selections: [boFaction], stake: 1_000)], plot: Plot(security: .init(drugs: 1_000))))

            // 2,000 against 1,000 of security: two drug points, before the first move (24.4).
            let drugged = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)")?.race?.chariots.first { $0.faction == boFaction })
            #expect(drugged.stats.team.horses.reduce(0) { $0 + $1.damage } == 2)
            try await bo.call(.POST, "api/rooms/\(lobby.code)/bribe", Empty(), status: .conflict)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/bribe", Empty(), as: RaceView.self)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/bribe", Empty(), status: .conflict)

            let over = try await finish(app, lobby.code, order: [annFaction, boFaction])
            let settled = try #require(await over.view(for: room.host, since: nil).book?.settlement)
            #expect(settled.foulPlay.map(\.device) == [.drug, .slow] && settled.purses.first { $0.bettor == room.host }?.plotted == 5_500)
            let ledger = try #require(try await ann.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(ledger.plotted == 5_500 && ledger.rows.contains { $0.kind == "skullduggery" && $0.amount == -5_000 && $0.faction == boFaction })
            let boLedger = try #require(try await bo.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(boLedger.rows.contains { $0.kind == "security" && $0.amount == -1_000 })
            let stables = try await Stable.query(on: app.db).filter(\.$season == season.id).all().map { try $0.requireID() }
            let raced = try await StableEntry.query(on: app.db).filter(\.$stable.$id ~~ stables).all().filter { $0.races == 1 }
            #expect(raced.count == 2 && raced.allSatisfy { $0.chariot.team.horses.allSatisfy { $0.drugged == nil } && $0.chariot.team.bribed == nil })
        }
    }

    @Test func loansMoveMoneyAndADefaultIsBankruptcy() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), cy = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 3, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await cy.call(.POST, "api/seasons/\(season.id)/join", JoinSeasonRequest(bettor: true), as: SeasonView.self)
            let joined = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host && !$0.bettor }).player
            let cyID = try #require(joined.standings.first { $0.bettor }).player
            let loans = "api/seasons/\(season.id)/loans"

            try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 1_000, repay: 900, dueAfter: 1), as: [LoanView].self, status: .badRequest)
            try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 1_050, repay: 1_200, dueAfter: 1), as: [LoanView].self, status: .badRequest)
            try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 1_000, repay: 1_200, dueAfter: 4), as: [LoanView].self, status: .badRequest)
            // Bo borrows 5,000 from Ann, 6,000 back after race 1; Cy lends Bo 2,000 more, due after race 2.
            let offered = try #require(try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 5_000, repay: 6_000, dueAfter: 1), as: [LoanView].self))
            let first = try #require(offered.first)
            try await ann.call(.POST, "\(loans)/\(first.id)/accept", Empty(), as: [LoanView].self, status: .conflict)
            try await bo.call(.POST, "\(loans)/\(first.id)/accept", Empty(), as: [LoanView].self)
            let second = try #require(try await bo.call(.POST, loans, LoanRequest(with: cyID, lend: false, principal: 2_000, repay: 2_500, dueAfter: 2), as: [LoanView].self)?.last)
            try await cy.call(.POST, "\(loans)/\(second.id)/accept", Empty(), as: [LoanView].self)
            var standings = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self)).standings
            #expect(standings.first { $0.player == boID }?.coins == 17_000 && standings.first { $0.player == cyID }?.coins == 8_000)

            // Bo spends it all, so can't repay after race 1.
            try await Ledger.post(.purchase, -16_500, to: boID, season: season.id, on: app.db)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 100, repay: 100, dueAfter: 2), as: [LoanView].self, status: .conflict)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/start", Empty())
            let race = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)")?.race)
            _ = try await finish(app, lobby.code, order: race.chariots.map(\.faction))

            let after = try #require(try await ann.call(.GET, loans, as: [LoanView].self)).first { $0.id == first.id }
            #expect(after?.state == .defaulted && after?.paid == 500)
            #expect(try #require(try await cy.call(.GET, loans, as: [LoanView].self)).first?.state == .defaulted)
            standings = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self)).standings
            let b = try #require(standings.first { $0.player == boID })
            #expect(b.bankrupt && b.coins == 0)
            try await Ledger.post(.payout, 50_000, to: boID, season: season.id, on: app.db)
            #expect(try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self)).standings.last?.player == boID)
            let ledger = try #require(try await ann.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(ledger.loans == -4_500 && ledger.rows.contains { $0.kind == "repayment" && $0.amount == 500 && $0.counterparty != nil })
            try await bo.call(.POST, loans, LoanRequest(with: joined.host, lend: false, principal: 100, repay: 100, dueAfter: 3), as: [LoanView].self, status: .forbidden)

            let next = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(!next.members.contains { $0.id == boID.uuidString })
        }
    }

    @Test func theSeasonsHostEndsARaceAnotherPlayerHosts() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), cy = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            for other in [bo, cy] { try await other.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self) }
            // With no chariot to race, the season's host sits out and the first entrant who can race hosts.
            try await SeasonEntrant.query(on: app.db).filter(\.$player == season.host).set(\.$bettor, to: true).update()
            let race = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(race.host != season.host.uuidString)

            try await cy.call(.POST, "api/rooms/\(race.code)/stop", Empty(), as: String.self, status: .forbidden)
            // The player who opened it hosts it, but the season's host ends it.
            let boID = try #require(try await bo.call(.GET, "api/me", as: MeResponse.self)).id
            let opener = race.host == boID ? bo : cy
            try await opener.call(.POST, "api/rooms/\(race.code)/stop", Empty(), as: String.self, status: .forbidden)
            #expect(try #require(try await opener.call(.GET, "api/lobby", as: LobbyView.self)).yours.first?.season == true)
            let casual = try #require(try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await ann.call(.POST, "api/rooms/\(casual.code)/stop", Empty(), as: String.self, status: .forbidden)
            try await ann.call(.POST, "api/rooms/\(race.code)/stop", Empty(), as: String.self, status: .noContent)
            let after = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(after.live == nil && after.racesRun == 0 && after.schedule.map(\.status) == [.void])
        }
    }

    @Test func aSeasonRacersChariotsAreHandedOverOnlyOnceTheyreAway() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(lobby.code)/start", Empty())
            let boID = try #require(lobby.members.first { $0.id != lobby.host }).id
            try await ann.call(.POST, "api/rooms/\(lobby.code)/handover", HandOverRequest(player: boID), status: .conflict)
            #expect(try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)")).members.allSatisfy { $0.left != true })
        }
    }

    @Test func onlyTheSeasonsRacersJoinItsRaces() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), cy = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await cy.call(.POST, "api/seasons/\(season.id)/join", JoinSeasonRequest(bettor: true), as: SeasonView.self)
            let room = "api/rooms/" + (try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))).code
            let stranger = try await Client(app).withPlayer()
            for outsider in [stranger, cy] {
                try await outsider.call(.POST, "\(room)/join", Empty(), status: .forbidden)
                try await outsider.call(.POST, "\(room)/stop", Empty(), as: String.self, status: .forbidden)
                #expect(try await outsider.call(.GET, room)?.members.count == 2)
            }
            // A racer who left may come back.
            try await bo.call(.POST, "\(room)/leave", Empty(), as: String.self, status: .noContent)
            #expect(try await bo.call(.POST, "\(room)/join", Empty())?.members.count == 2)
        }
    }

    @Test func anOldLoanOfferCantBeTakenUpAfterABankruptcyOrItsRace() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 3, bots: 0), as: SeasonView.self))
            let joined = try #require(try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host }).player
            let loans = "api/seasons/\(season.id)/loans"
            var offers: [UUID] = []
            for due in [1, 3] {
                let made = try #require(try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 100, repay: 100, dueAfter: due), as: [LoanView].self))
                offers.append(try #require(made.first { $0.dueAfter == due }).id)
            }
            let race = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(race.code)/stop", Empty(), as: String.self, status: .noContent)
            try await bo.call(.POST, "\(loans)/\(offers[0])/accept", Empty(), as: [LoanView].self, status: .conflict)
            try await SeasonEntrant.query(on: app.db).filter(\.$player == boID).set(\.$bankrupt, to: true).update()
            try await bo.call(.POST, "\(loans)/\(offers[1])/accept", Empty(), as: [LoanView].self, status: .conflict)

            for _ in offers.count..<Loans.openOffers {
                try await Loan(season: season.id, lender: joined.host, borrower: boID, proposedBy: joined.host, principal: 100, repay: 100, dueAfter: 3).create(on: app.db)
            }
            try await SeasonEntrant.query(on: app.db).filter(\.$player == boID).set(\.$bankrupt, to: false).update()
            try await ann.call(.POST, loans, LoanRequest(with: boID, lend: true, principal: 100, repay: 100, dueAfter: 3), as: [LoanView].self, status: .conflict)
        }
    }

    @Test func aHostWhoCantRaceStillOpensTheNextRace() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 3, bots: 0), as: SeasonView.self))
            let joined = try #require(try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host }).player
            for row in try #require(try await Stables.find(of: season.host, season: season.id, on: app.db)).entries {
                row.carLost = true
                try await row.update(on: app.db)
            }
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(lobby.host == boID.uuidString && !lobby.members.contains { $0.id == season.host.uuidString })
            let race = try #require(try await bo.call(.POST, "api/rooms/\(lobby.code)/start", Empty())?.race)
            #expect(!race.chariots.contains { $0.owner == season.host.uuidString })
            _ = try await finish(app, lobby.code, order: race.chariots.map(\.faction))

            try await SeasonEntrant.query(on: app.db).filter(\.$season == season.id).filter(\.$player == season.host).set(\.$bankrupt, to: true).update()
            let second = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(second.host == boID.uuidString)
        }
    }

    @Test func othersStartARaceOnceTheHostGoesQuiet() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), cy = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 3, bots: 0), as: SeasonView.self))
            let path = "api/seasons/\(season.id)"
            let joined = try #require(try await bo.call(.POST, "\(path)/join", Empty(), as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host }).player
            try await cy.call(.POST, "\(path)/join", JoinSeasonRequest(bettor: true), as: SeasonView.self)
            #expect(try #require(joined.othersStartIn) > SiteSettings().seconds(.firstRaceGrace) - 60)
            try await bo.call(.POST, "\(path)/next", Empty(), status: .forbidden)

            let row = try #require(try await Season.find(season.id, on: app.db))
            row.createdAt = Date().addingTimeInterval(-SiteSettings().seconds(.firstRaceGrace))
            try await row.update(on: app.db)
            try await Client(app).signedUp().call(.POST, "\(path)/next", Empty(), status: .forbidden)
            let first = try #require(try await bo.call(.POST, "\(path)/next", Empty()))
            #expect(first.host == boID.uuidString && first.members.contains { $0.id == season.host.uuidString })
            let live = try #require(try await bo.call(.GET, path, as: SeasonView.self))
            #expect(live.host == season.host && live.othersStartIn == nil)
            try await ann.call(.POST, "api/rooms/\(first.code)/stop", Empty(), as: String.self, status: .noContent)

            // The wait starts again from the end of that race.
            #expect(try #require(try await bo.call(.GET, path, as: SeasonView.self)?.othersStartIn) > SiteSettings().seconds(.hostGrace) - 60)
            try await bo.call(.POST, "\(path)/next", Empty(), status: .forbidden)
            try await RaceRecord.query(on: app.db).filter(\.$id == first.code).set(\.$endedAt, to: Date().addingTimeInterval(-SiteSettings().seconds(.hostGrace))).update()
            try await SeasonEntrant.query(on: app.db).filter(\.$player == boID).set(\.$bankrupt, to: true).update()
            try await bo.call(.POST, "\(path)/next", Empty(), status: .forbidden)
            try await SeasonEntrant.query(on: app.db).filter(\.$player == boID).set(\.$bankrupt, to: false).update()
            // A bettor opens it, but a racer other than the quiet host runs it.
            #expect(try await cy.call(.POST, "\(path)/next", Empty())?.host == boID.uuidString)
        }
    }

    @Test func aRacerStartsASeasonLobbyItsHostLeftWaiting() async throws {
        let ann = Member(id: UUID().uuidString, name: "Ann"), bo = Member(id: UUID().uuidString, name: "Bo")
        let late = Date().addingTimeInterval(SiteSettings().seconds(.hostGrace) + 1)
        var rules = RaceRules(teams: .oneEach, fillLanes: true)
        let casual = Room(code: "CASUAL", track: Tracks.oval, host: ann, seats: 8, rules: rules, seed: 1, store: nil)
        try await casual.join(bo)
        await #expect(throws: Abort.self) { try await casual.start(by: bo.id, now: late) }

        rules.season = UUID()
        let room = Room(code: "SEASON", track: Tracks.oval, host: ann, seats: 8, rules: rules, seed: 1, store: nil)
        try await room.openBook([ann, bo].map { .init(id: $0.id, name: $0.name, purse: 1000, bettorOnly: false) })
        try await room.join(bo)
        #expect(try #require(await room.view(for: bo.id, since: nil).othersStartIn) > SiteSettings().seconds(.hostGrace) - 60)
        await #expect(throws: Abort.self) { try await room.start(by: bo.id) }
        await #expect(throws: Abort.self) { try await room.start(by: UUID().uuidString, now: late) }
        try await room.start(by: bo.id, now: late)
        #expect(await room.status != .open)
    }

    @Test func twoPlayersStartingAtOnceOpenOneRace() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 3, bots: 0), as: SeasonView.self))
            let joined = try #require(try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self))
            let row = try #require(try await Season.find(season.id, on: app.db))
            row.createdAt = .distantPast
            try await row.update(on: app.db)
            let start = { @Sendable (player: Client) async throws -> HTTPStatus in
                var status = HTTPStatus.imATeapot
                try await app.testing().test(.POST, "api/seasons/\(season.id)/next", beforeRequest: { req in
                    req.headers.replaceOrAdd(name: .cookie, value: player.cookie ?? "")
                }, afterResponse: { status = $0.status })
                return status
            }
            async let a = start(ann)
            async let b = start(bo)
            let statuses = try await [a, b]
            #expect(statuses.filter { $0 == .ok }.count == 1 && statuses.contains(.conflict))
            let open = try await RaceRecord.query(on: app.db).filter(\.$host ~~ joined.standings.map(\.player))
                .filter(\.$status == Room.Status.open.rawValue).count()
            #expect(open == 1)
        }
    }

    @Test func theHostHandsTheSeasonOver() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            let path = "api/seasons/\(season.id)"
            let joined = try #require(try await bo.call(.POST, "\(path)/join", Empty(), as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host }).player
            try await bo.call(.POST, "\(path)/host", SeasonHostRequest(to: boID), as: SeasonView.self, status: .forbidden)
            for nobody in [season.host, UUID()] {
                try await ann.call(.POST, "\(path)/host", SeasonHostRequest(to: nobody), as: SeasonView.self, status: .badRequest)
            }
            #expect(try await ann.call(.POST, "\(path)/host", SeasonHostRequest(to: boID), as: SeasonView.self)?.host == boID)
            try await ann.call(.POST, "\(path)/next", Empty(), status: .forbidden)
            #expect(try await bo.call(.POST, "\(path)/next", Empty())?.host == boID.uuidString)
        }
    }

    @Test func entrantsBusyInAnotherRaceAreStillSeated() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let other = try #require(try await bo.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await ann.call(.POST, "api/rooms/\(other.code)/join", Empty())
            try await bo.call(.POST, "api/rooms/\(other.code)/start", Empty())

            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(Set(lobby.members.map(\.id)) == Set(other.members.map(\.id) + [season.host.uuidString]))
            #expect(try await bo.call(.GET, "api/me", as: MeResponse.self)?.races == [other.code, lobby.code])
        }
    }

    @Test func anEntrantSittingOutCantSpendStakedMoney() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            let joined = try #require(try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host }).player
            let rows = try #require(try await Stables.find(of: boID, season: season.id, on: app.db)).entries
            for row in rows {
                row.carLost = true
                try await row.update(on: app.db)
            }
            let buy = "api/stable/entries/\(try rows[0].requireID())/buy"
            _ = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await bo.call(.POST, buy, BuyRequest(item: .car), as: StableView.self, status: .conflict)
        }
    }

    @Test func aLoanRepaidEarlyIsSettled() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            let joined = try #require(try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self))
            let boID = try #require(joined.standings.first { $0.player != joined.host }).player
            let loans = "api/seasons/\(season.id)/loans"
            let loan = try #require(try await bo.call(.POST, loans, LoanRequest(with: season.host, lend: false, principal: 3_000, repay: 3_300, dueAfter: 2), as: [LoanView].self)?.first)
            try await bo.call(.POST, "\(loans)/\(loan.id)/repay", Empty(), as: [LoanView].self, status: .conflict)
            try await bo.call(.POST, "\(loans)/\(loan.id)/withdraw", Empty(), as: [LoanView].self)
            try await ann.call(.POST, "\(loans)/\(loan.id)/accept", Empty(), as: [LoanView].self, status: .conflict)
            let again = try #require(try await bo.call(.POST, loans, LoanRequest(with: season.host, lend: false, principal: 3_000, repay: 3_300, dueAfter: 2), as: [LoanView].self)?.last)
            try await ann.call(.POST, "\(loans)/\(again.id)/accept", Empty(), as: [LoanView].self)
            try await ann.call(.POST, "\(loans)/\(again.id)/repay", Empty(), as: [LoanView].self, status: .conflict)
            let repaid = try #require(try await bo.call(.POST, "\(loans)/\(again.id)/repay", Empty(), as: [LoanView].self)?.last)
            #expect(repaid.state == .repaid && repaid.paid == 3_300)
            let standings = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self)).standings
            #expect(standings.first { $0.player == boID }?.coins == 9_700 && standings.first { $0.player == season.host }?.coins == 10_300)
        }
    }

    @Test func anUnracedStableIsBuiltAgainWithItsPurseKept() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            let fast = Preparation(driver: 1, car: .light, teamSpeed: 2, endurance: 1, name: "Celer")
            let tough = Preparation(driver: 0, car: .heavy, teamSpeed: 0, endurance: 2, name: "Murus")
            let built = try #require(try await ann.call(.PUT, "api/stable?season=\(season.id)",
                                                        CreateStableRequest(name: "Domus", builds: [fast, tough, fast, tough, fast]), as: StableView.self))
            #expect(built.name == "Domus" && built.coins == 10_000 && built.entries.count == 5)
            #expect(built.entries.filter { $0.name == "Celer" }.allSatisfy { $0.chariot.car.type == .light } && built.entries.filter { $0.name == "Murus" }.count == 2)
            let bad = Preparation(driver: 2, car: .heavy, teamSpeed: 2, endurance: 2)
            try await ann.call(.PUT, "api/stable?season=\(season.id)", CreateStableRequest(builds: [bad]), as: StableView.self, status: .badRequest)

            let row = try #require(try await StableEntry.find(built.entries[0].id, on: app.db))
            row.races = 1
            try await row.update(on: app.db)
            try await ann.call(.PUT, "api/stable?season=\(season.id)", CreateStableRequest(), as: StableView.self, status: .conflict)
        }
    }

    @Test func guestsMustSignInToPlaySeasonsOrKeepAStable() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), guest = Client(app)
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            try await guest.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self, status: .forbidden)
            try await guest.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self, status: .forbidden)
            try await guest.call(.POST, "api/seasons/\(season.id)/join", JoinSeasonRequest(bettor: true), as: SeasonView.self, status: .forbidden)
            try await guest.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self, status: .forbidden)
            #expect(try await guest.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self)?.standings.count == 1)
            let room = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await guest.call(.POST, "api/rooms/\(room.code)/bets", BetsRequest(bets: []), status: .forbidden)
        }
    }

    @Test func aSeasonRaceIsAdvancedWithUpToTwoStableChariotsEach() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            let room = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            #expect(room.rules.ruleset == .advanced && room.rules.stableEntries && room.rules.chariotsEach == 2 && room.rules.season == season.id)
            #expect(room.members.count == 2 && room.members.allSatisfy { $0.stableEntries?.count == 1 })
            try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty(), status: .conflict)
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await Client(app).signedUp().call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self, status: .conflict)

            let stable = try #require(try await bo.call(.GET, "api/stable?season=\(season.id)", as: StableView.self))
            let two = Array(stable.entries.prefix(2).map(\.id))
            let three = Array(stable.entries.prefix(3).map(\.id))
            try await bo.call(.POST, "api/rooms/\(room.code)/entry", EntryRequest(entries: three), status: .badRequest)
            try await bo.call(.POST, "api/rooms/\(room.code)/entry", EntryRequest(entries: (0..<3).map { _ in UUID() }), status: .badRequest)
            try await bo.call(.POST, "api/rooms/\(room.code)/entry", EntryRequest(entries: two))
            try await ann.call(.POST, "api/rooms/\(room.code)/start", Empty())

            let snapshot = try await saved(app, room.code)
            guard case .racing(let race) = snapshot.phase else { return }
            let boID = try #require(room.members.first { $0.id != room.host }).id
            #expect(race.ruleset == .advanced && race.chariots.count == 8)
            #expect(race.chariots.filter { $0.owner == boID }.count == 2 && race.chariots.filter { $0.owner == room.host }.count == 1)
            #expect(Set(snapshot.stableFactions?.values.map { $0 } ?? []) == Set(two + [room.members[0].stableEntries![0]]))

            let view = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(view.status == .running && view.live == room.code && view.schedule.map(\.number) == [1])
            try await ann.call(.POST, "api/rooms/\(room.code)/rematch", Empty(), status: .conflict)
        }
    }

    /// `cut` horses are cut free and the rest of `lost` die in the traces.
    @Test(arguments: [(2, 0), (2, 1), (2, 2), (3, 1), (3, 3), (4, 2), (4, 4)], [false, true])
    func horsesLostTogetherAreBoughtBackOneByOne(loss: (lost: Int, cut: Int), inSeason: Bool) async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let room: RoomView, query: String
            if inSeason {
                let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 3, bots: 0), as: SeasonView.self))
                try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
                room = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
                query = "?season=\(season.id)"
            } else {
                room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, stableEntries: true)))
                try await bo.call(.POST, "api/rooms/\(room.code)/join", Empty())
                for player in [ann, bo] {
                    let stable = try #require(try await player.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
                    try await player.call(.POST, "api/rooms/\(room.code)/entry", EntryRequest(entries: [stable.entries[0].id]))
                }
                query = ""
            }
            try await ann.call(.POST, "api/rooms/\(room.code)/start", Empty())
            let snapshot = try await saved(app, room.code)
            guard case .racing(let race) = snapshot.phase else { return }
            let faction = try #require(race.chariots.first { $0.owner == room.host }).faction
            let entry = try #require(snapshot.stableFactions?[faction])

            // The first `cut` dead horses are cut free; the last horse is hurt when it lives.
            let finished = try await finish(app, room.code, order: []) { team in
                for h in 0..<loss.lost { team.horses[h].damage = team.horses[h].speed }
                if loss.lost < 4 { team.horses[3].damage = 1 }
                team.horses.removeFirst(loss.cut)
                team.cutLoose = Array(0..<loss.cut)
                team.horsesLost = loss.lost
            }
            let carry = try #require(await finished.view(for: room.host, since: nil).carryOver?.first { $0.entry == entry })
            #expect(carry.horses.map(\.dead) == (0..<4).map { $0 < loss.lost } && carry.bench.contains(.horseKilled))
            if loss.lost < 4 { #expect(carry.horses[3].hurt == 1 && carry.horses[3].damage == 0) }

            let owner = try #require(UUID(uuidString: room.host))
            let row = try #require(try await StableEntry.find(entry, on: app.db))
            let season = try await Stable.find(row.$stable.id, on: app.db)?.season
            #expect(row.chariot.team.horses.count == 4 - loss.cut && row.outOfAction)
            // Only the horses are under test.
            row.carLost = false
            row.driverKilled = false
            try await row.update(on: app.db)

            for left in stride(from: loss.lost, to: 0, by: -1) {
                await #expect(throws: Abort.self) { try await Stables.pick([entry], of: owner, season: season, on: app.db) }
                let view = try #require(try await ann.call(.GET, "api/stable\(query)", as: StableView.self)?.entries.first { $0.id == entry })
                let team = view.chariot.team
                let slot = team.horses.firstIndex(where: \.isDead) ?? team.horses.count
                #expect(team.horses.filter(\.isDead).count + 4 - team.horses.count == left)
                let bought = try #require(try await ann.call(.POST, "api/stable/entries/\(entry)/buy", BuyRequest(item: .horse, horse: slot, spend: 500), as: StableView.self))
                #expect(bought.coins == 10_000 - 500 * (loss.lost - left + 1))
            }
            let home = try #require(try await StableEntry.find(entry, on: app.db)).chariot.team
            #expect(home.horses.count == 4 && !home.needsHorse && home.horsesLost == 0 && home.startingEndurance >= 1)
            #expect(try await Stables.pick([entry], of: owner, season: season, on: app.db).count == 1)
            let arrange = "api/stable/entries/\(entry)/arrange"
            try await ann.call(.POST, arrange, ArrangeRequest(order: [0, 1]), as: StableView.self, status: .badRequest)
            try await Client(app).signedUp().call(.POST, arrange, ArrangeRequest(order: [3, 2, 1, 0]), as: StableView.self, status: .notFound)
            let placed = try #require(try await ann.call(.POST, arrange, ArrangeRequest(order: [3, 2, 1, 0]), as: StableView.self))
            #expect(placed.entries.first { $0.id == entry }?.chariot.team.horses == home.horses.reversed() && placed.coins == 10_000 - 500 * loss.lost)
            let untouched = try #require(placed.entries.first { $0.id != entry }).id
            try await ann.call(.POST, "api/stable/entries/\(untouched)/arrange", ArrangeRequest(order: [3, 2, 1, 0]), as: StableView.self, status: .conflict)
            for extra in [0, 4] {
                try await ann.call(.POST, "api/stable/entries/\(entry)/buy", BuyRequest(item: .horse, horse: extra, spend: 500), as: StableView.self, status: .conflict)
            }
        }
    }

    @Test func aFinishedRaceScoresAndAVoidOneDoesNot() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)

            let first = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(first.code)/stop", Empty(), as: String.self, status: .noContent)
            let afterVoid = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(afterVoid.schedule.map(\.status) == [.void] && afterVoid.racesRun == 0 && afterVoid.live == nil)

            let second = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(second.code)/start", Empty())
            let snapshot = try await saved(app, second.code)
            guard case .racing(let race) = snapshot.phase else { return }
            let annID = second.host, boID = try #require(second.members.first { $0.id != annID }).id
            let annFaction = try #require(race.chariots.first { $0.owner == annID }).faction
            let boFaction = try #require(race.chariots.first { $0.owner == boID }).faction
            try await finish(app, second.code, order: [annFaction, boFaction])

            let view = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(view.racesRun == 1 && view.schedule.map(\.status) == [.void, .finished] && view.status == .running)
            let annRow = try #require(view.standings.first { $0.player.uuidString == annID })
            let boRow = try #require(view.standings.first { $0.player.uuidString == boID })
            #expect(annRow.wins == 1 && annRow.points == 14 && annRow.starts == 1)
            #expect(boRow.placed == 1 && boRow.points == 8 && view.standings.first?.player == annRow.player)
            let entry = try #require(snapshot.stableFactions?[annFaction])
            #expect(try await StableEntry.find(entry, on: app.db)?.races == 1)

            let third = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(third.code)/start", Empty())
            let s3 = try await saved(app, third.code)
            guard case .racing(let race3) = s3.phase else { return }
            try await finish(app, third.code, order: [try #require(race3.chariots.first { $0.owner == boID }).faction])
            let done = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(done.status == .finished && done.racesRun == 2)
            try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty(), status: .conflict)
        }
    }

    // MARK: Bot rivals

    @Test func botRivalsFillTheLanesPeopleLeave() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp(), cy = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2), as: SeasonView.self))
            #expect(season.bots == 7 && season.standings.count == 1)
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await cy.call(.POST, "api/seasons/\(season.id)/join", JoinSeasonRequest(bettor: true), as: SeasonView.self)
            let lobby = try #require(try await ann.call(.POST, "api/seasons/\(season.id)/next", Empty()))
            let bots = lobby.members.filter { $0.bot != nil }
            #expect(lobby.members.count == 8 && bots.count == 6)
            #expect(bots.allSatisfy { $0.stableEntries?.count == 1 })
            #expect(Set(bots.map(\.name)).count == 6)
            try await ann.call(.POST, "api/rooms/\(lobby.code)/bots/remove", BotRequest(id: bots[0].id), status: .conflict)
            let entered = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            let rivals = entered.standings.filter { $0.bot != nil }
            #expect(entered.standings.count == 9 && rivals.count == 6)
            #expect(rivals.allSatisfy { $0.coins == 10_000 && $0.ready == 5 && !$0.bettor })

            try await ann.call(.POST, "api/rooms/\(lobby.code)/start", Empty())
            let room = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)")), race = try #require(room.race), book = try #require(room.book)
            let people = Set(room.members.filter { $0.bot == nil }.map(\.id))
            let botChariots = race.chariots.filter { !people.contains($0.owner) }.map(\.stats.name)
            #expect(Set(botChariots).count == 6 && !botChariots.contains(nil))
            #expect(room.members.count == 8 && Set(book.waitingFor) == people)
            let sealed = try #require(try await saved(app, lobby.code).book).sealed
            #expect(sealed.count == 6 && book.sealedPool == sealed.values.joined().reduce(0) { $0 + $1.stake })
            #expect(sealed.allSatisfy { id, bets in bets.contains { bet in race.chariots.contains { $0.faction == bet.selections[0] && $0.owner == id } } })
            // A bot answers between turns: no to backing what it would never bet against, yes to a gift.
            let itsOwn = try #require(race.chariots.first { $0.owner == bots[0].id }).faction
            let rival = try #require(race.chariots.first { $0.owner == bots[1].id }).faction
            for (on, stake, against) in [(itsOwn, 5_000, 100), (rival, 4_000, 100)] {
                try await ann.call(.POST, "api/rooms/\(lobby.code)/sidebets",
                                   SideBetOffer(to: bots[0].id, proposition: .wins, selections: [on], stake: stake, against: against))
            }
            let answered = try #require(try await ann.call(.GET, "api/rooms/\(lobby.code)")?.book).sideBets
            #expect(answered.map(\.state) == [.declined, .accepted])

            for (client, id) in [(ann, room.host), (bo, try #require(people.first { $0 != room.host }))] {
                let own = try #require(race.chariots.first { $0.owner == id }).faction
                try await client.call(.POST, "api/rooms/\(lobby.code)/bets", BetsRequest(bets: [.init(selections: [own], stake: 100)]))
            }
            let winner = try #require(race.chariots.first { $0.owner == bots[0].id }).faction
            try await finish(app, lobby.code, order: [winner])
            let after = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            let first = try #require(after.standings.first { $0.player.uuidString == bots[0].id })
            #expect(first.wins == 1 && first.starts == 1 && first.points == 14 && first.ready == 5)
            let losers = after.standings.filter { $0.bot != nil && $0.player != first.player }
            #expect(losers.allSatisfy { $0.starts == 1 && $0.ready == 4 })
            // Each purse moved by its own bets, side bets and plans alone.
            for bot in rivals {
                let rows = try await CoinTransaction.query(on: app.db).filter(\.$player == bot.player).filter(\.$race == lobby.code).all()
                let bets = -rows.filter { $0.kind == .bet }.reduce(0) { $0 + $1.amount }
                #expect(bets == sealed[bot.player.uuidString]?.reduce(0) { $0 + $1.stake })
                #expect(after.standings.first { $0.player == bot.player }?.coins == 10_000 + rows.reduce(0) { $0 + $1.amount })
            }
            // Every result keeps the build its stable chariot was bought with, the race's rules and each racer's net once.
            let results = try await RaceResult.query(on: app.db).filter(\.$race == lobby.code).all()
            #expect(results.count == race.chariots.count && results.allSatisfy { $0.preparation != nil && $0.buildCode == $0.preparation?.buildCode })
            #expect(results.allSatisfy { $0.season == season.id && $0.trackID == Tracks.oval.id && $0.ruleset == .advanced && $0.byTheBook == false && $0.endedAt != nil })
            for bot in rivals {
                let mine = results.filter { $0.player == bot.player }
                let net = try await CoinTransaction.query(on: app.db).filter(\.$player == bot.player).filter(\.$race == lobby.code).all().reduce(0) { $0 + $1.amount }
                #expect(mine.allSatisfy { $0.bot == bot.bot } && mine.compactMap(\.money) == [net])
                // Built to its type and temper.
                #expect(mine.first?.buildCode == bot.bot.map { k in
                    let b = k.build(bot.temper)
                    return Preparation(driver: b.driver, car: b.car, teamSpeed: b.teamSpeed, endurance: b.endurance).buildCode
                })
            }
            let board = try #require(try await ann.call(.GET, "api/leaderboard", as: LeaderboardView.self))
            let winnerKind = try #require(rivals.first { $0.player == first.player }?.bot)
            let preset = try #require(board.rows.first { $0.entrant == "bot:\(winnerKind.rawValue)" })
            #expect(preset.bot && preset.wins >= 1 && preset.money != nil)
            let racers = board.rows.filter { people.contains($0.entrant) }
            #expect(racers.count == 2 && racers.allSatisfy { $0.races == 1 && $0.wins == 0 && $0.losses == 1 && $0.money != nil })
            #expect(racers.contains { $0.you } && Set(results.compactMap(\.buildCode)).isSubset(of: Set(board.builds)))
            // The host's history has the season race with its net, and the season with her place in it.
            let history = try #require(try await ann.call(.GET, "api/me/history", as: HistoryView.self))
            let raced = try #require(history.races.first { $0.code == lobby.code })
            #expect(!history.guest && raced.season == season.id && raced.seasonName == season.name && raced.seasonRace == 1 && raced.money != nil)
            let entry = try #require(history.seasons.first { $0.id == season.id })
            #expect(history.seasons.count == 1 && entry.racesRun == 1 && entry.racesPlanned == 2 && entry.starts == 1 && entry.wins == 0 && !entry.stable.isEmpty)
            #expect(entry.rank == after.standings.firstIndex { $0.player.uuidString == room.host }! + 1 && entry.of == after.standings.count)

            let path = "api/seasons/\(season.id)"
            try await ann.call(.POST, "\(path)/host", SeasonHostRequest(to: first.player), as: SeasonView.self, status: .badRequest)
            for lend in [true, false] {
                try await ann.call(.POST, "\(path)/loans", LoanRequest(with: first.player, lend: lend, principal: 1_000, repay: 1_000, dueAfter: 2),
                                   as: [LoanView].self, status: .forbidden)
            }
            let second = try #require(try await ann.call(.POST, "\(path)/next", Empty()))
            #expect(Set(second.members.map(\.id)) == Set(lobby.members.map(\.id)))
        }
    }

    @Test func theHostChoosesHowManyBotsJoin() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            for bad in [-1, 8] { try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: bad), as: SeasonView.self, status: .badRequest) }
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 2), as: SeasonView.self))
            let path = "api/seasons/\(season.id)"
            let first = try #require(try await ann.call(.POST, "\(path)/next", Empty()))
            #expect(first.members.count == 3)
            try await ann.call(.POST, "api/rooms/\(first.code)/stop", Empty(), as: String.self, status: .noContent)
            let second = try #require(try await ann.call(.POST, "\(path)/next", Empty()))
            #expect(Set(second.members.map(\.id)) == Set(first.members.map(\.id)))
        }
    }

    @Test func aBotRivalSpendsItsExperienceAndBuysBackLostChariots() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let view = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(bots: 1), as: SeasonView.self))
            let first = try #require(try await ann.call(.POST, "api/seasons/\(view.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(first.code)/stop", Empty(), as: String.self, status: .noContent)
            let bot = try #require(first.members.first { $0.bot != nil }.flatMap { UUID(uuidString: $0.id) })
            func rows() async throws -> [StableEntry] {
                try #require(try await Stables.find(of: bot, season: view.id, on: app.db)).entries.sorted { $0.name < $1.name }
            }
            func balance() async throws -> Int { try await Ledger.balance(of: bot, season: view.id, on: app.db) }

            // Only one is left fit: the two cheapest to mend are bought back, the cars before the dearer driver and horse.
            let lost = try await rows()
            lost[0].driverKilled = true
            lost[1].carLost = true
            lost[2].chariot.team.horses[0].damage = lost[2].chariot.team.horses[0].speed
            lost[3].carLost = true
            lost[3].driverKilled = true
            lost[4].driverExperience = 27
            lost[4].teamExperience = 21
            for row in lost { try await row.update(on: app.db) }
            let trained = lost[4].chariot
            try await SeasonBots.manage(bot, season: view.id, on: app.db)
            var now = try await rows()
            #expect(now.map(\.outOfAction) == [true, false, false, true, false])
            #expect(now[2].chariot.team.horses[0].damage == 0)
            #expect(try await balance() == 10_000 - Purchase.car - SeasonBots.horseSpend)
            #expect(now[4].driverExperience == 2 && now[4].teamExperience == 1)
            #expect(now[4].chariot.driver.modifier == trained.driver.modifier + 1)
            let speeds = { (c: Chariot) -> Int in c.team.horses.map(\.speed).reduce(0, +) }
            #expect(speeds(now[4].chariot) == speeds(trained) + 2)

            // It keeps a stake while it has one to race, but not when that leaves it none.
            try await Ledger.post(.bet, 1_400 - balance(), to: bot, season: view.id, on: app.db)
            for row in now.dropLast() { row.carLost = true; try await row.update(on: app.db) }
            try await SeasonBots.manage(bot, season: view.id, on: app.db)
            #expect(try await balance() == 1_400)
            now = try await rows()
            now[4].carLost = true
            try await now[4].update(on: app.db)
            try await SeasonBots.manage(bot, season: view.id, on: app.db)
            // Left short of a stake by the car, it sells what it can't race.
            #expect(try await rows().filter { !$0.outOfAction }.count == 1)
            let left = try await rows().count, after = try await balance()
            #expect(left < 5 && after >= Book.botStake)

            // 21.3: it stakes what its purse holds, in 100s.
            // Sell what it still can't race first: opening the next race manages the bot again, and a purse under a stake
            // would sell another chariot there, topping it up by a value that depends on its random preset and names.
            for row in try await rows() where row.outOfAction {
                _ = try await Stables.sell(row.requireID(), of: bot, directory: nil, on: app.db)
            }
            try await Ledger.post(.bet, 650 - balance(), to: bot, season: view.id, on: app.db)
            let next = try #require(try await ann.call(.POST, "api/seasons/\(view.id)/next", Empty()))
            try await ann.call(.POST, "api/rooms/\(next.code)/start", Empty())
            let book = try #require(try await saved(app, next.code).book)
            #expect(book.bettor(bot.uuidString)?.purse == 650)
            let staked = try #require(book.sealed[bot.uuidString]).reduce(0) { $0 + $1.stake }
            #expect((100...600).contains(staked) && staked % 100 == 0)
        }
    }
}
