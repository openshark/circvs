import Foundation
import RaceEngine

/// What a bot bets from: the race on the board and the open book, never sealed bets, plots or written speeds.
struct BetTable: Sendable {
    var race: Race
    var id: PlayerID
    /// What it can still stake.
    var purse: Int
    /// Every chariot's chance of winning, in this bot's opinion.
    var chance: [Faction: Double]
    /// Empty until the reveal (26.2).
    var bets: [PlacedBet]
    /// Held in its side bets so far.
    var sideRisk: Int
    /// The season's people, by the chariots they race.
    var people: [Faction: PlayerID]

    var own: [Faction] { race.chariots.filter { $0.owner == id }.map(\.faction) }
    var rivals: [Faction] { race.chariots.filter { $0.owner != id }.map(\.faction) }
    /// A chariot's chance against an even share of the field: above 1 is better than most.
    func form(_ faction: Faction) -> Double { (chance[faction] ?? 0) * Double(race.chariots.count) }
    func running(_ faction: Faction) -> Bool { race.chariot(faction).status == .racing }

    func chance(of proposition: SideBet.Proposition, _ selections: [Faction]) -> Double {
        let a = chance[selections[0]] ?? 0
        guard proposition == .beats else { return a }
        let b = chance[selections[1]] ?? 0
        return a + b > 0 ? a / (a + b) : 0.5
    }
}

/// Every choice a bot makes with money, so a new kind of bettor only implements this (issue 131).
protocol BotBettor: Sendable {
    /// How far its opinion of a chariot strays from the figures, in log odds.
    var hunch: Double { get }
    /// 24-26.2: its pre-race bets, and its plans written with them.
    func opening(_ table: BetTable, dice: inout some Dice) -> (bets: [BetSlip], plot: Plot?)
    /// 26.3
    func raise(_ table: BetTable) -> [BetSlip]
    func takes(_ bet: SideBet, _ table: BetTable) -> Bool
    /// A side bet it proposes as a game turn starts.
    func offer(_ table: BetTable, dice: inout some Dice) -> SideBetOffer?
    /// Whether it still likes a side bet it offered.
    func standsBy(_ bet: SideBet, _ table: BetTable) -> Bool
    /// 24.3.2
    func reveals(_ plot: Plot, _ table: BetTable) -> Bool
}

/// The presets: a few dials on one bettor.
struct StyleBettor: BotBettor {
    enum Vice: Sendable { case bribe, drug, sabotage }

    /// Share of the purse on each of its chariots at an even chance.
    var boldness: Double
    /// Return it wants beyond the stake, as a share of the stake.
    var edge: Double
    var hunch: Double
    var backsRivals = false
    /// Most of the purse held in side bets; nothing turns them all down.
    var sideShare = 0.0
    var offers = false
    var vice: Vice?
    /// Paid against each of the three kinds when it races a favourite.
    var security = 0

    /// Form at which a chariot is a favourite, worth guarding.
    static let favourite = 1.3
    /// Plots and security need this much left after the bets.
    static let spare = 5_000
    /// One race in this many it plots, with the money to spare.
    static let viceOdds = 4
    static let offerOdds = 6

    private static func hundreds(_ amount: Double) -> Int { max(Int(amount / Double(Book.increment)), 0) * Book.increment }

    func opening(_ table: BetTable, dice: inout some Dice) -> (bets: [BetSlip], plot: Plot?) {
        // 26.1: each of its own must carry a bet.
        guard !table.own.isEmpty, table.purse >= table.own.count * Book.increment else { return ([], nil) }
        let most = Double(table.purse) / Double(table.own.count)
        var bets = table.own.map { f in
            BetSlip(selections: [f], stake: max(Self.hundreds(min(Double(table.purse) * boldness * min(max(table.form(f), 0.3), 2), most)), Book.increment))
        }
        let onOwn = bets.reduce(0) { $0 + $1.stake }
        if backsRivals, let best = table.rivals.max(by: { table.form($0) < table.form($1) }), table.form(best) > 1 + edge {
            let stake = min(Self.hundreds(Double(table.purse) * boldness * (table.form(best) - 1)), onOwn, table.purse - onOwn)
            if stake >= Book.increment { bets.append(BetSlip(selections: [best], stake: stake)) }
        }
        return (bets, plan(table, left: table.purse - bets.reduce(0) { $0 + $1.stake }, dice: &dice))
    }

    private func plan(_ table: BetTable, left: Int, dice: inout some Dice) -> Plot? {
        guard left >= Self.spare else { return nil }
        var plot = Plot()
        if security > 0, table.own.contains(where: { table.form($0) >= Self.favourite }) {
            plot.security = .init(bribery: security, drugs: security, sabotage: security)
        }
        if let vice, dice.next(below: Self.viceOdds) == 0, let target = mark(table, dice: &dice) {
            plot.target = target
            switch vice {
            case .bribe: (plot.bribe, plot.bribeAmount) = (.slow, 1_500 + 500 * dice.next(below: 2))
            case .drug: (plot.drug, plot.drugHorses) = (500 * (1 + dice.next(below: 2)), [dice.next(below: 4)])
            case .sabotage: (plot.sabotage, plot.sabotageLeft) = (1_000, dice.next(below: 2) == 0)
            }
        }
        return plot.cost > 0 ? plot : nil
    }

