import RaceEngine
import Vapor

extension RaceSetup: Content {}

/// A rolled setup with random preparations, until real races exist (milestone 7).
func demoSetup(seed: UInt64, track: Track = Tracks.oval) throws -> RaceSetup {
    var dice = SeededDice(seed: seed)
    var setup = try RaceSetup(track: track, players: ["P1", "P2", "P3"], dice: &dice)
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

    var trackID: String
    var turn: Int
    var stage: Stage
    var order: [Faction]
    var awaitingOrders: [Faction]
    var chariots: [RaceChariot]
    var wrecks: [Wreck]
    var footDrivers: [FootDriver]
    var wreckRam: Attack?
    /// 16.2: a dragged driver whose owner chooses whether to try cutting free.
    var cutLoose: CutLooseAsk?
    /// 17.2: drivers on foot waiting to be sent this end of turn.
    var footMoves: [FootAsk]
    var phase: MovementPhase?
    var canStrain: Bool
    var options: [MoveOption]
    var attackOptions: [AttackOption]
    var weaponOptions: [WeaponOption]
    var defenceOptions: [Defence]
    /// A head-on ram waiting on both drivers' picks.
    var showdown: ShowdownAsk?
    /// The ways the defender may evade; two only where both cost the same.
    var evadeOptions: [Track.Side]
    var markers: LapMarkers
    var finalTurn: Int?
    var standings: [Faction]
    var events: [RaceEvent]
    var dice: [[[Int]]]
    var eventCount: Int
    var forecasts: [StrainForecast]
    /// Faction name → Turn Speed written, for counters drawn so far this turn.
    var written: [String: Int]
    var strainWritten: [String]
    var optionals: [OptionalRule]
    var weather: Weather?
    /// Weather and other public conditions that bear on every move.
    var conditions: Conditions?
    var trails: [Trail]
    /// Faction name → starting squares; empty for races begun before this was recorded.
    var lineUp: [String: Placement]
    var clashes: [Clash]
    var snapshots: [RosterSnapshot]
    var declared: [DeclaredSpeed]
    var outcome: CommitOutcome?
    /// The mover may take back committed steps of this move.
    var canUndo = false
    /// How many lines of this move's MF ledger undo can't take back; nil where nothing sent can be.
    var finalSpends: Int?
    /// The steps an undo just took back, to plot again.
    var undone: [MoveAction]?
    var recap: RaceRecap?
    var auto: [[Int]] = []

    /// `since`: events from that index; a preview's strain checks become forecasts.
    init(_ race: Race, since: Int? = nil, outcome: CommitOutcome? = nil) {
        trackID = race.track.id
        turn = race.turn
        switch race.stage {
        case .orders: stage = Stage(kind: "orders")
        case .awaitingStart(let f): stage = Stage(kind: "awaitingStart", faction: f)
        case .moving(let p): stage = Stage(kind: "moving", faction: p.faction)
        case .over: stage = Stage(kind: "over")
        }
        // 5.2–5.5: counters are drawn one at a time, so only the drawn part of the order is shown.
        order = stage.faction.flatMap { race.order.firstIndex(of: $0) }.map { Array(race.order[...$0]) } ?? race.order
        awaitingOrders = race.awaitingOrders
        (trails, clashes) = race.history()
        lineUp = Dictionary(uniqueKeysWithValues: race.lineUp.map { ($0.key.rawValue, $0.value) })
        written = Dictionary(uniqueKeysWithValues: race.chariots.compactMap { c in race.writtenSpeed(c.faction).map { (c.faction.rawValue, $0) } })
        weather = race.weather
        conditions = race.conditions()
        optionals = race.ruleset == .advanced ? race.optionals.sorted { $0.rawValue < $1.rawValue } : []
        let shown = written
        strainWritten = race.strainOrders.map(\.rawValue).filter { shown[$0] != nil }.sorted()
        chariots = race.chariots
        wrecks = race.wrecks
        footDrivers = race.footDrivers
        wreckRam = race.pendingWreckRam
        cutLoose = race.awaitingCutLoose.map { f in
            let need = race.cutLooseTarget(f)
            return CutLooseAsk(faction: f, need: need, chance: Self.chance(twoDiceAtMost: need), hitsLeft: race.chariot(f).stats.driver.hitsLeft)
        }
        footMoves = race.awaitingCutLoose != nil ? [] : race.awaitingFootMoves.compactMap { f in
            guard let d = race.footDriverDue(f) else { return nil }
            return FootAsk(faction: f, square: d.square, steps: race.footSteps(f), options: race.footOptions(f, after: []) ?? [],
                           auto: race.autoFootPath(d))
        }
        phase = race.currentPhase
        if case .awaitingStart(let f) = race.stage { canStrain = race.canStrain(f) } else { canStrain = false }
        options = race.options()
        attackOptions = race.attackOptions()
        weaponOptions = race.weaponOptions()
        defenceOptions = race.defenceOptions()
        evadeOptions = race.evadeOptions()
        showdown = race.showdown.map { a in
            ShowdownAsk(attacker: a.attacker, defender: a.defender, waiting: race.showdownAwaiting,
                        canSwerve: [a.attacker, a.defender].filter(race.canSwerve), points: Showdown.swervePoints)
        }
        markers = race.markers
        finalTurn = race.finalTurn
        standings = race.standings
        if race.stage == .over { recap = race.recap }
        // An undo can leave a client's `since` past the end.
        let from = since.map { min(max($0, 0), race.events.count) } ?? max(race.events.count - 12, 0)
        events = race.events[from...].map { event in
            guard case .turnStarted(let turn, _) = event else { return event }
            return .turnStarted(turn: turn, order: [])
        }
        dice = Array(race.eventDice[from...])
        snapshots = race.snapshots.filter { $0.at >= from }
        declared = race.declared.filter { $0.at >= from || $0.turn == race.turn }
        eventCount = race.events.count
        self.outcome = outcome
        forecasts = events.compactMap { event in
            guard case .cornerStrain(let f, let square, let points, let lost, nil, nil, _, _) = event else { return nil }
            // The chart row is the roll plus weather and a lopsided car, less CDM.
            let c = race.chariot(f)
            let odds = CornerStrainChart.odds(points: points, modifier: c.stats.driver.currentModifier - race.strainRollBonus(c))
            return StrainForecast(square: square, points: points, enduranceLost: lost,
                                  flipChance: odds[.flip] ?? 0, effectChance: 1 - (odds[.none] ?? 0))
        }
    }
}

