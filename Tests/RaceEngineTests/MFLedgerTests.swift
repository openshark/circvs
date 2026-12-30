import Testing
@testable import RaceEngine

private let oval = Tracks.oval

private func chariot(_ faction: Faction, lane: Int, at index: Int, segment: String = "home", modifier: Int = 0) -> RaceChariot {
    let team = oval.squares(lane: lane, segment: segment)[index].id
    return RaceChariot(
        faction: faction, owner: "p",
        stats: Chariot(faction: faction, driver: Driver(modifier: modifier, hits: 7), car: Car(type: .normal),
                       team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
        team: team, car: oval.square(team).previous!)
}

private func moving(_ chariots: [RaceChariot], speed: Int, strain: Bool = false, turn: Int = 2, dice: [Int] = [],
                    prepare: (inout Race) -> Void = { _ in }) throws -> Race {
    var race = Race(track: oval, chariots: chariots, turn: turn)
    prepare(&race)
    for c in chariots { try race.submitTurnSpeed(c.faction == .red ? speed : 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    var none = ScriptedDice([])
    while race.stage != .awaitingStart(.red) { try race.beginMove(strain: false, dice: &none) }
    var d = ScriptedDice(dice)
    try race.beginMove(strain: strain, dice: &d)
    return race
}

private extension MovementPhase {
    var booked: Int { (sources ?? []).reduce(0) { $0 + $1.mfs } }
    var spent: Int { (ledger ?? []).reduce(0) { $0 + $1.mfs } }
}

/// Counts the phases a bot sees whose list doesn't add up.
private struct Auditor: BotDriver {
    let base: any BotDriver
    let tally: Tally
    /// One race on one thread, so nothing guards it.
    final class Tally: @unchecked Sendable {
        var seen = 0, wrong: [String] = []
    }

    func prepare(_ setup: RaceSetup, for faction: Faction) -> Preparation { base.prepare(setup, for: faction) }
    func turnSpeed(_ race: Race, for faction: Faction) -> (speed: Int, strain: Bool) { base.turnSpeed(race, for: faction) }
    func start(_ race: Race, for faction: Faction) -> (strain: Bool, boost: Bool) { base.start(race, for: faction) }
    func defend(_ race: Race, for faction: Faction) -> Defence { base.defend(race, for: faction) }
    func courage(_ race: Race, for faction: Faction) -> Int { base.courage(race, for: faction) }
    func cutLoose(_ race: Race, for faction: Faction) -> Bool { base.cutLoose(race, for: faction) }
    func footPath(_ race: Race, for faction: Faction) -> [SquareID] { base.footPath(race, for: faction) }
    func move(_ race: Race, for faction: Faction) -> BotMove {
        if let p = race.currentPhase, chariotDrives(race, p) {
            tally.seen += 1
            if p.spent + p.remaining != p.booked { tally.wrong.append("\(p)") }
        }
        return base.move(race, for: faction)
    }
    private func chariotDrives(_ race: Race, _ p: MovementPhase) -> Bool { race.chariot(p.faction).status == .racing }
}

@Suite struct MFLedgerTests {
    @Test func stepsAndAttacksAreListedInOrder() throws {
        var race = try moving([chariot(.red, lane: 4, at: 9), chariot(.blue, lane: 5, at: 9)], speed: 10)
        try race.perform(.forward)
        try race.attack(.blue, kind: .ram, target: .team)
        var dice = ScriptedDice([1, 1])
        try race.defend(.hold, dice: &dice)
        try race.perform(.brake(2))
        let phase = try #require(race.currentPhase)
        let ledger = try #require(phase.ledger)
        #expect(ledger.map(\.mfs) == [1, 1, 2])
        #expect(ledger[0].action == .forward)
        #expect(ledger[1].attack == .ram)
        #expect(ledger[1].defender == .blue)
        #expect(ledger[2].action == .brake(2))
        #expect(phase.booked == 10)
        #expect(phase.spent + phase.remaining == 10)
    }

    @Test func aJostleListsTheMFsItCosts() throws {
        let red = chariot(.red, lane: 1, at: oval.squares(lane: 1, segment: "home").count - 1, modifier: 2)
        var race = try moving([red], speed: 12, strain: true, dice: [4])
        #expect(race.currentPhase?.sources == [MFSource(reason: .turnSpeed, mfs: 12), MFSource(reason: .whip, mfs: 4)])
        try race.perform(.forward)
        var dice = ScriptedDice([3, 3, 4])
        #expect(race.resolveStrainCheck(dice: &dice) == .jostle)
        let phase = try #require(race.currentPhase)
        #expect(phase.ledger?.last?.lost == .jostle)
        #expect(phase.ledger?.last?.mfs == 4)
        #expect(phase.spent + phase.remaining == 16)
    }

    @Test func whatIsOwedAndTheStandingStartMakeUpTheTotal() throws {
        // Maximum 18, 3 owed: 15, less a standing-start die of 2.
        let race = try moving([chariot(.red, lane: 4, at: 9)], speed: 18, turn: 1, dice: [2]) { $0.chariots[0].next.speedLoss = 3 }
        #expect(race.currentPhase?.sources == [MFSource(reason: .turnSpeed, mfs: 18), MFSource(reason: .owed, mfs: -3),
                                               MFSource(reason: .standingStart, mfs: -2)])
        #expect(race.currentPhase?.remaining == 13)
    }

    /// Whole races with every rule on: at every decision, the list plus what is left is the total.
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6])
    func theListAlwaysAddsUp(seed: UInt64) throws {
        let tally = Auditor.Tally()
        var dice = SeededDice(seed: seed)
        let kinds = BotKind.presets + BotKind.presets
        let players = kinds.indices.map { "bot\($0)" }
        let track = seed.isMultiple(of: 2) ? Tracks.figureEight : Tracks.oval
        let optionals = Set(OptionalRule.allCases)
        var setup = try RaceSetup(track: track, players: players, share: .oneEach, detailed: true, dice: &dice)
        for e in setup.entrants {
            try setup.submit(kinds[players.firstIndex(of: e.owner)!].driver.prepare(setup, for: e.faction), for: e.faction, by: e.owner)
        }
        setup.revealIfComplete(dice: &dice)
        var race = Race(setup: setup, track: track)
        race.ruleset = .advanced
        race.optionals = optionals
        let bots = Dictionary(uniqueKeysWithValues: race.chariots.map {
            ($0.faction, Auditor(base: kinds[players.firstIndex(of: $0.owner)!].driver, tally: tally) as any BotDriver)
        })
        try race.play(bots: bots, dice: &dice, limit: 20_000)
        #expect(tally.seen > 100)
        #expect(tally.wrong == [])
    }
}
