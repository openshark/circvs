@testable import App
@testable import RaceEngine
import Testing
import Vapor

@Suite struct BotBettorTests {
    /// Eight chariots, one to each of p0 to p7.
    private func grid(_ seed: UInt64) throws -> Race {
        var dice = SeededDice(seed: seed)
        var setup = try RaceSetup(track: Tracks.oval, players: (0..<8).map { "p\($0)" }, share: .oneEach, dice: &dice)
        for e in setup.entrants { try setup.submit(BotKind.presets[Int(seed) % 4].build, for: e.faction, by: e.owner) }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: Tracks.oval)
        race.ruleset = .advanced
        return race
    }

    private func table(_ race: Race, _ id: String = "p0", purse: Int = 10_000, chance: [Faction: Double]? = nil, bets: [PlacedBet] = [], sideRisk: Int = 0) -> BetTable {
        BetTable(race: race, id: id, purse: purse, chance: chance ?? WinChance.estimate(race), bets: bets, sideRisk: sideRisk,
                 people: Dictionary(uniqueKeysWithValues: race.chariots.filter { $0.owner == "p1" }.map { ($0.faction, $0.owner) }))
    }

    private func later(_ race: Race, turn: Int, markersLeft: Int = 3) throws -> Race {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(race)) as! [String: Any]
        json["turn"] = turn
        json["markers"] = ["eggs": markersLeft, "dolphins": markersLeft]
        return try JSONDecoder().decode(Race.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func faction(_ race: Race, _ owner: String) -> Faction { race.chariots.first { $0.owner == owner }!.faction }

    @Test func chancesAddUpAndFavourTheFaster() throws {
        var race = try grid(1)
        let f = race.chariots[0].faction
        let before = WinChance.estimate(race)
        #expect(before.count == 8 && abs(before.values.reduce(0, +) - 1) < 0.000_1)
        race.chariots[0].stats.team.horses[0].speed += 2
        #expect(WinChance.estimate(race)[f]! > before[f]!)
        #expect(WinChance.estimate(race, leaning: [f: -1])[f]! < WinChance.estimate(race)[f]!)
        race.chariots[0].status = .flipped
        let after = WinChance.estimate(race)
        #expect(after[f] == 0 && abs(after.values.reduce(0, +) - 1) < 0.000_1)
    }

    @Test(arguments: BotKind.presets) func openingBetsAndPlansAreLegal(_ kind: BotKind) throws {
        var plotted = 0
        for seed in 0..<60 as Range<UInt64> {
            let race = try grid(seed), field = Set(race.chariots.map(\.faction)), id = UUID().uuidString
            var owned = race
            for i in owned.chariots.indices where owned.chariots[i].owner == "p0" { owned.chariots[i].owner = id }
            let purse = [100, 250, 900, 4_000, 10_000, 40_000][Int(seed) % 6]
            var book = Book(bettors: [.init(id: id, name: "Bot", purse: purse, bettorOnly: false, bot: true)])
            book.window = .pre
            let t = table(owned, id, purse: purse)
            var dice = SeededDice(seed: seed), again = SeededDice(seed: seed)
            let (bets, plot) = kind.bettor.opening(t, dice: &dice)
            let repeated = kind.bettor.opening(t, dice: &again)
            #expect(bets == repeated.bets)
            #expect(plot == repeated.plot)
            try book.check(bets, by: id, own: Set(t.own), field: field)
            if let plot {
                plotted += 1
                #expect(purse > StyleBettor.spare)
                try book.check(plot, by: id, own: Set(t.own), field: field, betting: bets.reduce(0) { $0 + $1.stake })
            }
        }
        #expect(plotted > 0)
    }

    @Test func aBetterChariotGetsMoreMoney() throws {
        let race = try grid(2), own = faction(race, "p0")
        var dice = SeededDice(seed: 1)
        let stake = { (chance: Double, dice: inout SeededDice) -> Int in
            let t = table(race, chance: Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, $0.faction == own ? chance : (1 - chance) / 7) }))
            return BotKind.veteran.bettor.opening(t, dice: &dice).bets.first { $0.selections == [own] }!.stake
        }
        let poor = stake(0.05, &dice), even = stake(0.125, &dice), good = stake(0.25, &dice)
        #expect(poor == 300 && even == 800 && good == 1_600)
    }

    @Test func aBrokeBotBetsNothing() throws {
        var dice = SeededDice(seed: 1)
        let opening = BotKind.steady.bettor.opening(table(try grid(1), purse: 90), dice: &dice)
        #expect(opening.bets.isEmpty && opening.plot == nil)
    }

    @Test func lapBetsWantOddsTheChanceBeatsAndAPoolThatCanPay() throws {
        let race = try grid(3), own = faction(race, "p0"), rival = faction(race, "p1")
        let bet = { (who: String, f: Faction, stake: Int, odds: Int) in
            PlacedBet(id: UUID(), bettor: who, market: WinMarket.id, selections: [f], stake: stake, timing: .pre, odds: odds)
        }
        let veteran = BotKind.veteran.bettor
        // 10,000 in the pool at 4-1 on 1,000 leaves plenty to pay more.
        let deep = [bet("p0", own, 1_000, 4), bet("p1", rival, 9_000, 1)]
        #expect(veteran.raise(table(race, chance: [own: 0.5], bets: deep)) == [BetSlip(selections: [own], stake: 1_000)])
        #expect(veteran.raise(table(race, chance: [own: 0.2], bets: deep)).isEmpty)
        // At these odds the winner already takes the whole pool.
        let shallow = [bet("p0", own, 1_000, 10), bet("p1", rival, 9_000, 1)]
        #expect(veteran.raise(table(race, chance: [own: 0.8], bets: shallow)).isEmpty)
    }

    @Test func sideBetsAreTakenOnlyOnGoodTerms() throws {
        var race = try grid(4)
        let own = faction(race, "p0"), theirs = faction(race, "p1"), other = faction(race, "p2")
        let chance: [Faction: Double] = [own: 0.2, theirs: 0.2, other: 0.2]
        let offer = { (p: SideBet.Proposition, on: [Faction], stake: Int, against: Int) in
            SideBet(id: UUID(), from: "p1", to: "p0", proposition: p, selections: on, stake: stake, against: against, state: .offered)
        }
        let veteran = BotKind.veteran.bettor
        func takes(_ bet: SideBet, sideRisk: Int = 0) -> Bool { veteran.takes(bet, table(race, chance: chance, sideRisk: sideRisk)) }
        #expect(takes(offer(.beats, [theirs, other], 600, 500)))
        #expect(!takes(offer(.beats, [theirs, other], 500, 500)))
        #expect(takes(offer(.wins, [theirs], 200, 500)))
        #expect(!takes(offer(.beats, [theirs, other], 6_000, 1_100)))
        #expect(!takes(offer(.beats, [theirs, other], 600, 500), sideRisk: 800))
        // Never against itself, nor when its rival need only lose to collect.
        #expect(!takes(offer(.beats, [own, other], 5_000, 100)) && !takes(offer(.wins, [own], 5_000, 100)))
        #expect(!takes(offer(.beats, [other, theirs], 5_000, 100)))
        race = try later(race, turn: 20, markersLeft: 1)
        #expect(!takes(offer(.beats, [theirs, other], 5_000, 100)))
    }

    @Test func itsOwnOffersFavourItAndGoToThePersonDriving() throws {
        let race = try grid(5), chance = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, 0.125) })
        let t = table(race, chance: chance), brawler = BotKind.brawler.bettor
        var dice = SeededDice(seed: 9), made: [SideBetOffer] = []
        for _ in 0..<200 { if let offer = brawler.offer(t, dice: &dice) { made.append(offer) } }
        let mine = t.own[0], people = t.people
        #expect(made.count > 10)
        #expect(made.allSatisfy { $0.selections[0] == mine && $0.stake == 500 && $0.against == 700 })
        #expect(made.allSatisfy { $0.to == people[$0.selections[1]] })
        #expect(made.contains { $0.to == "p1" })
        let bet = SideBet(id: UUID(), from: "p0", proposition: .beats, selections: made[0].selections, stake: 500, against: 700, state: .offered)
        var worse = chance
        #expect(brawler.standsBy(bet, t))
        worse[t.own[0]] = 0.05
        #expect(!brawler.standsBy(bet, table(race, chance: worse)))
        for _ in 0..<200 {
            let offer = BotKind.steady.bettor.offer(t, dice: &dice)
            #expect(offer?.stake == nil)
        }
    }

    @Test func aBribeIsRevealedOnceTheRivalIsTheBiggerThreat() throws {
        var race = try grid(6)
        let own = faction(race, "p0"), rival = faction(race, "p1")
        let plot = Plot(target: rival, bribe: .slow, bribeAmount: 1_500), veteran = BotKind.veteran.bettor
        #expect(!veteran.reveals(plot, table(race, chance: [own: 0.1, rival: 0.3])))
        race = try later(race, turn: 2)
        #expect(veteran.reveals(plot, table(race, chance: [own: 0.1, rival: 0.3])))
        #expect(!veteran.reveals(plot, table(race, chance: [own: 0.4, rival: 0.3])))
    }
}
