import Foundation
import Testing
@testable import RaceEngine

/// Eight bots from setup to the finish; a bot that cannot act throws `BotStuck`.
private func botRace(_ track: Track, kinds: [BotKind], ruleset: Ruleset = .standard,
                     optionals: Set<OptionalRule> = [], seed: UInt64) throws -> Race {
    var dice = SeededDice(seed: seed)
    let players = kinds.indices.map { "bot\($0)" }
    var setup = try RaceSetup(track: track, players: players, share: .oneEach,
                              detailed: optionals.contains(.detailedSpec), dice: &dice)
    for e in setup.entrants {
        let kind = kinds[players.firstIndex(of: e.owner)!]
        try setup.submit(kind.driver.prepare(setup, for: e.faction), for: e.faction, by: e.owner)
    }
    setup.revealIfComplete(dice: &dice)
    var race = Race(setup: setup, track: track)
    race.ruleset = ruleset
    race.optionals = optionals
    let bots = Dictionary(uniqueKeysWithValues: race.chariots.map {
        ($0.faction, kinds[players.firstIndex(of: $0.owner)!].driver)
    })
    try race.play(bots: bots, dice: &dice, limit: 20_000)
    return race
}

@Suite struct BotTests {
    @Test(arguments: [UInt64(1), 2, 3, 4, 5])
    func everyPresetFinishesTheOval(seed: UInt64) throws {
        let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: seed)
        #expect(race.stage == .over)
    }

    @Test(arguments: [UInt64(6), 7, 8])
    func advancedRacesWithEveryOptionFinish(seed: UInt64) throws {
        let race = try botRace(Tracks.oval, kinds: BotKind.presets + [.holding, .coasting, .steady, .veteran],
                               ruleset: .advanced, optionals: Set(OptionalRule.allCases), seed: seed)
        #expect(race.stage == .over)
    }

    @Test func snapshotsMatchTheTableAfterEachMove() throws {
        let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: 11)
        let ends = race.events.indices.filter { if case .phaseEnded = race.events[$0] { true } else { false } }.map { $0 + 1 }
        #expect(race.snapshots.first?.at == 0)
        #expect(race.snapshots.dropFirst().allSatisfy { ends.contains($0.at) })
        var table: [Faction: RosterRow] = [:]
        for row in race.snapshots.flatMap(\.rows) { table[row.faction] = row }
        #expect(race.chariots.allSatisfy { table[$0.faction] == RosterRow($0) })
        let saved = try JSONEncoder().encode(race)
        #expect(try JSONDecoder().decode(Race.self, from: saved).snapshots == race.snapshots)
    }

    @Test(arguments: [UInt64(1), 6, 11])
    func recapTellsTheRace(seed: UInt64) throws {
        let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, ruleset: seed == 6 ? .advanced : .standard, seed: seed)
        let recap = race.recap
        #expect(recap.leaders.map(\.turn) == Array(1...race.turn))
        #expect(recap.leaders.last?.leader == race.standings.first)
        let flips = race.events.filter { if case .flipped = $0 { true } else { false } }.count
        #expect(recap.wrecks.count == flips)
        #expect(recap.hits.count <= 3)
        #expect(zip(recap.hits, recap.hits.dropFirst()).allSatisfy { $0.score >= $1.score })
        #expect(recap.fastest.map { $0.mfs > 0 } ?? false)
        // The results page's position chart: every turn, every chariot once, the winner first at the end.
        #expect(recap.order.map(\.turn) == Array(1...race.turn))
        #expect(recap.order.allSatisfy { Set($0.running + $0.out) == Set(race.lineUp.keys) && $0.running.count + $0.out.count == race.lineUp.count })
        #expect(Array(recap.order.last!.running.prefix(race.standings.count)) == race.standings)
        #expect(recap.tallies.map(\.faction) == race.lineUp.keys.sorted())
        #expect(recap.tallies.map(\.landed).reduce(0, +) >= recap.hits.count)
        #expect(recap.tallies.allSatisfy { $0.landed <= $0.attacks })
        let saved = try JSONEncoder().encode(recap)
        #expect(try JSONDecoder().decode(RaceRecap.self, from: saved) == recap)
    }

    /// The recap's order after each turn, against the table's own corner counts. It never reads the draw, and a tie is no lead change.
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6, 7, 8], [Tracks.oval, Tracks.figureEight])
    func recapRanksEachTurnByMFsToFinish(seed: UInt64, track: Track) throws {
        let race = try botRace(track, kinds: BotKind.presets + BotKind.presets, ruleset: .advanced, seed: seed)
        let recap = race.recap
        var team = race.lineUp.mapValues(\.team), turns = recap.order.makeIterator(), ahead: Faction?
        for (i, event) in race.events.enumerated() {
            switch event {
            case .turnStarted(let turn, _):
                if turn > 1 {
                    let next = turns.next()
                    let ended = try #require(next)
                    var corners: [Faction: Int] = [:]
                    for row in race.snapshots.filter({ $0.at <= i }).flatMap(\.rows) { corners[row.faction] = row.cornersEntered }
                    let key = { (f: Faction) in (track.mfToFinish(from: team[f]!, cornersEntered: corners[f]!), track.square(team[f]!).lane) }
                    let ranked = ended.running.sorted { key($0) < key($1) }
                    #expect(ended.running == ranked, "turn \(ended.turn)")
                    let leader = try #require(recap.leaders.first { $0.turn == ended.turn }?.leader)
                    #expect(key(leader).0 == key(ranked[0]).0)
                    if let ahead, ahead != leader, ranked.contains(ahead) { #expect(key(ahead).0 > key(leader).0, "turn \(ended.turn)") }
                    ahead = leader
                }
            case .moved(let f, _, let to, _), .forcedSideslip(let f, let to, _), .braked(let f, let to, _), .evaded(let f, let to, _),
                 .swerved(let f, let to, _):
                team[f] = to
            default: break
            }
        }
    }

    @Test(arguments: [UInt64(9), 10])
    func figureEightFinishes(seed: UInt64) throws {
        let race = try botRace(Tracks.figureEight, kinds: BotKind.presets + BotKind.presets, ruleset: .advanced, seed: seed)
        #expect(race.stage == .over)
    }

    /// 10.1, 10.2: dolphin, egg, dolphin, egg, dolphin, then the last egg with the final turn,
    /// and nothing left on the spina at the end.
    @Test(arguments: [(UInt64(1), false), (2, false), (3, false), (4, false), (5, false), (9, true), (10, true)])
    func lapMarkersComeDownInOrder(seed: UInt64, figureEight: Bool) throws {
        let track = figureEight ? Tracks.figureEight : Tracks.oval
        let race = try botRace(track, kinds: BotKind.presets + BotKind.presets, ruleset: figureEight ? .advanced : .standard, seed: seed)
        var removed: [(faction: Faction, egg: Bool, eggs: Int, dolphins: Int)] = []
        var finalTurnAt: Int?
        for (i, e) in race.events.enumerated() {
            if case let .markerRemoved(f, egg, eggs, dolphins) = e { removed.append((f, egg, eggs, dolphins)) }
            if case .finalTurn = e { finalTurnAt = i }
        }
        #expect(removed.map(\.egg) == [false, true, false, true, false, true])
        #expect(removed.map(\.eggs) == [3, 2, 2, 1, 1, 0])
        #expect(removed.map(\.dolphins) == [2, 2, 1, 1, 0, 0])
        #expect(race.markers.eggs == 0 && race.markers.dolphins == 0)
        #expect(finalTurnAt != nil && race.finalTurn != nil)
        // The last egg goes to the first finisher (10.2).
        #expect(removed.last.map { race.standings.contains($0.faction) } == true)
        #expect(race.chariots.allSatisfy { $0.cornersEntered <= LapMarkers.total })
    }

    @Test func daredevilsMostlySurvive() throws {
        var flipped = 0, entered = 0
        for seed in UInt64(100)..<108 {
            let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: seed)
            let devils = race.chariots.filter { ["bot3", "bot7"].contains($0.owner) }
            entered += devils.count
            flipped += devils.filter { $0.status != .racing && $0.status != .finished }.count
        }
        // Veterans now lash Daredevils into corners; the 200-race probe still has them wrecking about one race in eight.
        #expect(flipped * 3 <= entered)
    }

    @Test func presetBuildsAreLegal() {
        for kind in BotKind.presets {
            let bot = kind.driver as? StyleBot
            #expect(bot?.spec.isValid == true, "\(kind)")
            #expect(bot?.build.isValid == true, "\(kind)")
        }
    }

    @Test func veteransLashTeamsIntoCorners() throws {
        var lashes = 0
        for seed in UInt64(1)...5 {
            let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: seed)
            let veterans = Set(race.chariots.filter { ["bot2", "bot6"].contains($0.owner) }.map(\.faction))
            lashes += race.events.filter {
                if case .attacked(let a) = $0 { veterans.contains(a.attacker) && a.kind == .lash && a.target == .team } else { false }
            }.count
        }
        #expect(lashes > 0)
    }

    @Test func allButDaredevilSlowForAMuddyCorner() {
        let team = Tracks.oval.squares(lane: 4, segment: "home").last!.id
        let red = RaceChariot(faction: .red, owner: "p",
                              stats: Chariot(faction: .red, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                             team: Team(speeds: [8, 8, 8, 8], endurance: 60)),
                              team: team, car: Tracks.oval.square(team).previous!)
        var race = Race(track: Tracks.oval, chariots: [red], turn: 3)
        race.ruleset = .advanced
        race.optionals = [.weather]
        func speed(_ kind: BotKind, _ weather: Weather) -> Int {
            race.weather = weather
            return kind.driver.turnSpeed(race, for: .red).speed
        }
        let dry = Weather(), rain = Weather(raining: true), mud = Weather(raining: true, mud: true)
        // Lane 4 is safe at 15, or 12 in mud.
        #expect([dry, rain, mud].map { speed(.steady, $0) } == [13, 12, 9])
        for kind in [BotKind.brawler, .veteran] { #expect([dry, rain, mud].map { speed(kind, $0) } == [17, 15, 12], "\(kind)") }
        #expect([dry, rain, mud].map { speed(.daredevil, $0) } == [18, 18, 18])
    }

    @Test func aRougherRollShrinksTheRiskTaken() {
        #expect(StyleBot.tolerated(3, modifier: 1, rougher: 0) == 3)
        #expect(StyleBot.tolerated(3, modifier: 1, rougher: 1) == 2)
        #expect(StyleBot.tolerated(2, modifier: 0, rougher: 4) == 0)
    }

    /// Alone, since a chariot in its way can leave it only braking or a small strain.
    @Test(arguments: [UInt64(11), 12, 13])
    func steadyNeverStrainsBeforeItsLastTwoMoves(seed: UInt64) throws {
        let race = try botRace(Tracks.oval, kinds: [.steady], seed: seed)
        #expect(race.stage == .over)
        // It judges the end two turns off, and can be a turn early.
        let ending = race.events.lastIndex { if case .turnStarted(race.turn - 2, _) = $0 { true } else { false } }!
        #expect(!race.events[..<ending].contains { if case .cornerStrain = $0 { true } else { false } })
    }
}

