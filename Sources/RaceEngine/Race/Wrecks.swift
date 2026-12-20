/// A flipped car left on the track (12).
public struct Wreck: Codable, Sendable, Hashable {
    public var faction: Faction
    public var square: SquareID
    /// 15.2.5: a runaway team stopped by a dead horse is jumped at +3.
    public var jumpModifier: Int?
    /// 27.3: a dead horse cut free, jumped like a wreck at −1.
    public var carcass: Bool?

    public init(faction: Faction, square: SquareID, jumpModifier: Int? = nil, carcass: Bool? = nil) {
        self.faction = faction
        self.square = square
        self.jumpModifier = jumpModifier
        self.carcass = carcass
    }
}

public enum WreckJumpResult: String, Codable, Sendable {
    case none, jostle, carDamaged, flip
}

/// 12.2: squares forward, then lanes to the driver's left (negative) or right.
public enum WreckLocationChart {
    public static func offset(roll: Int) -> (lanes: Int, forward: Int) {
        switch roll {
        case ...2: (-1, 3)
        case 3: (2, 5)
        case 4: (0, 0)
        case 5: (0, 2)
        case 6: (0, 1)
        case 7: (1, 3)
        case 8: (-1, 1)
        case 9: (1, 4)
        case 10: (3, 2)
        case 11: (4, 6)
        default: (-3, 4)
        }
    }
}

/// 14.3: three dice minus CDM, plus any endurance not paid.
public enum RunningOverWrecksChart {
    public static func result(total: Int) -> WreckJumpResult {
        switch total {
        case ...8: .none
        case 9...10: .jostle
        case 11...16: .carDamaged
        default: .flip
        }
    }
}

extension Race {
    /// Ruling: wrecks sharing a square are jumped at the worst modifier among them.
    func jumpModifier(at id: SquareID) -> Int {
        let cell = track.cell(id)
        return wrecks.filter { track.cell($0.square) == cell }.map { $0.jumpModifier ?? 0 }.max() ?? 0
    }

    func wreck(at id: SquareID) -> Wreck? {
        let cell = track.cell(id)
        return wrecks.first { track.cell($0.square) == cell }
    }

    /// 12.1: the car lands once the current mover's phase is over; here, before the next roll that needs it.
    public mutating func landFallingWrecks(dice: inout some Dice) {
        if case .moving = stage { return }
        if pendingWreckRam != nil { return }
        for i in chariots.indices where chariots[i].pendingDrag != nil { settleDrag(i, dice: &dice) }
        for i in chariots.indices where chariots[i].pendingCarCheck != nil { settleCarCheck(i, dice: &dice) }
        if let due = footMovesDue {
            footMovesDue = nil
            runForCover(endOfTurn: due, dice: &dice)
        }
        while !fallingWrecks.isEmpty {
            let falling = fallingWrecks.removeFirst()
            let roll = roll(2, &dice)
            let square = wreckLanding(from: falling.square, WreckLocationChart.offset(roll: roll))
            wrecks.append(Wreck(faction: falling.faction, square: square))
            let hit = occupant(square, ignoring: falling.faction)
            events.append(.wreckLanded(falling.faction, roll: roll, square: square, on: hit))
            if let hit {
                landedOn.insert(hit)
                let d = chariot(hit)
                let target: AttackTarget = track.cell(d.team) == track.cell(square) ? .team : .car
                // Ruling: the wreck comes down from above, so the defender picks the horse it hits.
                let attack = Attack(attacker: falling.faction, defender: hit, kind: .ram, target: target, side: .outside,
                                    fromAhead: target == .team, fromWreck: true)
                pendingWreckRam = attack
                events.append(.attacked(attack))
                return
            }
        }
        advanceTurnIfDue()
    }

    /// 12.3: a lane shift past the wall stops in the edge lane; the forward travel still happens.
    func wreckLanding(from start: SquareID, _ offset: (lanes: Int, forward: Int)) -> SquareID {
        var id = start
        // Ruling: forward first, then the lane shift. In a corner the order changes the square.
        for _ in 0..<offset.forward { id = track.square(id).next }
        let rightSide: Track.Side = track.isLeft(.inside, at: id) ? .outside : .inside
        let side = offset.lanes < 0 ? rightSide.opposite : rightSide
        for _ in 0..<abs(offset.lanes) {
            let here = track.square(id)
            let beside = track.beside(id, side: side)
            guard let next = beside.first(where: { $0.span.contains(here.span.mid) }) ?? beside.first else { break }
            id = next.id
        }
        return id
    }

