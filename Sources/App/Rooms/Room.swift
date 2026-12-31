import RaceEngine
import Vapor

struct Member: Content, Hashable {
    var id: PlayerID
    var name: String
    /// A bot seat, or the stand-in for a player who left mid-race.
    var bot: BotKind?
    var left: Bool?
    /// Took an empty lane at the start rather than a seat.
    var filler: Bool?
    /// Rule 11 timer: who takes a timed-out decision (nil is by the book), and the run of timeouts.
    var onTimeout: BotKind?
    var timeouts: Int?
    /// Two timeouts in a row: decisions are made at once until the player is back.
    var away: Bool?
    /// Set when the player said they're away: who drives until they're back, for this race only. They're never abandoned.
    var awayPick: BotKind?
    /// Since when a timed race has been waiting on this player, or they have been away, with no action from them.
    var idle: Date?
    /// Left by the abandon timer rather than by choice.
    var abandoned: Bool?
    /// Chariots picked from their stable, in the order they race.
    var stableEntries: [UUID]?
    var theme: ThemeTag?
    /// A bot's temper within its type; nil drives as the plain preset.
    var temper: BotTemper?

    /// A bot itself, not a player with one standing in.
    var isBot: Bool { bot != nil && left != true }

    /// Bots race as their preset, so a preset's results add up across races; a season's bot, and a player
    /// a bot stands in for, race under their own ID.
    var entrant: String {
        guard let bot, UUID(uuidString: id) == nil else { return id }
        return "bot:\(bot.rawValue)"
    }

    /// A rematch copies members; a run of timeouts belongs to the race it happened in, and the stable
    /// chariot is picked again.
    var joining: Member {
        var m = self
        m.timeouts = nil
        m.away = nil
        m.awayPick = nil
        m.idle = nil
        m.abandoned = nil
        m.stableEntries = nil
        return m
    }
}

/// Issue 45: what drives the chariots of a player who leaves mid-race.
enum WalkAway: String, Content, CaseIterable {
    case bot, hold, coast, retire
    /// 11.3, 11.7: the leaver misses every countdown.
    case book

    var stand: BotKind {
        switch self {
        case .bot: .steady
        case .coast: .coasting
        case .hold, .retire: .holding
        case .book: .book
        }
    }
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
    var detailed: Bool
    var weapons: Bool
}

/// Rules the host fixes when creating the race.
struct RaceRules: Content, Equatable {
    var undo = true
    var teams: TeamShare = .byTheBook
    var ruleset: Ruleset = .standard
    var optionals: Set<OptionalRule> = []
    var walkAway: WalkAway = .bot
    /// Bots of random presets take the lanes the team share leaves empty.
    var fillLanes = false
    /// Rule 11 seconds per decision; nil is off.
    var turnTimer: Int?
    /// Strict play: the house options are fixed to the rulebook, steps are final (11.2) and there is no plotting ahead (11.4).
    var byTheBook = false
    /// Quick race: one team per player, no set field size, and bots of random presets take every other lane at the start.
    var quick = false
    /// Players may enter a chariot from their stable; one team each, so a stable chariot is one faction.
    var stableEntries = false
    /// 20.2.2: up to two chariots per player; a second takes a lane only after everyone has one.
    var chariotsEach: Int?
    /// The season this race belongs to.
    var season: UUID?
    /// Seconds playback holds at the end of each game turn; 0 is off.
    var roundPause = RaceRules.defaultRoundPause
    /// Issue 51: the guided race against bots; everything else about it is fixed.
    var firstRace = false
    /// Left out of the lobby, and joined only with the race's invite link; anyone with the race link can still watch.
    /// Fixed at creation. A private season's races are private too, but seat the season's entrants, with no invite of their own.
    var isPrivate = false

    static let firstRaceBots: [BotKind] = [.steady, .brawler, .veteran]
    static let defaultRoundPause = 10

    init(undo: Bool = true, teams: TeamShare = .byTheBook, ruleset: Ruleset = .standard, optionals: Set<OptionalRule> = [],
         walkAway: WalkAway = .bot, fillLanes: Bool = false, turnTimer: Int? = nil, byTheBook: Bool = false, quick: Bool = false,
         stableEntries: Bool = false, chariotsEach: Int? = nil, season: UUID? = nil, roundPause: Int = RaceRules.defaultRoundPause,
         isPrivate: Bool = false) {
        self.fillLanes = fillLanes
        self.roundPause = roundPause
        self.turnTimer = turnTimer
        self.undo = undo
        self.teams = teams
        self.ruleset = ruleset
        self.optionals = ruleset == .advanced ? optionals : []
        self.walkAway = walkAway
        self.byTheBook = byTheBook
        if byTheBook {
            self.undo = false
            self.teams = .byTheBook
            self.fillLanes = false
            self.walkAway = .book
            self.turnTimer = turnTimer ?? SettingKey.bookTimer.standardInt
        }
        // Quick race keeps its own team share; by the book still fixes the timing, undo and walk-away.
        self.quick = quick
        if quick {
            self.teams = .oneEach
            self.fillLanes = true
        }
        self.stableEntries = stableEntries && !byTheBook
        if self.stableEntries { self.teams = .oneEach }
        self.chariotsEach = self.stableEntries ? chariotsEach.map { min(max($0, 1), 2) } : nil
        self.season = season
        self.isPrivate = isPrivate
    }

    static var guided: RaceRules {
        var rules = RaceRules(teams: .oneEach, roundPause: 0)
        rules.firstRace = true
        return rules
    }

    /// Players needed before the host can start: with lanes filled by bots, the host alone will do.
    var fewestPlayers: Int { fillLanes && teams != .byTheBook ? 1 : 2 }

    // Saves from before the ruleset existed are Standard games.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        undo = try c.decode(Bool.self, forKey: .undo)
        teams = try c.decode(TeamShare.self, forKey: .teams)
        ruleset = try c.decodeIfPresent(Ruleset.self, forKey: .ruleset) ?? .standard
        optionals = try c.decodeIfPresent(Set<OptionalRule>.self, forKey: .optionals) ?? []
        walkAway = try c.decodeIfPresent(WalkAway.self, forKey: .walkAway) ?? .bot
        fillLanes = try c.decodeIfPresent(Bool.self, forKey: .fillLanes) ?? false
        turnTimer = try c.decodeIfPresent(Int.self, forKey: .turnTimer)
        byTheBook = try c.decodeIfPresent(Bool.self, forKey: .byTheBook) ?? false
        quick = try c.decodeIfPresent(Bool.self, forKey: .quick) ?? false
        stableEntries = try c.decodeIfPresent(Bool.self, forKey: .stableEntries) ?? false
        chariotsEach = try c.decodeIfPresent(Int.self, forKey: .chariotsEach)
        season = try c.decodeIfPresent(UUID.self, forKey: .season)
        roundPause = try c.decodeIfPresent(Int.self, forKey: .roundPause) ?? Self.defaultRoundPause
        firstRace = try c.decodeIfPresent(Bool.self, forKey: .firstRace) ?? false
        isPrivate = try c.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
    }
}

/// Issue 105: a pause freezes the turn timer, auto-play, bots and the abandon clock.
struct Pause: Content, Equatable {
    var id = UUID()
    /// nil: the admin page.
    var by: PlayerID?
    var name: String
    var at: Date
    /// Auto-resume; nil for the admin.
    var until: Date?
    var turn: Int
    var timerKey: String?
    var timerLeft: Double?
    var resumed: Date?
    var resumedBy: String?
}

/// A decision of a player's own.
enum Decision: String, Codable, Sendable {
    case speed, start, move, attack, weapon, defence, swerve, cutLoose, foot
}

struct MulliganOffer: Content, Equatable {
    /// To send back with the request.
    var step: Int
    var decision: Decision
}

struct RoomView: Content {
    enum Phase: String, Content {
        case lobby, setup, racing
    }

    var code: String
    var trackID: String
    var phase: Phase
    var seats: Int
    var rules: RaceRules
    var host: PlayerID
    var you: PlayerID
    var members: [Member]
    var version: Int
    /// Seconds left on the rule 11 timer for whoever the race waits on.
    var timerLeft: Double?
    /// The decision the timer belongs to, running or held.
    var timerKey: String?
    /// Players whose browsers are still replaying the moves before the decision (or the end-of-turn pause):
    /// its timer starts once they all say they're ready.
    var timerHeld: Set<PlayerID>?
    var setup: SetupView?
    var race: RaceView?
    var rematch: String?
    var book: BookView?
    var carryOver: [CarryOver]?
    /// Lobby of a season race: seconds until any racer in it may start it, 0 once they may.
    var othersStartIn: Double?
    var pause: Pause?
    var pauses: [Pause]?
    /// Pauses the viewer may still call; nil when they can't pause this race. At least 1 in a solo race, which has no limit.
    var pausesLeft: Int?
    /// One player against bots, not by the book: no timers, pauses without limit, and each turn waits for them.
    var solo: Bool?
    /// Solo: the player asked for the rest of the race to play out.
    var playOut: Bool?
    /// Solo: what the next undo takes back when that needs a mulligan; nil when it doesn't, or the viewer can't take one.
    var mulligan: MulliganOffer?
    /// Mulligans taken; with any, the race doesn't count.
    var mulligans: Int?
    /// The steps of a move a mulligan just took back, to plot again.
    var undone: [MoveAction]?
    /// A private race's invite token, for its players only: the link to share is /r/<code>?invite=<token>.
    var invite: String?
}

