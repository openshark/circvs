@testable import App
import Fluent
import Foundation
@testable import RaceEngine
import Testing
import Vapor

/// Whole seasons through the app's rooms, book, loans and stables, for qa/season.py.
/// Runs only with SEASON_OUT set: `make seasons`.
@Suite struct SeasonSim {
    struct Purse: Encodable {
        var player: String
        var balance: Int
        var bettor: Bool
        var bankrupt: Bool
        var entries: [StableSeriesSim.Sheet]
    }

    struct Coin: Encodable {
        var player: String
        var kind: String
        var amount: Int
        var race: String?
        var reference: String?
    }

    struct Debt: Encodable {
        var id: UUID
        var lender: UUID
        var borrower: UUID
        var principal: Int
        var repay: Int
        var dueAfter: Int
        var state: String
        var paid: Int
    }

    struct Wager: Encodable {
        var player: String
        var window: String
        var slips: [BetSlip]
        var plot: Plot?
        /// What the player could still stake when asking.
        var free: Int
        var refused: String?
    }

    struct Leg: Encodable {
        var number: Int
        var code: String
        /// Between races, after shopping and loans; then what the race read its purses from.
        var before: [Purse]
        var debtsBefore: [Debt]
        var bettors: [Book.Bettor]
        var wagers: [Wager]
        /// Purchases the app let through while the race was open.
        var boughtDuring: Int
        var factions: [String: String]
        var chariots: [RaceChariot]
        var foulPlay: [FoulPlay]
        var bribesOff: Int
        var bets: [PlacedBet]
        var odds: [String: Int]
        var side: [SideBet]
        var plots: [String: Plot]
        var placings: [Placing]
        var after: [Purse]
        var debtsAfter: [Debt]
    }

    struct Standing: Encodable {
        var player: UUID
        var coins: Int
        var points: Int
        var wins: Int
        var bankrupt: Bool
    }

    struct Record: Encodable {
        var seed: UInt64
        var races: Int
        /// Bot rivals and their presets.
        var bots: [String: BotKind]
        var legs: [Leg]
        var ledger: [Coin]
        var status: String
        var standings: [Standing]
        var stuck: [String]
    }

    static let env = ProcessInfo.processInfo.environment

    @Test(.enabled(if: env["SEASON_OUT"] != nil))
    func run() async throws {
        let out = URL(fileURLWithPath: Self.env["SEASON_OUT"]!)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let count = UInt64(Self.env["SEASON_COUNT"] ?? "") ?? 4, first = UInt64(Self.env["SEASON_SEED"] ?? "") ?? 1
        let races = Int(Self.env["SEASON_RACES"] ?? "") ?? 10, bots = Int(Self.env["SEASON_BOTS"] ?? "") ?? 0
        try await withThrowingTaskGroup(of: Void.self) { group in
            var next = first
            let start = { (group: inout ThrowingTaskGroup<Void, any Error>, seed: UInt64) in
                group.addTask {
                    let record = try await Self.season(seed: seed, races: races, bots: bots)
                    try JSONEncoder().encode(record).write(to: out.appendingPathComponent("season-\(seed).json"))
                }
            }
            while next < first + min(count, 8) { start(&group, next); next += 1 }
            while try await group.next() != nil {
                if next < first + count { start(&group, next); next += 1 }
            }
        }
        try JSONEncoder().encode((first..<(first + count)).map { "season-\($0).json" }).write(to: out.appendingPathComponent("index.json"))
    }

    static func season(seed: UInt64, races: Int, bots: Int) async throws -> Record {
        let app = try await Application.make(.testing)
        app.logger.logLevel = .error
        do {
            try await configure(app)
            let record = try await play(app, seed: seed, races: races, bots: bots)
            try await app.asyncShutdown()
            return record
        } catch {
            try? await app.asyncShutdown()
            throw error
        }
    }