    /// 14.2, 14.3. Endurance is paid as far as it goes; the shortfall is added to the roll.
    @discardableResult
    mutating func runOverWreck(_ i: Int, extra: Int = 0, dice: inout some Dice) -> WreckJumpResult {
        let faction = chariots[i].faction
        let enduranceRoll = roll(1, &dice)
        let paid = min(enduranceRoll, max(chariots[i].stats.team.endurance, 0))
        loseEndurance(i, paid)
        let roll = roll(3, &dice)
        let total = roll - chariots[i].stats.driver.currentModifier + (enduranceRoll - paid) + extra
        let result = RunningOverWrecksChart.result(total: total)
        events.append(.wreckJump(faction, enduranceRoll: enduranceRoll, enduranceLost: paid, roll: roll, total: total, result: result))
        switch result {
        case .none:
            break
        case .jostle:
            jostle(i)
        case .carDamaged:
            for left in [true, false] where chariots[i].status == .racing {
                let die = self.roll(1, &dice)
                let points = max(die - 3, 0)
                if left { chariots[i].stats.car.leftWheelDamage += points } else { chariots[i].stats.car.rightWheelDamage += points }
                events.append(.wheelDamaged(faction, left: left, roll: die, points: points))
                if chariots[i].stats.car.damage(left: left) >= chariots[i].stats.car.boxes(left: left) {
                    flip(i, .wheel)
                }
            }
        case .flip:
            flip(i, .wreck)
        }
        return result
    }

    /// The jump waiting after the team left a wreck square this step.
    @discardableResult
    public mutating func resolveWreckJump(dice: inout some Dice) -> WreckJumpResult {
        guard var phase = currentPhase, let square = phase.pendingJump else { return .none }
        phase.pendingJump = nil
        stage = .moving(phase)
        let result = runOverWreck(index(of: phase.faction), extra: jumpModifier(at: square), dice: &dice)
        if currentPhase?.faction == phase.faction { finishIfDone() }
        return result
    }
}

extension Race {
    /// 15.1, 16.1. A team held by a dead horse stays where it is, out of the race.
    mutating func becomeRunaway(_ i: Int, emptyCar: Bool = false) {
        guard !chariots[i].stats.team.hasDeadHorse else { return }
        let dragging = chariots[i].stats.driver.hitsLeft > 0
        chariots[i].status = .runaway
        chariots[i].dragging = dragging
        chariots[i].emptyCar = emptyCar ? true : nil
        if !dragging, !emptyCar { chariots[i].car = chariots[i].team }
        chariots[i].pendingDrag = DragCheck(cutLoose: dragging, moved: false, turn: turn, trail: [], flippedAt: chariots[i].car)
        events.append(.ranAway(chariots[i].faction, dragging: dragging, emptyCar: emptyCar))
    }

    /// 15.2.2: always at full team speed, with no driver to add a modifier.
    public func runawaySpeed(_ faction: Faction) -> Int { chariot(faction).stats.team.speed }

    /// 15.2: drawn like a chariot and moved at once; the owner only starts it.
    mutating func runawayPhase(_ i: Int, dice: inout some Dice) {
        let faction = chariots[i].faction
        landedOn.remove(faction)
        var bolt = Optional(dice)
        let moved = runaway(i, mfs: runawaySpeed(faction), dice: &bolt)
        dice = bolt!
        settleCarCheck(i, dice: &dice)
        if moved > 0, chariots[i].dragging == true { dragDamage(i, dice: &dice) }
        if chariots[i].status == .finished, chariots[i].dragging != true {
            chariots[i].status = .flipped
            chariots[i].finishRemaining = nil
        }
        endPhase(faction)
    }

