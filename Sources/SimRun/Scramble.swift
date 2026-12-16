import Foundation
import RaceEngine

/// The mid-race position a scrambled race starts from, as the auditor loads it.
struct StartState: Encodable {
    var turn: Int
    var chariots: [RaceChariot]
    var wrecks: [Wreck]
    var footDrivers: [FootDriver]
    var markers: LapMarkers
    var weather: Weather?
    /// 12.4: wrecks on these chariots are jumped as they next move.
    var landedOn: [Faction]
}

/// Builds a random position that play could have reached by the start of a turn.
/// No chariot has finished: 10.2 ends the race in the turn of the first finish.
struct Scrambler {
    private var roll: SeededDice
    private let track: Track
    /// Team squares open to a chariot, and those of them in corners or the crossing.
    private let open: [SquareID]
    private let tight: [SquareID]
    private var taken: Set<SquareID> = []

    init(seed: UInt64, track: Track) {
        roll = SeededDice(seed: seed &+ 0x5C4A_3B1E)
        self.track = track
        open = track.squares.filter { !$0.isStart }.map(\.id)
        tight = open.filter { track.square($0).safeSpeed != nil || track.square($0).coincident != nil }
    }

    private mutating func chance(_ percent: Int) -> Bool { roll.next(below: 100) < percent }
    private mutating func pick<T>(_ list: [T]) -> T { list[roll.next(below: list.count)] }
    private mutating func within(_ range: ClosedRange<Int>) -> Int { range.lowerBound + roll.next(below: range.count) }
    private func cell(_ id: SquareID) -> SquareID { track.cell(id) }

    mutating func scramble(_ race: inout Race) throws -> StartState {
        let optional = { [race] (rule: OptionalRule) in race.has(rule) }
        let advanced = race.ruleset == .advanced
        var start: StartState
        repeat {
            taken = []
            start = position(race.chariots, advanced: advanced, has: optional)
        } while start.chariots.filter(Self.contends).count < 2
        race = try install(start, in: race)
        return start
    }

    private static func contends(_ c: RaceChariot) -> Bool {
        let team = c.stats.team
        let dry = team.horses.reduce(0) { $0 + $1.currentSpeed } - team.fatigue + c.stats.driver.modifier <= 0
        return c.status == .racing && !(team.hasDeadHorse && !c.stats.driver.hasKnife) && !(c.exhausted && dry)
    }

    private mutating func position(_ lined: [RaceChariot], advanced: Bool, has: (OptionalRule) -> Bool) -> StartState {
        var chariots = lined
        let pack = chance(60) ? (at: chance(40) ? pick(tight) : pick(open), lap: roll.next(below: 3)) : nil
        for i in chariots.indices { place(&chariots[i], pack: pack, advanced: advanced) }
        // A driver no longer behind his team removes no marker (10.1 ruling).
        let removed = chariots.filter { $0.status != .runaway || $0.dragging == true }.map(\.cornersEntered).max() ?? 0
        let turn = removed + within(2...7)
        for i in chariots.indices { wear(&chariots[i], turn: turn, has: has) }

        var markers = LapMarkers()
        markers.eggs -= removed / 2
        markers.dolphins -= (removed + 1) / 2
        let weather = has(.weather) ? sky(chariots) : nil
        let loss = weather.flatMap { $0.mud ? 2 : $0.raining ? 1 : nil }
        for i in chariots.indices { chariots[i].stats.team.weather = loss }

        var wrecks: [Wreck] = [], landedOn: Set<Faction> = [], onFoot: [FootDriver] = []
        for c in chariots where advanced {
            if c.status != .racing {
                let (square, hit) = wreckage(chariots)
                wrecks.append(Wreck(faction: c.faction, square: square))
                if let hit { landedOn.insert(hit) }
                if c.status == .flipped, c.stats.team.hasDeadHorse, chance(60) {
                    wrecks.append(Wreck(faction: c.faction, square: clearOfTeams(chariots), jumpModifier: 3))
                }
                if c.dragging != true, c.stats.driver.hitsLeft > 0, chance(60), let square = empty(open) {
                    onFoot.append(Self.decoded(["faction": c.faction.rawValue, "square": square, "movesFrom": turn - within(0...1)]))
                }
            }
            for _ in c.stats.team.cutLoose ?? [] where has(.horseCarcasses) {
                wrecks.append(Wreck(faction: c.faction, square: clearOfTeams(chariots), jumpModifier: -1, carcass: true))
            }
        }
        return StartState(turn: turn, chariots: chariots, wrecks: wrecks, footDrivers: onFoot, markers: markers,
                          weather: weather, landedOn: landedOn.sorted())
    }

    // MARK: Where