@Suite struct BlockedBotTests {
    private let track = Tracks.figureEight

    private func stats(_ f: Faction, speeds: [Int], endurance: Int, fatigue: Int = 0, whip: Bool = true) -> Chariot {
        var s = Chariot(faction: f, driver: Driver(modifier: 0, hits: 4), car: Car(type: .normal), team: Team(speeds: speeds, endurance: endurance))
        s.team.fatigue = fatigue
        s.driver.hasWhip = whip
        return s
    }

    /// Green can write 3, one sideslip: lanes 1 and 2 are shut by chariots that never move again, lane 3 by a wreck.
    private func boxedIn(endurance: Int = 5, whip: Bool = true) -> Race {
        var purple = RaceChariot(faction: .purple, owner: "purple", stats: stats(.purple, speeds: [7, 3], endurance: 0, fatigue: 40), team: 1056, car: 1055)
        purple.exhausted = true
        var white = RaceChariot(faction: .white, owner: "white", stats: stats(.white, speeds: [2], endurance: 0), team: 728, car: 727)
        white.exhausted = true
        white.status = .runaway
        white.dragging = true
        white.boltRolled = true
        let green = RaceChariot(faction: .green, owner: "green", stats: stats(.green, speeds: [2, 1], endurance: endurance, whip: whip), team: 1054, car: 1053)
        var race = Race(track: track, chariots: [green, purple, white], turn: 27)
        race.ruleset = .advanced
        race.wrecks = [Wreck(faction: .purple, square: 867)]
        return race
    }

