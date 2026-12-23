import Testing
@testable import RaceEngine

private let oval = Tracks.oval

private func chariot(_ faction: Faction, lane: Int, _ segment: String, at index: Int, corners: Int) -> RaceChariot {
    let team = oval.squares(lane: lane, segment: segment)[index].id
    var c = RaceChariot(
        faction: faction, owner: "p",
        stats: Chariot(faction: faction, driver: Driver(modifier: 0, hits: 7), car: Car(type: .normal),
                       team: Team(speeds: [5, 4, 4, 5], endurance: 40)),
        team: team, car: oval.square(team).previous!)
    c.cornersEntered = corners
    return c
}

private var lastStretch: LapMarkers {
    var m = LapMarkers()
    m.dolphins = 0
    m.eggs = 1
    return m
}

/// Orders in and the turn drawn; returns the race waiting on the first mover.
private func ordered(_ chariots: [RaceChariot], speeds: [Faction: Int], markers: LapMarkers = LapMarkers()) throws -> Race {
    var race = Race(track: oval, chariots: chariots, turn: 2, markers: markers)
    for c in chariots { try race.submitTurnSpeed(speeds[c.faction] ?? 0, for: c.faction, by: "p") }
    var order = ScriptedDice(Array(repeating: 1, count: 20))
    race.startTurnIfReady(dice: &order)
    return race
}

/// Each mover in draw order begins and runs `forward` steps, then brakes off the rest.
private func play(_ race: inout Race, forward: [Faction: Int]) throws {
    var none = ScriptedDice([])
    while case .awaitingStart(let f) = race.stage {
        try race.beginMove(strain: false, dice: &none)
        guard race.currentPhase?.faction == f else { continue }
        if let steps = forward[f], steps > 0 { try race.commit(Array(repeating: .forward, count: steps), dice: &none) }
        if let left = race.currentPhase, left.faction == f, left.remaining > 0 { try race.commit([.brake(left.remaining)], dice: &none) }
    }
}

@Suite struct LapMarkerTests {
    @Test func firstIntoTurnOneTakesADolphin() throws {
        var race = try ordered([chariot(.red, lane: 4, "home", at: 32, corners: 0)], speeds: [.red: 4])
        try play(&race, forward: [.red: 4])
        #expect(race.chariot(.red).cornersEntered == 1)
        #expect(race.markers.dolphins == 2 && race.markers.eggs == 3)
    }

    @Test func followersTakeNoMarker() throws {
        var race = try ordered([chariot(.red, lane: 4, "home", at: 33, corners: 0), chariot(.blue, lane: 5, "home", at: 33, corners: 0)],
                               speeds: [.red: 2, .blue: 2])
        try play(&race, forward: [.red: 2, .blue: 2])
        #expect(race.chariot(.red).cornersEntered == 1 && race.chariot(.blue).cornersEntered == 1)
        #expect(race.markers.dolphins == 2)
    }

    @Test func turnTwoTakesAnEgg() throws {
        var markers = LapMarkers()
        markers.dolphins = 2
        var race = try ordered([chariot(.red, lane: 4, "back", at: 33, corners: 1)], speeds: [.red: 2], markers: markers)
        try play(&race, forward: [.red: 2])
        #expect(race.markers.eggs == 2)
    }

    @Test func onlyTheNextCornerInRaceOrderCounts() {
        let c = chariot(.red, lane: 4, "home", at: 0, corners: 1)
        let race = Race(track: oval, chariots: [c], turn: 2)
        #expect(!race.enteringCorner(c, team: oval.squares(lane: 4, segment: "turn1")[0].id))
        #expect(race.enteringCorner(c, team: oval.squares(lane: 4, segment: "turn2")[0].id))
    }
}

@Suite struct FinishTests {
    @Test func leavingTheLastStretchFinishesWithoutStrain() throws {
        // Lane 1 is safe at 8; at 12 a corner would strain, but 10.3 lets finishers off.
        var race = try ordered([chariot(.red, lane: 1, "back", at: 31, corners: 5)], speeds: [.red: 12], markers: lastStretch)
        var none = ScriptedDice([])
        try race.beginMove(strain: false, dice: &none)
        try race.commit([.forward, .forward, .forward], dice: &none)
        let red = race.chariot(.red)
        #expect(red.status == .finished && red.finishRemaining == 9)
        #expect(race.markers.eggs == 0 && race.finalTurn == 2)
        #expect(race.stage == .over)
        #expect(race.standings == [.red])
    }