    /// Half laps run once the team stands in this square on that lap, or nil past the finish.
    private func halfLaps(_ id: SquareID, lap: Int) -> Int? {
        let order = track.segments.map(\.id)
        let corners = track.segments.filter { $0.kind == .corner }.map(\.id)
        let here = order.firstIndex(of: track.square(id).segment)!
        let n = 2 * lap + corners.filter { order.firstIndex(of: $0)! <= here }.count
        return n < LapMarkers.total ? n : nil
    }

    private mutating func place(_ c: inout RaceChariot, pack: (at: SquareID, lap: Int)?, advanced: Bool) {
        let fate = roll.next(below: 100)
        c.status = fate < 12 ? .flipped : fate < 26 && advanced ? .runaway : .racing
        if c.status == .runaway {
            c.dragging = chance(60)
            c.wrongWay = track.squares.contains { $0.coincident != nil } && chance(20) ? true : nil
        }
        if c.status == .racing, pack == nil, chance(4) {
            // Still in its start box, as after writing 0 every turn.
            taken.formUnion([cell(c.team), cell(c.car)])
            return
        }
        while true {
            var team = chance(35) ? pick(tight) : pick(open), lap = roll.next(below: 3)
            if let pack, chance(85) {
                (team, lap) = (pack.at, pack.lap)
                for _ in 0..<roll.next(below: 9) { team = track.square(team).next }
                for _ in 0..<roll.next(below: 4) {
                    if let side = track.beside(team, side: chance(50) ? .inside : .outside).first { team = side.id }
                }
            }
            guard let previous = track.square(team).previous, let corners = halfLaps(team, lap: lap) else { continue }
            let alone = c.status == .runaway && c.dragging != true
            let car = alone ? team : c.wrongWay == true ? track.square(team).next : previous
            guard c.status == .flipped || taken.isDisjoint(with: [cell(team), cell(car)]) else { continue }
            if c.status != .flipped { taken.formUnion([cell(team), cell(car)]) }
            (c.team, c.car, c.cornersEntered) = (team, car, corners)
            if c.status == .runaway, track.square(team).coincident != nil { c.boltRolled = true }
            return
        }
    }

    private mutating func empty(_ squares: [SquareID]) -> SquareID? {
        for _ in 0..<50 {
            let id = pick(squares)
            if !taken.contains(cell(id)) { return id }
        }
        return nil
    }

    /// A chariot may stand with its car on a wreck its team has jumped, but not its team.
    private mutating func clearOfTeams(_ chariots: [RaceChariot]) -> SquareID {
        let shut = Set(chariots.filter { $0.status != .flipped }.flatMap { c in
            c.dragging == true ? [cell(c.team), cell(c.car)] : [cell(c.team)]
        })
        while true {
            let id = chance(40) ? pick(tight) : pick(open)
            if !shut.contains(cell(id)) { return id }
        }
    }

    /// Where a flipped car lies, and the chariot it came down on, if any (12.4).
    private mutating func wreckage(_ chariots: [RaceChariot]) -> (SquareID, Faction?) {
        let racing = chariots.filter { $0.status == .racing && !track.square($0.car).isStart }
        if chance(25), !racing.isEmpty {
            let c = pick(racing)
            return (chance(50) ? c.team : c.car, c.faction)
        }
        return (clearOfTeams(chariots), nil)
    }

    // MARK: What it has been through

