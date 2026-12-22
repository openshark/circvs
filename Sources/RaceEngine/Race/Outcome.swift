/// How each chariot's race ended, for results that outlive the race.
public struct ChariotOutcome: Codable, Sendable, Hashable {
    public enum Fate: String, Codable, Sendable {
        case finished
        /// Issue 45: its player left and the host's rules retired it.
        case retired
        case driverKilled
        case flipped
        /// The car is wrecked or the team has gone.
        case wrecked
        /// Still on the track when the race ended.
        case running
    }

    public struct State: Codable, Sendable, Hashable {
        public var chariot: Chariot
        public var attacksMade: Int
        public var attacksReceived: Int

        public init(chariot: Chariot, attacksMade: Int, attacksReceived: Int) {
            self.chariot = chariot
            self.attacksMade = attacksMade
            self.attacksReceived = attacksReceived
        }
    }

    public var faction: Faction
    public var owner: PlayerID
    /// nil unless finished.
    public var place: Int?
    public var fate: Fate
    /// Half laps begun, out of `LapMarkers.total` (10.1); a finisher has run them all.
    public var halfLaps: Int
    public var state: State
    /// Squares to the next chariot behind, for the 23.1 bonuses; nil for a placer with no chariot left behind.
    public var margin: Int? = nil
    /// Fewest MFs still needed to finish; only for a chariot running at the end.
    public var mfToFinish: Int? = nil
    /// Position in the final order: finishers by place, then the running by `mfToFinish`, ties sharing a position. Not a placing (10.5).
    public var finalOrder: Int? = nil
}

extension Race {
    public var outcomes: [ChariotOutcome] {
        let standings = standings
        var killed: Set<Faction> = [], retired: Set<Faction> = [], gone: Set<Faction> = []
        var made: [Faction: Int] = [:], received: [Faction: Int] = [:]
        for event in events {
            switch event {
            case .driverKilled(let f, _): killed.insert(f)
            case .withdrew(let f): retired.insert(f)
            case .teamLeft(let f), .teamDown(let f): gone.insert(f)
            case .attacked(let a):
                made[a.attacker, default: 0] += 1
                received[a.defender, default: 0] += 1
            case .weaponThrown(let f, _, let at, _, _, _):
                made[f, default: 0] += 1
                received[at, default: 0] += 1
            default: break
            }
        }
        let line = standings.map { f in chariots.first { $0.faction == f }?.finishRemaining ?? 0 }
        let stillRunning = chariots.contains { [.racing, .runaway].contains($0.status) }
        let unfinished = unfinished
        return chariots.map { c in
            let f = c.faction
            let fate: ChariotOutcome.Fate =
                if c.status == .finished { .finished }
                else if retired.contains(f) { .retired }
                else if killed.contains(f) { .driverKilled }
                else if c.status == .flipped { .flipped }
                else if c.status == .runaway || gone.contains(f) { .wrecked }
                else { .running }
            let place = standings.firstIndex(of: f)
            // Not in the book: a chariot still short of the line is at least one square behind the last finisher.
            let margin: Int? = place.flatMap { p in
                p + 1 < line.count ? line[p] - line[p + 1] : stillRunning ? line[p] + 1 : nil
            }
            let short = unfinished.first { $0.faction == f }?.mfToFinish
            return ChariotOutcome(faction: f, owner: c.owner, place: place.map { $0 + 1 }, fate: fate,
                                  halfLaps: c.status == .finished ? LapMarkers.total : c.cornersEntered,
                                  state: .init(chariot: c.stats, attacksMade: made[f, default: 0], attacksReceived: received[f, default: 0]),
                                  margin: margin, mfToFinish: short,
                                  finalOrder: place.map { $0 + 1 } ?? short.map { mfs in standings.count + unfinished.count { $0.mfToFinish < mfs } + 1 })
        }
    }
}
