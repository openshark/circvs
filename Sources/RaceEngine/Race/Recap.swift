/// Issue 49: the story of a finished race, read back from its event log.
public struct RaceRecap: Codable, Sendable, Hashable {
    public struct Lead: Codable, Sendable, Hashable {
        public var turn: Int
        public var leader: Faction
    }

    public enum Effect: Codable, Sendable, Hashable {
        case flipped(Faction, FlipCause)
        case driverKilled(Faction)
        case horseKilled(Faction)
        case horseHurt(Faction, points: Int)
        case wounds(Faction, Int)
        case critical(Faction, CriticalHit)
        case wheel(Faction, points: Int)
        case endurance(Faction, Int)
        case carDamaged(Faction)

        var faction: Faction {
            switch self {
            case .flipped(let f, _), .driverKilled(let f), .horseKilled(let f), .horseHurt(let f, _), .wounds(let f, _),
                 .critical(let f, _), .wheel(let f, _), .endurance(let f, _), .carDamaged(let f): f
            }
        }
    }

    /// One attack and what it did, ranked by `score`.
    public struct Hit: Codable, Sendable, Hashable {
        /// Index of the event that opened the attack.
        public var at: Int
        public var turn: Int
        public var attacker: Faction
        public var defender: Faction
        /// "lash", "ram", or the weapon thrown.
        public var kind: String
        public var effects: [Effect]
        public var score: Int
    }

    public struct Wreck: Codable, Sendable, Hashable {
        public var at: Int
        public var turn: Int
        public var faction: Faction
        public var cause: FlipCause
        /// The attacker whose hit flipped it.
        public var by: Faction?
    }

    public struct Fastest: Codable, Sendable, Hashable {
        public var at: Int
        public var turn: Int
        public var faction: Faction
        public var mfs: Int
    }

    /// The running order at the end of a turn: chariots still in it (finishers first), then the ones out, in the order they went out.
    public struct Order: Codable, Sendable, Hashable {
        public var turn: Int
        public var running: [Faction]
        public var out: [Faction]
    }

    /// One chariot's whole race in numbers.
    public struct Tally: Codable, Sendable, Hashable {
        public var faction: Faction
        /// Attacks made, landed or not: lashes, rams and weapons thrown.
        public var attacks: Int = 0
        /// Attacks that did a rival harm.
        public var landed: Int = 0
        /// Harm done to rivals and taken from them, on the same scale that ranks the biggest hits.
        public var dealt: Int = 0
        public var taken: Int = 0
        /// MFs moved over the race, brakes not counted.
        public var mfs: Int = 0
    }

    /// The leader at the end of every turn.
    public var leaders: [Lead]
    public var leadChanges: Int
    public var wrecks: [Wreck]
    public var hits: [Hit]
    public var fastest: Fastest?
    /// MFs between the first two finishers at the line.
    public var margin: Int?
    /// The running order after every turn, for the results page's position chart.
    public var order: [Order] = []
    public var tallies: [Tally] = []
    /// Chariots running at the end, nearest the finish first.
    public var unfinished: [Unfinished] = []
}

extension Track {
    /// Distance along the course in half laps: corners entered, then the place within the segment.
    /// The win odds are fitted to it; places go by `mfToFinish`.
    func progress(team: SquareID, cornersEntered: Int) -> Double {
        let sq = square(team)
        let lap = segments.filter { $0.kind != .start }
        guard let here = lap.firstIndex(where: { $0.id == sq.segment }) else { return sq.span.mid / 100 }
        let length = squares(lane: sq.lane, segment: sq.segment).map(\.span.upper).max() ?? 1
        let within = sq.span.mid / length
        if lap[here].kind == .corner { return Double(cornersEntered) + within / 2 }
        // Figure 8 runs several straights and bends between its corners; they share the second half of the half lap.
        func steps(_ way: Int) -> Int { (1..<lap.count).first { lap[(here + way * $0 + lap.count * $0) % lap.count].kind == .corner } ?? 1 }
        let past = steps(-1), legs = past + steps(1) - 1
        return Double(cornersEntered) + 0.5 + (Double(past - 1) + within) / Double(legs) / 2
    }
}

