import RaceEngine
import Vapor

struct Member: Content, Hashable {
    var id: PlayerID
    var name: String
}

struct SetupView: Content {
    struct Entrant: Content {
        var faction: Faction
        var owner: PlayerID
        var lane: Int
        var team: SquareID
        var car: SquareID
        var submitted: Bool
    }

    var entrants: [Entrant]
    var waitingFor: [Faction]
    /// String keys: Swift encodes enum-keyed dictionaries as flat arrays.
    var yours: [String: Preparation]
    var options: [Preparation]
}

struct RoomView: Content {
    enum Phase: String, Content {
        case lobby, setup, racing
    }

    var code: String
    var trackID: String
    var phase: Phase
    var seats: Int
    var host: PlayerID
    var you: PlayerID
    var members: [Member]
    var version: Int
    var setup: SetupView?
    var race: RaceView?
}

/// One online race from lobby to finish. All rules decisions stay in the engine; the room
/// only checks that the caller owns the faction the action is for.
actor Room {
    enum Phase: Codable {
        case lobby
        case setup(RaceSetup)
        case racing(Race)
    }

    struct Snapshot: Codable, Sendable {
        var code: String
        var trackID: String
        var host: PlayerID
        var seats: Int
        var members: [Member]
        var phase: Phase
        var dice: SeededDice
        var version: Int
    }

    let code: String
    let track: Track
    let host: PlayerID
    let seats: Int
    private(set) var members: [Member] = []
    private var phase = Phase.lobby
    private var dice: SeededDice
    private(set) var version = 0
    private var listeners: [UUID: @Sendable (Int) -> Void] = [:]
    private let store: RaceStore?

    init(code: String, track: Track, host: Member, seats: Int, seed: UInt64, store: RaceStore?) {
        self.code = code
        self.track = track
        self.host = host.id
        self.seats = seats
        members = [host]
        dice = SeededDice(seed: seed)
        self.store = store
        store?.save(code, kind: .room, version: 0, state: Snapshot(
            code: code, trackID: track.id, host: host.id, seats: seats, members: [host], phase: .lobby,
            dice: SeededDice(seed: seed), version: 0))
    }

    init(_ saved: Snapshot, store: RaceStore?) throws {
        guard let track = Tracks.track(id: saved.trackID) else { throw Abort(.internalServerError, reason: "Unknown track") }
        code = saved.code
        self.track = track
        host = saved.host
        seats = saved.seats
        members = saved.members
        phase = saved.phase
        dice = saved.dice
        version = saved.version
        self.store = store
    }

    private var snapshot: Snapshot {
        Snapshot(code: code, trackID: track.id, host: host, seats: seats, members: members, phase: phase, dice: dice,
                 version: version)
    }

    // MARK: Live updates

    func listen(_ id: UUID, _ send: @escaping @Sendable (Int) -> Void) {
        listeners[id] = send
        send(version)
    }

    func stopListening(_ id: UUID) {
        listeners[id] = nil
    }

    private func changed() {
        version += 1
        store?.save(code, kind: .room, version: version, state: snapshot)
        for send in listeners.values { send(version) }
    }

    // MARK: Lobby

    func join(_ member: Member) throws {
        if let i = members.firstIndex(where: { $0.id == member.id }) {
            members[i].name = member.name
            return
        }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard members.count < seats else { throw Abort(.conflict, reason: "This race is full") }
        members.append(member)
        changed()
    }

    func leave(_ player: PlayerID) throws {
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard player != host else { throw Abort(.forbidden, reason: "The host cannot leave their own race") }
        members.removeAll { $0.id == player }
        changed()
    }

    /// 3.2–3.4: the host starts once at least two players are in.
    func start(by player: PlayerID) throws {
        guard player == host else { throw Abort(.forbidden, reason: "Only the host can start the race") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "Already started") }
        guard members.count >= 2 else { throw Abort(.conflict, reason: "Waiting for at least one more player") }
        phase = .setup(try RaceSetup(track: track, players: members.map(\.id), dice: &dice))
        changed()
    }

    // MARK: Setup

    func prepare(_ preparation: Preparation, for faction: Faction, by player: PlayerID) throws {
        guard case .setup(var setup) = phase else { throw Abort(.conflict, reason: "Not in setup") }
        try setup.submit(preparation, for: faction, by: player)
        setup.revealIfComplete(dice: &dice)
        phase = setup.phase == .ready ? .racing(Race(setup: setup, track: track)) : .setup(setup)
        changed()
    }

    // MARK: Racing

    private func race() throws -> Race {
        guard case .racing(let race) = phase else { throw Abort(.conflict, reason: "The race has not started") }
        return race
    }

    private func requireOwner(_ faction: Faction?, _ player: PlayerID, _ race: Race) throws {
        guard let faction, race.chariot(faction).owner == player else {
            throw Abort(.forbidden, reason: "Not your chariot to move")
        }
    }

    private var mover: Faction? {
        guard case .racing(let race) = phase else { return nil }
        switch race.stage {
        case .awaitingStart(let f): return f
        case .moving(let p): return p.faction
        default: return nil
        }
    }

    private func act(_ body: (inout Race) throws -> CommitOutcome?) throws -> RaceView {
        var race = try race()
        let before = race.events.count
        let outcome = try body(&race)
        phase = .racing(race)
        changed()
        return RaceView(race, since: before, outcome: outcome)
    }

    func orders(_ speeds: [String: Int], by player: PlayerID) throws -> RaceView {
        try act { race in
            for (name, speed) in speeds {
                guard let faction = Faction(rawValue: name) else { throw Abort(.badRequest, reason: "Unknown faction \(name)") }
                try race.submitTurnSpeed(speed, for: faction, by: player)
            }
            race.startTurnIfReady(dice: &dice)
            return nil
        }
    }

    func begin(strain: Bool, boost: Bool, by player: PlayerID) throws -> RaceView {
        let race = try race()
        try requireOwner(mover, player, race)
        return try act { race in
            try race.beginMove(strain: strain, boost: boost, dice: &dice)
            return nil
        }
    }

    func preview(_ path: [MoveAction], by player: PlayerID) throws -> RaceView {
        let race = try race()
        try requireOwner(mover, player, race)
        return RaceView(try race.preview(path), since: race.events.count)
    }

    func route(from path: [MoveAction], to square: SquareID, by player: PlayerID) throws -> RouteResponse {
        let race = try race()
        try requireOwner(mover, player, race)
        guard let extra = try race.preview(path).route(to: square) else {
            throw Abort(.unprocessableEntity, reason: "No route there this move")
        }
        return RouteResponse(path: path + extra)
    }

    func commit(_ path: [MoveAction], by player: PlayerID) throws -> RaceView {
        let race = try race()
        try requireOwner(mover, player, race)
        return try act { race in try race.commit(path, dice: &dice) }
    }

    func attack(_ request: AttackRequest, by player: PlayerID) throws -> RaceView {
        let race = try race()
        try requireOwner(mover, player, race)
        return try act { race in
            try race.attack(request.defender, kind: request.kind, target: request.target)
            return nil
        }
    }

    func defend(_ request: DefendRequest, by player: PlayerID) throws -> RaceView {
        let race = try race()
        try requireOwner(race.currentPhase?.pendingAttack?.defender, player, race)
        return try act { race in
            try race.defend(request.defence, horse: request.horse, dice: &dice)
            return nil
        }
    }

    // MARK: Views

    func view(for player: PlayerID, since: Int?) -> RoomView {
        var view = RoomView(code: code, trackID: track.id, phase: .lobby, seats: seats, host: host, you: player,
                            members: members, version: version)
        switch phase {
        case .lobby:
            break
        case .setup(let setup):
            view.phase = .setup
            view.setup = SetupView(
                entrants: setup.entrants.map {
                    .init(faction: $0.faction, owner: $0.owner, lane: $0.lane, team: $0.team, car: $0.car,
                          submitted: !setup.waitingFor.contains($0.faction))
                },
                waitingFor: setup.waitingFor,
                yours: Dictionary(uniqueKeysWithValues: setup.preparations(visibleTo: player).map { ($0.key.rawValue, $0.value) }),
                options: Preparation.allValid)
        case .racing(let race):
            view.phase = .racing
            view.race = RaceView(race, since: since)
        }
        return view
    }
}

/// Live races are held in memory (plan: Deploy, State); a restart ends them.
actor RoomRegistry {
    private var rooms: [String: Room] = [:]
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    private let store: RaceStore?

    init(store: RaceStore? = nil) {
        self.store = store
    }

    func restore() async throws -> Int {
        guard let store else { return 0 }
        for (code, data) in try await store.load(.room) {
            guard let saved = try? JSONDecoder().decode(Room.Snapshot.self, from: data) else { continue }
            rooms[code] = try Room(saved, store: store)
        }
        return rooms.count
    }

    func create(track: Track, host: Member, seats: Int) -> Room {
        var code: String
        repeat {
            code = String((0..<6).map { _ in Self.alphabet.randomElement()! })
        } while rooms[code] != nil
        let room = Room(code: code, track: track, host: host, seats: seats, seed: .random(in: 1 ... .max), store: store)
        rooms[code] = room
        return room
    }

    func room(_ code: String) throws -> Room {
        guard let room = rooms[code.uppercased()] else { throw Abort(.notFound, reason: "No race with code \(code)") }
        return room
    }
}
