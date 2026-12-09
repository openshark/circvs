public struct RaceChariot: Codable, Sendable, Hashable {
    public var faction: Faction
    public var owner: PlayerID
    public var stats: Chariot
    public var team: SquareID
    public var car: SquareID
}

public enum MoveAction: Sendable, Hashable {
    case forward
    case laneChange(Track.Side)
    case sideslip(Track.Side)
    case brake(Int)

    /// 6.3, 6.4, 6.6.1, 6.7.3.
    public var cost: Int {
        switch self {
        case .forward: 1
        case .laneChange(.inside): 2
        case .laneChange(.outside): 1
        case .sideslip: 3
        case .brake(let n): n
        }
    }
}

extension MoveAction: Codable {
    private enum Kind: String, Codable { case forward, laneChange, sideslip, brake }
    private enum Keys: String, CodingKey { case type, side, count }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(Kind.self, forKey: .type) {
        case .forward: self = .forward
        case .laneChange: self = .laneChange(try c.decode(Track.Side.self, forKey: .side))
        case .sideslip: self = .sideslip(try c.decode(Track.Side.self, forKey: .side))
        case .brake: self = .brake(try c.decode(Int.self, forKey: .count))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .forward: try c.encode(Kind.forward, forKey: .type)
        case .laneChange(let side): try c.encode(Kind.laneChange, forKey: .type); try c.encode(side, forKey: .side)
        case .sideslip(let side): try c.encode(Kind.sideslip, forKey: .type); try c.encode(side, forKey: .side)
        case .brake(let n): try c.encode(Kind.brake, forKey: .type); try c.encode(n, forKey: .count)
        }
    }
}

public struct MoveOption: Codable, Sendable, Hashable {
    public var action: MoveAction
    public var team: SquareID
    public var car: SquareID
}

public struct MovementPhase: Codable, Sendable, Hashable {
    public var faction: Faction
    public var turnSpeed: Int
    public var standingStartRoll: Int?
    public var strainRoll: Int?
    public var strainAdded = 0
    /// Turn Speed plus MFs added by straining: compared with corner safe speeds (6.5.1.1, 7.3.1).
    public var totalSpeed: Int { turnSpeed + strainAdded }
    public var remaining: Int
    public var path: [SquareID]
}

public enum RaceEvent: Codable, Sendable, Hashable {
    case turnStarted(turn: Int, order: [Faction])
    case standingStart(Faction, roll: Int)
    case strained(Faction, roll: Int, added: Int)
    case moved(Faction, MoveAction, team: SquareID, car: SquareID)
    case stuck(Faction, enduranceLost: Int)
    case phaseEnded(Faction)
}

public struct Race: Codable, Sendable {
    public enum Stage: Codable, Sendable, Hashable {
        /// 5.1: every faction secretly writes a Turn Speed.
        case orders
        /// 6.5.2.2: the mover may announce voluntary straining before moving.
        case awaitingStart(Faction)
        case moving(MovementPhase)
    }

    public enum Failure: Error, Equatable {
        case notYourFaction(Faction)
        case wrongStage
        case speedOutOfRange(max: Int)
        case alreadyOrdered(Faction)
        case cannotStrain
        case notEnoughMovement
        case blocked
        case occupied
        case noSquare
        case wall
        case notBlocked
        case notEnoughEndurance
    }

    public let track: Track
    public private(set) var chariots: [RaceChariot]
    public private(set) var turn = 1
    public private(set) var stage = Stage.orders
    public private(set) var order: [Faction] = []
    public private(set) var markers: LapMarkers
    public private(set) var events: [RaceEvent] = []
    private var orders: [Faction: Int] = [:]

    public init(setup: RaceSetup, track: Track) {
        precondition(setup.phase == .ready && setup.trackID == track.id)
        self.track = track
        markers = setup.markers
        chariots = setup.entrants.sorted { $0.faction < $1.faction }.map {
            RaceChariot(faction: $0.faction, owner: $0.owner, stats: $0.chariot!, team: $0.team, car: $0.car)
        }
    }

    /// Mid-race positions, for tests and scenarios.
    init(track: Track, chariots: [RaceChariot], turn: Int) {
        self.track = track
        self.chariots = chariots.sorted { $0.faction < $1.faction }
        self.turn = turn
        markers = LapMarkers()
    }

    public func chariot(_ faction: Faction) -> RaceChariot {
        chariots.first { $0.faction == faction }!
    }

    private func index(of faction: Faction) -> Int {
        chariots.firstIndex { $0.faction == faction }!
    }