    static func play(_ app: Application, seed: UInt64, races: Int, bots: Int) async throws -> Record {
        let db = app.db, directory = RaceDirectory(db: db)
        let clock = ManualClock(), registry = RoomRegistry(directory: directory, clock: clock)
        var dice = SeededDice(seed: seed), stuck: [String] = []
        var players: [Player] = []
        let racing = max(Int(Self.env["SEASON_PEOPLE"] ?? "") ?? 5, 1)
        for n in 0...racing {
            let player = Player(name: "p\(n)")
            try await player.create(on: db)
            players.append(player)
        }
        let season = try await Seasons.create(by: players[0], CreateSeasonRequest(races: races, bots: bots), on: db)
        let seasonID = try season.requireID()
        // The last player only bets (26.5).
        for (n, player) in players.enumerated().dropFirst() { try await Seasons.join(season, player, bettor: n == racing, on: db) }
        let kinds = Dictionary(uniqueKeysWithValues: players.map { ($0.id!.uuidString, BotKind.presets[dice.next(below: BotKind.presets.count)]) })
        var legs: [Leg] = [], rivals: [Player] = []
        for number in 1...races {
            if number > 1 {
                for player in players.prefix(racing) {
                    _ = try await StableSeriesSim.manage(player, season: seasonID, dice: &dice, on: db)
                }
            }
            try await borrow(players, season, number: number, races: races, dice: &dice, on: db)
            var before = try await purses(players, seasonID, on: db)
            let debtsBefore = try await debts(seasonID, on: db)
            let room: Room
            do { room = try await Seasons.next(season, by: players[0], registry: registry, on: db) } catch let abort as Abort {
                stuck.append("race \(number): \(abort.reason)")
                break
            }
            // Bot rivals join with the first race, and shop as each one opens.
            rivals = try await Player.query(on: db).filter(\.$bot != nil).all()
            before += try await purses(rivals, seasonID, on: db)
            for player in players.prefix(racing) where dice.next(below: 2) == 0 {
                let id = player.id!.uuidString
                guard await room.isMember(id) else { continue }
                let two = try await Stables.fittest(2, of: player.id!, season: seasonID, on: db)
                try? await room.enter(two, by: id)
            }
            try await room.start(by: room.host)
            var boughtDuring = 0
            for player in players.prefix(racing) {
                for entry in try await Stables.find(of: player.id!, season: seasonID, on: db)?.entries ?? [] {
                    let requests = [BuyRequest(item: .car), BuyRequest(item: .driver, modifier: 0), BuyRequest(item: .team, spends: [500, 500, 500, 500])]
                    for request in requests where (try? await Stables.buy(entry.id!, request, of: player.id!, directory: directory, on: db)) != nil { boughtDuring += 1 }
                }
            }
            let wagers = try await race(room, clock: clock, kinds: kinds, dice: &dice, stuck: &stuck)
            // The recorder frees the players last.
            for _ in 0..<2_000 {
                if try await directory.current(room.host) == nil { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            let end = await room.snapshot
            guard case .racing(let race) = end.phase, race.stage == .over, let book = end.book else {
                stuck.append("race \(number) never finished")
                break
            }
            let placings = await room.summary.results ?? []
            legs.append(Leg(number: number, code: await room.code, before: before, debtsBefore: debtsBefore, bettors: book.bettors, wagers: wagers, boughtDuring: boughtDuring,
                            factions: Dictionary(uniqueKeysWithValues: (end.stableFactions ?? [:]).map { ($0.key.rawValue, $0.value.uuidString) }),
                            chariots: race.chariots,
                            foulPlay: race.events.compactMap { if case .foulPlay(let f) = $0 { f } else { nil } },
                            bribesOff: race.events.filter { if case .bribeOff = $0 { true } else { false } }.count,
                            bets: book.bets, odds: book.odds?[WinMarket.id] ?? [:], side: book.sideBets, plots: book.plots ?? [:],
                            placings: placings, after: try await purses(players + rivals, seasonID, on: db), debtsAfter: try await debts(seasonID, on: db)))
        }
        let view = try await Seasons.view(season, for: players[0].id!, on: db)
        let ledger = try await CoinTransaction.query(on: db).filter(\.$season == seasonID).all().map {
            Coin(player: $0.player.uuidString, kind: $0.kind.rawValue, amount: $0.amount, race: $0.race, reference: $0.reference)
        }
        return Record(seed: seed, races: races, bots: Dictionary(uniqueKeysWithValues: rivals.map { ($0.id!.uuidString, $0.bot!) }), legs: legs, ledger: ledger, status: view.status.rawValue,
                      standings: view.standings.map { .init(player: $0.player, coins: $0.coins, points: $0.points, wins: $0.wins, bankrupt: $0.bankrupt) },
                      stuck: stuck)
    }

    static func purses(_ players: [Player], _ season: UUID, on db: any Database) async throws -> [Purse] {
        var out: [Purse] = []
        for player in players {
            let entrant = try await SeasonEntrant.query(on: db).filter(\.$season == season).filter(\.$player == player.id!).first()!
            let entries = try await Stables.find(of: player.id!, season: season, on: db)?.entries ?? []
            out.append(Purse(player: player.id!.uuidString, balance: try await Ledger.balance(of: player.id!, season: season, on: db),
                             bettor: entrant.bettor, bankrupt: entrant.bankrupt,
                             entries: entries.sorted { $0.name < $1.name }.map(StableSeriesSim.Sheet.init)))
        }
        return out
    }

    static func debts(_ season: UUID, on db: any Database) async throws -> [Debt] {
        try await Loan.query(on: db).filter(\.$season == season).all().map {
            Debt(id: $0.id!, lender: $0.lender, borrower: $0.borrower, principal: $0.principal, repay: $0.repay, dueAfter: $0.dueAfter,
                 state: $0.state.rawValue, paid: $0.paid)
        }
    }

    /// 21.2: offers between races, taken, refused or left open; some borrowers repay early.
    static func borrow(_ players: [Player], _ season: Season, number: Int, races: Int, dice: inout SeededDice, on db: any Database) async throws {
        for player in players where dice.next(below: 4) == 0 {
            let other = players[dice.next(below: players.count)]
            let principal = 100 * (1 + dice.next(below: 40))
            let request = LoanRequest(with: other.id!, lend: dice.next(below: 2) == 0, principal: principal, repay: principal + 100 * dice.next(below: 20),
                                      dueAfter: number + dice.next(below: 4))
            guard (try? await Loans.propose(request, in: season, by: player.id!, on: db)) != nil else { continue }
            let offers = try await Loan.query(on: db).filter(\.$season == season.id!).filter(\.$state == .offered).filter(\.$proposedBy == player.id!).all()
            for offer in offers {
                try? await Loans.act(dice.next(below: 5) == 0 ? .decline : .accept, loan: offer.id!, in: season, by: other.id!, on: db)
            }
        }
        for loan in try await Loan.query(on: db).filter(\.$season == season.id!).filter(\.$state == .active).all() where dice.next(below: 8) == 0 {
            try? await Loans.act(.repay, loan: loan.id!, in: season, by: loan.borrower, on: db)
        }
    }

    // MARK: One race, every person deciding through the room

    static func race(_ room: Room, clock: ManualClock, kinds: [String: BotKind], dice: inout SeededDice, stuck: inout [String]) async throws -> [Wager] {
        var wagers: [Wager] = []
        var rounds: Set<String> = []
        var open = await room.snapshot.book!.bettors.filter { $0.bot != true }.map(\.id)
        // Bettors without a chariot first: the reveal doesn't wait for them.
        let racing = Set(await room.snapshot.race?.chariots.map(\.owner) ?? [])
        open.sort { !racing.contains($0) && racing.contains($1) }
        for id in open {
            for attempt in 0..<4 {
                let state = await room.snapshot
                guard let race = state.race, state.book?.window == .pre else { break }
                let wager = await place(room, id, race, book: state.book!, wild: attempt < 2 && dice.next(below: 5) == 0, broke: attempt == 3, dice: &dice)
                wagers.append(wager)
                if wager.refused == nil { break }
            }
        }
        // Whoever can't afford a bet lets the timer run out.
        if await room.snapshot.book?.window == .pre { await clock.advance(by: 600) }
        for _ in 0..<60_000 {
            let state = await room.snapshot
            guard let race = state.race, race.stage != .over, let (faction, decision) = race.nextDecision else { break }
            let owner = race.chariot(faction).owner
            guard let book = state.book, let kind = kinds[owner] else { break }
            if dice.next(below: 60) == 0 { await sideBet(room, book, race, dice: &dice) }
            if let window = book.window, window != .pre, rounds.insert(window.rawValue).inserted {
                for bettor in book.bettors where bettor.bot != true && dice.next(below: 2) == 0 {
                    wagers.append(await raise(room, bettor.id, window, dice: &dice))
                }
            }
            if dice.next(below: 80) == 0, let (briber, _) = (book.plots ?? [:]).sorted(by: { $0.key < $1.key }).first(where: { $1.hasBribe && $1.revealed != true && book.bettor($0)?.bot != true }) {
                _ = try? await room.revealBribe(by: briber)
                continue
            }
            do { try await decide(room, kind.driver, race, faction, decision, owner) } catch {
                stuck.append("\(faction) \(decision) turn \(race.turn): \(error)")
                break
            }
        }
        return wagers
    }

    static func free(_ book: Book, _ id: String) -> Int { (book.bettor(id)?.purse ?? 0) - book.staked(by: id) }

    /// `wild` breaks a rule now and then, so the refusals are checked too.
    static func place(_ room: Room, _ id: String, _ race: Race, book: Book, wild: Bool, broke: Bool, dice: inout SeededDice) async -> Wager {
        let own = race.chariots.filter { $0.owner == id }.map(\.faction), rivals = race.chariots.filter { $0.owner != id }.map(\.faction)
        let free = Self.free(book, id)
        let budget = broke ? 100 * max(own.count, 1) : max(100, min(free, 100 * (1 + dice.next(below: 60))))
        var slips = own.map { BetSlip(selections: [$0], stake: max(100, budget / max(own.count, 1) / 100 * 100)) }
        let onOwn = slips.reduce(0) { $0 + $1.stake }
        if own.isEmpty || (!broke && dice.next(below: 2) == 0) {
            let stake = own.isEmpty ? budget / 100 * 100 : 100 * (1 + dice.next(below: max(onOwn / 100, 1)))
            slips.append(BetSlip(selections: [rivals[dice.next(below: rivals.count)]], stake: stake))
        }
        if wild {
            switch dice.next(below: 4) {
            case 0: slips[0].stake += 50
            case 1: slips.append(BetSlip(selections: [rivals[0]], stake: onOwn + 5_000))
            case 2: if !own.isEmpty { slips.removeFirst() }
            default: slips[0].stake = (free / 100 + 1) * 100
            }
        }
        var plot: Plot?
        if !broke, dice.next(below: 2) == 0 {
            var p = Plot()
            if dice.next(below: 3) > 0 {
                p.target = wild && !own.isEmpty ? own[0] : rivals[dice.next(below: rivals.count)]
                if dice.next(below: 2) == 0 { p.bribe = dice.next(below: 2) == 0 ? .noAttack : .slow; p.bribeAmount = 100 * (5 + dice.next(below: 36)) }
                if dice.next(below: 2) == 0 {
                    p.drug = 100 * (5 + dice.next(below: 30))
                    p.drugHorses = dice.next(below: 2) == 0 ? [dice.next(below: 4)] : [0, 1, 2, 3]
                }
                if dice.next(below: 2) == 0 { p.sabotage = 100 * (10 + dice.next(below: 25)); p.sabotageLeft = dice.next(below: 2) == 0 }
            }
            if dice.next(below: 2) == 0 {
                p.security = .init(bribery: 100 * dice.next(below: 12), drugs: 100 * dice.next(below: 12), sabotage: 100 * dice.next(below: 12))
            }
            plot = p
        }
        var wager = Wager(player: id, window: "pre", slips: slips, plot: plot, free: free)
        do { _ = try await room.bet(slips, plot: plot, by: id) } catch { wager.refused = (error as? Abort)?.reason ?? "\(error)" }
        return wager
    }

    /// 26.3
    static func raise(_ room: Room, _ id: String, _ window: Book.Window, dice: inout SeededDice) async -> Wager {
        let book = await room.snapshot.book!
        var slips: [BetSlip] = []
        for bet in book.bets where bet.bettor == id && bet.timing == .pre && dice.next(below: 2) == 0 {
            slips.append(BetSlip(selections: bet.selections, stake: 100 * (1 + dice.next(below: bet.stake / 100 + 2))))
        }
        var wager = Wager(player: id, window: window.rawValue, slips: slips, free: free(book, id))
        do { _ = try await room.bet(slips, by: id) } catch { wager.refused = (error as? Abort)?.reason ?? "\(error)" }
        return wager
    }

    static func sideBet(_ room: Room, _ book: Book, _ race: Race, dice: inout SeededDice) async {
        let field = race.chariots.map(\.faction), ids = book.bettors.map(\.id), people = book.bettors.filter { $0.bot != true }.map(\.id)
        let from = people[dice.next(below: people.count)], other = ids[dice.next(below: ids.count)]
        let a = dice.next(below: field.count), b = (a + 1 + dice.next(below: field.count - 1)) % field.count
        let wins = dice.next(below: 2) == 0
        let offer = SideBetOffer(to: dice.next(below: 2) == 0 ? other : nil, proposition: wins ? .wins : .beats, selections: wins ? [field[a]] : [field[a], field[b]],
                                 stake: 100 * (1 + dice.next(below: 20)), against: 100 * (1 + dice.next(below: 20)))
        guard (try? await room.offerSideBet(offer, by: from)) != nil, let made = await room.snapshot.book?.sideBets.last else { return }
        // Bot rivals answer for themselves.
        guard people.contains(other) else { return }
        let action: Room.SideBetAction = [.accept, .accept, .accept, .decline, .withdraw][dice.next(below: 5)]
        _ = try? await room.sideBet(made.id, action, by: action == .withdraw ? from : other)
    }

    static func decide(_ room: Room, _ bot: any BotDriver, _ race: Race, _ f: Faction, _ decision: BotDecision, _ owner: String) async throws {
        switch decision {
        case .orders:
            let (speed, strain) = bot.turnSpeed(race, for: f)
            _ = try await room.orders([f.rawValue: speed], strain: strain ? [f.rawValue] : [], by: owner)
        case .start:
            let (strain, boost) = bot.start(race, for: f)
            do { _ = try await room.begin(strain: strain, boost: boost, by: owner) } catch { _ = try await room.begin(strain: false, boost: boost, by: owner) }
        case .cutLoose:
            _ = try await room.cutLoose(CutLooseRequest(faction: f, cut: bot.cutLoose(race, for: f)), by: owner)
        case .footMove:
            _ = try await room.sendOnFoot(FootRequest(faction: f, path: bot.footPath(race, for: f)), by: owner)
        case .swerve:
            _ = try await room.swerve(SwerveRequest(faction: f, pick: .stay), by: owner)
        case .defend:
            do { _ = try await room.defend(DefendRequest(defence: bot.defend(race, for: f)), by: owner) } catch {
                _ = try await room.defend(DefendRequest(defence: .hold), by: owner)
            }
        case .move:
            switch bot.move(race, for: f) {
            case .attack(let defender, let kind, let target, let approach):
                if (try? await room.attack(AttackRequest(defender: defender, kind: kind, target: target, approach: approach), by: owner)) != nil { return }
            case .weapon(let weapon, let defender, let target):
                if (try? await room.weapon(WeaponRequest(weapon: weapon, defender: defender, target: target), by: owner)) != nil { return }
            case .steps(let steps):
                for step in steps { if (try? await room.commit([step], by: owner)) != nil { return } }
            }
            if case .steps(let steps) = StyleBot(build: .walkAway, lane: nil).move(race, for: f) {
                for step in steps { if (try? await room.commit([step], by: owner)) != nil { return } }
            }
            throw Abort(.conflict, reason: "no legal move")
        }
    }
}

extension Room.Snapshot {
    var race: Race? { if case .racing(let race) = phase { race } else { nil } }
}

extension StableSeriesSim.Sheet {
    init(_ row: StableEntry) {
        self.init(id: row.id!, name: row.name, chariot: row.chariot, races: row.races, driverKilled: row.driverKilled, carLost: row.carLost,
                  driverExperience: row.driverExperience, teamExperience: row.teamExperience)
    }
}