    private func play(_ race: inout Race, _ kind: BotKind, seed: UInt64) throws {
        var dice = SeededDice(seed: seed)
        try race.play(bots: [.green: kind.driver, .purple: BotKind.steady.driver, .white: BotKind.steady.driver], dice: &dice, limit: 3000)
    }

    @Test(arguments: BotKind.allCases)
    func aBoxedInBotDoesNotSlideForever(kind: BotKind) throws {
        for seed in UInt64(1)...10 {
            var race = boxedIn()
            try play(&race, kind, seed: seed)
            #expect(race.stage == .over, "\(kind) seed \(seed) turn \(race.turn)")
        }
    }

    @Test func aWhipCarriesItOverTheWreck() throws {
        let out = try (UInt64(1)...20).filter { seed in
            var race = boxedIn(endurance: 20)
            try play(&race, .daredevil, seed: seed)
            return race.events.contains { if case .moved(.green, .forward, _, _) = $0 { true } else { false } }
        }
        #expect(out.count >= 15)
    }

    @Test func aBotWithNoSpeedLeftWhipsWhateverItsReserve() {
        var race = boxedIn(endurance: 1)
        race.chariots[0].stats.team.horses = [Horse(speed: 1)]
        race.chariots[0].stats.team.weather = 2
        #expect(race.chariot(.green).stats.maximumTurnSpeed == 0)
        for kind in [BotKind.veteran, .daredevil, .brawler] {
            #expect(kind.driver.turnSpeed(race, for: .green).strain, "\(kind)")
        }
        #expect(!BotKind.steady.driver.turnSpeed(race, for: .green).strain)
    }