    /// 15.2.1: straight on, swerving only round what is in the way. Ruling: with no swerve, a team
    /// runs over a wreck (there is no car to flip) but stops behind a chariot. Returns the MFs used.
    @discardableResult
    mutating func runaway(_ i: Int, mfs: Int, speed: Int? = nil) -> Int {
        var none: SeededDice? = nil
        return runaway(i, mfs: mfs, speed: speed, dice: &none)
    }

    /// `speed`: the phase's whole speed, for the empty car's corner checks (16.7).
    @discardableResult
    mutating func runaway<D: Dice>(_ i: Int, mfs: Int, speed: Int? = nil, dice: inout D?) -> Int {
        let faction = chariots[i].faction
        var left = mfs
        var checked: Int?
        bolt(i, dice: &dice)
        while left > 0, chariots[i].status == .runaway {
            guard let (action, team) = runawayStep(chariots[i], budget: left) else { break }
            left -= action.cost
            let car = chariots[i].trailing ? (runawayCar(behind: track.square(team), from: chariots[i]) ?? chariots[i].team) : team
            chariots[i].team = team
            chariots[i].car = car
            chariots[i].pendingDrag?.trail?.append(car)
            events.append(.moved(faction, action, team: team, car: car))
            _ = runDown(at: team, by: faction)
            // Ruling (16.6, 16.7): with no driver at the reins, the empty car is wrecked on it.
            if chariots[i].emptyCar == true, wreck(at: car) != nil { wreckEmptyCar(i) }
            if chariots[i].dragging == true, wreck(at: car) != nil {
                // 16.6
                killDriver(i, overWreck: true)
            }
            if chariots[i].emptyCar == true { noteCarStrain(i, speed: speed ?? mfs, checked: &checked) }
            if chariots[i].wrongWay != true { passedMarker(i, remaining: left) }
            bolt(i, dice: &dice)
        }
        if chariots[i].status == .finished { chariots[i].finishRemaining = left }
        return mfs - left
    }

    private func runawayStep(_ c: RaceChariot, budget: Int) -> (MoveAction, SquareID)? {
        let clear = { (id: SquareID) in !self.isOccupied(id, ignoring: c.faction) && self.wreck(at: id) == nil }
        let wrongWay = c.wrongWay == true
        let ahead = wrongWay ? track.square(c.team).previous! : track.square(c.team).next
        if clear(ahead) { return (.forward, ahead) }
        let chariotAhead = isOccupied(ahead, ignoring: c.faction)
        for side in [Track.Side.outside, .inside] {
            let action: MoveAction = chariotAhead ? .sideslip(side) : .laneChange(side)
            guard action.cost <= budget else { continue }
            let target = wrongWay
                ? track.beside(chariotAhead ? c.team : ahead, side: side).first
                : chariotAhead ? sideslipTarget(from: c.team, side: side) : track.laneChangeTarget(from: c.team, side: side)
            guard let target, clear(target.id) else { continue }
            if c.trailing, let car = runawayCar(behind: target, from: c), isOccupied(car, ignoring: c.faction) { continue }
            return (action, target.id)
        }
        return chariotAhead ? nil : (.forward, ahead)
    }

    /// Nowhere to run on to, counting only the chariots in this race. A team yet to roll for bolting may still turn off.
    func shutsIn(_ c: RaceChariot) -> Bool {
        if track.square(c.team).coincident != nil, c.boltRolled != true { return false }
        return runawayStep(c, budget: c.bestRun) == nil
    }

    private func runawayCar(behind target: Square, from c: RaceChariot) -> SquareID? {
        c.wrongWay == true ? target.next : carSquare(behind: target, from: c)
    }

