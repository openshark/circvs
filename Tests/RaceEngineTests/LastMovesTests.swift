import Foundation
import Testing
@testable import RaceEngine

/// ttt, 2026-12-22: bots drive their last two moves to win.
@Suite struct LastMovesTests {
    private let track = Tracks.oval

    private func at(_ faction: Faction, _ square: Square, speeds: [Int] = [5, 5, 5, 5], endurance: Int = 40, entered: Int = LapMarkers.total - 1) -> RaceChariot {
        var c = RaceChariot(faction: faction, owner: faction.rawValue,
                            stats: Chariot(faction: faction, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                                           team: Team(speeds: speeds, endurance: endurance)),
                            team: square.id, car: square.previous!)
        c.cornersEntered = entered
        return c
    }

    private func race(_ chariots: [RaceChariot]) -> Race {
        var markers = LapMarkers()
        (markers.dolphins, markers.eggs) = (0, 1)
        return Race(track: track, chariots: chariots, turn: 8, markers: markers)
    }

    /// Red's move with `mfs` in hand; the others in `order` before red have moved.
    private func moving(_ chariots: [RaceChariot], mfs: Int, order: [Faction]) throws -> Race {
        var r = race(chariots)
        var dice = SeededDice(seed: 1)
        for c in chariots { try r.submitTurnSpeed(0, for: c.faction, by: c.owner) }
        for seed in UInt64(1)...500 where r.order != order {
            r.stage = .orders
            dice = SeededDice(seed: seed)
            r.startTurnIfReady(dice: &dice)
        }
        try #require(r.order == order)
        r.stage = .moving(MovementPhase(faction: .red, turnSpeed: mfs, remaining: mfs, path: [r.chariot(.red).team]))
        return r
    }

    private func attacked(_ race: Race, by bot: any BotDriver) throws -> [Faction] {
        var race = race, dice = SeededDice(seed: 3)
        while race.currentPhase?.faction == .red, let (f, decision) = race.nextDecision {
            try race.decide(f == .red ? bot : BotKind.steady.driver, f, decision, dice: &dice)
        }
        return race.events.compactMap { if case .attacked(let a) = $0, a.attacker == .red, !a.involuntary { a.defender } else { nil } }
    }

    private var three: [Square] { track.squares(lane: 3, segment: "back") }
    private var four: [Square] { track.squares(lane: 4, segment: "back") }

    private func whips(_ kind: BotKind, _ square: Square, endurance: Int, entered: Int = LapMarkers.total - 1) -> Bool {
        kind.driver.turnSpeed(race([at(.red, square, endurance: endurance, entered: entered)]), for: .red).strain
    }

    @Test(arguments: BotKind.presets)
    func everyTypeWhipsItsLastTwoMovesWhileItHasTheEndurance(_ kind: BotKind) {
        let n = four.count
        // The last move: anything left will do.
        #expect(whips(kind, four[n - 5], endurance: 1))
        // The one before it keeps enough back.
        #expect(whips(kind, four[n - 26], endurance: 7))
        #expect(!whips(kind, four[n - 26], endurance: 6))
    }

    @Test func steadyDoesNotWhipBeforeTheEnd() {
        #expect(!whips(.steady, four[four.count - 30], endurance: 40, entered: 1))
    }

    @Test func standInsDriveAsBefore() throws {
        let n = four.count
        for kind in [BotKind.holding, .coasting, .book] {
            #expect(!whips(kind, four[n - 5], endurance: 40), "\(kind)")
            let race = try moving([at(.red, four[n - 20]), at(.green, three[n - 20])], mfs: 4, order: [.red, .green])
            #expect(try attacked(race, by: kind.driver).isEmpty, "\(kind)")
        }
    }

    /// Green can cross this turn; red can't.
    @Test(arguments: BotKind.presets)
    func aBotThatCannotWinAttacksTheOneThatWill(_ kind: BotKind) throws {
        let n = four.count
        let race = try moving([at(.red, four[n - 12]), at(.green, three[n - 12])], mfs: 4, order: [.red, .green])
        #expect(try attacked(race, by: kind.driver).first == .green)
    }