    private mutating func wear(_ c: inout RaceChariot, turn: Int, has: (OptionalRule) -> Bool) {
        var s = c.stats
        // 15.1: a team runs on only with no dead horse in its traces.
        let lost = min([0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4][roll.next(below: 12)], c.status == .runaway ? 3 : 4)
        let cut = c.status == .runaway ? lost : min(roll.next(below: lost + 1), 3)
        var places = Array(s.team.horses.indices)
        for i in 0..<lost {
            let at = roll.next(below: places.count)
            let place = places.remove(at: at)
            s.team.horses[place].damage = s.team.horses[place].speed
            if i < cut {
                s.team.cutLoose = (s.team.cutLoose ?? []) + [place]
                s.team.cutSpeed = (s.team.cutSpeed ?? 0) + s.team.horses[place].speed
            }
        }
        for i in s.team.horses.indices where !s.team.horses[i].isDead && chance(40) {
            s.team.horses[i].damage = roll.next(below: s.team.horses[i].speed)
        }
        let gone = s.team.cutLoose ?? []
        s.team.horses = s.team.horses.indices.filter { !gone.contains($0) }.map { s.team.horses[$0] }
        s.team.horsesLost = lost

        s.team.endurance = chance(20) ? -roll.next(below: 4) : roll.next(below: s.team.startingEndurance + 1)
        // 9.5.2: each death takes its share of what is left, the fourth all of it.
        for n in 0..<lost { s.team.endurance -= max(s.team.endurance, 0) / [4, 3, 2, 1][n] }
        c.exhausted = s.team.endurance <= 0
        // 8.4.3: the first recovery after running out has already cost one.
        if c.exhausted { s.team.fatigue = within(1...3) }

        if chance(60) { s.driver.hitsTaken = chance(30) ? s.driver.hits - 1 : roll.next(below: s.driver.hits) }
        if c.status == .flipped || (c.status == .runaway && c.dragging != true), chance(60) { s.driver.hitsTaken = s.driver.hits }
        s.driver.modifier -= Driver.woundPenalty(hits: s.driver.hits, taken: s.driver.hitsTaken)
            + (c.exhausted ? 1 : 0) + (chance(10) ? 1 : 0)
        s.driver.currentModifier = s.driver.modifier - (chance(45) ? within(1...5) : 0)
        if chance(15) { s.driver.hasWhip = false }
        s.driver.armWound = chance(10)
        if chance(10) { s.driver.blindLeft = chance(50) }

        for left in [true, false] where chance(60) {
            let points = chance(30) ? s.car.boxes(left: left) - 1 : roll.next(below: s.car.boxes(left: left))
            if left { s.car.leftWheelDamage = points } else { s.car.rightWheelDamage = points }
        }
        if c.status != .racing, chance(50) { s.car.leftWheelDamage = s.car.boxes(left: true) }

        if has(.specialWeapons), var arms = s.driver.arms {
            if chance(50) { arms.dust = false }
            if chance(50) { arms.knife = false }
            if chance(10) { arms.smallKnife = false }
            if arms.spear, chance(50) { arms.spearTurn = turn - 1 }
            s.driver.arms = arms
            if c.status == .racing, chance(10) {
                var daze: Daze = Self.decoded([:])
                if chance(50) { daze.straightThrough = within(turn...(turn + 1)) }
                if chance(50) {
                    daze.blindSpeed = roll.next(below: s.team.speed / 2 + 1)
                    daze.blindTurn = turn - 1
                }
                s.driver.daze = daze
            }
        }
        c.stats = s
        guard c.status == .racing else { return }
        c.lastSpeed = roll.next(below: s.maximumTurnSpeed + 7)
        if chance(20) { c.noStrainThroughTurn = within((turn - 1)...turn) }
        if chance(10) { c.noInsideThroughTurn = turn - 1 }
        if chance(25) {
            c.next.speedLoss = within(1...6)
            if chance(50) { c.next.evaded = min(c.next.speedLoss, within(1...2)) }
        }
        if chance(20) { c.next.forcedBoost = within(1...6) }
        if chance(20) { c.next.optionalBoost = within(1...2) }
    }

    /// 27.7: checked each turn from the first, so some weather always stands.
    private mutating func sky(_ chariots: [RaceChariot]) -> Weather {
        let lap = (chariots.filter { $0.status == .racing }.map(\.cornersEntered).max() ?? 0) / 2 + 1
        let kind = roll.next(below: 10)
        let raining = kind < 4, mud = kind < 2 || kind == 4
        var state: [String: Any] = ["raining": raining, "mud": mud, "unsettled": !raining && !mud && kind < 8,
                                    "lapChecked": max(lap - roll.next(below: 2), 1)]
        if raining {
            state["rainCorners"] = chariots.flatMap { c -> [Any] in
                [c.faction.rawValue, max(c.cornersEntered - roll.next(below: 4), 0)]
            }
        }
        return Self.decoded(state)
    }

    // MARK: Into the race

    private static func decoded<T: Decodable>(_ object: [String: Any]) -> T {
        try! JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// Through a saved race, the one public way to set a position.
    private func install(_ start: StartState, in race: Race) throws -> Race {
        func object(_ value: some Encodable) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) }
        var saved = try object(race) as! [String: Any]
        let chariots = try object(start.chariots) as! [[String: Any]]
        saved["turn"] = start.turn
        saved["chariots"] = chariots
        saved["wrecks"] = try object(start.wrecks)
        saved["footDrivers"] = try object(start.footDrivers)
        saved["markers"] = try object(start.markers)
        saved["landedOn"] = try object(start.landedOn)
        if let weather = start.weather { saved["weather"] = try object(weather) }
        saved["lineUp"] = start.chariots.flatMap { [$0.faction.rawValue, ["team": $0.team, "car": $0.car]] as [Any] }
        let columns: Set = ["faction", "stats", "status", "next", "cornersEntered", "finishRemaining"]
        saved["snapshots"] = [["at": 0, "rows": chariots.map { $0.filter { columns.contains($0.key) } }]]
        return try JSONDecoder().decode(Race.self, from: JSONSerialization.data(withJSONObject: saved))
    }
}