    /// Drawn by chance of winning, so several bots don't all turn on one chariot.
    private func mark(_ table: BetTable, dice: inout some Dice) -> Faction? {
        let threats = table.rivals.filter { table.form($0) >= 1 }, weights = threats.map { max(Int((table.chance[$0] ?? 0) * 1_000), 1) }
        guard !threats.isEmpty else { return nil }
        var roll = dice.next(below: weights.reduce(0, +))
        for (f, w) in zip(threats, weights) { if roll < w { return f } else { roll -= w } }
        return threats.last
    }

    func raise(_ table: BetTable) -> [BetSlip] {
        var left = min(table.purse, Self.hundreds(Double(table.purse) * boldness * 2)), bets: [BetSlip] = []
        let before = Dictionary(grouping: table.bets.filter { $0.bettor == table.id && $0.timing == .pre }) { $0.selections[0] }
        for f in before.keys.sorted() where table.running(f) {
            let cap = min(before[f]!.reduce(0) { $0 + $1.stake }, left)
            // 26.4.1: the pool may not cover more at these odds, so the gain is what it would really pay.
            for part in [1.0, 0.5] {
                let stake = Self.hundreds(Double(cap) * part)
                guard stake > 0 else { continue }
                let gain = Bookmaker.gain(stake, on: f, by: table.id, odds: before[f]![0].odds ?? 0, with: table.bets)
                guard (table.chance[f] ?? 0) * Double(gain) >= Double(stake) * (1 + edge) else { continue }
                bets.append(BetSlip(selections: [f], stake: stake))
                left -= stake
                break
            }
        }
        return bets
    }

    /// The last lap is too near the finish to price.
    private func open(_ table: BetTable) -> Bool { WinChance.stage(table.race) < WinChance.weights.count - 1 }
    private func sideLimit(_ table: BetTable) -> Int { Self.hundreds(Double(table.purse + table.sideRisk) * sideShare) }

    private func worth(_ table: BetTable, wins chance: Double, _ win: Int, risk: Int) -> Bool {
        chance * Double(win) - (1 - chance) * Double(risk) >= edge * Double(risk)
    }

    func takes(_ bet: SideBet, _ table: BetTable) -> Bool {
        guard open(table), bet.selections.allSatisfy(table.running), !table.own.contains(bet.selections[0]),
              // Whoever drives the chariot that must lose could see to it.
              bet.selections.dropFirst().allSatisfy({ table.race.chariot($0).owner != bet.from }),
              bet.against <= min(table.purse, sideLimit(table) - table.sideRisk) else { return false }
        return worth(table, wins: 1 - table.chance(of: bet.proposition, bet.selections), bet.stake, risk: bet.against)
    }

    func offer(_ table: BetTable, dice: inout some Dice) -> SideBetOffer? {
        guard offers, open(table), table.sideRisk == 0, dice.next(below: Self.offerOdds) == 0 else { return nil }
        guard let mine = table.own.filter(table.running).max(by: { table.form($0) < table.form($1) }) else { return nil }
        let fair = table.rivals.filter { table.running($0) && (0.35...0.75).contains(table.chance(of: .beats, [mine, $0])) }
        let stake = min(Self.hundreds(Double(sideLimit(table)) / 2), table.purse)
        guard !fair.isEmpty, stake >= Book.increment else { return nil }
        let rival = fair[dice.next(below: fair.count)], chance = table.chance(of: .beats, [mine, rival])
        let against = Self.hundreds(Double(stake) * (1 - chance + edge) / chance) + Book.increment
        return SideBetOffer(to: table.people[rival], proposition: .beats, selections: [mine, rival], stake: stake, against: against)
    }

    func standsBy(_ bet: SideBet, _ table: BetTable) -> Bool {
        open(table) && bet.selections.allSatisfy(table.running)
            && worth(table, wins: table.chance(of: bet.proposition, bet.selections), bet.against, risk: bet.stake)
    }

    func reveals(_ plot: Plot, _ table: BetTable) -> Bool {
        guard let target = plot.target, table.race.turn > 1, table.running(target) else { return false }
        let best = table.own.map { table.chance[$0] ?? 0 }.max() ?? 0
        return table.chance[target] ?? 0 > best
    }
}

extension BotKind {
    var bettor: any BotBettor {
        switch self {
        case .brawler: StyleBettor(boldness: 0.1, edge: 0.15, hunch: 0.4, sideShare: 0.1, offers: true, vice: .sabotage)
        case .veteran: StyleBettor(boldness: 0.08, edge: 0.1, hunch: 0.1, backsRivals: true, sideShare: 0.1, offers: true, vice: .bribe, security: 200)
        case .daredevil: StyleBettor(boldness: 0.13, edge: 0.05, hunch: 0.6, backsRivals: true, sideShare: 0.15, offers: true, vice: .drug)
        case .steady, .holding, .coasting, .book:
            StyleBettor(boldness: 0.07, edge: 0.25, hunch: 0.2, backsRivals: true, sideShare: 0.05, security: 200)
        }
    }
}

extension Bookmaker {
    /// What one more bet would add to a bettor's payout if its chariot won.
    static func gain(_ stake: Int, on faction: Faction, by id: PlayerID, odds: Int, with bets: [PlacedBet]) -> Int {
        let total = { (bets: [PlacedBet]) -> Int in
            let paid = settle(bets, standings: [faction])
            return bets.filter { $0.bettor == id }.reduce(0) { $0 + (paid[$1.id] ?? 0) }
        }
        let more = PlacedBet(id: UUID(), bettor: id, market: WinMarket.id, selections: [faction], stake: stake, timing: .lap1, odds: odds)
        return total(bets + [more]) - total(bets)
    }
}
