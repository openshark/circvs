@testable import App
@testable import RaceEngine
import Testing
import Vapor

@Suite struct BettingTests {
    private func bet(_ who: String, _ f: Faction, _ stake: Int, odds: Int? = nil, _ timing: BetTiming = .pre) -> PlacedBet {
        PlacedBet(id: UUID(), bettor: who, market: WinMarket.id, selections: [f], stake: stake, timing: timing, odds: odds)
    }

    @Test func oddsAreThePoolOverTheChariotRoundedDown() {
        // 26.2's example: 30,000 bet in all, 4,900 on red: 6-1.
        let odds = WinMarket().odds([bet("a", .red, 4_900), bet("b", .blue, 25_100)])
        #expect(odds["red"] == 6 && odds["blue"] == 1)
    }

    @Test func onlyTheWinnerPaysOddsTimesTheStake() {
        let a = bet("a", .red, 1_500, odds: 6), b = bet("b", .blue, 7_500, odds: 1)
        #expect(Bookmaker.settle([a, b], standings: [.red, .blue]) == [a.id: 9_000])
        #expect(Bookmaker.settle([a, b], standings: [.green]).isEmpty)
        #expect(Bookmaker.settle([a, b], standings: []).isEmpty)
    }

    @Test func aShortPoolCutsTheSmallestPayoffsFirst() {
        let big = bet("a", .red, 1_000, odds: 3), small = bet("b", .red, 500, odds: 3, .lap1), other = bet("c", .blue, 500, odds: 2)
        #expect(Bookmaker.settle([big, small, other], standings: [.red]) == [big.id: 2_000, small.id: 0])
    }

    @Test func theSettlementShowsOddsPayoffsAndPurses() {
        var book = Book(bettors: [.init(id: "a", name: "A", purse: 5_000, bettorOnly: false), .init(id: "b", name: "B", purse: 4_000, bettorOnly: true)])
        book.bets = [bet("a", .red, 700, odds: 3), bet("b", .blue, 2_000, odds: 1), bet("bot", .blue, 1_000, odds: 1, .lap1)]
        book.odds = ["win": ["red": 3, "blue": 1]]
        let s = Settlement(book, field: [.red, .blue, .green], standings: [.red, .blue], names: ["bot": "Bot"])
        #expect(s.pool == 3_700 && s.winner == .red && s.moneyChangers == 1_600)
        #expect(s.field.map(\.staked) == [700, 3_000, 0] && s.field.map(\.odds) == [3, 1, nil])
        #expect(s.bets.map(\.paid) == [2_100, 0, 0] && s.bets.last?.name == "Bot" && s.bets.last?.timing == .lap1)
        #expect(s.purses.map(\.after) == [6_400, 2_000, nil] && s.purses.map(\.won) == [2_100, 0, 0])
    }

    @Test func aShortPoolShowsTheCutInTheSettlement() {
        var book = Book(bettors: [])
        book.bets = [bet("a", .red, 1_000, odds: 3), bet("b", .red, 500, odds: 3, .lap1), bet("c", .blue, 500, odds: 2)]
        let s = Settlement(book, field: [.red, .blue], standings: [.red], names: [:])
        #expect(s.moneyChangers == 0 && s.bets.map(\.owed) == [3_000, 0, 1_500] && s.bets.map(\.paid) == [2_000, 0, 0])
    }

    @Test func racersBetOnTheirOwnChariotFirst() throws {
        var book = Book(bettors: [.init(id: "a", name: "A", purse: 1_000, bettorOnly: false), .init(id: "s", name: "S", purse: 500, bettorOnly: true)])
        book.window = .pre
        let field: Set<Faction> = [.red, .blue, .green]
        let own: Set<Faction> = [.red]
        #expect(throws: Abort.self) { try book.check([.init(selections: [.blue], stake: 100)], by: "a", own: own, field: field) }
        #expect(throws: Abort.self) { try book.check([.init(selections: [.red], stake: 150)], by: "a", own: own, field: field) }
        #expect(throws: Abort.self) { try book.check([.init(selections: [.red], stake: 300), .init(selections: [.blue], stake: 400)], by: "a", own: own, field: field) }
        #expect(throws: Abort.self) { try book.check([.init(selections: [.red], stake: 1_100)], by: "a", own: own, field: field) }
        #expect(throws: Abort.self) { try book.check([.init(selections: [.purple], stake: 100)], by: "s", own: [], field: field) }
        try book.check([.init(selections: [.red], stake: 400), .init(selections: [.blue], stake: 400)], by: "a", own: own, field: field)
        try book.check([.init(selections: [.green], stake: 500)], by: "s", own: [], field: field)

        _ = book.place([.init(selections: [.red], stake: 400), .init(selections: [.blue], stake: 400)], by: "a")
        #expect(throws: Abort.self) { try book.check([.init(selections: [.red], stake: 100)], by: "a", own: own, field: field) }
        #expect(book.waitingFor(racers: ["a"]).isEmpty && book.bets.isEmpty)
        book.reveal()
        #expect(book.bets.count == 2 && book.odds?["win"]?["red"] == 2 && book.bets.allSatisfy { $0.odds == 2 })

        // 26.3: during the race, up to the pre-race bet on that chariot, at the same odds.
        book.window = .lap1
        #expect(throws: Abort.self) { try book.check([.init(selections: [.red], stake: 500)], by: "a", own: own, field: field) }
        #expect(throws: Abort.self) { try book.check([.init(selections: [.green], stake: 100)], by: "a", own: own, field: field) }
        try book.check([.init(selections: [.blue], stake: 200)], by: "a", own: own, field: field)
        let late = book.place([.init(selections: [.blue], stake: 200)], by: "a")
        #expect(late.first?.odds == 2 && late.first?.timing == .lap1)
        #expect(throws: Abort.self) { try book.check([.init(selections: [.red], stake: 100)], by: "a", own: own, field: field) }
    }

    @Test func lapWindowsOpenAfterLapsOneAndTwoForAGameTurn() {
        var book = Book(bettors: [])
        book.follow(laps: 0, turn: 3, over: false)
        #expect(book.window == nil)
        book.follow(laps: 1, turn: 4, over: false)
        #expect(book.window == .lap1 && book.windowTurn == 4)
        book.follow(laps: 1, turn: 5, over: false)
        #expect(book.window == .lap1)
        book.follow(laps: 1, turn: 6, over: false)
        #expect(book.window == nil)
        book.follow(laps: 2, turn: 9, over: false)
        #expect(book.window == .lap2 && book.lapsOffered == 2)
        book.follow(laps: 3, turn: 9, over: true)
        #expect(book.window == nil)
        book.window = .pre
        book.follow(laps: 3, turn: 12, over: false)
        #expect(book.window == .pre)
    }
}