    @Test func itPicksTheLikelyWinnerOverTheChariotBesideIt() throws {
        let n = four.count, five = track.squares(lane: 5, segment: "back")
        let slow = at(.blue, five[n - 14], speeds: [1, 1, 1, 1])
        let race = try moving([at(.red, four[n - 14]), slow, at(.green, three[n - 11])], mfs: 6, order: [.red, .blue, .green])
        #expect(try attacked(race, by: BotKind.brawler.driver).first == .green)
    }

    @Test(arguments: [BotKind.steady, .daredevil])
    func aBotThatCanStillWinLeavesOthersAlone(_ kind: BotKind) throws {
        let n = four.count
        let slow = at(.green, three[n - 20], speeds: [1, 1, 1, 1])
        #expect(try attacked(moving([at(.red, four[n - 20]), slow], mfs: 8, order: [.red, .green]), by: kind.driver).isEmpty)
    }

    /// Red crosses with a few MFs left but green, still to move, would have more.
    @Test func itSpendsSpareMFsOnTheWinnerAndStillFinishes() throws {
        let n = four.count
        var race = try moving([at(.red, four[n - 4]), at(.green, three[n - 4])], mfs: 8, order: [.red, .green])
        let steady = BotKind.steady.driver
        guard case .attack(.green, _, _, _) = steady.move(race, for: .red) else { Issue.record("no attack"); return }
        var dice = SeededDice(seed: 5)
        while race.currentPhase?.faction == .red, let (f, decision) = race.nextDecision { try race.decide(steady, f, decision, dice: &dice) }
        #expect(race.chariot(.red).status == .finished)
    }

    @Test func itCrossesWhenTheWinnerIsAlreadyHome() throws {
        let n = four.count
        var home = at(.blue, four[n - 1])
        home.status = .finished
        home.finishRemaining = 15
        var race = race([at(.red, four[n - 4]), at(.green, three[n - 4]), home])
        race.stage = .moving(MovementPhase(faction: .red, turnSpeed: 8, remaining: 8, path: [four[n - 4].id]))
        #expect(try attacked(race, by: BotKind.brawler.driver).isEmpty)
    }

    /// Leaving the last corner in lane 1, safe at 8: Daredevil's usual 3 over makes 11.
    @Test func itRisksTheLastCornerOnlyWhenItMust() {
        let corner = track.squares(lane: 1, segment: "turn1")
        let red = at(.red, corner.last!, speeds: [8, 8, 8, 8])
        func speed(_ rivals: [RaceChariot], season: Bool = false) -> Int {
            var r = race([red] + rivals)
            r.placesPay = season
            return BotKind.daredevil.driver.turnSpeed(r, for: .red).speed
        }
        #expect(speed([]) == 8)
        // Green would cross next turn with a few more MFs left than red's usual driving gives it.
        let green = at(.green, three[4], speeds: [5, 5, 5, 5])
        #expect(speed([green]) > 11)
        #expect(speed([green], season: true) <= 11)
    }

    @Test func inASeasonItKeepsAPaidPlace() throws {
        let n = four.count
        var race = try moving([at(.red, four[n - 4]), at(.green, three[n - 4])], mfs: 8, order: [.red, .green])
        race.placesPay = true
        guard case .steps = BotKind.steady.driver.move(race, for: .red) else { Issue.record("gambled its place"); return }
    }

    @Test(arguments: BotKind.presets)
    func theLastLegGoesByTheCheapestWay(_ kind: BotKind) throws {
        let race = try moving([at(.red, four[4])], mfs: 6, order: [.red])
        guard case .steps(let steps) = kind.driver.move(race, for: .red), let first = steps.first else { Issue.record("no step"); return }
        var after = race
        try after.perform(first)
        #expect(track.mfToFinish(from: after.chariot(.red).team, cornersEntered: LapMarkers.total - 1) + first.cost
            == track.mfToFinish(from: four[4].id, cornersEntered: LapMarkers.total - 1))
    }
}