    @Test func aRunawayDraggingItsDriverFinishesWithItsMFsLeft() throws {
        var race = Race(track: oval, chariots: [chariot(.red, lane: 4, "back", at: 33, corners: 5)], turn: 2, markers: lastStretch)
        race.ruleset = .advanced
        race.chariots[0].status = .runaway
        race.chariots[0].dragging = true
        race.runaway(0, mfs: 10)
        #expect(race.events.contains(.finished(.red, remaining: 9)))
        #expect(race.chariot(.red).finishRemaining == 9)
    }

    @Test func theFinalTurnIsPlayedOut() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 33, corners: 5), chariot(.blue, lane: 5, "back", at: 20, corners: 5)],
                               speeds: [.red: 3, .blue: 3], markers: lastStretch)
        try play(&race, forward: [.red: 1, .blue: 3])
        #expect(race.stage == .over)
        #expect(race.standings == [.red])
        #expect(race.chariot(.blue).status == .racing)
    }

    @Test func mostMFsLeftWins() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 30, corners: 5), chariot(.blue, lane: 5, "back", at: 33, corners: 5)],
                               speeds: [.red: 6, .blue: 6], markers: lastStretch)
        try play(&race, forward: [.red: 4, .blue: 1])
        #expect(race.chariot(.red).finishRemaining == 2 && race.chariot(.blue).finishRemaining == 5)
        #expect(race.standings == [.blue, .red])
    }

    @Test func equalMFsGoToTheEarlierDraw() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 33, corners: 5), chariot(.blue, lane: 5, "back", at: 33, corners: 5)],
                               speeds: [.red: 4, .blue: 4], markers: lastStretch)
        let first = race.order[0]
        try play(&race, forward: [.red: 1, .blue: 1])
        #expect(race.standings == [first, first == .red ? .blue : .red])
    }

    @Test func reachEndsAtTheLineWithTheMFsToSpare() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 31, corners: 5)], speeds: [.red: 12], markers: lastStretch)
        var none = ScriptedDice([])
        try race.beginMove(strain: false, dice: &none)
        let corner = oval.squares(lane: 4, segment: "turn2").map(\.id)
        let map = race.reach()
        let line = try #require(map[corner[0]])
        #expect(line.finishes && line.left == 9 && line.checks == 0)
        #expect(map[corner[1]] == nil)
        #expect(map.allSatisfy { $0.value.finishes == (oval.square($0.key).segment == "turn2") })
    }

    @Test func aRoutePastTheLineFinishesWithTheMostMFsLeft() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 31, corners: 5)], speeds: [.red: 12], markers: lastStretch)
        var none = ScriptedDice([])
        try race.beginMove(strain: false, dice: &none)
        for lane in [1, 4] {
            let beyond = try #require(oval.squares(lane: lane, segment: "turn2").last).id
            let path = try #require(race.route(to: beyond))
            let red = try race.preview(path).chariot(.red)
            #expect(red.status == .finished && red.finishRemaining == 9)
        }
        #expect(race.route(to: oval.squares(lane: 4, segment: "home")[5].id) == nil)
    }

    @Test func noRoutePastTheLineWhenItIsOutOfReach() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 20, corners: 5)], speeds: [.red: 5], markers: lastStretch)
        var none = ScriptedDice([])
        try race.beginMove(strain: false, dice: &none)
        #expect(race.route(to: oval.squares(lane: 4, segment: "turn2")[3].id) == nil)
    }

    @Test func lappedChariotsDoNotFinish() throws {
        var race = try ordered([chariot(.red, lane: 4, "back", at: 33, corners: 3)], speeds: [.red: 2], markers: lastStretch)
        try play(&race, forward: [.red: 2])
        #expect(race.chariot(.red).status == .racing && race.chariot(.red).cornersEntered == 4)
        #expect(race.finalTurn == nil)
    }
}

@Suite struct UnfinishedTests {
    @Test func countsTheStepOverTheLine() {
        for lane in 1...8 {
            let back = oval.squares(lane: lane, segment: "back")
            #expect(oval.mfToFinish(from: back.last!.id, cornersEntered: 5) == 1)
            #expect(oval.mfToFinish(from: back[0].id, cornersEntered: 5) == back.count)
        }
    }

