import Fluent
import RaceEngine
import Vapor

/// 24, 25: a player's secret plan for one race, written with their pre-race bets.
struct Plot: Content, Hashable {
    struct Security: Content, Hashable {
        var bribery = 0
        var drugs = 0
        var sabotage = 0
        var total: Int { bribery + drugs + sabotage }
    }

    /// 24.1: one rival faction a race.
    var target: Faction?
    /// `noAttack` or `slow` (24.3).
    var bribe: Device?
    var bribeAmount: Int?
    var drug: Int?
    /// Zero-based; the injury points go round them in turn (24.4.2).
    var drugHorses: [Int]?
    var sabotage: Int?
    var sabotageLeft: Bool?
    var security: Security?
    /// 24.3.2: a bribe does nothing until its briber reveals it.
    var revealed: Bool?

    var amounts: [Int] {
        let s = security ?? .init()
        return [bribeAmount, drug, sabotage, s.bribery, s.drugs, s.sabotage].compactMap { $0 }
    }
    var devices: Int { (bribeAmount ?? 0) + (drug ?? 0) + (sabotage ?? 0) }
    var cost: Int { devices + (security?.total ?? 0) }
    var hasBribe: Bool { bribe != nil && (bribeAmount ?? 0) > 0 }
}

extension Book {
    /// 24, 25: checked against the purse with the bets written alongside it.
    func check(_ plot: Plot, by id: PlayerID, own: Set<Faction>, field: Set<Faction>, betting: Int) throws {
        guard window == .pre else { throw Abort(.conflict, reason: "Skullduggery and security are planned before the race (25.1)") }
        guard UUID(uuidString: id) != nil else { throw Abort(.forbidden, reason: "Only the season's players plot") }
        guard plot.amounts.allSatisfy({ $0 >= 0 && $0 % Self.increment == 0 }) else { throw Abort(.badRequest, reason: "Sums are in 100s") }
        // Each alone first: their total must stay within Int.
        guard plot.amounts.allSatisfy({ $0 <= bettor(id)?.purse ?? 0 }) else { throw Abort(.conflict, reason: "Not enough sesterces (21.3)") }
        if plot.devices > 0 {
            guard let target = plot.target, field.contains(target), !own.contains(target) else {
                throw Abort(.badRequest, reason: "Pick one rival chariot (24.1)")
            }
        }
        if let amount = plot.bribeAmount, amount > 0 {
            guard let kind = plot.bribe, kind == .noAttack || kind == .slow else {
                throw Abort(.badRequest, reason: "A bribe is to not attack you or to slow down, not both (24.3)")
            }
            guard amount >= 500 else { throw Abort(.badRequest, reason: "A bribe under 500 can't take (24.3.2)") }
            guard kind == .slow || !own.isEmpty else { throw Abort(.badRequest, reason: "Only a racer can buy a driver's peace (24.3.2.1)") }
        }
        if let drug = plot.drug, drug > 0 {
            guard drug >= 500 else { throw Abort(.badRequest, reason: "Drugs cost 500 or more (24.4)") }
            guard let horses = plot.drugHorses, !horses.isEmpty, horses.allSatisfy((0..<4).contains) else {
                throw Abort(.badRequest, reason: "Pick the horses to drug (24.4.2)")
            }
        }
        if let sabotage = plot.sabotage, sabotage > 0 {
            guard sabotage >= 1_000 else { throw Abort(.badRequest, reason: "Sabotage costs 1,000 or more (24.5)") }
            guard plot.sabotageLeft != nil else { throw Abort(.badRequest, reason: "Pick the wheel to sabotage (24.5.2)") }
        }
        guard plot.cost + betting <= (bettor(id)?.purse ?? 0) - staked(by: id) else {
            throw Abort(.conflict, reason: "Not enough sesterces (21.3)")
        }
    }

    func security(of id: PlayerID) -> Plot.Security { plots?[id]?.security ?? .init() }
}

extension CoinTransaction.Kind {
    /// 24
    static let skullduggery: Self = "skullduggery"
    /// 25
    static let security: Self = "security"
}

enum Plots {
    /// 24.3.1, 25.4: spent whatever happens, posted once the race is over.
    static func record(_ plots: [PlayerID: Plot], race: String, season: UUID?, on db: any Database) async throws {
        guard !plots.isEmpty, try await CoinTransaction.query(on: db).filter(\.$race == race)
            .filter(\.$kind ~~ [.skullduggery, .security]).count() == 0 else { return }
        for (id, plot) in plots.sorted(by: { $0.key < $1.key }) {
            guard let player = UUID(uuidString: id) else { continue }
            if plot.devices > 0 {
                try await Ledger.post(.skullduggery, -plot.devices, to: player, season: season, race: race, reference: plot.target?.rawValue, on: db)
            }
            if let s = plot.security, s.total > 0 {
                try await Ledger.post(.security, -s.total, to: player, season: season, race: race, on: db)
            }
        }
    }
}