struct CutLooseAsk: Content {
    var faction: Faction
    /// Two dice at or under this free him.
    var need: Int
    var chance: Double
    var hitsLeft: Int
}

/// Who has picked, never what.
struct ShowdownAsk: Content {
    var attacker: Faction
    var defender: Faction
    var waiting: [Faction]
    var canSwerve: [Faction]
    /// Strain points of a lone swerve.
    var points: Int
}

struct FootAsk: Content {
    var faction: Faction
    var square: SquareID
    var steps: Int
    /// The first step's squares.
    var options: [FootOption]
    /// The automatic run for the wall, as a timeout would send him.
    var auto: [SquareID]
}

extension RaceView {
    static func chance(twoDiceAtMost n: Int) -> Double {
        var hits = 0
        for a in 1...6 { for b in 1...6 where a + b <= n { hits += 1 } }
        return Double(hits) / 36
    }

    /// A plotted path, not yet committed. Once it spends the move, the trial race has drawn the next counter
    /// or begun a new turn: none of that may show while the move can still be undone (5.2–5.5).
    init(previewing path: [MoveAction], in race: Race) throws {
        let trial = try race.preview(path)
        self.init(trial, since: race.events.count)
        guard let mover = race.currentPhase?.faction, trial.currentPhase?.faction != mover else { return }
        let now = RaceView(race, since: race.events.count)
        stage = Stage(kind: "plotted", faction: mover)
        turn = now.turn
        order = now.order
        awaitingOrders = now.awaitingOrders
        written = now.written
        strainWritten = now.strainWritten
        declared = now.declared
        canStrain = false
        options = []
        attackOptions = []
        weaponOptions = []
        defenceOptions = []
        evadeOptions = []
        recap = nil
        if let end = events.lastIndex(of: .phaseEnded(mover)) {
            eventCount -= events.count - (end + 1)
            events = Array(events[...end])
            dice = Array(dice[...end])
        }
        if trial.turn != race.turn {
            for i in chariots.indices {
                let before = race.chariot(chariots[i].faction).stats
                // 8.4.4: a move that exhausts the team lowers both modifiers, and that does show.
                let lost = before.driver.modifier - chariots[i].stats.driver.modifier
                chariots[i].stats.driver.currentModifier = before.driver.currentModifier - lost
                chariots[i].stats.team.fatigue = before.team.fatigue
            }
        }
    }
}

struct StrainForecast: Content {
    var square: SquareID
    var points: Int
    var enduranceLost: Int
    var flipChance: Double
    var effectChance: Double
}

