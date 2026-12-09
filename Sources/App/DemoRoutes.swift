import RaceEngine
import Vapor

extension RaceSetup: Content {}

/// A rolled setup with random preparations, until real races exist (milestone 7).
func demoSetup(seed: UInt64) throws -> RaceSetup {
    var dice = SeededDice(seed: seed)
    var setup = try RaceSetup(track: Tracks.oval, players: ["Player 1", "Player 2", "Player 3"], dice: &dice)
    for entrant in setup.entrants {
        let preparation = Preparation.allValid[dice.next(below: Preparation.allValid.count)]
        try setup.submit(preparation, for: entrant.faction, by: entrant.owner)
    }
    setup.revealIfComplete(dice: &dice)
    return setup
}

func demoRoutes(_ app: Application) {
    app.get("api", "demo", "setup") { req -> RaceSetup in
        let seed = req.query[UInt64.self, at: "seed"] ?? UInt64.random(in: 1...UInt64(UInt32.max))
        return try demoSetup(seed: seed)
    }
}

struct RaceView: Content {
    struct Stage: Content {
        var kind: String
        var faction: Faction?
    }

    var turn: Int
    var stage: Stage
    var order: [Faction]
    var awaitingOrders: [Faction]
    var chariots: [RaceChariot]
    var phase: MovementPhase?
    var canStrain: Bool
    var options: [MoveOption]
    var markers: LapMarkers
    var recentEvents: [RaceEvent]

    init(_ race: Race) {
        turn = race.turn
        switch race.stage {
        case .orders: stage = Stage(kind: "orders")
        case .awaitingStart(let f): stage = Stage(kind: "awaitingStart", faction: f)
        case .moving(let p): stage = Stage(kind: "moving", faction: p.faction)
        }
        order = race.order
        awaitingOrders = race.awaitingOrders
        chariots = race.chariots
        phase = race.currentPhase
        if case .awaitingStart(let f) = race.stage { canStrain = race.canStrain(f) } else { canStrain = false }
        options = race.options()
        markers = race.markers
        recentEvents = Array(race.events.suffix(12))
    }
}

struct PathRequest: Content {
    var path: [MoveAction]
}

struct OrdersRequest: Content {
    var speeds: [String: Int]
}

struct RouteRequest: Content {
    var path: [MoveAction]
    var to: SquareID
}

struct RouteResponse: Content {
    var path: [MoveAction]
}

struct BeginRequest: Content {
    var strain: Bool
}

/// One hot-seat race for trying the rules before online play exists.
actor DemoRace {
    private var race: Race
    private var dice: SeededDice

    init(seed: UInt64) throws {
        race = Race(setup: try demoSetup(seed: seed), track: Tracks.oval)
        dice = SeededDice(seed: seed &* 31)
    }

    func reset(seed: UInt64) throws {
        race = Race(setup: try demoSetup(seed: seed), track: Tracks.oval)
        dice = SeededDice(seed: seed &* 31)
    }

    var view: RaceView { RaceView(race) }

    func orders(_ speeds: [String: Int]) throws -> RaceView {
        var next = race
        for (name, speed) in speeds {
            guard let faction = Faction(rawValue: name) else { throw Abort(.badRequest, reason: "Unknown faction \(name)") }
            try next.submitTurnSpeed(speed, for: faction, by: next.chariot(faction).owner)
        }
        next.startTurnIfReady(dice: &dice)
        race = next
        return view
    }

    func begin(strain: Bool) throws -> RaceView {
        try race.beginMove(strain: strain, dice: &dice)
        return view
    }

    /// Where the plotted path leaves the chariot, and the legal next steps from there.
    func preview(_ path: [MoveAction]) throws -> RaceView {
        var trial = race
        try trial.commit(path)
        return RaceView(trial)
    }

    func route(from path: [MoveAction], to square: SquareID) throws -> RouteResponse {
        var trial = race
        try trial.commit(path)
        guard let extra = trial.route(to: square) else { throw Abort(.unprocessableEntity, reason: "No route there this move") }
        return RouteResponse(path: path + extra)
    }

    func commit(_ path: [MoveAction]) throws -> RaceView {
        try race.commit(path)
        return view
    }
}

extension Race.Failure: AbortError {
    public var status: HTTPResponseStatus { .unprocessableEntity }
    public var reason: String { "\(self)" }
}

func demoRaceRoutes(_ app: Application, demo: DemoRace) {
    let r = app.grouped("api", "demo", "race")
    r.get { _ in await demo.view }
    r.post { req -> RaceView in
        let seed = req.query[UInt64.self, at: "seed"] ?? UInt64.random(in: 1...UInt64(UInt32.max))
        try await demo.reset(seed: seed)
        return await demo.view
    }
    r.post("orders") { req in try await demo.orders(try req.content.decode(OrdersRequest.self).speeds) }
    r.post("begin") { req in try await demo.begin(strain: try req.content.decode(BeginRequest.self).strain) }
    r.post("preview") { req in try await demo.preview(try req.content.decode(PathRequest.self).path) }
    r.post("route") { req in
        let body = try req.content.decode(RouteRequest.self)
        return try await demo.route(from: body.path, to: body.to)
    }
    r.post("commit") { req in try await demo.commit(try req.content.decode(PathRequest.self).path) }
}