    /// 28.4: rolled on entering the crossing, turning the team onto the other leg on a 1 (left)
    /// or 6 (right). Ruling: a team that reaches it finishing a flipped chariot's move, with no
    /// dice to hand, rolls at the start of its own next move.
    mutating func bolt<D: Dice>(_ i: Int, dice: inout D?) {
        let c = chariots[i]
        guard c.status == .runaway, let twin = track.square(c.team).coincident else {
            chariots[i].boltRolled = nil
            return
        }
        guard c.boltRolled != true, dice != nil else { return }
        chariots[i].boltRolled = true
        let roll = roll(1, &dice!)
        let left: Bool? = roll == 1 ? true : roll == 6 ? false : nil
        if let left {
            let here = Self.centre(track.square(c.team))
            let ahead = Self.centre(track.square(c.wrongWay == true ? track.square(c.team).previous! : track.square(c.team).next))
            let h = Point(ahead.x - here.x, ahead.y - here.y)
            // Board y runs down the screen, so left of (x, y) is (y, −x).
            let turn = left ? Point(h.y, -h.x) : Point(-h.y, h.x)
            let along = Self.centre(track.square(track.square(twin).next))
            let twinHere = Self.centre(track.square(twin))
            let wrongWay = (along.x - twinHere.x) * turn.x + (along.y - twinHere.y) * turn.y < 0
            chariots[i].team = twin
            chariots[i].wrongWay = wrongWay ? true : nil
            if !c.trailing { chariots[i].car = twin }
        }
        events.append(.bolted(c.faction, roll: roll, left: left, team: chariots[i].team, car: chariots[i].car))
    }

    private static func centre(_ square: Square) -> Point { FigureEightTrackBuilder.centre(square.shape) }

    /// 16.2, then 16.3 for the phase the chariot flipped in.
    mutating func settleDrag(_ i: Int, dice: inout some Dice) {
        guard let check = chariots[i].pendingDrag else { return }
        chariots[i].pendingDrag = nil
        guard chariots[i].dragging == true else { return }
        if check.cutLoose, !chariots[i].stats.driver.hasKnife {
            events.append(.noKnife(chariots[i].faction))
        } else if check.cutLoose {
            let roll = roll(2, &dice)
            let total = roll - chariots[i].stats.driver.currentModifier
            let freed = total <= chariots[i].stats.driver.hitsLeft
            events.append(.cutLoose(chariots[i].faction, roll: roll, total: total, freed: freed))
            if freed {
                // 16.2: dragged as far as the adjusted roll, but no further than the team went.
                let trail = check.trail ?? []
                let square = min(total, trail.count) > 0 ? trail[min(total, trail.count) - 1] : check.flippedAt ?? chariots[i].car
                release(i)
                if chariots[i].stats.driver.hitsLeft > 0 {
                    footDrivers.append(FootDriver(faction: chariots[i].faction, square: square, movesFrom: (check.turn ?? turn) + 1))
                    events.append(.onFoot(chariots[i].faction, square: square))
                }
                return
            }
        }
        if check.moved { dragDamage(i, dice: &dice) }
    }

    /// 16.3: half a die of hits, rounded up.
    mutating func dragDamage(_ i: Int, dice: inout some Dice) {
        let roll = roll(1, &dice)
        // 27.9.5: a third in mud.
        let hits = weather?.mud == true ? (roll + 2) / 3 : (roll + 1) / 2
        events.append(.dragged(chariots[i].faction, roll: roll, hits: hits))
        for _ in 0..<hits where chariots[i].dragging == true {
            _ = wound(i)
            if chariots[i].stats.driver.hitsLeft <= 0 { killDriver(i, overWreck: false) }
        }
    }

    mutating func killDriver(_ i: Int, overWreck: Bool) {
        if overWreck { chariots[i].stats.driver.hitsTaken = chariots[i].stats.driver.hits }
        events.append(.driverKilled(chariots[i].faction, overWreck: overWreck))
        release(i)
        if chariots[i].status == .finished {
            // 16.4: a driver must live through the turn he finishes in to place.
            chariots[i].status = .flipped
            chariots[i].finishRemaining = nil
        }
    }

    private mutating func release(_ i: Int) {
        chariots[i].dragging = false
        if chariots[i].emptyCar != true { chariots[i].car = chariots[i].team }
    }

    /// 16.7, 7.2: as for a chariot, against the lowest safe speed entered and not yet checked.
    mutating func noteCarStrain(_ i: Int, speed: Int, checked: inout Int?) {
        let c = chariots[i]
        let corner = [c.team, c.car].map(track.square).filter { $0.safeSpeed != nil }
        guard let square = corner.min(by: { $0.safeSpeed! < $1.safeSpeed! }), let safe = safeSpeed(square),
              speed > safe, safe < (checked ?? .max) else { return }
        checked = safe
        let points = speed - safe
        if (c.pendingCarCheck?.points ?? 0) < points {
            chariots[i].pendingCarCheck = StrainCheck(square: square.id, points: points, enduranceLost: 0,
                                                      detail: strainDetail(square, safe: safe, speed: speed, phase: nil))
        }
    }