struct PathRequest: Content {
    var path: [MoveAction]
}

struct OrdersRequest: Content {
    var speeds: [String: Int]
    /// 27.6: factions whose Turn Speed carries an S.
    var strain: [String]?
}

struct RouteRequest: Content {
    var path: [MoveAction]
    var to: SquareID
}

struct RouteResponse: Content {
    var path: [MoveAction]
}

/// Each reachable square with the last step of its cheapest route, so the client can draw any route.
struct ReachResponse: Content {
    struct Entry: Content {
        var square: SquareID
        var step: ReachStep
    }
    var squares: [Entry]

    init(_ race: Race) {
        squares = race.reach().map { Entry(square: $0.key, step: $0.value) }.sorted { $0.square < $1.square }
    }
}

struct BeginRequest: Content {
    var strain: Bool
    var boost: Bool?
}

struct WeaponRequest: Content {
    var weapon: Weapon
    var defender: Faction
    var target: AttackTarget
}

struct AttackRequest: Content {
    var defender: Faction
    var kind: AttackKind
    var target: AttackTarget
    var approach: Approach?
}

/// 16.2: try to cut free (true) or hang on.
struct CutLooseRequest: Content {
    var faction: Faction
    var cut: Bool
}

/// 17.2: the squares a driver on foot runs through this end of turn.
struct FootRequest: Content {
    var faction: Faction
    var path: [SquareID]
}

struct FootOptionsResponse: Content {
    var options: [FootOption]
}

struct SwerveRequest: Content {
    var faction: Faction
    var pick: Swerve
}

struct DefendRequest: Content {
    var defence: Defence
    /// The way to evade, where the race offers both.
    var side: Track.Side?
    var horse: Int?
    var rearDamage: RearDamage?
}

actor DemoRace {
    struct Snapshot: Codable, Sendable {
        var race: Race
        var dice: SeededDice
    }

    private let id: String
    private let store: RaceStore?
    private var version = 0
    // Dice always change before or with the race, so saving on race changes captures both.
    private var race: Race { didSet { save() } }
    private var dice: SeededDice

    init(seed: UInt64, id: String = "", store: RaceStore? = nil) throws {
        self.id = id
        self.store = store
        race = Race(setup: try demoSetup(seed: seed), track: Tracks.oval)
        dice = SeededDice(seed: seed &* 31)
        store?.save(id, kind: .demo, version: version, state: Snapshot(race: race, dice: dice))
    }

    init(_ saved: Snapshot, id: String, store: RaceStore?) {
        self.id = id
        self.store = store
        race = saved.race
        dice = saved.dice
    }

    private func save() {
        version += 1
        store?.save(id, kind: .demo, version: version, state: Snapshot(race: race, dice: dice))
    }

    func reset(seed: UInt64, track: Track = Tracks.oval) throws {
        dice = SeededDice(seed: seed &* 31)
        race = Race(setup: try demoSetup(seed: seed, track: track), track: track)
    }

    var view: RaceView { RaceView(race) }

    func orders(_ speeds: [String: Int], strain: [String] = []) throws -> RaceView {
        var next = race
        for (name, speed) in speeds {
            guard let faction = Faction(rawValue: name) else { throw Abort(.badRequest, reason: "Unknown faction \(name)") }
            guard let owner = next.chariots.first(where: { $0.faction == faction })?.owner else { throw Race.Failure.notYourFaction(faction) }
            try next.submitTurnSpeed(speed, for: faction, by: owner, strain: strain.contains(name))
        }
        next.startTurnIfReady(dice: &dice)
        race = next
        return view
    }

    func begin(strain: Bool, boost: Bool = false) throws -> RaceView {
        let before = race.events.count
        try race.beginMove(strain: strain, boost: boost, dice: &dice)
        return RaceView(race, since: before)
    }

    func attack(_ request: AttackRequest) throws -> RaceView {
        let before = race.events.count
        try race.attack(request.defender, kind: request.kind, target: request.target, approach: request.approach)
        return RaceView(race, since: before)
    }

    func defend(_ request: DefendRequest) throws -> RaceView {
        let before = race.events.count
        try race.defend(request.defence, side: request.side, horse: request.horse, rearDamage: request.rearDamage, dice: &dice)
        return RaceView(race, since: before)
    }

    func swerve(_ request: SwerveRequest) throws -> RaceView {
        let before = race.events.count
        guard let owner = race.chariots.first(where: { $0.faction == request.faction })?.owner else { throw Race.Failure.notYourFaction(request.faction) }
        try race.pickSwerve(request.pick, for: request.faction, by: owner, dice: &dice)
        return RaceView(race, since: before)
    }

    /// Where the plotted path leaves the chariot, and the legal next steps from there.
    func preview(_ path: [MoveAction]) throws -> RaceView {
        try RaceView(previewing: path, in: race)
    }

    func route(from path: [MoveAction], to square: SquareID) throws -> RouteResponse {
        let trial = try race.preview(path)
        guard let extra = trial.route(to: square) else { throw Abort(.unprocessableEntity, reason: "No route there this move") }
        return RouteResponse(path: path + extra)
    }

    func reach(from path: [MoveAction]) throws -> ReachResponse {
        ReachResponse(try race.preview(path))
    }

    func commit(_ path: [MoveAction]) throws -> RaceView {
        let before = race.events.count
        let outcome = try race.commit(path, dice: &dice)
        return RaceView(race, since: before, outcome: outcome)
    }
}