extension Race {
    public var recap: RaceRecap {
        var team = lineUp.mapValues(\.team)
        var corners: [Faction: Int] = [:]
        var out: Set<Faction> = []
        var finished: [Faction] = []
        var hitsLeft = Dictionary(uniqueKeysWithValues: (snapshots.first?.rows ?? []).map { ($0.faction, $0.stats.driver.hitsLeft) })
        let cornerIDs = track.segments.filter { $0.kind == .corner }.map(\.id)
        var turn = 1
        var leaders: [RaceRecap.Lead] = []
        var wrecks: [RaceRecap.Wreck] = []
        var hits: [RaceRecap.Hit] = []
        var open: RaceRecap.Hit?
        var fastest: RaceRecap.Fastest?
        var phase: (faction: Faction, at: Int, mfs: Int)?
        var order: [RaceRecap.Order] = []
        var gone: [Faction] = []
        var tally = Dictionary(uniqueKeysWithValues: lineUp.keys.map { ($0, RaceRecap.Tally(faction: $0)) })

        func needed(_ f: Faction) -> Int { track.mfToFinish(from: team[f]!, cornersEntered: corners[f, default: 0]) }
        func leader() -> Faction? {
            if let first = finished.first { return first }
            let order = running()
            // A tie isn't a lead change.
            if let ahead = leaders.last?.leader, let first = order.first, order.contains(ahead), needed(ahead) == needed(first) { return ahead }
            return order.first
        }
        func running() -> [Faction] {
            let key = { (f: Faction) in (needed(f), track.square(team[f]!).lane, f) }
            return finished + team.keys.filter { !out.contains($0) && !finished.contains($0) }.sorted { key($0) < key($1) }
        }
        func place(_ f: Faction, on square: SquareID) {
            // 10.1: corners count in race order, as `passedMarker` counts them.
            let entered = corners[f, default: 0]
            if !cornerIDs.isEmpty, track.square(square).segment == cornerIDs[entered % cornerIDs.count] { corners[f] = entered + 1 }
            team[f] = square
        }
        func closeHit() {
            // A backfire is shown but not scored: the list is for hits landed.
            if var hit = open {
                hit.score = hit.effects.filter { $0.faction != hit.attacker }.map(Self.weight).reduce(0, +)
                if hit.score > 0 {
                    hits.append(hit)
                    tally[hit.attacker]?.landed += 1
                    tally[hit.attacker]?.dealt += hit.score
                }
                for e in hit.effects { tally[e.faction]?.taken += Self.weight(e) }
            }
            open = nil
        }
        func goOut(_ f: Faction) {
            out.insert(f)
            if !gone.contains(f) { gone.append(f) }
        }
        func effect(_ e: RaceRecap.Effect) { open?.effects.append(e) }

        for (i, event) in events.enumerated() {
            switch event {
            case .moved, .phaseEnded, .attacked, .weaponThrown, .turnStarted: closeHit()
            default: break
            }
            switch event {
            case .turnStarted(let t, _):
                if t > 1, let f = leader() {
                    leaders.append(.init(turn: turn, leader: f))
                    order.append(.init(turn: turn, running: running(), out: gone))
                }
                turn = t
            case .moved(let f, let action, let to, _):
                if phase?.faction != f { phase = (f, i, 0) }
                if case .brake = action {} else {
                    phase?.mfs += track.cost(of: action, to: to)
                    tally[f]?.mfs += track.cost(of: action, to: to)
                }
                place(f, on: to)
            case .forcedSideslip(let f, let to, _), .braked(let f, let to, _), .evaded(let f, let to, _), .swerved(let f, let to, _):
                place(f, on: to)
            case .phaseEnded(let f):
                if let p = phase, p.faction == f, p.mfs > (fastest?.mfs ?? 0) { fastest = .init(at: p.at, turn: turn, faction: f, mfs: p.mfs) }
                phase = nil
            case .attacked(let a):
                tally[a.attacker]?.attacks += 1
                open = .init(at: i, turn: turn, attacker: a.attacker, defender: a.defender, kind: a.kind.rawValue, effects: [], score: 0)
            case .weaponThrown(let f, let weapon, let at, _, _, let hit):
                tally[f]?.attacks += 1
                if hit { open = .init(at: i, turn: turn, attacker: f, defender: at, kind: weapon.rawValue, effects: [], score: 0) }
            case .finished(let f, _):
                finished.append(f)
            case .flipped(let f, let cause):
                goOut(f)
                wrecks.append(.init(at: i, turn: turn, faction: f, cause: cause, by: open.flatMap { $0.attacker == f ? nil : $0.attacker }))
                effect(.flipped(f, cause))
            case .teamLeft(let f), .withdrew(let f), .teamDown(let f):
                goOut(f)
            case .driverKilled(let f, _):
                effect(.driverKilled(f))
            case .horseInjured(let f, _, _, let points, let dead, let lost, _):
                effect(dead ? .horseKilled(f) : .horseHurt(f, points: points))
                if lost > 0 { effect(.endurance(f, lost)) }
            case .wounded(let f, let left, _):
                let lost = (hitsLeft[f] ?? left + 1) - left
                hitsLeft[f] = left
                if lost > 0 { effect(.wounds(f, lost)) }
            case .criticalHit(let f, _, let result) where result != .none:
                effect(.critical(f, result))
            case .wheelDamaged(let f, _, _, let points) where points > 0:
                effect(.wheel(f, points: points))
            case .lashedTeam(let f, _, _, let lost, _, _) where lost > 0:
                effect(.endurance(f, lost))
            case .carRam(let f, _, let result):
                guard let defender = open?.defender else { break }
                if result == .defender || result == .both { effect(.carDamaged(defender)) }
                if result == .attacker || result == .both { effect(.carDamaged(f)) }
            default:
                break
            }
        }
        closeHit()
        if let f = standings.first ?? leader(), leaders.last?.turn != turn { leaders.append(.init(turn: turn, leader: f)) }
        // The last turn's finishers go by the line (10.4, 10.5), not by the order they crossed it.
        var last = running()
        let unfinished = unfinished
        if stage == .over {
            let ranked = standings + unfinished.map(\.faction)
            last = ranked + last.filter { !ranked.contains($0) }
        }
        if order.last?.turn != turn { order.append(.init(turn: turn, running: last, out: gone)) }

        let changes = zip(leaders, leaders.dropFirst()).filter { $0.leader != $1.leader }.count
        let top = hits.enumerated().sorted { ($0.element.score, -$0.offset) > ($1.element.score, -$1.offset) }.prefix(3).map(\.element)
        let line = chariots.filter { $0.status == .finished }.compactMap(\.finishRemaining).sorted(by: >)
        return RaceRecap(leaders: leaders, leadChanges: changes, wrecks: wrecks, hits: top, fastest: fastest,
                         margin: line.count > 1 ? line[0] - line[1] : nil, order: order,
                         tallies: tally.values.sorted { $0.faction < $1.faction }, unfinished: unfinished)
    }

    /// A flip outranks any damage; the rest by how hard it is to recover from.
    private static func weight(_ e: RaceRecap.Effect) -> Int {
        switch e {
        case .flipped: 100
        case .driverKilled: 80
        case .horseKilled: 40
        case .critical: 25
        case .wounds(_, let n): 10 * n
        case .horseHurt(_, let n), .wheel(_, let n): 5 * n
        case .carDamaged: 8
        case .endurance(_, let n): 2 * n
        }
    }
}