/// One online race from lobby to finish. All rules decisions stay in the engine; the room
/// only checks that the caller owns the faction the action is for.
actor Room {
    enum Status: String, Codable {
        case open, setup, racing, finished, cancelled, stopped

        var started: Bool { self != .open && self != .cancelled }
        var ended: Bool { self == .finished || self == .cancelled || self == .stopped }
    }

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
        var created: Date
        var rules: RaceRules?
        var rematch: String?
        var updated: Date?
        var schema = SnapshotFormat.current
        var stablePicks: [PlayerID: [StablePick]]?
        var stableFactions: [Faction: UUID]?
        var book: Book?
        var pause: Pause?
        var pauses: [Pause]?
        var builds: [Faction: Preparation]?
        var invite: String?
        var playOut: Bool?
        var undoable: [UndoStep]?
        var turnStart: RaceCheckpoint?
        var mulligans: Int?
    }

    /// One decision to take back, with everything it led to.
    struct UndoStep: Codable, Sendable {
        /// The race before it.
        var point: RaceCheckpoint
        var decision: Decision
        /// The steps of a move, to plot again.
        var path: [MoveAction]?
        /// Only a mulligan takes it back.
        var final = false
    }

    struct StablePick: Codable, Sendable, Hashable {
        var id: UUID
        /// As it left its last race.
        var chariot: Chariot
        var driverExperience: Int? = nil
        var teamExperience: Int? = nil
        var preparation: Preparation? = nil
    }

    let code: String
    let track: Track
    let host: PlayerID
    let seats: Int
    let rules: RaceRules
    private(set) var members: [Member] = []
    private var phase = Phase.lobby
    private var dice: SeededDice
    /// What can be taken back, oldest first: commits of the current move that only moved the chariot. Anything else clears it,
    /// except in a race that allows mulligans, where it holds every decision of the player.
    private var undoable: [UndoStep] = []
    private(set) var version = 0
    private(set) var updated: Date
    private(set) var rematch: String?
    private var stablePicks: [PlayerID: [StablePick]] = [:]
    /// Set at the start: the stable chariot each faction races.
    private(set) var stableFactions: [Faction: UUID] = [:]
    /// Set at the reveal: each faction's preparation, for its result.
    private var builds: [Faction: Preparation] = [:]
    /// Season races only (26).
    private var book: Book?
    let created: Date
    private var listeners: [UUID: @Sendable (Int) -> Void] = [:]
    private let store: RaceStore?
    private var lastSummary: RaceSummary?
    private var onSummary: (@Sendable (RaceSummary, Int) -> Void)?
    /// The running timer. Each start gets its own id, so a sleep left over from an earlier start of the same
    /// decision (after an undo or "I'm back") can't cut the new one short.
    private var timer: (key: String, id: UUID, deadline: Date)?
    /// A system lockout before a timed decision: connected players watching replays or the end-of-turn pause.
    /// No timer runs until they report ready, or the hold runs out.
    private var held: (key: String, players: Set<PlayerID>, id: UUID)?
    /// The last decision whose hold ended: plotting or "I'm back" restarts its timer without a new hold.
    private var released: String?
    /// Live sockets and whose they are.
    private var watchers: [UUID: PlayerID] = [:]
    /// Event ranges the server decided (timeouts, away players, bots, runaway teams): playback shows them even on the owner's screen.
    private var autoPlayed: [[Int]] = []
    private let clock: any TurnClock
    private(set) var pause: Pause?
    /// Ended pauses, oldest first.
    private var pauses: [Pause] = []
    private var abandonCheck: UUID?
    /// The turn everyone away is waiting to see start.
    private var rest: (turn: Int, id: UUID)?
    /// The last turn let past `resting` or `waitsForNext`.
    private var openTurn: Int?
    /// Solo: with their own chariot out, the player asked for the rest of the race to play out.
    private var playOut: Bool?
    /// Solo: this turn before anyone wrote a Turn Speed.
    private var turnStart: RaceCheckpoint?
    private var mulligans = 0
    private let settings: SiteSettings
    /// A private race's invite token; the host may replace it before the start.
    private(set) var invite: String?

    private static let inviteAlphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
    /// 22 characters from the system's secure generator: about 128 bits.
    static func newInvite() -> String {
        var rng = SystemRandomNumberGenerator()
        return String((0..<22).map { _ in inviteAlphabet.randomElement(using: &rng)! })
    }

    init(code: String, track: Track, host: Member, seats: Int, rules: RaceRules = RaceRules(), seed: UInt64, store: RaceStore?,
         clock: any TurnClock = LiveClock(), settings: SiteSettings = SiteSettings()) {
        self.clock = clock
        self.settings = settings
        self.code = code
        self.track = track
        self.host = host.id
        self.seats = seats
        self.rules = rules
        members = [host.joining]
        dice = SeededDice(seed: seed)
        created = Date()
        updated = created
        self.store = store
        invite = rules.isPrivate && rules.season == nil ? Self.newInvite() : nil
        store?.save(code, kind: .room, version: 0, state: Snapshot(
            code: code, trackID: track.id, host: host.id, seats: seats, members: [host], phase: .lobby,
            dice: SeededDice(seed: seed), version: 0, created: created, rules: rules, invite: invite))
    }

    init(_ saved: Snapshot, store: RaceStore?, clock: any TurnClock = LiveClock(), settings: SiteSettings = SiteSettings()) throws {
        self.clock = clock
        self.settings = settings
        guard let track = Tracks.track(id: saved.trackID) else { throw Abort(.internalServerError, reason: "Unknown track") }
        code = saved.code
        self.track = track
        host = saved.host
        seats = saved.seats
        let rules = saved.rules ?? RaceRules()
        self.rules = rules
        members = saved.members
        phase = saved.phase
        dice = saved.dice
        version = saved.version
        created = saved.created
        updated = saved.updated ?? saved.created
        rematch = saved.rematch
        stablePicks = saved.stablePicks ?? [:]
        stableFactions = saved.stableFactions ?? [:]
        book = saved.book
        pause = saved.pause
        pauses = saved.pauses ?? []
        builds = saved.builds ?? [:]
        playOut = saved.playOut
        undoable = saved.undoable ?? []
        turnStart = saved.turnStart
        mulligans = saved.mulligans ?? 0
        // A private race saved without its token gets a new one, so it never opens to everyone.
        invite = rules.isPrivate && rules.season == nil ? saved.invite ?? Self.newInvite() : nil
        self.store = store
    }

    var snapshot: Snapshot {
        Snapshot(code: code, trackID: track.id, host: host, seats: seats, members: members, phase: phase, dice: dice,
                 version: version, created: created, rules: rules, rematch: rematch, updated: updated,
                 stablePicks: stablePicks.isEmpty ? nil : stablePicks, stableFactions: stableFactions.isEmpty ? nil : stableFactions,
                 book: book, pause: pause, pauses: pauses.isEmpty ? nil : pauses, builds: builds.isEmpty ? nil : builds,
                 invite: invite, playOut: playOut, undoable: undoable.isEmpty ? nil : undoable, turnStart: turnStart,
                 mulligans: mulligans == 0 ? nil : mulligans)
    }

    var status: Status {
        switch phase {
        case .lobby: .open
        case .setup: .setup
        case .racing(let race): race.stage == .over ? .finished : .racing
        }
    }

    var summary: RaceSummary {
        var turn: Int?, winner: String?, winnerEntrant: String?, results: [Placing]?
        if case .racing(let race) = phase {
            turn = race.turn
            if case .over = race.stage {
                let byID = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                results = race.outcomes.map { o in
                    let m = byID[o.owner]
                    return Placing(entrant: stableFactions[o.faction].map { "stable:\($0.uuidString)" } ?? m?.entrant ?? o.owner, player: UUID(uuidString: o.owner) == nil ? nil : o.owner,
                                   name: m?.name ?? o.owner, faction: o.faction, place: o.place, fate: o.fate,
                                   halfLaps: o.halfLaps, state: o.state, margin: o.margin, preparation: builds[o.faction],
                                   bot: m?.isBot == true ? m?.bot : nil, theme: m?.theme?.id,
                                   mfToFinish: o.mfToFinish, finalOrder: o.finalOrder)
                }
                if let first = race.outcomes.first(where: { $0.place == 1 }) {
                    winner = "\(byID[first.owner]?.name ?? first.owner) (\(first.faction.rawValue))"
                    winnerEntrant = byID[first.owner]?.entrant ?? first.owner
                }
            }
        }
        return RaceSummary(code: code, host: members.first { $0.id == host }?.name ?? "", track: track.name, trackID: track.id, seats: seats,
                           players: members.map(\.name), entrants: members.map(\.entrant), status: status, turn: turn,
                           created: created, winner: winner, winnerEntrant: winnerEntrant, rules: rules, results: results,
                           bets: results == nil ? nil : book?.bets, sideBets: results == nil ? nil : book?.acceptedSideBets,
                           plots: results == nil ? nil : book?.plots, paused: pause == nil ? nil : true,
                           mulligans: mulligans == 0 ? nil : mulligans)
    }

    func isMember(_ player: PlayerID) -> Bool {
        members.contains { $0.id == player }
    }

    /// A season race seats its own entrants; those sitting it out only bet.
    func welcomes(_ player: PlayerID) -> Bool {
        rules.season == nil || isMember(player) || book?.bettor(player)?.bettorOnly == false
    }

    /// A private race takes new players only with its invite token.
    func admits(_ player: PlayerID, invite token: String?) -> Bool {
        // A season race seats the season's own entrants (`welcomes`).
        guard rules.isPrivate, rules.season == nil, !isMember(player) else { return true }
        guard let invite, let token else { return false }
        // Same length always; compared without stopping at the first difference.
        let a = Array(invite.utf8), b = Array(token.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    func stableEntries(of player: PlayerID) -> Set<UUID> {
        Set(members.first { $0.id == player }?.stableEntries ?? [])
    }

    /// A member who hasn't left: their race list shows this race.
    func isRacing(_ player: PlayerID) -> Bool {
        members.contains { $0.id == player && $0.left != true }
    }

    func entry(for player: PlayerID) -> YourRace {
        let s = summary, away = members.contains { $0.id == player && $0.away == true }
        return YourRace(code: code, track: track.name, hosting: player == host, status: s.status, turn: s.turn, need: away ? nil : need(of: player), paused: s.paused,
                        season: rules.season == nil ? nil : true, rules: rules)
    }

    /// What the race waits on from `player` right now.
    private func need(of player: PlayerID) -> YourRace.Need? {
        switch phase {
        case .lobby: return nil
        case .setup(let setup):
            return setup.entrants.contains { $0.owner == player && setup.waitingFor.contains($0.faction) } ? .build : nil
        case .racing(let race):
            if book?.window == .pre, book?.waitingFor(racers: racers(race)).contains(player) == true { return .bets }
            if waitsForNext(race), soloPlayer?.id == player { return .next }
            guard let (faction, decision) = race.nextDecision else { return nil }
            if case .footMove = decision {
                return race.awaitingFootMoves.contains { race.chariot($0).owner == player } ? .move : nil
            }
            if case .swerve = decision {
                return race.showdownAwaiting.contains { race.chariot($0).owner == player } ? .move : nil
            }
            if case .orders = decision {
                return race.chariots.contains { $0.owner == player && race.awaitingOrders.contains($0.faction) } ? .orders : nil
            }
            return race.chariot(faction).owner == player ? .move : nil
        }
    }

    func observe(_ body: @escaping @Sendable (RaceSummary, Int) -> Void) {
        onSummary = body
        lastSummary = summary
    }

    func forget(_ player: PlayerID) {
        var saved = snapshot
        saved.forget(player)
        members = saved.members
        book = saved.book
        pauses = saved.pauses ?? []
        version += 1
        store?.save(code, kind: .room, version: version, state: snapshot)
        // Not a change to record: that would write the race's results again.
        lastSummary = summary
        for send in listeners.values { send(version) }
    }

    // MARK: Live updates

    func listen(_ id: UUID, player: PlayerID? = nil, _ send: @escaping @Sendable (Int) -> Void) {
        listeners[id] = send
        if let player { watchers[id] = player }
        send(version)
    }

    func stopListening(_ id: UUID) {
        listeners[id] = nil
        // A closed browser replays nothing: don't hold the timer for it.
        if let player = watchers.removeValue(forKey: id), !watchers.values.contains(player),
           held?.players.contains(player) == true {
            held?.players.remove(player)
            changed()
        }
    }

    var watched: Bool { !listeners.isEmpty }

    private func changed() {
        if case .racing(let race) = phase {
            book?.follow(race)
            if race.stage == .over {
                undoable = []
                turnStart = nil
            }
        }
        scheduleTimer()
        scheduleRest()
        trackIdle()
        version += 1
        updated = Date()
        store?.save(code, kind: .room, version: version, state: snapshot)
        for send in listeners.values { send(version) }
        let now = summary
        if now != lastSummary {
            lastSummary = now
            onSummary?(now, version)
        }
    }

    // MARK: Lobby

    func join(_ member: Member) throws {
        if let i = members.firstIndex(where: { $0.id == member.id }) {
            members[i].name = member.name
            // A player who walked away takes their chariots back.
            if members[i].left == true {
                members[i].left = nil
                members[i].bot = nil
                members[i].abandoned = nil
                members[i].idle = nil
                playOn()
                changed()
            }
            return
        }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard members.count < seats else { throw Abort(.conflict, reason: "This race is full") }
        members.append(member.joining)
        changed()
    }

    /// A private race's host replaces its invite link; the old one stops working. Players already in stay.
    func resetInvite(by player: PlayerID) throws {
        guard rules.isPrivate, rules.season == nil else { throw Abort(.conflict, reason: "Only a private race has an invite link") }
        guard player == host else { throw Abort(.forbidden, reason: "Only the host can make a new invite link") }
        guard !status.ended else { throw Abort(.conflict, reason: "This race is over") }
        invite = Self.newInvite()
        changed()
    }

    /// The host takes a player out before the start. With the invite link unchanged, they could join again.
    func remove(_ player: PlayerID, by caller: PlayerID) throws {
        guard caller == host else { throw Abort(.forbidden, reason: "Only the host can remove a player") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard player != host else { throw Abort(.badRequest, reason: "The host cancels the race instead") }
        guard members.contains(where: { $0.id == player && $0.bot == nil }) else { throw Abort(.notFound, reason: "Not a player in this race") }
        members.removeAll { $0.id == player }
        stablePicks[player] = nil
        changed()
    }

    func setTheme(_ theme: Theme?, by player: PlayerID) throws {
        guard rules.season == nil else { throw Abort(.conflict, reason: "In a season, your stable sets the theme") }
        if case .racing = phase { throw Abort(.conflict, reason: "Pick a theme before the race starts") }
        guard let i = members.firstIndex(where: { $0.id == player && $0.left != true }) else { throw Abort(.notFound, reason: "Not a player in this race") }
        members[i].theme = theme?.tag
        changed()
    }

    func leave(_ player: PlayerID) throws {
        guard player != host else { throw Abort(.forbidden, reason: "The host cancels the race instead of leaving") }
        guard case .lobby = phase else { return try walkAway(player) }
        members.removeAll { $0.id == player }
        stablePicks[player] = nil
        changed()
    }

    func addBot(_ kind: BotKind, by player: PlayerID) throws {
        guard player == host else { throw Abort(.forbidden, reason: "Only the host can add bots") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard BotKind.presets.contains(kind) else { throw Abort(.badRequest, reason: "Unknown bot") }
        guard members.count < seats else { throw Abort(.conflict, reason: "This race is full") }
        // Not the race's own dice: what they roll shouldn't depend on bots added and removed.
        var draw = SeededDice(seed: .random(in: 1 ... .max))
        members.append(try botMember(kind, dice: &draw))
        changed()
    }

    /// ttt (2026-12-20): bots are dealt so every type races before any races twice, and every temper of a type before any repeats.
    private func botMember(_ wanted: BotKind?, dice: inout SeededDice) throws -> Member {
        let bots = members.filter(\.isBot).compactMap { m in m.bot.map { ($0, m.temper) } }
        let wanted = wanted ?? BotKind.deal(after: bots.map(\.0), dice: &dice)
        let id = "bot-" + UUID().uuidString.prefix(8).lowercased()
        guard let pick = Themes.pick(wanted, taken: Set(members.compactMap(\.theme?.id)), dice: &dice) else {
            throw Abort(.internalServerError, reason: "No theme left for a bot")
        }
        // The guided first race keeps its bots plain, as its walkthrough describes them.
        let temper = rules.firstRace ? nil : pick.kind.temper(after: bots, dice: &dice)
        return Member(id: id, name: pick.name, bot: pick.kind, theme: pick.theme.tag, temper: temper)
    }

    func removeBot(_ id: PlayerID, by player: PlayerID) throws {
        guard player == host else { throw Abort(.forbidden, reason: "Only the host can remove bots") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard members.contains(where: { $0.id == id && $0.bot != nil }) else { throw Abort(.notFound, reason: "No such bot") }
        guard stablePicks[id] == nil else { throw Abort(.conflict, reason: "That bot is one of the season's rivals") }
        members.removeAll { $0.id == id }
        changed()
    }

    /// An absent player's chariots go to the race's walk-away choice, an active player's to a bot, never out of the race.
    /// Either takes them back by joining again.
    func handOver(_ player: PlayerID, by caller: PlayerID, admin: Bool = false) throws {
        guard caller == host || admin else { throw Abort(.forbidden, reason: "Only the host or an admin can hand over a chariot") }
        guard player != caller else { throw Abort(.badRequest, reason: "You can't hand over your own chariots") }
        if case .lobby = phase { throw Abort(.conflict, reason: "This race hasn't started") }
        // ttt: by the book, only for someone who has stopped answering.
        let member = members.first { $0.id == player }
        guard member?.awayPick == nil else { throw Abort(.conflict, reason: "They chose who drives while they're away") }
        let absent = member?.away == true
        if rules.byTheBook, !absent { throw Abort(.conflict, reason: "By the book, only an absent player's chariots can be handed over") }
        // Season races are played for money: a racer's chariots go to a bot only once they stop answering.
        if rules.season != nil, !absent, !admin {
            throw Abort(.conflict, reason: "In a season race, only an absent player's chariots can be handed over")
        }
        try walkAway(player, to: absent ? rules.walkAway.stand : .steady)
    }

    private func walkAway(_ player: PlayerID, to stand: BotKind? = nil) throws {
        guard let i = members.firstIndex(where: { $0.id == player && $0.bot == nil }) else {
            throw Abort(.notFound, reason: "Not a player in this race")
        }
        members[i].left = true
        members[i].bot = stand ?? rules.walkAway.stand
        present(player)
        handOverChariots()
        changed()
    }

    private func handOverChariots() {
        switch phase {
        case .lobby: break
        case .setup(var setup): advance(&setup)
        case .racing(var race):
            playBots(&race)
            phase = .racing(race)
        }
    }

    // MARK: Turn timer (rule 11)

    func setOnTimeout(_ kind: BotKind?, by player: PlayerID) throws {
        guard kind == nil || kind == .book || BotKind.presets.contains(kind!) else { throw Abort(.badRequest, reason: "Unknown behaviour") }
        guard let i = members.firstIndex(where: { $0.id == player && $0.bot == nil }) else { throw Abort(.notFound, reason: "Not a player in this race") }
        members[i].onTimeout = kind == .book ? nil : kind
        changed()
    }

    /// "Step away" (ttt, 2026-12-22): their pick drives at once, until they're back or the race ends.
    func stepAway(_ kind: BotKind?, by player: PlayerID) throws {
        let pick = kind ?? .book
        guard pick == .book || BotKind.presets.contains(pick) else { throw Abort(.badRequest, reason: "Unknown behaviour") }
        guard !rules.byTheBook || pick == .book else { throw Abort(.badRequest, reason: "By the book, no bot can stand in") }
        guard case .racing(var race) = phase, race.stage != .over else { throw Abort(.conflict, reason: "Only a race under way can be left to a stand-in") }
        guard let i = members.firstIndex(where: { $0.id == player && $0.bot == nil }) else { throw Abort(.notFound, reason: "Not a player in this race") }
        // The turn they were playing goes on at once; only later ones wait.
        if members[i].away != true { openTurn = race.turn }
        members[i].away = true
        members[i].awayPick = pick
        members[i].timeouts = nil
        members[i].idle = nil
        betForAway(&race)
        playBots(&race)
        phase = .racing(race)
        changed()
    }

    /// "I'm back": the player decides again, with a fresh timer.
    func back(_ player: PlayerID) throws {
        guard members.contains(where: { $0.id == player && $0.bot == nil }) else { throw Abort(.notFound, reason: "Not a player in this race") }
        present(player)
        playOn()
        timer = nil
        changed()
    }

    private func present(_ player: PlayerID) {
        guard let i = members.firstIndex(where: { $0.id == player }) else { return }
        members[i].timeouts = nil
        members[i].away = nil
        members[i].awayPick = nil
        members[i].idle = nil
    }

    /// Plotting a move is activity too: the player gets a fresh timer for the decision they are working on.
    private func plotting(_ player: PlayerID) {
        present(player)
        timer = nil
        changed()
    }

    /// The decision the timer runs on, and the people it waits for. A new step in a move restarts it (11.6).
    private func timedDecision() -> (key: String, players: Set<PlayerID>)? {
        guard case .racing(let race) = phase else { return nil }
        if book?.window == .pre, let waiting = book?.waitingFor(racers: racers(race)), !waiting.isEmpty { return ("bets", waiting) }
        guard let (faction, decision) = race.nextDecision else { return nil }
        let people = Set(members.filter { $0.bot == nil && $0.away != true }.map(\.id))
        switch decision {
        case .defend where rules.byTheBook, .swerve where rules.byTheBook:
            // 11.5: no time limit on attacks and chart checks.
            return nil
        case .orders:
            let waiting = Set(race.chariots.filter { race.awaitingOrders.contains($0.faction) }.map(\.owner)).intersection(people)
            return waiting.isEmpty ? nil : ("orders-\(race.turn)", waiting)
        case .swerve:
            // Both drivers pick at once, on one clock.
            let waiting = Set(race.showdownAwaiting.map { race.chariot($0).owner }).intersection(people)
            return waiting.isEmpty ? nil : ("showdown-\(race.turn)-\(race.events.count)", waiting)
        case .footMove:
            // 17.6: every driver on foot is sent at once, on one clock.
            let waiting = Set(race.awaitingFootMoves.map { race.chariot($0).owner }).intersection(people)
            return waiting.isEmpty ? nil : ("foot-\(race.turn)", waiting)
        default:
            let owner = race.chariot(faction).owner
            guard people.contains(owner) else { return nil }
            return ("\(decision)-\(race.turn)-\(faction.rawValue)-\(race.events.count)", [owner])
        }
    }

    private func scheduleTimer() {
        let turn = turnTimer
        guard turn > 0, pause == nil, let (key, players) = timedDecision() else {
            timer = nil
            held = nil
            return
        }
        if timer?.key == key { return }
        // ttt: no player's timer runs during a system lockout (replays of other moves, the end-of-turn pause).
        if released != key {
            if held?.key != key { hold(key, players) }
            if held?.players.isEmpty == false { timer = nil; return }
            held = nil
            released = key
        }
        // Ruling: betting gets longer than one decision.
        let seconds = key == "bets" ? max(Double(turn) * settings.number(.betTimerTurns), settings.seconds(.betTimerMin)) : Double(turn)
        startTimer(key, seconds: seconds)
    }

    /// Tests only: changes the running race in place, as if it had played out that way.
    func rigRace(_ body: @Sendable (inout Race) -> Void) {
        guard case .racing(var race) = phase else { return }
        body(&race)
        playBots(&race)
        phase = .racing(race)
        timer = nil
        changed()
    }

    /// Holds the decision's timer for the players whose browsers are open, until each reports its replay done.
    private func hold(_ key: String, _ players: Set<PlayerID>) {
        let id = UUID()
        held = (key, players.intersection(watchers.values), id)
        guard held?.players.isEmpty == false else { return }
        // So a stalled browser can't stop the race.
        let limit = settings.seconds(.holdLimit) + (key.hasPrefix("orders-") ? Double(rules.roundPause) : 0)
        clock.schedule(at: clock.now.addingTimeInterval(limit)) { [weak self] in await self?.holdRanOut(id) }
    }

    private func holdRanOut(_ id: UUID) {
        guard held?.id == id, held?.players.isEmpty == false else { return }
        held?.players = []
        changed()
    }

    /// A player's browser has finished replaying and shows the decision: their part of the hold ends.
    func ready(_ player: PlayerID, key: String) {
        guard held?.key == key, held?.players.contains(player) == true else { return }
        held?.players.remove(player)
        changed()
    }

    private func startTimer(_ key: String, seconds: Double) {
        let id = UUID(), deadline = clock.now.addingTimeInterval(seconds)
        timer = (key, id, deadline)
        clock.schedule(at: deadline) { [weak self] in await self?.expire(id) }
    }

    /// Restarts the timer after a server restart.
    func resumeTimer() {
        timer = nil
        if let pause { schedulePauseEnd(pause) }
        // A race saved before runaways ran by themselves may be waiting on one.
        if case .racing(var race) = phase, case .awaitingStart(let f) = race.stage, race.chariot(f).status == .runaway {
            playBots(&race)
            phase = .racing(race)
            changed()
            return
        }
        scheduleTimer()
        scheduleRest()
        trackIdle()
    }

    // MARK: Solo races

    /// ttt (2026-12-24): one player against bots holds nobody up, so unless they race by the book nothing hurries them.
    /// Fixed once the race starts, as nobody can join after that. A player who left may still come back, so they count,
    /// and so do a season's other players, who bet on the race.
    private var soloPlayer: Member? {
        if rules.byTheBook { return nil }
        if case .lobby = phase { return nil }
        let people = members.filter { !$0.isBot }
        guard people.count == 1, let me = people.first else { return nil }
        return book?.bettors.contains { $0.bot != true && $0.id != me.id } == true ? nil : me
    }

    /// Seconds per decision as played: a solo race has no timer, whatever the host's option says.
    private var turnTimer: Int { soloPlayer == nil ? rules.turnTimer ?? 0 : 0 }

    private func outOfRace(_ player: PlayerID, _ race: Race) -> Bool {
        !race.chariots.contains { $0.owner == player && $0.status == .racing }
    }

    /// Solo, with the player's own chariot out: each new turn waits for them, so the race never runs to the end unasked.
    private func waitsForNext(_ race: Race) -> Bool {
        guard playOut != true, openTurn != race.turn, race.stage == .orders, race.pendingWreckRam == nil, !race.awaitingDriverChoice,
              let me = soloPlayer, me.left != true, me.away != true else { return false }
        return outOfRace(me.id, race)
    }

    /// `turn` is the one the player saw waiting, so a double click plays one turn, not two.
    func nextTurn(_ turn: Int, finish: Bool, by player: PlayerID) throws {
        try requireRunning()
        guard case .racing(let race) = phase, race.turn == turn, soloPlayer?.id == player, waitsForNext(race) else {
            throw Abort(.conflict, reason: "The race isn't waiting for you to go on")
        }
        if finish { playOut = true }
        openTurn = turn
        playOn()
        changed()
    }

    // MARK: Undo and mulligans

    /// ttt (2026-12-24): racing alone, a player may take back even what is final, one event at a time, but the race then
    /// doesn't count. It goes with undo, so never by the book; and never in a season or with stable chariots, which carry over.
    private var mulliganer: Member? {
        guard rules.undo, rules.season == nil, !rules.stableEntries else { return nil }
        return soloPlayer
    }

    /// Before the bots write their Turn Speeds, so taking back a Turn Speed has them choose again.
    private func markTurnStart(_ race: Race) {
        guard mulliganer != nil, race.atTurnStart, turnStart?.turn != race.turn else { return }
        turnStart = race.checkpoint
    }

    /// Something the last step can't be taken back from without a mulligan has happened.
    private func seal() {
        if mulliganer == nil { undoable = [] } else if let i = undoable.indices.last { undoable[i].final = true }
    }

    /// Nobody rolled, no one else acted and nothing but the chariot moved, so taking it back changes nothing for anyone.
    private func isPlain(_ after: Race, since before: Race, rolled: SeededDice) -> Bool {
        guard rules.undo, dice.state == rolled.state, case .moving(let p) = after.stage else { return false }
        switch before.stage {
        case .moving(let q): guard q.faction == p.faction else { return false }
        // Alone, starting a move that rolled nothing is no more final than a step.
        case .awaitingStart(let f): guard f == p.faction, mulliganer != nil else { return false }
        default: return false
        }
        return p.pendingAttack == nil && after.events[before.events.count...].allSatisfy { if case .moved = $0 { true } else { false } }
    }

    /// Whether undo can take back what was last sent, and which lines of the move's MF list it can't reach.
    private func showUndo(in view: inout RaceView) {
        let open = undoable.reversed().prefix { !$0.final }
        view.canUndo = !open.isEmpty
        view.finalSpends = open.last.map { step in
            // Alone, undo may reach back to before the move started.
            guard case .moving(let phase) = step.point.stage else { return 0 }
            return phase.ledger?.count ?? 0
        }
    }

    private func mulliganOffer(_ race: Race) -> MulliganOffer? {
        guard let me = mulliganer, me.away != true, me.left != true, race.stage != .over, let last = undoable.last, last.final else { return nil }
        return MulliganOffer(step: undoable.count, decision: last.decision)
    }

    /// `step` is the one the player was offered, so a double click takes back one, not two. Returns the steps of a move taken back.
    @discardableResult
    func mulligan(_ step: Int, by player: PlayerID) throws -> [MoveAction]? {
        try requireRunning()
        guard mulliganer?.id == player else {
            throw Abort(.forbidden, reason: "Mulligans are only for a player alone against bots, in a casual race with undo on")
        }
        guard case .racing(let now) = phase, mulliganOffer(now)?.step == step, let last = undoable.popLast() else {
            throw Abort(.conflict, reason: "There's no such mulligan to take")
        }
        var race = now.restored(to: last.point)
        // The old dice would roll the same again, and the player has seen them.
        dice = SeededDice(seed: .random(in: 1 ... .max))
        mulligans += 1
        playOut = nil
        openTurn = nil
        turnStart = nil
        let end = race.events.count
        autoPlayed = autoPlayed.compactMap { $0[0] < end ? [$0[0], min($0[1], end)] : nil }
        playBots(&race)
        phase = .racing(race)
        changed()
        return last.path
    }

    // MARK: Pace with everyone away

    /// ttt (2026-12-22): with everyone away, each turn waits until the last could be watched, so "I'm back" still finds a race.
    private func resting(_ race: Race) -> Bool {
        guard openTurn != race.turn, book?.window != .pre, let (_, decision) = race.nextDecision, decision == .orders else { return false }
        let waiting = Set(race.awaitingOrders.map { race.chariot($0).owner })
        // A solo player who stepped away still finds the race on its way, even with their chariot out.
        if let me = soloPlayer, me.away == true, playOut != true, outOfRace(me.id, race) { return true }
        let people = members.filter { $0.bot == nil && waiting.contains($0.id) }
        return !people.isEmpty && people.allSatisfy { $0.away == true }
    }

    private func scheduleRest() {
        guard pause == nil, case .racing(let race) = phase, resting(race) else { rest = nil; return }
        if rest?.turn == race.turn { return }
        let id = UUID()
        rest = (race.turn, id)
        clock.schedule(at: clock.now.addingTimeInterval(watchTime(race))) { [weak self] in await self?.restOver(id) }
    }

    /// The interlude a head-on showdown plays in the browser (showdown.js).
    static let showdownSeconds = 10.0

    /// Roughly how long the last turn's replay runs at the site's default pace. No end-of-turn pause: players away skip it.
    private func watchTime(_ race: Race) -> TimeInterval {
        var moves = 0.0, attacks = 0.0, showdowns = 0.0
        scan: for event in race.events.reversed() {
            switch event {
            case .turnStarted: break scan
            case .phaseEnded: moves += 1
            case .attacked: attacks += 1
            case .showdown: showdowns += 1
            default: break
            }
        }
        let replay = moves * (settings.seconds(.moveDelay) + settings.seconds(.rollExtra)) + attacks * settings.seconds(.attackHold) + showdowns * Self.showdownSeconds
        return max(min(replay, settings.seconds(.holdLimit)), 1)
    }

    private func restOver(_ id: UUID) {
        guard rest?.id == id, case .racing(let race) = phase else { return }
        rest = nil
        openTurn = race.turn
        playOn()
        changed()
    }

    /// Someone coming back during the wait frees the drivers of those still away.
    private func playOn() {
        guard case .racing(var race) = phase else { return }
        playBots(&race)
        phase = .racing(race)
    }

    /// By the book, a player's own timeout choice gives way to the 11.3 and 11.7 penalties.
    private func timeoutDriver(_ m: Member) -> any BotDriver {
        // Away for good, perhaps: like a leaver's, the book stand-in never parks at 0.
        if let pick = m.awayPick { return rules.byTheBook ? pick.driver : BotKind.onTimeout(pick, byTheBook: false) }
        return BotKind.onTimeout(m.onTimeout, byTheBook: rules.byTheBook)
    }

    private func expire(_ id: UUID) {
        guard timer?.id == id, case .racing(var race) = phase, let (key, players) = timedDecision() else { return }
        timer = nil
        if key == "bets" {
            defaultBets(players, race)
            closeSealedBets(&race)
            phase = .racing(race)
            changed()
            return
        }
        let late = members.filter { players.contains($0.id) }
        for m in late {
            let i = members.firstIndex(of: m)!
            members[i].timeouts = (m.timeouts ?? 0) + 1
            if members[i].timeouts! >= 2 { members[i].away = true }
        }
        let drivers = Dictionary(uniqueKeysWithValues: late.map { ($0.id, timeoutDriver($0)) })
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.compactMap { c in drivers[c.owner].map { (c.faction, $0) } })
        let start = race.events.count
        do {
            // 11.3: a missed start or move forfeits the whole movement phase; orders and defences are one decision.
            if let (_, decision) = race.nextDecision, decision == .footMove {
                // 17.6: one clock for every driver on foot, so each late owner's go at once.
                let late = Set(bots.keys)
                while race.awaitingFootMoves.contains(where: late.contains) { try race.play(bots: bots, dice: &dice, limit: 1) }
            } else if race.showdown != nil {
                let late = Set(bots.keys)
                while race.showdownAwaiting.contains(where: late.contains) { try race.play(bots: bots, dice: &dice, limit: 1) }
            } else if let (f, decision) = race.nextDecision, decision == .start || decision == .move {
                let turn = race.turn
                while let (g, d) = race.nextDecision, g == f, d == .start || d == .move, race.turn == turn {
                    try race.play(bots: bots, dice: &dice, limit: 1)
                }
            } else {
                try race.play(bots: bots, dice: &dice, limit: 1)
            }
        } catch {
            Logger(label: "circvs.timer").error("Room \(code): \(error)")
        }
        race.landFallingWrecks(dice: &dice)
        markAuto(from: start, race)
        seal()
        playBots(&race)
        phase = .racing(race)
        changed()
    }

    // MARK: Pause (issue 105)

    private func requireRunning() throws {
        if pause != nil { throw Abort(.conflict, reason: "The race is paused") }
    }

    private var pausable: Bool {
        switch phase {
        case .lobby: false
        case .setup: true
        case .racing(let race): race.stage != .over
        }
    }

    private func canPause(_ player: PlayerID) -> Bool {
        guard pausable else { return false }
        return player == host || members.contains { $0.id == player && $0.bot == nil && $0.left != true && $0.filler != true }
    }

    private func pausesUsed(by player: PlayerID) -> Int {
        (pauses + (pause.map { [$0] } ?? [])).filter { $0.by == player }.count
    }

    /// A nil player is the admin page: no limit and no auto-resume. Nor has a solo race's player.
    func pause(by player: PlayerID?) throws {
        guard pausable else { throw Abort(.conflict, reason: "Only a race under way can be paused") }
        guard pause == nil else { throw Abort(.conflict, reason: "The race is already paused") }
        let solo = soloPlayer != nil
        if let player {
            guard canPause(player) else { throw Abort(.forbidden, reason: "Only someone racing can pause") }
            let allowed = settings.int(.pausesPerPlayer)
            guard solo || pausesUsed(by: player) < allowed else {
                throw Abort(.conflict, reason: allowed == 0 ? "Players can't pause races at the moment"
                    : "You've used your \(allowed == 1 ? "one pause" : "\(allowed) pauses") in this race")
            }
        }
        var turn = 0
        if case .racing(let race) = phase { turn = race.turn }
        let now = clock.now
        let next = Pause(by: player, name: player.flatMap { p in members.first { $0.id == p }?.name } ?? "The admin", at: now,
                         until: player == nil || solo ? nil : now.addingTimeInterval(settings.seconds(.pauseLength)), turn: turn,
                         timerKey: timer?.key, timerLeft: timer.map { max($0.deadline.timeIntervalSince(now), 0) })
        pause = next
        timer = nil
        // A hold starts over after the pause; browsers still on the decision report ready at once.
        held = nil
        abandonCheck = nil
        schedulePauseEnd(next)
        changed()
    }

    func resume(by player: PlayerID?) throws {
        guard let current = pause else { throw Abort(.conflict, reason: "The race is not paused") }
        if let player, player != host, player != current.by {
            throw Abort(.forbidden, reason: "Only \(current.name) or the host can resume")
        }
        end(current, by: player.flatMap { p in members.first { $0.id == p }?.name } ?? "The admin")
    }

    private func schedulePauseEnd(_ p: Pause) {
        guard let until = p.until else { return }
        clock.schedule(at: until) { [weak self] in await self?.pauseRanOut(p.id) }
    }

    private func pauseRanOut(_ id: UUID) {
        guard let current = pause, current.id == id else { return }
        end(current, by: "Time")
    }

    private func end(_ current: Pause, by name: String) {
        let now = clock.now
        var ended = current
        ended.resumed = now
        ended.resumedBy = name
        pauses.append(ended)
        pause = nil
        let paused = now.timeIntervalSince(current.at)
        for i in members.indices { members[i].idle = members[i].idle?.addingTimeInterval(paused) }
        if let key = current.timerKey, let left = current.timerLeft, timedDecision()?.key == key {
            startTimer(key, seconds: left)
        }
        switch phase {
        case .lobby: break
        case .setup(var setup): advance(&setup)
        case .racing(var race):
            betForAway(&race)
            playBots(&race)
            phase = .racing(race)
        }
        changed()
    }

    // MARK: Abandon timer

    /// ttt (2026-12-18): the host's walk-away choice; with "bot", the player's own timeout pick drives.
    private func abandonStand(_ m: Member) -> BotKind {
        guard rules.walkAway == .bot else { return rules.walkAway.stand }
        return m.onTimeout.flatMap { BotKind.presets.contains($0) ? $0 : nil } ?? .steady
    }

    /// Players a timed race is waiting on, and players away, except those who said so.
    private var needed: Set<PlayerID> {
        var ids = Set(members.filter { $0.away == true }.map(\.id))
        switch phase {
        case .lobby: break
        case .setup(let setup): ids.formUnion(setup.entrants.filter { setup.waitingFor.contains($0.faction) }.map(\.owner))
        case .racing(let race): if race.stage != .over, let (_, players) = timedDecision() { ids.formUnion(players) }
        }
        return ids.intersection(members.filter { $0.bot == nil && $0.left != true && $0.awayPick == nil }.map(\.id))
    }

    private func trackIdle() {
        guard pause == nil, turnTimer > 0, status != .finished else { abandonCheck = nil; return }
        let now = clock.now, waiting = needed
        for i in members.indices {
            if waiting.contains(members[i].id) {
                if members[i].idle == nil { members[i].idle = now }
            } else if members[i].away != true {
                members[i].idle = nil
            }
        }
        guard let first = members.compactMap(\.idle).min() else { abandonCheck = nil; return }
        let id = UUID()
        abandonCheck = id
        clock.schedule(at: first.addingTimeInterval(settings.seconds(.abandonAfter))) { [weak self] in await self?.abandonIdle(id) }
    }

    private func abandonIdle(_ id: UUID) {
        guard abandonCheck == id, pause == nil else { return }
        let cutoff = clock.now.addingTimeInterval(-settings.seconds(.abandonAfter))
        let gone = members.indices.filter { i in members[i].idle.map { $0 <= cutoff } ?? false }
        guard !gone.isEmpty else { return trackIdle() }
        for i in gone {
            members[i].left = true
            members[i].abandoned = true
            members[i].bot = abandonStand(members[i])
            members[i].idle = nil
            members[i].away = nil
            members[i].timeouts = nil
        }
        handOverChariots()
        changed()
    }

    // MARK: Bots

    private func markAuto(from start: Int, _ race: Race) {
        let end = race.events.count
        guard end > start else { return }
        if let last = autoPlayed.last, last[1] == start { autoPlayed[autoPlayed.count - 1][1] = end } else { autoPlayed.append([start, end]) }
    }

    private func prepareBots(_ setup: inout RaceSetup) {
        var fleets: [PlayerID: [String]] = [:]
        for e in setup.entrants where setup.waitingFor.contains(e.faction) {
            guard let member = members.first(where: { $0.id == e.owner }), let bot = member.bot else { continue }
            var build = bot.driver(member.isBot ? member.temper : nil).prepare(setup, for: e.faction)
            let fleet = setup.factions(of: e.owner)
            // One chariot goes by its owner's name.
            if member.isBot, fleet.count > 1, let i = fleet.firstIndex(of: e.faction), let theme = Themes[member.theme?.id] {
                if fleets[e.owner] == nil { fleets[e.owner] = theme.chariotNames(for: bot, owner: member.name, dice: &dice) }
                build.name = fleets[e.owner]?.dropFirst(i).first
            }
            try? setup.submit(build, for: e.faction, by: e.owner)
        }
    }

    private func advance(_ setup: inout RaceSetup) {
        prepareBots(&setup)
        setup.revealIfComplete(dice: &dice)
        guard setup.phase == .ready else { phase = .setup(setup); return }
        let picks = Dictionary(stablePicks.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        builds = setup.preparations.merging(stableFactions.compactMapValues { picks[$0]?.preparation }) { a, _ in a }
        var race = race(from: setup)
        if book != nil { openBets(race) }
        playBots(&race)
        phase = .racing(race)
    }

    private func playBots(_ race: inout Race) {
        if rules.walkAway == .retire {
            for m in members where m.left == true && (m.abandoned == true || m.bot == rules.walkAway.stand) {
                for c in race.chariots where c.owner == m.id { race.withdraw(c.faction) }
            }
        }
        let drivers = Dictionary(uniqueKeysWithValues: members.compactMap { m in
            m.bot.map { (m.id, $0.driver(m.isBot ? m.temper : nil)) } ?? (m.away == true ? (m.id, timeoutDriver(m)) : nil)
        })
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.compactMap { c in drivers[c.owner].map { (c.faction, $0) } })
        guard book?.window != .pre, pause == nil else { return }
        let start = race.events.count
        defer { markAuto(from: start, race) }
        do {
            // A step at a time, so bot rivals get every betting window.
            for _ in 0..<5_000 {
                book?.follow(race)
                botsBet(&race)
                markTurnStart(race)
                if resting(race) || waitsForNext(race) { break }
                guard try runRunaway(&race) || race.play(bots: bots, dice: &dice, limit: 1) else { break }
                seal()
            }
        } catch {
            Logger(label: "circvs.bots").error("Room \(code): \(error)")
        }
    }

    /// ttt: a runaway team runs by the rules alone (15.2), so it never waits for its owner. True if the race moved on.
    private func runRunaway(_ race: inout Race) throws -> Bool {
        guard race.pendingWreckRam == nil, !race.awaitingDriverChoice else { return false }
        // With only dragged drivers left in the race, no Turn Speed comes in to start the turn.
        if race.stage == .orders, race.awaitingOrders.isEmpty {
            race.startTurnIfReady(dice: &dice)
            return race.stage != .orders
        }
        guard case .awaitingStart(let f) = race.stage, race.chariot(f).status == .runaway else { return false }
        try race.beginMove(strain: false, dice: &dice)
        race.landFallingWrecks(dice: &dice)
        return true
    }

    func checkCancel(by player: PlayerID) throws -> [PlayerID] {
        guard player == host else { throw Abort(.forbidden, reason: "Only the host can cancel the race") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        return members.map(\.id)
    }

    /// Ruling: a season race whose host goes quiet in the lobby would hold up everyone's season.
    private func othersStartIn(now: Date = Date()) -> Double? {
        guard rules.season != nil, case .lobby = phase else { return nil }
        return max(created.addingTimeInterval(settings.seconds(.hostGrace)).timeIntervalSince(now), 0)
    }

    /// 3.2–3.4: the host starts once at least two players are in, or alone when bots fill the empty lanes.
    func start(by player: PlayerID, now: Date = Date()) throws {
        let standsIn = isMember(player) && othersStartIn(now: now) == 0
        guard player == host || standsIn else { throw Abort(.forbidden, reason: "Only the host can start the race") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "Already started") }
        guard members.count >= rules.fewestPlayers else { throw Abort(.conflict, reason: "Waiting for at least one more player") }
        var setup = try RaceSetup(track: track, players: members.map(\.id), share: rules.teams,
                                  detailed: rules.optionals.contains(.detailedSpec),
                                  weapons: rules.optionals.isSuperset(of: [.detailedSpec, .specialWeapons]), dice: &dice)
        if rules.firstRace { setup.startInside(host, on: track) }
        let seconds = members.filter { (stablePicks[$0.id]?.count ?? 0) > 1 }.map(\.id)
        if !seconds.isEmpty { setup.fillEmptyLanes(on: track, owners: seconds, dice: &dice) }
        if rules.fillLanes {
            var fillers: [PlayerID] = []
            for _ in 0..<setup.emptyLanes(on: track) {
                var bot = try botMember(nil, dice: &dice)
                bot.filler = true
                members.append(bot)
                fillers.append(bot.id)
            }
            setup.fillEmptyLanes(on: track, owners: fillers, dice: &dice)
        }
        for (owner, picks) in stablePicks {
            for (faction, pick) in zip(setup.factions(of: owner), picks) {
                try setup.enter(pick.chariot.carriedOver, for: faction, by: owner)
                stableFactions[faction] = pick.id
            }
        }
        advance(&setup)
        changed()
    }

    /// Picks (or with none drops) the stable chariots a member races, before the start.
    func enter(_ picks: [StablePick], by player: PlayerID) throws {
        guard rules.stableEntries else { throw Abort(.conflict, reason: "This race doesn't take stable chariots") }
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        guard picks.count <= rules.chariotsEach ?? 1 else { throw Abort(.badRequest, reason: "Up to \(rules.chariotsEach ?? 1) chariots each") }
        guard let i = members.firstIndex(where: { $0.id == player }) else { throw Abort(.notFound, reason: "Not a player in this race") }
        members[i].stableEntries = picks.isEmpty ? nil : picks.map(\.id)
        stablePicks[player] = picks.isEmpty ? nil : picks
        changed()
    }

    /// Only the host, only once the race is over; a second call returns the same rematch.
    func checkRematch(by player: PlayerID) throws -> String? {
        guard player == host else { throw Abort(.forbidden, reason: "Only the host can start a rematch") }
        guard rules.season == nil else { throw Abort(.conflict, reason: "Season races go on from the season page") }
        guard status == .finished else { throw Abort(.conflict, reason: "The race is not over") }
        return rematch
    }

    func setRematch(_ code: String) {
        rematch = code
        changed()
    }

    // MARK: Setup

    func prepare(_ preparation: Preparation, for faction: Faction, by player: PlayerID) throws {
        try requireRunning()
        guard case .setup(var setup) = phase else { throw Abort(.conflict, reason: "Not in setup") }
        try Theme.requireUnmarked(preparation.name)
        try setup.submit(preparation, for: faction, by: player)
        advance(&setup)
        changed()
    }

    // MARK: Betting

    /// Season races: who may bet, with their purses. Before the start.
    func openBook(_ bettors: [Book.Bettor]) throws {
        guard case .lobby = phase else { throw Abort(.conflict, reason: "This race has already started") }
        book = Book(bettors: bettors)
        changed()
    }

    private func racers(_ race: Race) -> Set<PlayerID> {
        Set(race.chariots.map(\.owner)).subtracting(members.filter(\.isBot).map(\.id))
    }

    private var racers: Set<PlayerID> {
        guard case .racing(let race) = phase else { return [] }
        return racers(race)
    }

    /// 26.2: the field is known; bots bet at once.
    private func openBets(_ race: Race) {
        book?.window = .pre
        let people = racers(race)
        for c in race.chariots where !people.contains(c.owner) && book?.bettor(c.owner) == nil {
            book?.sealed[c.owner, default: []].append(
                PlacedBet(id: UUID(), bettor: c.owner, market: WinMarket.id, selections: [c.faction], stake: Book.botStake, timing: .pre))
        }
        for id in botRivals { botOpening(id, race) }
        if book?.waitingFor(racers: racers(race)).isEmpty == true { book?.reveal() }
    }

    private var botRivals: [PlayerID] { book?.bettors.filter { $0.bot == true }.map(\.id).sorted() ?? [] }

    private func bettor(_ id: PlayerID) -> any BotBettor { (members.first { $0.id == id }?.bot ?? .steady).bettor }

    private func table(_ id: PlayerID, _ race: Race) -> BetTable {
        let book = book!, people = racers(race)
        return BetTable(race: race, id: id, purse: (book.bettor(id)?.purse ?? 0) - book.staked(by: id),
                        chance: WinChance.estimate(race, leaning: book.hunches?[id] ?? [:]), bets: book.bets,
                        sideRisk: book.sideBets.reduce(0) { $0 + $1.held(by: id) },
                        people: Dictionary(uniqueKeysWithValues: race.chariots.compactMap { c in
                            people.contains(c.owner) && book.bettor(c.owner) != nil ? (c.faction, c.owner) : nil
                        }))
    }

    private func botOpening(_ id: PlayerID, _ race: Race) {
        let bettor = bettor(id), field = race.chariots.map(\.faction)
        var hunches = book?.hunches ?? [:]
        hunches[id] = Dictionary(uniqueKeysWithValues: field.map { ($0, bettor.hunch * Double(dice.next(below: 201) - 100) / 100) })
        book?.hunches = hunches
        let table = table(id, race), own = Set(table.own)
        let (slips, plot) = bettor.opening(table, dice: &dice)
        guard var book, (try? book.check(slips, by: id, own: own, field: Set(field))) != nil else { return }
        if let plot, (try? book.check(plot, by: id, own: own, field: Set(field), betting: slips.reduce(0) { $0 + $1.stake })) != nil {
            book.plots = (book.plots ?? [:]).merging([id: plot]) { $1 }
        }
        _ = book.place(slips, by: id)
        self.book = book
    }

    /// Bot rivals bet only as a game turn starts: with a turn half played, the chariots still to move look worse than they are.
    private func botsBet(_ race: inout Race) {
        guard race.stage == .orders, book?.window != .pre, book?.botsTurn != race.turn else { return }
        book?.botsTurn = race.turn
        let field = Set(race.chariots.map(\.faction))
        for id in botRivals {
            let bettor = bettor(id)
            if book?.window != nil {
                let slips = bettor.raise(table(id, race))
                if (try? book?.check(slips, by: id, own: [], field: field)) != nil { _ = book?.place(slips, by: id) }
            }
            if let plot = book?.plots?[id], plot.hasBribe, plot.revealed != true, bettor.reveals(plot, table(id, race)) {
                reveal(plot, by: id, &race)
            }
            for bet in book?.sideBets ?? [] where bet.state == .offered {
                if bet.from == id {
                    if !bettor.standsBy(bet, table(id, race)) { try? book?.withdraw(bet.id, by: id) }
                } else if bet.to == id || (bet.to == nil && bet.turn ?? 0 < race.turn) {
                    botAnswers(bet, id, race)
                }
            }
            let mayOffer = book?.sideBets.contains { bet in bet.from == id || (bet.state == .offered && botRivals.contains(bet.from)) } == false
            if mayOffer, let offer = bettor.offer(table(id, race), dice: &dice) {
                _ = try? book?.offer(offer, by: id, field: field, turn: race.turn)
            }
        }
    }

    private func botAnswers(_ bet: SideBet, _ id: PlayerID, _ race: Race) {
        if bettor(id).takes(bet, table(id, race)) {
            try? book?.answer(bet.id, by: id, accept: true)
        } else if bet.to == id {
            try? book?.answer(bet.id, by: id, accept: false)
        }
    }

    private func defaultBets(_ late: Set<PlayerID>, _ race: Race) {
        guard var book else { return }
        for id in late {
            let own = race.chariots.filter { $0.owner == id }.map(\.faction)
            let cost = own.count * Book.defaultStake
            guard let purse = book.bettor(id)?.purse, cost <= purse else { book.sealed[id] = []; continue }
            book.sealed[id] = own.map { PlacedBet(id: UUID(), bettor: id, market: WinMarket.id, selections: [$0], stake: Book.defaultStake, timing: .pre) }
        }
        self.book = book
    }

    /// Betting would otherwise wait for a player who has said they're away.
    private func betForAway(_ race: inout Race) {
        guard pause == nil, book?.window == .pre, let waiting = book?.waitingFor(racers: racers(race)) else { return }
        let gone = waiting.intersection(members.filter { $0.awayPick != nil }.map(\.id))
        guard !gone.isEmpty else { return }
        defaultBets(gone, race)
        closeSealedBets(&race)
    }

    private func closeSealedBets(_ race: inout Race) {
        guard book?.window == .pre, book?.waitingFor(racers: racers(race)).isEmpty == true else { return }
        book?.reveal()
        resolvePlots(&race)
        playBots(&race)
    }

    /// 24.4, 24.5: drugs and sabotage are revealed before the first move; bribes wait for their briber (24.3.2).
    private func resolvePlots(_ race: inout Race) {
        guard let book, let plots = book.plots else { return }
        for (player, plot) in plots.sorted(by: { $0.key < $1.key }) {
            guard let target = plot.target else { continue }
            let guarded = book.security(of: race.chariot(target).owner)
            if let drug = plot.drug, drug > 0 {
                race.drug(target, by: player, spent: drug, security: guarded.drugs, horses: plot.drugHorses ?? [0, 1, 2, 3])
            }
            if let sabotage = plot.sabotage, sabotage > 0 {
                race.sabotage(target, by: player, spent: sabotage, security: guarded.sabotage, left: plot.sabotageLeft ?? true, dice: &dice)
            }
        }
    }

    /// 24.3.2: any time in the race, once.
    func revealBribe(by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        guard let plot = book?.plots?[player], plot.hasBribe else {
            throw Abort(.conflict, reason: "You have no bribe to reveal")
        }
        guard plot.revealed != true else { throw Abort(.conflict, reason: "That bribe is already revealed") }
        return try act { race in
            if case .over = race.stage { throw Abort(.conflict, reason: "The race is over") }
            reveal(plot, by: player, &race)
            return nil
        }
    }

    private func reveal(_ plot: Plot, by player: PlayerID, _ race: inout Race) {
        guard let book, let target = plot.target, let kind = plot.bribe else { return }
        let own = Set(race.chariots.filter { $0.owner == player }.map(\.faction))
        race.bribe(target, kind, by: player, spent: plot.bribeAmount ?? 0, security: book.security(of: race.chariot(target).owner).bribery,
                   protecting: own, dice: &dice)
        self.book?.plots?[player]?.revealed = true
    }

    func bet(_ slips: [BetSlip], plot: Plot? = nil, by player: PlayerID) throws -> RoomView {
        try requireRunning()
        guard case .racing(var race) = phase, var book else { throw Abort(.conflict, reason: "Betting is closed") }
        guard book.bettor(player) != nil else { throw Abort(.forbidden, reason: "Only the season's players bet") }
        let own = Set(race.chariots.filter { $0.owner == player }.map(\.faction))
        let field = Set(race.chariots.map(\.faction))
        try book.check(slips, by: player, own: book.bettor(player)!.bettorOnly ? [] : own, field: field)
        if let plot, plot.amounts.contains(where: { $0 != 0 }) {
            try book.check(plot, by: player, own: own, field: field, betting: slips.reduce(0) { $0 + $1.stake })
            book.plots = (book.plots ?? [:]).merging([player: plot]) { _, new in new }
        }
        _ = book.place(slips, by: player)
        self.book = book
        closeSealedBets(&race)
        phase = .racing(race)
        changed()
        return view(for: player, since: nil)
    }

    enum SideBetAction { case accept, decline, withdraw }

    /// 26.1: from the start until the finish; the race doesn't wait for them.
    private func sideBook() throws -> (Book, Race) {
        guard case .racing(let race) = phase, let book else { throw Abort(.conflict, reason: "Side bets are closed") }
        if case .over = race.stage { throw Abort(.conflict, reason: "Side bets are closed") }
        return (book, race)
    }

    func offerSideBet(_ offer: SideBetOffer, by player: PlayerID) throws -> RoomView {
        var (book, race) = try sideBook()
        let made = try book.offer(offer, by: player, field: Set(race.chariots.map(\.faction)), turn: race.turn)
        self.book = book
        if let to = made.to, botRivals.contains(to), race.stage == .orders { botAnswers(made, to, race) }
        changed()
        return view(for: player, since: nil)
    }

    func sideBet(_ id: UUID, _ action: SideBetAction, by player: PlayerID) throws -> RoomView {
        var (book, _) = try sideBook()
        switch action {
        case .accept: try book.answer(id, by: player, accept: true)
        case .decline: try book.answer(id, by: player, accept: false)
        case .withdraw: try book.withdraw(id, by: player)
        }
        self.book = book
        changed()
        return view(for: player, since: nil)
    }

    // MARK: Racing

    private func race(from setup: RaceSetup) -> Race {
        var race = Race(setup: setup, track: track)
        race.ruleset = rules.ruleset
        race.optionals = rules.optionals
        // 16.2, 17.2: by the book too, the owner decides; bots, timeouts and stand-ins take the automatic choice.
        race.driverChoices = true
        // Ruling (ttt, 2026-12-21): a ram on the horses from ahead hits a random horse; by the book the defender picks (6.7.4).
        race.randomRamHorse = rules.byTheBook ? nil : true
        race.placesPay = rules.season == nil ? nil : true
        return race
    }

    private func race() throws -> Race {
        guard case .racing(let race) = phase else { throw Abort(.conflict, reason: "The race has not started") }
        guard book?.window != .pre else { throw Abort(.conflict, reason: "Bets first") }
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

    private func act(_ decision: Decision? = nil, path: [MoveAction]? = nil, _ body: (inout Race) throws -> CommitOutcome?) throws -> RaceView {
        var race = try race()
        let old = race, rolled = dice, before = race.events.count
        let outcome = try body(&race)
        race.landFallingWrecks(dice: &dice)
        // Turn Speeds written one chariot at a time are taken back together.
        if let decision, decision != .speed || undoable.last?.decision != .speed || undoable.last?.point.turn != old.turn {
            let start = decision == .speed && turnStart?.turn == old.turn ? turnStart : nil
            undoable.append(UndoStep(point: start ?? old.checkpoint, decision: decision, path: path))
        }
        playBots(&race)
        if !isPlain(race, since: old, rolled: rolled) { seal() }
        phase = .racing(race)
        changed()
        var view = RaceView(race, since: before, outcome: outcome)
        view.auto = autoPlayed.filter { $0[1] > before }
        showUndo(in: &view)
        return view
    }

    func orders(_ speeds: [String: Int], strain: [String] = [], by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        return try act(.speed) { race in
            for (name, speed) in speeds {
                guard let faction = Faction(rawValue: name) else { throw Abort(.badRequest, reason: "Unknown faction \(name)") }
                try race.submitTurnSpeed(speed, for: faction, by: player, strain: strain.contains(name))
            }
            race.startTurnIfReady(dice: &dice)
            return nil
        }
    }

    func begin(strain: Bool, boost: Bool, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        let race = try race()
        try requireOwner(mover, player, race)
        return try act(.start) { race in
            try race.beginMove(strain: strain, boost: boost, dice: &dice)
            return nil
        }
    }

    func preview(_ path: [MoveAction], by player: PlayerID) throws -> RaceView {
        try requireRunning()
        try forbidPlotting()
        let race = try race()
        try requireOwner(mover, player, race)
        let view = try RaceView(previewing: path, in: race)
        plotting(player)
        return view
    }

    func route(from path: [MoveAction], to square: SquareID, by player: PlayerID) throws -> RouteResponse {
        try requireRunning()
        try forbidPlotting()
        let race = try race()
        try requireOwner(mover, player, race)
        guard let extra = try race.preview(path).route(to: square) else {
            throw Abort(.unprocessableEntity, reason: "No route there this move")
        }
        plotting(player)
        return RouteResponse(path: path + extra)
    }

    /// The reachability map goes with undo: the host's undo option allows both, by the book neither.
    func reach(from path: [MoveAction], by player: PlayerID) throws -> ReachResponse {
        try requireRunning()
        try forbidPlotting()
        guard rules.undo else { throw Abort(.forbidden, reason: "Undo and the reachability map are off for this race") }
        let race = try race()
        try requireOwner(mover, player, race)
        return ReachResponse(try race.preview(path))
    }

    /// 11.4: no counting squares ahead of the move.
    private func forbidPlotting() throws {
        if rules.byTheBook { throw Abort(.forbidden, reason: "By the book: no plotting ahead") }
    }

    func commit(_ path: [MoveAction], by player: PlayerID) throws -> RaceView {
        try requireRunning()
        if rules.byTheBook, path.count > 1 { throw Abort(.forbidden, reason: "By the book: one step at a time") }
        present(player)
        try requireOwner(mover, player, try race())
        return try act(.move, path: path) { race in try race.commit(path, dice: &dice) }
    }

    func undo(by player: PlayerID) throws -> RaceView {
        try requireRunning()
        let race = try race()
        try requireOwner(mover, player, race)
        guard rules.undo else { throw Abort(.forbidden, reason: "Undo is off for this race") }
        guard undoable.last?.final == false, let last = undoable.popLast() else { throw Abort(.conflict, reason: "Nothing to undo") }
        present(player)
        // It rolled nothing, so the dice stay as they are.
        let back = race.restored(to: last.point)
        phase = .racing(back)
        timer = nil
        changed()
        var view = RaceView(back, since: back.events.count)
        showUndo(in: &view)
        view.undone = last.path
        return view
    }

    func attack(_ request: AttackRequest, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        let race = try race()
        try requireOwner(mover, player, race)
        return try act(.attack) { race in
            try race.attack(request.defender, kind: request.kind, target: request.target, approach: request.approach)
            return nil
        }
    }

    func weapon(_ request: WeaponRequest, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        let race = try race()
        try requireOwner(mover, player, race)
        return try act(.weapon) { race in
            try race.useWeapon(request.weapon, at: request.defender, target: request.target, dice: &dice)
            return nil
        }
    }

    func defend(_ request: DefendRequest, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        let race = try race()
        try requireOwner(race.currentPhase?.pendingAttack?.defender ?? race.pendingWreckRam?.defender, player, race)
        return try act(.defence) { race in
            try race.defend(request.defence, side: request.side, horse: request.horse, rearDamage: request.rearDamage, dice: &dice)
            return nil
        }
    }

    /// Both drivers of a head-on ram pick in secret; it is settled once both are in.
    func swerve(_ request: SwerveRequest, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        return try act(.swerve) { race in
            try race.pickSwerve(request.pick, for: request.faction, by: player, dice: &dice)
            return nil
        }
    }

    /// 16.2: the owner of a dragged driver says whether he tries to cut free.
    func cutLoose(_ request: CutLooseRequest, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        let race = try race()
        try requireOwner(race.awaitingCutLoose, player, race)
        return try act(.cutLoose) { race in
            try race.chooseCutLoose(request.cut, for: request.faction, by: player, dice: &dice)
            return nil
        }
    }

    /// 17.2: where a driver on foot can step next after `path`.
    func footOptions(_ request: FootRequest, by player: PlayerID) throws -> FootOptionsResponse {
        let race = try race()
        guard race.footDriverDue(request.faction) != nil, race.chariot(request.faction).owner == player else {
            throw Abort(.conflict, reason: "That driver isn't waiting to move")
        }
        guard let options = race.footOptions(request.faction, after: request.path) else { throw Abort(.badRequest, reason: "He can't go that way") }
        return FootOptionsResponse(options: options)
    }

    /// 17.2: the owner sends a driver on foot; once every one due is sent, they all move.
    func sendOnFoot(_ request: FootRequest, by player: PlayerID) throws -> RaceView {
        try requireRunning()
        present(player)
        return try act(.foot) { race in
            try race.sendOnFoot(request.path, for: request.faction, by: player, dice: &dice)
            return nil
        }
    }

    // MARK: Views

    /// Who or what the race is stuck on, for the admin page.
    var waitingOn: String {
        switch phase {
        case .lobby: return "players to join and the host to start"
        case .setup(let setup):
            let owners = Set(setup.entrants.filter { setup.waitingFor.contains($0.faction) }.map(\.owner))
            return "preparation from " + names(owners)
        case .racing(let race):
            if let attack = race.pendingWreckRam { return "defence by \(attack.defender.rawValue) against a falling wreck" }
            if let f = race.awaitingCutLoose { return "\(f.rawValue)'s dragged driver to cut free or hang on" }
            if !race.awaitingFootMoves.isEmpty {
                return "drivers on foot from " + names(Set(race.awaitingFootMoves.map { race.chariot($0).owner }))
            }
            switch race.stage {
            case .over: return "nothing; finished"
            case .orders:
                if waitsForNext(race), let me = soloPlayer { return "\(me.name) to go on to turn \(race.turn)" }
                let owners = Set(race.chariots.filter { race.awaitingOrders.contains($0.faction) }.map(\.owner))
                return "Turn Speeds from " + names(owners)
            case .awaitingStart(let f): return "\(f.rawValue) to start moving"
            case .moving(let m):
                if race.showdown != nil { return "head-on showdown picks from " + names(Set(race.showdownAwaiting.map { race.chariot($0).owner })) }
                if let attack = m.pendingAttack { return "defence by \(attack.defender.rawValue)" }
                return "\(m.faction.rawValue) to finish moving"
            }
        }
    }

    private func names(_ ids: Set<PlayerID>) -> String {
        members.filter { ids.contains($0.id) }.map(\.name).joined(separator: ", ")
    }

    private var carryOver: [CarryOver]? {
        guard !stableFactions.isEmpty, case .racing(let race) = phase, case .over = race.stage else { return nil }
        let picks = Dictionary(stablePicks.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return race.outcomes.compactMap { o in
            guard let id = stableFactions[o.faction], let pick = picks[id] else { return nil }
            return CarryOver(o, entry: id, start: pick)
        }
    }

    func view(for player: PlayerID, since: Int?) -> RoomView {
        var view = RoomView(code: code, trackID: track.id, phase: .lobby, seats: seats, rules: rules, host: host, you: player,
                            members: members, version: version, rematch: rematch)
        view.timerLeft = pause.map(\.timerLeft) ?? timer.map { max($0.deadline.timeIntervalSince(clock.now), 0) }
        view.timerKey = pause?.timerKey ?? timer?.key ?? held?.key
        if pause == nil, let held, !held.players.isEmpty { view.timerHeld = held.players }
        view.pause = pause
        view.pauses = pauses.isEmpty ? nil : pauses
        let solo = soloPlayer != nil
        if canPause(player) { view.pausesLeft = max(settings.int(.pausesPerPlayer) - pausesUsed(by: player), solo ? 1 : 0) }
        view.solo = solo ? true : nil
        view.playOut = playOut
        view.mulligans = mulligans == 0 ? nil : mulligans
        switch phase {
        case .lobby:
            view.othersStartIn = othersStartIn()
        case .setup(let setup):
            view.phase = .setup
            view.setup = SetupView(
                entrants: setup.entrants.map {
                    .init(faction: $0.faction, owner: $0.owner, lane: $0.lane, team: $0.team, car: $0.car,
                          submitted: !setup.waitingFor.contains($0.faction))
                },
                waitingFor: setup.waitingFor,
                yours: Dictionary(uniqueKeysWithValues: setup.preparations(visibleTo: player).map { ($0.key.rawValue, $0.value) }),
                options: Preparation.allValid,
                detailed: setup.detailed == true,
                weapons: setup.weapons == true)
        case .racing(let race):
            view.phase = .racing
            view.race = RaceView(race, since: since)
            view.race.map { var shown = $0; showUndo(in: &shown); view.race = shown }
            if mulliganer?.id == player { view.mulligan = mulliganOffer(race) }
            let from = race.events.count - (view.race?.events.count ?? 0)
            view.race?.auto = autoPlayed.filter { $0[1] > from }
        }
        if let book {
            var standings: [Faction]?, field: [Faction] = [], foulPlay: [FoulPlay] = []
            if case .racing(let race) = phase, case .over = race.stage {
                standings = race.standings
                field = race.outcomes.map(\.faction)
                foulPlay = race.events.compactMap { if case .foulPlay(let f) = $0 { f } else { nil } }
            }
            view.book = BookView(book, for: player, racers: racers, standings: standings, field: field,
                                 members: Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }), foulPlay: foulPlay)
        }
        view.carryOver = carryOver
        if members.contains(where: { $0.id == player && $0.bot == nil }) { view.invite = invite }
        return view
    }
}

/// Every room is held in memory and saved behind by `RaceStore`.
actor RoomRegistry {
    private var rooms: [String: Room] = [:]
    private var hosts: [String: PlayerID] = [:]
    private var recorded: [String: Int] = [:]
    /// Directory writes per race run in order: a write read before another saved would undo it.
    private var writes: [String: Task<Void, any Error>] = [:]
    private var lobbyVersion = 0
    private var listeners: [UUID: @Sendable (Int) -> Void] = [:]
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    private let store: RaceStore?
    nonisolated let directory: RaceDirectory?
    private let logger = Logger(label: "circvs.rooms")
    private let clock: any TurnClock
    private let limits: LimitSettings
    nonisolated let settings: SiteSettings
    /// Hosts of races being created, not yet in `rooms`.
    private var creating: [PlayerID] = []

    init(store: RaceStore? = nil, directory: RaceDirectory? = nil, clock: any TurnClock = LiveClock(), limits: LimitSettings = .off,
         settings: SiteSettings = SiteSettings()) {
        self.limits = limits
        self.settings = settings
        self.store = store
        self.directory = directory
        self.clock = clock
    }

    func restore() async throws -> Int {
        guard let store else { return 0 }
        let ended = try await directory?.notRestorable() ?? []
        for (code, data) in try await store.load(.room) where !ended.contains(code) {
            let room: Room, host: PlayerID
            do {
                let saved = try SnapshotFormat.decode(Room.Snapshot.self, from: data)
                room = try Room(saved, store: store, clock: clock, settings: settings)
                host = saved.host
            } catch SnapshotFormat.Failure.newer(let schema) {
                // A rollback: leave the race for the newer server to pick up again.
                logger.warning("Race \(code) not restored: schema \(schema) is newer than \(SnapshotFormat.current)")
                continue
            } catch {
                logger.error("Race \(code) ended by a server update, its saved state no longer loads: \(error)")
                try await directory?.endByUpdate(race: code)
                continue
            }
            if await room.status == .finished { continue }
            await room.resumeTimer()
            await track(room, host: host)
        }
        return rooms.count
    }

    /// A finished race nobody has watched for this long leaves memory; `room(_:)` loads it again for its summary and replay.
    static let finishedKeep: TimeInterval = 15 * 60

    func prune(now: Date = Date()) async {
        guard store != nil else { return }
        for (code, room) in rooms where await room.status == .finished {
            guard await !room.watched, await now.timeIntervalSince(room.updated) >= Self.finishedKeep else { continue }
            rooms[code] = nil
            hosts[code] = nil
            recorded[code] = nil
            writes[code] = nil
        }
    }

    private func reload(_ code: String) async throws -> Room? {
        guard let store, let data = try await store.load(code),
              let saved = try? SnapshotFormat.decode(Room.Snapshot.self, from: data),
              let room = try? Room(saved, store: store, clock: clock, settings: settings), await room.status == .finished else { return nil }
        if let loaded = rooms[code] { return loaded }
        await track(room, host: saved.host)
        return room
    }

    private func track(_ room: Room, host: PlayerID) async {
        let code = room.code
        rooms[code] = room
        hosts[code] = host
        await room.observe { summary, version in Task { await self.changed(summary, version: version) } }
        bumpLobby()
    }

    private func changed(_ summary: RaceSummary, version: Int) async {
        guard version > recorded[summary.code, default: -1] else { return }
        recorded[summary.code] = version
        bumpLobby()
        guard let directory, let host = hosts[summary.code] else { return }
        do {
            try await inOrder(summary.code) {
                try await directory.record(summary, host: host)
                if summary.status.ended { try await directory.releaseAll(race: summary.code) }
            }
        } catch {
            directory.db.logger.error("Recording race \(summary.code) failed: \(error)")
        }
    }

    private func inOrder(_ code: String, _ body: @escaping @Sendable () async throws -> Void) async throws {
        let previous = writes[code]
        let task = Task { _ = await previous?.result; try await body() }
        writes[code] = task
        try await task.value
    }

    private func bumpLobby() {
        lobbyVersion += 1
        for send in listeners.values { send(lobbyVersion) }
    }

    func create(track: Track, host: Member, seats: Int, rules: RaceRules = RaceRules()) async throws -> Room {
        await prune()
        // Holds a place across the awaits below, so requests sent at once can't all pass the caps.
        creating.append(host.id)
        defer { creating.remove(at: creating.firstIndex(of: host.id)!) }
        try await requireRoom(for: host.id)
        var code: String
        repeat {
            code = String((0..<6).map { _ in Self.alphabet.randomElement()! })
        } while rooms[code] != nil
        let room = Room(code: code, track: track, host: host, seats: seats, rules: rules, seed: .random(in: 1 ... .max), store: store, clock: clock, settings: settings)
        if let directory {
            try await directory.record(await room.summary, host: host.id)
            do {
                try await directory.claim(host.id, race: code)
            } catch {
                try? await directory.record(cancelledSummary(await room.summary), host: host.id)
                throw error
            }
        }
        await self.track(room, host: host.id)
        return room
    }

    /// A race nobody has touched for this long no longer counts towards the site's cap: without it, races left
    /// unfinished would add up until nobody could start one.
    static let idleAfter: TimeInterval = 24 * 60 * 60

    /// Call with the new race's host already in `creating`.
    private func requireRoom(for host: PlayerID, now: Date = Date()) async throws {
        let starting = creating.count, theirs = creating.filter { $0 == host }.count
        var active = 0, hosted = 0
        for (code, room) in rooms where await !room.status.ended {
            if hosts[code] == host { hosted += 1 }
            if await now.timeIntervalSince(room.updated) < Self.idleAfter { active += 1 }
        }
        if limits.hostedRaces > 0, hosted + theirs > limits.hostedRaces {
            throw Abort(.conflict, reason: "You're already hosting \(hosted) unfinished race\(hosted == 1 ? "" : "s"). Finish or end one first.")
        }
        if limits.activeRaces > 0, active + starting > limits.activeRaces {
            throw Abort(.serviceUnavailable, reason: "Every track is busy right now. Try again in a few minutes.")
        }
    }

    private func cancelledSummary(_ summary: RaceSummary) -> RaceSummary {
        var summary = summary
        summary.status = .cancelled
        return summary
    }

    /// Same track, seats and rules; everyone still free joins the new lobby, and the host starts it.
    func rematch(_ room: Room, by player: PlayerID) async throws -> Room {
        if let code = try await room.checkRematch(by: player), let existing = rooms[code] { return existing }
        let members = await room.members
        guard let host = members.first(where: { $0.id == player }) else { throw Abort(.forbidden, reason: "Not in this race") }
        if let directory {
            let old = room.code
            try await inOrder(old) { try await directory.releaseAll(race: old) }
        }
        var rules = room.rules
        rules.firstRace = false
        let next = try await create(track: room.track, host: host, seats: room.seats, rules: rules)
        for member in members where member.id != player && member.left != true && member.filler != true {
            try? await join(next, member)
        }
        await room.setRematch(next.code)
        return next
    }

    func room(_ code: String) async throws -> Room {
        if let room = rooms[code.uppercased()] { return room }
        if let room = try await reload(code.uppercased()) { return room }
        if try await directory?.endedByUpdate(race: code.uppercased()) == true {
            throw Abort(.gone, reason: "Race \(code.uppercased()) was ended by a server update")
        }
        throw Abort(.notFound, reason: "No race with code \(code)")
    }

    /// Takes a deleted player's name out of their ended races.
    func forget(_ player: PlayerID, in races: Set<String>) async throws {
        for code in races {
            if let room = try? await room(code) {
                if await room.status.ended { await room.forget(player) }
            } else if let store, let data = try await store.load(code) {
                // Stopped, or too old to load: kept for inspection only.
                if var saved = try? SnapshotFormat.decode(Room.Snapshot.self, from: data) {
                    saved.forget(player)
                    saved.version += 1
                    store.save(code, kind: .room, version: saved.version, state: saved)
                } else {
                    store.delete(code)
                }
            }
        }
    }

    func join(_ room: Room, _ member: Member) async throws {
        guard let directory, member.bot == nil, await !room.isMember(member.id) else { return try await room.join(member) }
        try await directory.claim(member.id, race: room.code)
        do {
            try await room.join(member)
        } catch {
            try? await directory.release(member.id, race: room.code)
            throw error
        }
    }

    func remove(_ player: PlayerID, from room: Room, by host: PlayerID) async throws {
        try await room.remove(player, by: host)
        try await directory?.release(player, race: room.code)
    }

    func leave(_ room: Room, _ player: PlayerID) async throws {
        try await room.leave(player)
        try await directory?.release(player, race: room.code)
    }

    func cancel(_ room: Room, by player: PlayerID) async throws {
        _ = try await room.checkCancel(by: player)
        let code = room.code
        let summary = cancelledSummary(await room.summary)
        rooms[code] = nil
        store?.delete(code)
        bumpLobby()
        try await directory?.record(summary, host: player)
        try await directory?.releaseAll(race: code)
    }

    /// The host, or for a season race the season's host, or an admin stops the race and frees everyone.
    /// The save is kept for inspection but never reloaded. A nil player is the operator, who may end any race the server holds.
    func stop(_ code: String, by player: PlayerID?, admin: Bool = false) async throws {
        let code = code.uppercased()
        let room = rooms[code]
        if let player {
            // A race this server couldn't load is known only by its record.
            var record: RaceRecord?
            if room == nil, let directory { record = try await RaceRecord.find(code, on: directory.db) }
            var seasonHost: UUID?
            if let directory { seasonHost = try await Seasons.host(ofRace: code, on: directory.db) }
            let roomSeason = await room?.rules.season
            let inSeason = seasonHost != nil || roomSeason != nil
            // A season race's own host is whoever opened it; voiding it is the season host's call.
            let allowed = admin || (inSeason ? seasonHost?.uuidString == player : (hosts[code] ?? record?.host.uuidString) == player)
            guard allowed else {
                throw Abort(.forbidden, reason: "Only the \(inSeason ? "season's host" : "host") or an admin can end race \(code)")
            }
            guard room != nil || record != nil else { throw Abort(.notFound, reason: "No race with code \(code)") }
            if let record, Room.Status(rawValue: record.status)?.ended == true { throw Abort(.conflict, reason: "Race \(code) is already over") }
        } else if room == nil {
            throw Abort(.notFound, reason: "No race with code \(code)")
        }
        // Its result stands, and its bets have been paid.
        if await room?.status == .finished { throw Abort(.conflict, reason: "Race \(code) is already over") }
        rooms[code] = nil
        let host = hosts.removeValue(forKey: code)
        bumpLobby()
        guard let directory else { return }
        var stopped = await room?.summary
        stopped?.status = .stopped
        let summary = stopped
        try await inOrder(code) {
            if let summary, let host { try await directory.record(summary, host: host) }
            else { try await directory.markStopped(race: code) }
            try await directory.releaseAll(race: code)
        }
    }

    func adminList() async -> [AdminRace] {
        var all: [AdminRace] = []
        for room in rooms.values {
            all.append(AdminRace(summary: await room.summary, waitingOn: await room.waitingOn, version: await room.version,
                                 updated: await room.updated))
        }
        return all.sorted { $0.updated < $1.updated }
    }

    // MARK: Lobby

    func listen(_ id: UUID, _ send: @escaping @Sendable (Int) -> Void) {
        listeners[id] = send
        send(lobbyVersion)
    }

    func stopListening(_ id: UUID) {
        listeners[id] = nil
    }

    /// The player's live races, oldest first: the directory's, or the rooms held here when there is none.
    func races(of player: PlayerID) async throws -> [YourRace] {
        var codes = try await directory?.races(of: player) ?? []
        if directory == nil {
            for (code, room) in rooms.sorted(by: { $0.key < $1.key }) where await room.isRacing(player) { codes.append(code) }
        }
        var list: [YourRace] = []
        for code in codes {
            guard let room = try? await room(code), await room.isRacing(player) else { continue }
            let entry = await room.entry(for: player)
            if !entry.status.ended { list.append(entry) }
        }
        return list
    }

    /// A stable chariot races in one race at a time.
    func requireFree(_ entries: [UUID], of player: PlayerID, except code: String) async throws {
        guard !entries.isEmpty else { return }
        for other in try await races(of: player) where other.code != code {
            guard let room = rooms[other.code] else { continue }
            if !(await room.stableEntries(of: player)).isDisjoint(with: entries) {
                throw Abort(.conflict, reason: "That chariot is already entered in race \(other.code)")
            }
        }
    }

    func lobby(for player: PlayerID) async throws -> LobbyView {
        await prune()
        var all: [RaceSummary] = []
        for room in rooms.values { all.append(await room.summary) }
        all.sort { $0.created > $1.created }
        return LobbyView(version: lobbyVersion, yours: try await races(of: player),
                         open: all.filter { $0.status == .open && !$0.rules.isPrivate },
                         running: all.filter { ($0.status == .setup || $0.status == .racing) && !$0.rules.isPrivate },
                         recent: try await directory?.recent() ?? [])
    }
}