    // MARK: Orders

    public var awaitingOrders: [Faction] {
        guard stage == .orders else { return [] }
        return chariots.map(\.faction).filter { orders[$0] == nil }
    }

    /// Only the player's own factions until the turn's movement starts.
    public func orders(visibleTo player: PlayerID) -> [Faction: Int] {
        guard stage == .orders else { return orders }
        return orders.filter { chariot($0.key).owner == player }
    }

    public mutating func submitTurnSpeed(_ speed: Int, for faction: Faction, by player: PlayerID) throws {
        guard stage == .orders else { throw Failure.wrongStage }
        let c = chariot(faction)
        guard c.owner == player else { throw Failure.notYourFaction(faction) }
        guard orders[faction] == nil else { throw Failure.alreadyOrdered(faction) }
        let max = c.stats.maximumTurnSpeed
        guard (0...max).contains(speed) else { throw Failure.speedOutOfRange(max: max) }
        orders[faction] = speed
    }

    /// 5.2: once every Turn Speed is in, draw the movement order from the cup.
    public mutating func startTurnIfReady(dice: inout some Dice) {
        guard stage == .orders, awaitingOrders.isEmpty else { return }
        order = dice.shuffled(chariots.map(\.faction))
        events.append(.turnStarted(turn: turn, order: order))
        stage = .awaitingStart(order[0])
    }

    // MARK: Movement phase

    /// 6.5.2.1: whip in hand, endurance left and CDM not negative.
    public func canStrain(_ faction: Faction) -> Bool {
        let s = chariot(faction).stats
        return s.driver.hasWhip && s.team.endurance > 0 && s.driver.currentModifier >= 0
    }

    /// Straining is announced before any die is seen (6.5.2.2, first-turn special rule).
    public mutating func beginMove(strain: Bool, dice: inout some Dice) throws {
        guard case .awaitingStart(let faction) = stage else { throw Failure.wrongStage }
        if strain, !canStrain(faction) { throw Failure.cannotStrain }
        let i = index(of: faction)
        var phase = MovementPhase(faction: faction, turnSpeed: orders[faction]!, remaining: 0, path: [chariots[i].team])

        // Ruling: the standing-start die comes off the written Turn Speed, not below zero.
        if turn == 1 {
            let roll = dice.d6()
            phase.standingStartRoll = roll
            phase.turnSpeed = max(phase.turnSpeed - roll, 0)
            events.append(.standingStart(faction, roll: roll))
        }
        if strain {
            let roll = dice.d6()
            let added = min(roll, chariots[i].stats.team.endurance)
            phase.strainRoll = roll
            phase.strainAdded = added
            chariots[i].stats.team.endurance -= added
            events.append(.strained(faction, roll: roll, added: added))
        }
        phase.remaining = phase.totalSpeed
        stage = .moving(phase)
        finishIfDone()
    }

    public var currentPhase: MovementPhase? {
        if case .moving(let phase) = stage { return phase }
        return nil
    }

    private func isOccupied(_ id: SquareID, ignoring faction: Faction? = nil) -> Bool {
        chariots.contains { $0.faction != faction && ($0.team == id || $0.car == id) }
    }

    /// 6.7.1: a chariot directly ahead stops both forward movement and lane changes, which
    /// begin with a step forward.
    public func isBlocked(_ faction: Faction) -> Bool {
        isOccupied(track.square(chariot(faction).team).next, ignoring: faction)
    }

    /// Team square, then car square behind it in the new lane (6.4.5).
    private func landing(_ action: MoveAction, for c: RaceChariot) -> Result<(SquareID, SquareID), Failure> {
        let team = track.square(c.team)
        switch action {
        case .forward:
            if isBlocked(c.faction) { return .failure(.blocked) }
            return .success((team.next, c.team))
        case .laneChange(let side):
            if isBlocked(c.faction) { return .failure(.blocked) }
            guard let target = track.laneChangeTarget(from: c.team, side: side) else {
                return .failure(isWall(team, side) ? .wall : .noSquare)
            }
            return pair(target, for: c)
        case .sideslip(let side):
            if !isBlocked(c.faction) { return .failure(.notBlocked) }
            // 6.7.3: in a corner, only a square totally beside or partially behind.
            let candidates = track.beside(c.team, side: side)
            let target = candidates.first { track.relation(of: $0.id, to: c.team) == .parallel }
                ?? candidates.filter { track.relation(of: $0.id, to: c.team) == .partiallyBehind }.max { $0.span.mid < $1.span.mid }
            guard let target else { return .failure(isWall(team, side) ? .wall : .noSquare) }
            return pair(target, for: c)
        case .brake:
            return .success((c.team, c.car))
        }
    }