    /// 16.7: three dice at CDM 0 on the Corner Strain Chart. Ruling: only a flip counts, as
    /// there is no driver to jostle or car to slide; the roll waits for the move to end.
    mutating func settleCarCheck(_ i: Int, dice: inout some Dice) {
        guard let check = chariots[i].pendingCarCheck else { return }
        chariots[i].pendingCarCheck = nil
        // A team that finished or left the track took the car with it.
        guard chariots[i].emptyCar == true, chariots[i].status == .runaway else { return }
        let roll = roll(3, &dice)
        let row = CornerStrainChart.row(roll: roll, modifier: 0)
        let flipped = CornerStrainChart.result(row: row, points: check.points) == .flip
        var detail = check.detail
        detail?.modifier = 0
        events.append(.cornerStrain(chariots[i].faction, square: check.square, points: check.points, enduranceLost: 0,
                                    roll: roll, result: flipped ? .flip : CornerStrainResult.none, row: row, detail: detail))
        if flipped { wreckEmptyCar(i) }
    }

    /// The car falls as a wreck (12); a driver still dragged stays where it was, behind the team.
    mutating func wreckEmptyCar(_ i: Int) {
        guard chariots[i].emptyCar == true else { return }
        chariots[i].emptyCar = nil
        chariots[i].pendingCarCheck = nil
        events.append(.carWrecked(chariots[i].faction))
        fallingWrecks.append(Wreck(faction: chariots[i].faction, square: chariots[i].car))
        if chariots[i].dragging != true { chariots[i].car = chariots[i].team }
    }
}

extension Race {
    /// 17.4: every driver on foot in the square the team enters is killed. Returns true if any was.
    mutating func runDown(at square: SquareID, by faction: Faction) -> Bool {
        let cell = track.cell(square)
        let hit = footDrivers.filter { track.cell($0.square) == cell }
        guard !hit.isEmpty else { return false }
        footDrivers.removeAll { track.cell($0.square) == cell }
        for d in hit {
            if let i = chariots.firstIndex(where: { $0.faction == d.faction }) {
                chariots[i].stats.driver.hitsTaken = chariots[i].stats.driver.hits
            }
            events.append(.ranDown(faction, driver: d.faction))
        }
        return true
    }

    /// 17.4: a die of MFs lost this phase; what can't come off now comes off the next turn's speed.
    mutating func resolveRunDown(dice: inout some Dice) {
        guard var phase = currentPhase, phase.pendingRunDown == true else { return }
        phase.pendingRunDown = nil
        let roll = roll(1, &dice)
        let now = min(roll, phase.remaining)
        phase.remaining -= now
        stage = .moving(phase)
        chariots[index(of: phase.faction)].next.speedLoss += roll - now
        events.append(.runDownLoss(phase.faction, roll: roll, now: now))
        finishIfDone()
    }

    /// 17.2, 17.3. Ruling: a driver on foot always runs for the nearer wall, then on along it
    /// (never back), trying to climb at each wall square he reaches.
    mutating func runForCover(endOfTurn: Int, dice: inout some Dice) {
        var still: [FootDriver] = []
        for var d in footDrivers {
            guard endOfTurn >= d.movesFrom else {
                still.append(d)
                continue
            }
            let hitsLeft = chariots[index(of: d.faction)].stats.driver.hitsLeft
            // 27.9.6: one square per three hits in mud.
            var steps = weather?.mud == true ? (hitsLeft + 2) / 3 : (hitsLeft + 1) / 2
            var path: [SquareID] = []
            var climbs: [RaceEvent] = []
            var escaped = false
            let lane = track.square(d.square).lane
            let start: Track.Side = lane - 1 <= track.laneCount - lane ? .inside : .outside
            // The same wall stays on the same hand where the lane numbering flips (rulings 28).
            let wallOnLeft = track.isLeft(start, at: d.square)
            while steps > 0, !escaped {
                steps -= 1
                let side: Track.Side = track.isLeft(.inside, at: d.square) == wallOnLeft ? .inside : .outside
                if isWall(track.square(d.square), side) {
                    d.square = track.square(d.square).next
                    path.append(d.square)
                    let roll = roll(1, &dice)
                    escaped = roll % 2 == 0
                    climbs.append(.climbedWall(d.faction, roll: roll, escaped: escaped))
                } else {
                    let here = track.square(d.square)
                    let beside = track.beside(d.square, side: side)
                    guard let next = beside.first(where: { $0.span.contains(here.span.mid) }) ?? beside.first else { break }
                    d.square = next.id
                    path.append(d.square)
                }
            }
            if !path.isEmpty { events.append(.ranForCover(d.faction, path: path)) }
            events += climbs
            if !escaped { still.append(d) }
        }
        footDrivers = still
    }
}