    @Test func aTimedOutChariotNeverSlidesBackOntoASquareThisPhase() throws {
        var race = boxedIn(endurance: 30)
        race.chariots[0].stats.team.horses = [Horse(speed: 7), Horse(speed: 7)]
        var black = RaceChariot(faction: .black, owner: "black", stats: stats(.black, speeds: [2], endurance: 0, fatigue: 40), team: 782, car: 781)
        black.exhausted = true
        race.chariots.append(black)
        var dice = SeededDice(seed: 1)
        let stand = BotKind.onTimeout(nil, byTheBook: true)
        try race.play(bots: [.green: stand, .purple: BotKind.steady.driver, .white: BotKind.steady.driver, .black: BotKind.steady.driver],
                      dice: &dice, limit: 40)
        var here: SquareID = 1054, been: [SquareID] = [], slides = 0
        for event in race.events {
            switch event {
            case .turnStarted: been = [here]
            case .moved(.green, let action, let team, _):
                if case .sideslip = action { slides += 1; #expect(!been.contains(team), "back onto \(team)") }
                been.append(team)
                here = team
            default: continue
            }
        }
        #expect(slides > 0)
    }

    @Test func slidingBackAndForthForTwoTurnsIsNotARut() throws {
        var race = boxedIn()
        let slides: [RaceEvent] = [.moved(.green, .sideslip(.outside), team: 918, car: 917), .moved(.green, .sideslip(.inside), team: 1054, car: 1053)]
        race.events = [.moved(.green, .forward, team: 1054, car: 1053)]
        for turn in 28...31 { race.events += [.turnStarted(turn: turn, order: []), slides[turn % 2]] }
        #expect(race.circled(by: .green) == nil)
        for turn in 32...33 { race.events += [.turnStarted(turn: turn, order: []), slides[turn % 2]] }
        #expect(race.circled(by: .green) == [918, 1054])
        race.events.append(.moved(.green, .forward, team: 1054, car: 1053))
        #expect(race.circled(by: .green) == nil)
    }
}

@Suite struct LastHorseTests {
    @Test(arguments: [Ruleset.standard, .advanced])
    func cuttingTheLastHorseFreeEndsTheRace(ruleset: Ruleset) throws {
        let oval = Tracks.oval
        let team = oval.squares(lane: 2, segment: "back")[3].id
        var stats = Chariot(faction: .red, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                            team: Team(speeds: [4], endurance: 20))
        stats.team.horses[0].damage = 4
        let c = RaceChariot(faction: .red, owner: "p", stats: stats, team: team, car: oval.square(team).previous!)
        var race = Race(track: oval, chariots: [c], turn: 2)
        race.ruleset = ruleset
        try race.submitTurnSpeed(0, for: .red, by: "p")
        var dice = ScriptedDice([1, 1])
        race.startTurnIfReady(dice: &dice)
        try race.beginMove(strain: false, dice: &dice)
        #expect(race.chariot(.red).status == .flipped)
        #expect(race.events.contains(.flipped(.red, .noHorses)))
        #expect(race.wrecks.contains { $0.square == c.car } == (ruleset == .advanced))
    }
}

@Suite struct BotSpeedTests {
    private func inTurnOne(modifier: Int, segment: String = "turn1") -> Race {
        let team = Tracks.oval.squares(lane: 1, segment: segment)[2].id
        let red = RaceChariot(faction: .red, owner: "p",
                              stats: Chariot(faction: .red, driver: Driver(modifier: modifier, hits: 7), car: Car(type: .light),
                                             team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
                              team: team, car: Tracks.oval.square(team).previous!)
        return Race(track: Tracks.oval, chariots: [red], turn: 2)
    }

    /// Over the safe speed it would only have to brake the excess.
    @Test func aBarredBotWritesNoMoreThanTheBendsSafeSpeed() {
        #expect(BotKind.daredevil.driver.turnSpeed(inTurnOne(modifier: 0), for: .red).speed == 11)
        #expect(BotKind.daredevil.driver.turnSpeed(inTurnOne(modifier: -1), for: .red).speed == 8)
    }

    @Test(arguments: BotKind.allCases)
    func aBotCrossesTheLineWithMFsToSpare(_ kind: BotKind) throws {
        let team = Tracks.oval.squares(lane: 4, segment: "back")[31].id
        var red = RaceChariot(faction: .red, owner: "p",
                              stats: Chariot(faction: .red, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                             team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
                              team: team, car: Tracks.oval.square(team).previous!)
        red.cornersEntered = LapMarkers.total - 1
        red.lastSpeed = 12
        var markers = LapMarkers()
        (markers.dolphins, markers.eggs) = (0, 1)
        var race = Race(track: Tracks.oval, chariots: [red], turn: 2, markers: markers)
        var dice = SeededDice(seed: 1)
        try race.play(bots: [.red: kind.driver], dice: &dice)
        let moves = race.events.compactMap { if case .moved(_, let action, _, _) = $0 { action } else { nil } }
        #expect(moves == [.forward, .forward, .forward])
        #expect(race.chariot(.red).status == .finished && race.finalTurn == 2)
        #expect(try #require(race.chariot(.red).finishRemaining) > 0)
    }

    @Test(arguments: BotKind.presets)
    func theCornerPastTheLineDoesNotSlowABot(_ kind: BotKind) {
        // Lane 1 is safe at 8; the team can write 18.
        func speed(cornersEntered: Int) -> Int {
            let team = Tracks.oval.squares(lane: 1, segment: "back")[28].id
            var red = RaceChariot(faction: .red, owner: "p",
                                  stats: Chariot(faction: .red, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                                 team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
                                  team: team, car: Tracks.oval.square(team).previous!)
            red.cornersEntered = cornersEntered
            return kind.driver.turnSpeed(Race(track: Tracks.oval, chariots: [red], turn: 2), for: .red).speed
        }
        #expect(speed(cornersEntered: LapMarkers.total - 1) == 18)
        #expect(speed(cornersEntered: 1) < 12)
    }

    @Test func aTimeoutRepeatsAWrittenZeroButAWalkAwayDoesNot() throws {
        let team = Tracks.oval.squares(lane: 4, segment: "home")[2].id
        let red = RaceChariot(faction: .red, owner: "p",
                              stats: Chariot(faction: .red, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                             team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
                              team: team, car: Tracks.oval.square(team).previous!)
        var race = Race(track: Tracks.oval, chariots: [red], turn: 2)
        #expect(BotKind.onTimeout(nil, byTheBook: true).turnSpeed(race, for: .red).speed > 0)
        try race.submitTurnSpeed(0, for: .red, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([])
        try race.beginMove(strain: false, dice: &dice)
        try race.commit([], dice: &dice)
        #expect(race.turn == 3)
        #expect(BotKind.onTimeout(nil, byTheBook: true).turnSpeed(race, for: .red).speed == 0)
        #expect(BotKind.onTimeout(nil, byTheBook: false).turnSpeed(race, for: .red).speed == 0)
        #expect(BotKind.book.driver.turnSpeed(race, for: .red).speed > 0)
        #expect(BotKind.holding.driver.turnSpeed(race, for: .red).speed > 0)
    }

    @Test func byTheBookRepeatsTheWrittenSpeedNotTheMFsUsed() throws {
        let team = Tracks.oval.squares(lane: 4, segment: "home")[2].id
        let red = RaceChariot(faction: .red, owner: "p",
                              stats: Chariot(faction: .red, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                             team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
                              team: team, car: Tracks.oval.square(team).previous!)
        var race = Race(track: Tracks.oval, chariots: [red], turn: 2)
        try race.submitTurnSpeed(10, for: .red, by: "p")
        var order = ScriptedDice(Array(repeating: 1, count: 20))
        race.startTurnIfReady(dice: &order)
        var dice = ScriptedDice([3])
        try race.beginMove(strain: true, dice: &dice)
        try race.commit(Array(repeating: .forward, count: 13), dice: &dice)
        #expect(race.turn == 3 && race.chariot(.red).lastSpeed == 13)
        #expect(BotKind.book.driver.turnSpeed(race, for: .red).speed == 10)
    }

    /// Ruling (ttt, 2026-12-12): casual timeouts stop at the safe speed while barred in a corner; By the book doesn't.
    @Test func casualTimeoutsCapABarredChariotAtTheCornersSafeSpeed() {
        let casual = BotKind.onTimeout(nil, byTheBook: false), strict = BotKind.onTimeout(nil, byTheBook: true)
        #expect(casual.turnSpeed(inTurnOne(modifier: -1), for: .red).speed == 8)
        #expect(strict.turnSpeed(inTurnOne(modifier: -1), for: .red).speed == 17)
        #expect(casual.turnSpeed(inTurnOne(modifier: 0), for: .red).speed == 18)
        #expect(casual.turnSpeed(inTurnOne(modifier: -1, segment: "home"), for: .red).speed == 17)
    }
}

@Suite struct OutcomeTests {
    @Test func everyChariotHasAnOutcomeMatchingTheRace() throws {
        let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, ruleset: .advanced, seed: 6)
        let outcomes = race.outcomes
        #expect(outcomes.map(\.faction) == race.chariots.map(\.faction))
        #expect(outcomes.compactMap(\.place).sorted() == Array(1...race.standings.count))
        for o in outcomes {
            #expect((o.place != nil) == (o.fate == .finished))
            #expect(o.fate != .finished || o.halfLaps == LapMarkers.total)
            #expect(o.state.chariot == race.chariot(o.faction).stats)
        }
        #expect(outcomes.map(\.state.attacksMade).reduce(0, +) == outcomes.map(\.state.attacksReceived).reduce(0, +))
    }

    @Test func fatesFollowStatusAndEvents() throws {
        var race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: 1)
        let f = race.chariots.map(\.faction)
        race.events = [.withdrew(f[1]), .driverKilled(f[2], overWreck: false), .teamDown(f[4])]
        for i in 1...6 { race.chariots[i].status = .flipped }
        race.chariots[0].status = .finished
        race.chariots[4].status = .runaway
        race.chariots[5].status = .runaway
        race.chariots[6].status = .racing
        race.chariots[6].cornersEntered = 3
        let fates = race.outcomes.map(\.fate)
        #expect(Array(fates.prefix(7)) == [.finished, .retired, .driverKilled, .flipped, .wrecked, .wrecked, .running])
        #expect(race.outcomes[6].halfLaps == 3 && race.outcomes[6].place == nil)
    }

    @Test func placersCarryTheGapToTheNextChariotBehind() throws {
        var race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: 1)
        for (i, left) in [(0, 14), (1, 7), (2, 1)] {
            race.chariots[i].status = .finished
            race.chariots[i].finishRemaining = left
        }
        for i in 3..<race.chariots.count { race.chariots[i].status = .flipped }
        #expect(race.outcomes.prefix(4).map(\.margin) == [7, 6, nil, nil])
        race.chariots[3].status = .racing
        #expect(race.outcomes[2].margin == 2)
    }

    @Test func attacksAreCountedForBothSides() throws {
        var race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: 1)
        let f = race.chariots.map(\.faction)
        race.events = [
            .attacked(Attack(attacker: f[0], defender: f[1], kind: .lash, target: .team, side: .inside)),
            .weaponThrown(f[0], weapon: .spear, at: f[2], roll: 3, total: 5, hit: false),
        ]
        let o = race.outcomes
        #expect(o[0].state.attacksMade == 2 && o[1].state.attacksReceived == 1 && o[2].state.attacksReceived == 1)
        #expect(o[1].state.attacksMade == 0)
    }
}

/// ttt, 2026-12-22: bots avoid obvious blunders in traffic.
@Suite struct BotTrafficTests {
    private let track = Tracks.oval

    private func at(_ faction: Faction, _ square: Square) -> RaceChariot {
        RaceChariot(faction: faction, owner: faction.rawValue,
                    stats: Chariot(faction: faction, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                   team: Team(speeds: [5, 5, 5, 5], endurance: 40)),
                    team: square.id, car: square.previous!)
    }

    /// Red mid-move with `speed` MFs in hand; plays out its phase and returns its steps and the race after it.
    private func drive(_ bot: any BotDriver, speed: Int, red: Square, others: [(Faction, Square)],
                       wrecks: [Square] = [], lastLeg: Bool = false) throws -> (steps: [MoveAction], race: Race) {
        var markers = LapMarkers()
        if lastLeg { (markers.dolphins, markers.eggs) = (0, 1) }
        var race = Race(track: track, chariots: [at(.red, red)] + others.map { at($0.0, $0.1) }, turn: 3, markers: markers)
        race.wrecks = wrecks.map { Wreck(faction: .purple, square: $0.id) }
        if lastLeg { race.chariots[race.index(of: .red)].cornersEntered = LapMarkers.total - 1 }
        race.stage = .moving(MovementPhase(faction: .red, turnSpeed: speed, remaining: speed, path: [red.id]))
        var dice = SeededDice(seed: 1)
        while race.currentPhase?.faction == .red, let (f, decision) = race.nextDecision {
            try race.decide(f == .red ? bot : BotKind.steady.driver, f, decision, dice: &dice)
        }
        return (race.events.compactMap { if case .moved(.red, let action, _, _) = $0 { action } else { nil } }, race)
    }

    @Test func steadyGoesRoundAndDrivesOn() throws {
        let lane = track.squares(lane: 6, segment: "turn1")
        // Green's car is directly ahead, so red can only sideslip.
        let (steps, race) = try drive(BotKind.steady.driver, speed: 15, red: lane[4], others: [(.green, lane[6])])
        #expect(steps.filter { if case .sideslip = $0 { true } else { false } } == [.sideslip(.outside)])
        #expect(steps.filter { $0 == .forward }.count >= 9, "\(steps)")
        #expect(!race.isBlocked(.red))
    }

    @Test(arguments: BotKind.presets)
    func presetsPullOutBeforeTheyAreStuck(_ kind: BotKind) throws {
        let lane = track.squares(lane: 6, segment: "back")
        for speed in 3...6 {
            let (steps, race) = try drive(kind.driver, speed: speed, red: lane[4], others: [(.green, lane[4 + speed + 1])])
            #expect(steps.contains(.laneChange(.outside)), "\(kind) \(speed)")
            #expect(!steps.contains { if case .sideslip = $0 { true } else { false } }, "\(kind) \(speed)")
            #expect(!race.isBlocked(.red), "\(kind) \(speed)")
        }
    }

    @Test(arguments: BotKind.presets)
    func presetsGoRoundAWreck(_ kind: BotKind) throws {
        let lane = track.squares(lane: 6, segment: "back")
        for ahead in 1...3 {
            let (steps, race) = try drive(kind.driver, speed: 8, red: lane[4], others: [], wrecks: [lane[4 + ahead]])
            #expect(steps.contains(.laneChange(.outside)), "\(kind) \(ahead)")
            #expect(!race.events.contains { if case .wreckJump = $0 { true } else { false } }, "\(kind) \(ahead)")
        }
    }

    /// Green is alongside, so both would attack if the line were out of reach.
    @Test(arguments: [BotKind.brawler, .veteran])
    func aFinishInReachComesBeforeAnAttack(_ kind: BotKind) throws {
        let three = track.squares(lane: 3, segment: "back"), four = track.squares(lane: 4, segment: "back")
        let attacks = { (race: Race) in race.events.contains { if case .attacked(let a) = $0 { a.attacker == .red } else { false } } }
        let n = four.count
        let near = try drive(kind.driver, speed: 8, red: four[n - 3], others: [(.green, three[n - 3])], lastLeg: true).race
        #expect(!attacks(near) && near.chariot(.red).status == .finished)
        let far = try drive(kind.driver, speed: 8, red: four[n - 20], others: [(.green, three[n - 20])], lastLeg: true).race
        #expect(attacks(far))
    }

    /// ttt, 2026-12-22: race UATJ9Y, turn 13. Lane 7 is shut by purple; lane 8 has a wreck two squares on with purple alongside.
    @Test func steadySlidesInsideRatherThanOntoAWreckItCantDodge() throws {
        let seven = track.squares(lane: 7, segment: "turn2"), eight = track.squares(lane: 8, segment: "turn2")
        let (steps, race) = try drive(BotKind.steady.driver, speed: 21, red: seven[14], others: [(.purple, seven[16])], wrecks: [eight[17]])
        #expect(steps.first == .sideslip(.inside), "\(steps)")
        #expect(!race.events.contains { if case .wreckJump(.red, _, _, _, _, _) = $0 { true } else { false } })
    }

    /// Green sits beside the last squares before the wreck, so red must leave its lane earlier.
    @Test(arguments: BotKind.presets)
    func presetsLeaveTheLaneBeforeTheWayRoundAWreckShuts(_ kind: BotKind) throws {
        let five = track.squares(lane: 5, segment: "back"), six = track.squares(lane: 6, segment: "back"), seven = track.squares(lane: 7, segment: "back")
        let (steps, race) = try drive(kind.driver, speed: 8, red: six[4], others: [(.green, seven[9]), (.blue, five[9])], wrecks: [six[9]])
        #expect(!race.events.contains { if case .wreckJump(.red, _, _, _, _, _) = $0 { true } else { false } }, "\(kind) \(steps)")
        #expect(race.wreck(at: race.chariot(.red).team) == nil, "\(kind) \(steps)")
    }

    /// ttt, 2026-12-22: *Apollo rammed the horses of *Dutch, long flipped, in race UATJ9Y.
    @Test(arguments: BotKind.presets)
    func presetsLeaveARunawayTeamAlone(_ kind: BotKind) throws {
        let three = track.squares(lane: 3, segment: "back"), four = track.squares(lane: 4, segment: "back")
        for status in [RaceChariot.Status.racing, .runaway] {
            var race = Race(track: track, chariots: [at(.red, four[4]), at(.green, three[3])], turn: 3)
            race.chariots[race.index(of: .green)].status = status
            race.stage = .moving(MovementPhase(faction: .red, turnSpeed: 8, remaining: 8, path: [four[4].id]))
            #expect(race.attackOptions().contains { $0.defender == .green })
            let attacks = if case .attack = kind.driver.move(race, for: .red) { true } else { false }
            #expect(attacks == (status == .racing && [.brawler, .veteran].contains(kind)), "\(kind) \(status)")
        }
    }

    @Test func aStandInKeepsItsLane() throws {
        let lane = track.squares(lane: 6, segment: "back")
        for kind in [BotKind.holding, .coasting, .book] {
            #expect(try drive(kind.driver, speed: 3, red: lane[4], others: [(.green, lane[9])]).steps == [.forward, .forward, .forward], "\(kind)")
        }
    }

    /// The only way round is lane 3, too tight for this speed in the corner ahead.
    @Test func aLaneChangeThatWouldStrainIsNotWorthIt() throws {
        let four = track.squares(lane: 4, segment: "back"), five = track.squares(lane: 5, segment: "back")
        let n = four.count
        let (steps, _) = try drive(BotKind.steady.driver, speed: 15, red: four[n - 6], others: [(.green, four[n - 3]), (.blue, five[n - 5])])
        #expect(steps.first == .forward)
        #expect(!steps.contains(.laneChange(.inside)))
    }
}

/// ttt, 2026-12-23: *Robert Peel braked 16 MFs away in race WTP3FZ, turn 12, rather than risk a small corner strain.
@Suite struct BotBrakingTests {
    private let track = Tracks.figureEight

    /// Purple as an evasion left it: on square 612 in lane 4, with evasion MFs counting towards its corner speed.
    private func evaded(speed: Int = 16, evasion: Int = 4, modifier: Int = 2, endurance: Int = 17, barred: Bool = false) -> Race {
        var c = RaceChariot(faction: .purple, owner: "purple",
                            stats: Chariot(faction: .purple, driver: Driver(modifier: 2, hits: 7), car: Car(type: .light),
                                           team: Team(speeds: [7, 4, 4, 4], endurance: endurance)),
                            team: 612, car: 611)
        c.stats.driver.currentModifier = modifier
        c.cornersEntered = 4
        if barred { c.noStrainThroughTurn = 12 }
        var race = Race(track: track, chariots: [c], turn: 12)
        race.stage = .moving(MovementPhase(faction: .purple, turnSpeed: speed, remaining: speed, path: [612], evasionCarried: evasion))
        return race
    }

    private func firstStep(_ race: Race, _ bot: any BotDriver = BotKind.steady.driver) -> MoveAction? {
        guard case .steps(let steps) = bot.move(race, for: .purple) else { return nil }
        return steps.first { race.check($0) == nil }
    }

    @Test(arguments: BotKind.presets)
    func aSmallStrainBeatsBrakingAWholeMoveAway(_ kind: BotKind) throws {
        var race = evaded()
        #expect(race.strainPoints(.forward) == 5 && race.strainPoints(.laneChange(.outside)) == 3)
        #expect(firstStep(race, kind.driver) == .laneChange(.outside))
        var dice = SeededDice(seed: 1)
        while race.currentPhase != nil { try race.decide(kind.driver, .purple, .move, dice: &dice) }
        #expect(!race.events.contains { if case .moved(_, .brake, _, _) = $0 { true } else { false } })
        #expect(race.chariot(.purple).stats.team.endurance >= 12)
    }

    @Test func aBarredBotStillBrakes() {
        #expect(firstStep(evaded(barred: true)) == .brake(1))
    }

    @Test func aDangerousStrainIsWorseThanBraking() {
        #expect(firstStep(evaded(evasion: 6, modifier: 0)) == .brake(1))
    }

    @Test func aFewMFsAreCheaperToBrake() {
        #expect(firstStep(evaded(speed: 5, evasion: 15)) == .brake(1))
    }

    /// Braking would run it out of endurance with MFs left, and an exhausted team flips in the corner (8.4.1).
    @Test func aTeamThatCannotBrakeItAllAwayStrains() {
        #expect(firstStep(evaded(modifier: 0, endurance: 10)) == .laneChange(.outside))
    }
}
