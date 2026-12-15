/// 3.7: eggs sit at the start/finish end of the spina, dolphins at the other end. One is
/// removed each time the leader enters a corner (10.1).
public struct LapMarkers: Codable, Sendable, Hashable {
    public var eggs = 3
    public var dolphins = 3
    /// One per half lap (10.1); the last is taken by the first finisher (10.2).
    public static let total = 6

    public init() {}
}

public struct StartingChariot: Codable, Sendable, Hashable {
    public var faction: Faction
    public var owner: PlayerID
    public var lane: Int
    public var car: SquareID
    public var team: SquareID
    public var chariot: Chariot?
}

/// Everything from the faction draw (3.3) to rolled chariots in their start boxes (3.6).
public struct RaceSetup: Codable, Sendable {
    public enum Phase: String, Codable, Sendable {
        case preparing
        case ready
    }

    public enum Failure: Error, Equatable {
        case notYourFaction(Faction)
        case invalidPreparation
        case alreadySubmitted(Faction)
        case notPreparing
    }

    public var trackID: String
    public var players: [PlayerID]
    public var entrants: [StartingChariot]
    public var markers = LapMarkers()
    public private(set) var phase = Phase.preparing
    /// Secret until every faction has submitted (3.6).
    public private(set) var preparations: [Faction: Preparation] = [:]
    /// 27.1: every chariot is bought off the Specification Chart.
    public private(set) var detailed: Bool?
    /// 27.2: weapons bought out of the 32 points.
    public private(set) var weapons: Bool?
    /// Chariots that come ready-made (a stable's) instead of from a preparation.
    public private(set) var entered: [Faction: Chariot]?

    /// 3.2–3.3: draw factions, then place them randomly in the start lanes; undrawn lanes stay empty.
    public init(track: Track, players: [PlayerID], share: TeamShare = .byTheBook, detailed: Bool = false, weapons: Bool = false,
                dice: inout some Dice) throws {
        self.detailed = detailed ? true : nil
        self.weapons = weapons && detailed ? true : nil
        let owners = try FactionDraw.assign(players: players, share: share, dice: &dice)
        let starts = dice.shuffled(track.startPositions)
        trackID = track.id
        self.players = players
        entrants = zip(Faction.allCases.filter { owners[$0] != nil }, starts).map { faction, start in
            StartingChariot(faction: faction, owner: owners[faction]!, lane: start.lane, car: start.car, team: start.team)
        }
    }

    /// Start lanes the draw left empty.
    public func emptyLanes(on track: Track) -> Int { track.startPositions.count - entrants.count }

    /// House option: one more chariot in each empty lane, for the given owners in turn.
    public mutating func fillEmptyLanes(on track: Track, owners: [PlayerID], dice: inout some Dice) {
        let used = Set(entrants.map(\.faction)), taken = Set(entrants.map(\.lane))
        let factions = dice.shuffled(Faction.allCases.filter { !used.contains($0) })
        let starts = track.startPositions.filter { !taken.contains($0.lane) }
        for ((faction, start), owner) in zip(zip(factions, starts), owners) {
            entrants.append(StartingChariot(faction: faction, owner: owner, lane: start.lane, car: start.car, team: start.team))
            if !players.contains(owner) { players.append(owner) }
        }
    }

    /// First race: a middling build never strains in the outer lanes, so the field starts inside with `player` in the middle of it.
    public mutating func startInside(_ player: PlayerID, on track: Track) {
        let lanes = [3, 2, 4, 5, 1, 6, 7, 8].compactMap { lane in track.startPositions.first { $0.lane == lane } }
        let order = entrants.indices.sorted {
            (entrants[$0].owner == player ? 0 : 1, entrants[$0].lane) < (entrants[$1].owner == player ? 0 : 1, entrants[$1].lane)
        }
        for (i, start) in zip(order, lanes) {
            entrants[i].lane = start.lane
            entrants[i].car = start.car
            entrants[i].team = start.team
        }
    }

    public func factions(of player: PlayerID) -> [Faction] {
        entrants.filter { $0.owner == player }.map(\.faction)
    }

    public var waitingFor: [Faction] {
        entrants.map(\.faction).filter { preparations[$0] == nil && entered?[$0] == nil }
    }

    public mutating func submit(_ preparation: Preparation, for faction: Faction, by player: PlayerID) throws {
        guard phase == .preparing else { throw Failure.notPreparing }
        guard factions(of: player).contains(faction) else { throw Failure.notYourFaction(faction) }
        guard preparation.isValid, (preparation.detail != nil) == (detailed == true),
              preparation.detail?.armed != true || weapons == true else { throw Failure.invalidPreparation }
        guard preparations[faction] == nil else { throw Failure.alreadySubmitted(faction) }
        preparations[faction] = preparation
    }

    /// A ready-made chariot races as it is, in place of a preparation.
    public mutating func enter(_ chariot: Chariot, for faction: Faction, by player: PlayerID) throws {
        guard phase == .preparing else { throw Failure.notPreparing }
        guard factions(of: player).contains(faction) else { throw Failure.notYourFaction(faction) }
        guard waitingFor.contains(faction) else { throw Failure.alreadySubmitted(faction) }
        var chariot = chariot
        chariot.faction = faction
        entered = (entered ?? [:]).merging([faction: chariot]) { _, new in new }
    }

    /// 3.6: once all are in, reveal in faction order and roll each chariot.
    public mutating func revealIfComplete(dice: inout some Dice) {
        guard phase == .preparing, waitingFor.isEmpty else { return }
        for i in entrants.indices.sorted(by: { entrants[$0].faction < entrants[$1].faction }) {
            let faction = entrants[i].faction
            entrants[i].chariot = entered?[faction] ?? preparations[faction]!.roll(for: faction, dice: &dice)
        }
        phase = .ready
    }

    /// What `player` may see: other factions' preparations stay hidden until the reveal.
    public func preparations(visibleTo player: PlayerID) -> [Faction: Preparation] {
        guard phase == .preparing else { return preparations }
        let own = Set(factions(of: player))
        return preparations.filter { own.contains($0.key) }
    }
}