extension Race {
    /// 16.5: a team on the dragged driver's square rams him; wheel damage comes off him doubled.
    mutating func ramDraggedDriver(_ ai: Int, _ di: Int, dice: inout some Dice) {
        let roll = roll(2, &dice)
        let points = WheelDamageChart.points(roll: roll)
        events.append(.draggedRam(chariots[di].faction, roll: roll, points: points))
        for _ in 0..<(2 * points) where chariots[di].dragging == true {
            _ = wound(di)
            if chariots[di].stats.driver.hitsLeft <= 0 { killDriver(di, overWreck: false) }
        }
    }

    /// 15.2.5: a runaway team with a dead horse stops for good and is a wreck from then on.
    /// Ruling: a driver still tied to it is cut free and left on foot.
    mutating func runawayDown(_ i: Int) {
        guard chariots[i].status == .runaway, chariots[i].stats.team.hasDeadHorse else { return }
        let faction = chariots[i].faction
        chariots[i].status = .flipped
        wrecks.append(Wreck(faction: faction, square: chariots[i].team, jumpModifier: 3))
        events.append(.teamDown(faction))
        if chariots[i].emptyCar == true {
            // Ruling (16.7): the empty car stops with its team, a wreck like any other.
            chariots[i].emptyCar = nil
            chariots[i].pendingCarCheck = nil
            wrecks.append(Wreck(faction: faction, square: chariots[i].car))
        }
        if chariots[i].dragging == true {
            let square = chariots[i].car
            chariots[i].dragging = false
            chariots[i].car = chariots[i].team
            footDrivers.append(FootDriver(faction: faction, square: square, movesFrom: turn + 1))
            events.append(.onFoot(faction, square: square))
        }
    }
}

extension Race {
    /// 12.4: brake or evade as against any ram, against 2 dice with no modifier.
    mutating func defendWreck(_ defence: Defence, horse: Int?, dice: inout some Dice) throws {
        guard let attack = pendingWreckRam else { throw Failure.wrongStage }
        guard defenceOptions().contains(defence) else { throw Failure.cannotDefend }
        pendingWreckRam = nil
        let di = index(of: attack.defender)
        var avoided = false
        if defence == .hold {
            events.append(.defended(attack.defender, .hold, attackerTotal: nil, defenderTotal: nil, succeeded: false))
        } else {
            let at = roll(2, &dice)
            let dt = roll(2, &dice) + defenceModifier(di)
            avoided = dt >= at
            events.append(.defended(attack.defender, defence, attackerTotal: at, defenderTotal: dt, succeeded: avoided))
            if avoided {
                if defence == .brake { brakeBack(di) } else if let side = evadeSide(chariots[di], attack) { evade(di, side: side, dice: &dice) }
            }
        }
        if !avoided { resolve(attack, horse: horse, dice: &dice) }
        landFallingWrecks(dice: &dice)
        startTurnIfReady(dice: &dice)
    }

    /// 12.4: the wreck to jump at the start of its move: the one that fell on it, or the one it dodged onto.
    /// A falling wreck is a car, never a carcass, so a car wreck under it comes first; then the last one down.
    func wreckUnderfoot(_ c: RaceChariot) -> SquareID? {
        let under = wrecks.filter { Set([c.team, c.car].map(track.cell)).contains(track.cell($0.square)) }
        return (under.last { $0.carcass != true } ?? under.last)?.square
    }
}