    /// From turn 1 in lane 8 it pays to cut inside; the count is never more than going straight on.
    @Test(arguments: [Tracks.oval, Tracks.figureEight]) func neverMoreThanStayingInLane(_ track: Track) {
        let corners = track.segments.filter { $0.kind == .corner }.map(\.id)
        for lane in [1, 4, 8] {
            var id = track.squares(lane: lane, segment: corners[0])[0].id, entered = 5, straight = 0
            let least = track.mfToFinish(from: id, cornersEntered: entered)
            while entered < LapMarkers.total {
                id = track.square(id).next
                straight += 1
                if track.square(id).segment == corners[entered % corners.count] { entered += 1 }
            }
            #expect(least <= straight && least > 0)
            if track.id == oval.id, lane == 8 { #expect(least < straight) }
            if track.id == oval.id, lane == 1 { #expect(least == straight) }
        }
    }

    @Test(arguments: [Tracks.oval, Tracks.figureEight]) func countIsTheCheapestNextStepPlusTheRest(_ track: Track) {
        let corners = track.segments.filter { $0.kind == .corner }.map(\.id)
        for entered in 0..<LapMarkers.total {
            for s in track.squares {
                let steps = [(1, s.next)] + [(Track.Side.outside, 1), (.inside, 2)].compactMap { side, cost in
                    track.laneChangeTarget(from: s.id, side: side).map { ($0.coincident != nil ? 1 : cost, $0.id) }
                }
                let least = steps.map { cost, to in
                    cost + track.mfToFinish(from: to, cornersEntered: entered + (track.square(to).segment == corners[entered % corners.count] ? 1 : 0))
                }.min()
                #expect(track.mfToFinish(from: s.id, cornersEntered: entered) == least)
            }
        }
    }

    /// The staggered start is fair: every lane needs the same MFs.
    @Test func everyOvalStartNeedsTheSameMFs() {
        let counts = Set(oval.startPositions.map { oval.mfToFinish(from: $0.team, cornersEntered: 0) })
        #expect(oval.startPositions.count == 8 && counts.count == 1)
    }

    /// Lanes 2 and 3 stand level on the back straight, so blue and green tie.
    @Test func tiesShareAPositionInnerLaneFirst() throws {
        var race = try ordered([chariot(.red, lane: 1, "back", at: 33, corners: 5), chariot(.blue, lane: 3, "back", at: 28, corners: 5),
                                chariot(.green, lane: 2, "back", at: 28, corners: 5), chariot(.black, lane: 5, "back", at: 20, corners: 5)],
                               speeds: [.red: 3], markers: lastStretch)
        try play(&race, forward: [.red: 1])
        #expect(race.unfinished.map(\.faction) == [.green, .blue, .black])
        #expect(race.unfinished[0].mfToFinish == race.unfinished[1].mfToFinish)
        let order = Dictionary(uniqueKeysWithValues: race.outcomes.map { ($0.faction, $0.finalOrder) })
        #expect(order == [.red: 1, .green: 2, .blue: 2, .black: 4])
    }

    @Test func ranksTheRunningByMFsNeededWithoutPlacingThem() throws {
        var race = try ordered([chariot(.red, lane: 1, "back", at: 33, corners: 5), chariot(.blue, lane: 2, "back", at: 20, corners: 5),
                                chariot(.green, lane: 3, "back", at: 28, corners: 5), chariot(.black, lane: 5, "home", at: 10, corners: 4)],
                               speeds: [.red: 3], markers: lastStretch)
        #expect(race.unfinished.isEmpty)
        try play(&race, forward: [.red: 1])
        #expect(race.stage == .over && race.standings == [.red])
        #expect(race.unfinished.map(\.faction) == [.green, .blue, .black])
        #expect(race.unfinished.prefix(2).map(\.mfToFinish) == [6, 14])
        let green = try #require(race.outcomes.first { $0.faction == .green })
        #expect(green.place == nil && green.mfToFinish == 6 && green.finalOrder == 2)
        let red = try #require(race.outcomes.first { $0.faction == .red })
        #expect(red.place == 1 && red.mfToFinish == nil && red.finalOrder == 1)
        #expect(race.recap.unfinished == race.unfinished)
        #expect(race.recap.order.last?.running == [.red, .green, .blue, .black])
    }
}
