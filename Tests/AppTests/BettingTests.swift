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

    @Test func aShortPoolCutsThePlayerOwedLeastNotTheSmallestBet() {
        let first = bet("a", .red, 500, odds: 4), late = bet("a", .red, 200, odds: 4, .lap1), single = bet("b", .red, 600, odds: 4)
        let other = bet("c", .blue, 3_500, odds: 1)
        // 4,800 in the pool; a is owed 2,800 and b 2,400.
        #expect(Bookmaker.settle([first, late, single, other], standings: [.red]) == [first.id: 2_000, late.id: 800, single.id: 2_000])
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

    @Test func hugeSumsAreRefusedNotAddedUp() throws {
        let a = UUID().uuidString, huge = Int.max / 100 * 100
        var book = Book(bettors: [.init(id: a, name: "A", purse: 1_000, bettorOnly: false)])
        book.window = .pre
        let field: Set<Faction> = [.red, .blue]
        #expect(throws: Abort.self) {
            try book.check([.init(selections: [.red], stake: huge), .init(selections: [.red], stake: huge)], by: a, own: [.red], field: field)
        }
        for plot in [Plot(target: .blue, drug: huge, drugHorses: [0], sabotage: huge, sabotageLeft: true),
                     Plot(security: .init(bribery: huge, drugs: huge, sabotage: huge))] {
            #expect(throws: Abort.self) { try book.check(plot, by: a, own: [.red], field: field, betting: 100) }
        }
    }

    @Test func eachChariotTakesOneBetARound() throws {
        let a = UUID().uuidString
        var book = Book(bettors: [.init(id: a, name: "A", purse: 10_000, bettorOnly: true)])
        book.window = .pre
        let slip = BetSlip(selections: [.red], stake: 100)
        #expect(throws: Abort.self) { try book.check([slip, slip], by: a, own: [], field: [.red, .blue]) }
        try book.check([slip, .init(selections: [.blue], stake: 100)], by: a, own: [], field: [.red, .blue])
    }

    @Test func drugsGoToEachHorseOnce() throws {
        let a = UUID().uuidString
        var book = Book(bettors: [.init(id: a, name: "A", purse: 10_000, bettorOnly: false)])
        book.window = .pre
        let field: Set<Faction> = [.red, .blue]
        for horses in [[0, 0], [0, 1, 2, 3, 0], Array(repeating: 1, count: 1_000)] {
            #expect(throws: Abort.self) { try book.check(Plot(target: .blue, drug: 500, drugHorses: horses), by: a, own: [.red], field: field, betting: 100) }
        }
        try book.check(Plot(target: .blue, drug: 500, drugHorses: [3, 1]), by: a, own: [.red], field: field, betting: 100)
    }

    @Test func sideBetOffersAreCapped() throws {
        let a = UUID().uuidString
        var book = Book(bettors: [.init(id: a, name: "A", purse: 1_000, bettorOnly: false)])
        let offer = SideBetOffer(proposition: .wins, selections: [.red], stake: 100, against: 100)
        for _ in 0..<Book.sideOffers { try book.withdraw(book.offer(offer, by: a, field: [.red]).id, by: a) }
        #expect(throws: Abort.self) { try book.offer(offer, by: a, field: [.red]) }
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

    @Test func sideBetsHoldTheMoneyAtRiskAndCantBeTakenBack() throws {
        let a = UUID().uuidString, b = UUID().uuidString, c = UUID().uuidString
        var book = Book(bettors: [.init(id: a, name: "A", purse: 1_000, bettorOnly: false), .init(id: b, name: "B", purse: 500, bettorOnly: false),
                                  .init(id: c, name: "C", purse: 1_000, bettorOnly: true)])
        let field: Set<Faction> = [.red, .blue]
        let offer = { (to: String?, stake: Int, against: Int) in SideBetOffer(to: to, proposition: .beats, selections: [.red, .blue], stake: stake, against: against) }
        #expect(throws: Abort.self) { try book.offer(offer(a, 100, 100), by: a, field: field) }
        #expect(throws: Abort.self) { try book.offer(offer(b, 150, 100), by: a, field: field) }
        #expect(throws: Abort.self) { try book.offer(offer(b, 1_100, 100), by: a, field: field) }
        #expect(throws: Abort.self) { try book.offer(offer("bot", 100, 100), by: a, field: field) }
        #expect(throws: Abort.self) { try book.offer(.init(proposition: .beats, selections: [.red, .red], stake: 100, against: 100), by: a, field: field) }
        #expect(throws: Abort.self) { try book.offer(.init(proposition: .wins, selections: [.green], stake: 100, against: 100), by: a, field: field) }

        let toB = try book.offer(offer(b, 600, 400), by: a, field: field)
        #expect(book.staked(by: a) == 600)
        #expect(throws: Abort.self) { try book.answer(toB.id, by: c, accept: true) }
        let open = try book.offer(.init(proposition: .wins, selections: [.blue], stake: 400, against: 800), by: a, field: field)
        #expect(throws: Abort.self) { try book.offer(offer(nil, 100, 100), by: a, field: field) }
        try book.answer(toB.id, by: b, accept: true)
        #expect(book.staked(by: b) == 400)
        #expect(throws: Abort.self) { try book.answer(open.id, by: b, accept: true) }
        #expect(throws: Abort.self) { try book.withdraw(toB.id, by: a) }
        #expect(throws: Abort.self) { try book.answer(open.id, by: c, accept: false) }
        try book.withdraw(open.id, by: a)
        #expect(book.staked(by: a) == 600 && book.acceptedSideBets.map(\.taker) == [b])

        _ = try book.offer(offer(nil, 100, 100), by: c, field: field)
        book.follow(laps: 3, turn: 20, over: true)
        #expect(book.sideBets.last?.state == .lapsed && book.staked(by: c) == 0)
    }

    @Test func sideBetsSettleOnTheFinishingOrder() {
        let bet = { (p: SideBet.Proposition, s: [Faction]) in
            SideBet(id: UUID(), from: "a", taker: "b", proposition: p, selections: s, stake: 300, against: 200, state: .accepted)
        }
        #expect(bet(.wins, [.red]).outcome(standings: [.red, .blue]) == true)
        #expect(bet(.wins, [.red]).outcome(standings: []) == false)
        #expect(bet(.beats, [.red, .blue]).outcome(standings: [.blue, .red]) == false)
        #expect(bet(.beats, [.red, .blue]).outcome(standings: [.green, .red]) == true)
        #expect(bet(.beats, [.red, .blue]).outcome(standings: [.green]) == nil)

        var book = Book(bettors: [.init(id: "a", name: "A", purse: 1_000, bettorOnly: false), .init(id: "b", name: "B", purse: 1_000, bettorOnly: false)])
        book.side = [bet(.wins, [.red]), bet(.beats, [.green, .blue])]
        let s = Settlement(book, field: [.red, .blue, .green], standings: [.red], names: [:])
        #expect(s.sideBets.map(\.winner) == ["A", nil] && s.sideBets.map(\.amount) == [200, 0])
        #expect(s.purses.map(\.side) == [200, -200] && s.purses.map(\.after) == [1_200, 800])
    }
}