    private func pair(_ target: Square, for c: RaceChariot) -> Result<(SquareID, SquareID), Failure> {
        guard let car = target.previous else { return .failure(.noSquare) }
        if isOccupied(target.id, ignoring: c.faction) || isOccupied(car, ignoring: c.faction) {
            return .failure(.occupied)
        }
        return .success((target.id, car))
    }

    private func isWall(_ square: Square, _ side: Track.Side) -> Bool {
        side == .inside ? square.lane == 1 : square.lane == track.laneCount
    }

    public func check(_ action: MoveAction) -> Failure? {
        guard let phase = currentPhase else { return .wrongStage }
        guard action.cost > 0, action.cost <= phase.remaining else { return .notEnoughMovement }
        let c = chariot(phase.faction)
        if case .brake(let n) = action, c.stats.team.endurance < n { return .notEnoughEndurance }
        if case .failure(let failure) = landing(action, for: c) { return failure }
        return nil
    }

    public func legalActions() -> [MoveAction] {
        guard let phase = currentPhase else { return [] }
        let moves: [MoveAction] = [.forward, .laneChange(.inside), .laneChange(.outside), .sideslip(.inside), .sideslip(.outside)]
        let brakes = (0..<phase.remaining).map { MoveAction.brake($0 + 1) }
        return (moves + brakes).filter { check($0) == nil }
    }

    /// Legal next steps with where each lands, for the client to preview.
    public func options() -> [MoveOption] {
        guard let phase = currentPhase else { return [] }
        let c = chariot(phase.faction)
        return legalActions().compactMap { action in
            guard case .success(let (team, car)) = landing(action, for: c) else { return nil }
            return MoveOption(action: action, team: team, car: car)
        }
    }

    /// Cheapest forward and lane-change steps that put the team on `target` this phase.
    public func route(to target: SquareID) -> [MoveAction]? {
        guard let phase = currentPhase else { return nil }
        var best: [SquareID: Int] = [chariot(phase.faction).team: 0]
        var frontier: [(race: Race, path: [MoveAction], cost: Int)] = [(self, [], 0)]
        while !frontier.isEmpty {
            frontier.sort { $0.cost < $1.cost }
            let (race, path, cost) = frontier.removeFirst()
            guard let p = race.currentPhase, p.faction == phase.faction else { continue }
            for action in [MoveAction.forward, .laneChange(.outside), .laneChange(.inside)] where race.check(action) == nil {
                var next = race
                try? next.perform(action)
                let team = next.chariot(phase.faction).team
                let total = cost + action.cost
                if team == target { return path + [action] }
                if total < best[team, default: .max] {
                    best[team] = total
                    frontier.append((next, path + [action], total))
                }
            }
        }
        return nil
    }

    /// A plotted path, applied all or nothing.
    public mutating func commit(_ path: [MoveAction]) throws {
        var trial = self
        for action in path { try trial.perform(action) }
        self = trial
    }

    public mutating func perform(_ action: MoveAction) throws {
        if let failure = check(action) { throw failure }
        guard var phase = currentPhase, case .success(let (team, car)) = landing(action, for: chariot(phase.faction))
        else { return }
        let i = index(of: phase.faction)
        chariots[i].team = team
        chariots[i].car = car
        if case .brake(let n) = action { chariots[i].stats.team.endurance -= n }
        phase.remaining -= action.cost
        if team != phase.path.last { phase.path.append(team) }
        stage = .moving(phase)
        events.append(.moved(phase.faction, action, team: team, car: car))
        finishIfDone()
    }

    /// 6.2.2: every MF must be spent. 6.7.4: a chariot that can neither move nor brake loses
    /// its remaining endurance; the involuntary ram on it is resolved with combat (9.6).
    private mutating func finishIfDone() {
        guard let phase = currentPhase else { return }
        if phase.remaining > 0 {
            guard legalActions().isEmpty else { return }
            let i = index(of: phase.faction)
            let lost = max(chariots[i].stats.team.endurance, 0)
            chariots[i].stats.team.endurance -= lost
            events.append(.stuck(phase.faction, enduranceLost: lost))
        }
        events.append(.phaseEnded(phase.faction))
        let next = order.firstIndex(of: phase.faction)! + 1
        if next < order.count {
            stage = .awaitingStart(order[next])
        } else {
            turn += 1
            orders = [:]
            order = []
            stage = .orders
        }
    }
}
