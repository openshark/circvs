public typealias PlayerID = String

public enum FactionDraw {
    public enum Failure: Error, Equatable {
        case playerCount(Int)
        case duplicatePlayers
    }

    /// 3.3–3.4. Every player draws one colour in turn. With 2 or 4 players the turns repeat
    /// until all colours are taken. Otherwise every player rolls 3 dice, ties re-roll, and
    /// the remaining colours are drawn in order of highest roll, cycling until all are taken.
    public static func assign(players: [PlayerID], dice: inout some Dice) throws -> [Faction: PlayerID] {
        let factions = Faction.allCases
        guard (2...factions.count).contains(players.count) else { throw Failure.playerCount(players.count) }
        guard Set(players).count == players.count else { throw Failure.duplicatePlayers }

        var cup = factions
        var owners: [Faction: PlayerID] = [:]
        func draw(for player: PlayerID) {
            owners[cup.remove(at: dice.next(below: cup.count))] = player
        }

        for player in players { draw(for: player) }

        let order = factions.count % players.count == 0 ? players : rollOrder(players, dice: &dice)
        var turn = 0
        while !cup.isEmpty {
            draw(for: order[turn % order.count])
            turn += 1
        }
        return owners
    }

    /// Highest 3-dice total first; tied players roll again among themselves.
    static func rollOrder(_ players: [PlayerID], dice: inout some Dice) -> [PlayerID] {
        guard players.count > 1 else { return players }
        let rolls = players.map { ($0, dice.roll(3)) }
        let totals = Set(rolls.map(\.1)).sorted(by: >)
        return totals.flatMap { total in
            rollOrder(rolls.filter { $0.1 == total }.map(\.0), dice: &dice)
        }
    }
}
