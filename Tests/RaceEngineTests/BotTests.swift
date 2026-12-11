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
        let saved = try JSONEncoder().encode(recap)
        #expect(try JSONDecoder().decode(RaceRecap.self, from: saved) == recap)
        print("recap", seed, recap.leaders.map { "\($0.turn):\($0.leader)" }, recap.leadChanges, recap.wrecks.map { "\($0.faction) \($0.cause) by \($0.by.map(\.rawValue) ?? "-")" }, recap.hits.map { "\($0.attacker)>\($0.defender) \($0.kind) \($0.score) \($0.effects)" }, recap.fastest as Any, recap.margin as Any)
    }

    @Test(arguments: [UInt64(9), 10])
    func figureEightFinishes(seed: UInt64) throws {
        let race = try botRace(Tracks.figureEight, kinds: BotKind.presets + BotKind.presets, ruleset: .advanced, seed: seed)
        #expect(race.stage == .over)
    }

    @Test func daredevilsMostlySurvive() throws {
        var flipped = 0, entered = 0
        for seed in UInt64(100)..<104 {
            let race = try botRace(Tracks.oval, kinds: BotKind.presets + BotKind.presets, seed: seed)
            let devils = race.chariots.filter { ["bot3", "bot7"].contains($0.owner) }
            entered += devils.count
            flipped += devils.filter { $0.status != .racing && $0.status != .finished }.count
        }
        #expect(flipped * 4 <= entered)
    }

    @Test func presetBuildsAreLegal() {
        for kind in BotKind.presets {
            let bot = kind.driver as? StyleBot
            #expect(bot?.spec.isValid == true, "\(kind)")
            #expect(bot?.build.isValid == true, "\(kind)")
        }
    }

    @Test func steadyNeverStrains() throws {
        let race = try botRace(Tracks.oval, kinds: Array(repeating: .steady, count: 4), seed: 11)
        #expect(race.stage == .over)
        #expect(!race.events.contains { if case .cornerStrain = $0 { true } else { false } })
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