extension Race.Failure: AbortError {
    public var status: HTTPResponseStatus { .unprocessableEntity }
    public var reason: String { "\(self)" }
}

/// One hot-seat race per guest, so visitors and tabs of other players never move each other's race.
actor DemoRaces {
    private var races: [PlayerID: DemoRace] = [:]
    private let store: RaceStore?

    init(store: RaceStore? = nil) {
        self.store = store
    }

    func restore() async throws -> Int {
        guard let store else { return 0 }
        for (player, data) in try await store.load(.demo) {
            let saved: DemoRace.Snapshot
            do {
                saved = try JSONDecoder().decode(DemoRace.Snapshot.self, from: data)
            } catch {
                // Each guest gets a new demo race on their next visit.
                Logger(label: "circvs.demos").warning("Demo race of \(player) dropped, its saved state no longer loads: \(error)")
                continue
            }
            races[player] = DemoRace(saved, id: player, store: store)
        }
        return races.count
    }

    func race(for player: PlayerID) throws -> DemoRace {
        if let race = races[player] { return race }
        let race = try DemoRace(seed: .random(in: 1...UInt64(UInt32.max)), id: player, store: store)
        races[player] = race
        return race
    }

    func drop(_ player: PlayerID) {
        races[player] = nil
        store?.delete(player)
    }
}

func demoRaceRoutes(_ app: Application, demos: DemoRaces) {
    let r = app.grouped("api", "demo", "race").grouped(GuestMiddleware())
    @Sendable func demo(_ req: Request) async throws -> DemoRace {
        try await demos.race(for: req.player.member.id)
    }
    r.get { req in
        // Opening a demo race saves it, so a visitor without a player has to POST for one.
        guard req.hasSavedPlayer else { throw Abort(.notFound, reason: "No demo race yet") }
        return try await demo(req).view
    }
    r.post { req -> RaceView in
        let seed = req.query[UInt64.self, at: "seed"] ?? UInt64.random(in: 1...UInt64(UInt32.max))
        let race = try await demo(req)
        let track = req.query[String.self, at: "track"].flatMap(Tracks.track(id:)) ?? Tracks.oval
        try await race.reset(seed: seed, track: track)
        return await race.view
    }
    r.post("orders") { req in
        let body = try req.content.decode(OrdersRequest.self)
        return try await demo(req).orders(body.speeds, strain: body.strain ?? [])
    }
    r.post("begin") { req in
        let body = try req.content.decode(BeginRequest.self)
        return try await demo(req).begin(strain: body.strain, boost: body.boost ?? false)
    }
    r.post("attack") { req in try await demo(req).attack(try req.content.decode(AttackRequest.self)) }
    r.post("swerve") { req in try await demo(req).swerve(try req.content.decode(SwerveRequest.self)) }
    r.post("defend") { req in try await demo(req).defend(try req.content.decode(DefendRequest.self)) }
    r.post("preview") { req in try await demo(req).preview(try req.content.decode(PathRequest.self).path) }
    r.post("route") { req in
        let body = try req.content.decode(RouteRequest.self)
        return try await demo(req).route(from: body.path, to: body.to)
    }
    r.post("reach") { req in try await demo(req).reach(from: try req.content.decode(PathRequest.self).path) }
    r.post("commit") { req in try await demo(req).commit(try req.content.decode(PathRequest.self).path) }
}

extension RaceSetup.Failure: AbortError {
    public var status: HTTPResponseStatus { .unprocessableEntity }
    public var reason: String { "\(self)" }
}
