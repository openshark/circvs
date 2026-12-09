import Testing
@testable import RaceEngine

@Suite struct OvalTrackTests {
    let track = Tracks.oval

    @Test func validates() {
        #expect(TrackValidator.problems(in: track) == [])
    }

    @Test func cornerSafeSpeedsMatchRulebook() {
        for segment in ["turn1", "turn2"] {
            let speeds = (1...8).map { track.squares(lane: $0, segment: segment)[0].safeSpeed }
            #expect(speeds == [8, 9, 12, 15, 17, 20, 24, 28])
        }
    }

    @Test func cornerSquareCountsMatchTheBoard() {
        for segment in ["turn1", "turn2"] {
            let counts = (1...8).map { track.squares(lane: $0, segment: segment).count }
            #expect(counts == [6, 9, 12, 15, 18, 21, 24, 27])
        }
    }

    @Test func startGridMatchesTheBoard() {
        let counts = (1...8).map { track.squares(lane: $0, segment: "start").count }
        #expect(counts == [16, 15, 14, 13, 12, 11, 10, 9])
    }

    @Test(arguments: ["turn1", "turn2"], [1.0 / 3, 2.0 / 3])
    func wedgeBoundariesAreParallelAcrossAllLanes(segment: String, boundary: Double) throws {
        for lane in 1...7 {
            let inner = try #require(track.squares(lane: lane, segment: segment).first { abs($0.span.lower - boundary) < 1e-9 })
            let outer = try #require(track.squares(lane: lane + 1, segment: segment).first { abs($0.span.lower - boundary) < 1e-9 })
            #expect(track.relation(of: inner.id, to: outer.id) == .parallel)
        }
    }

    @Test func laneChangeOntoWedgeBoundaryGoesStraightSideways() throws {
        for lane in 2...7 {
            let run = track.squares(lane: lane, segment: "turn1")
            let from = try #require(run.first { abs(track.square($0.next).span.lower - 1.0 / 3) < 1e-9 })
            let forward = track.square(from.next)
            for side in [Track.Side.inside, .outside] {
                let target = try #require(track.laneChangeTarget(from: from.id, side: side))
                #expect(abs(target.span.lower - forward.span.lower) < 1e-9)
            }
        }
    }

    @Test func straightLaneChangeGoesForwardThenSideways() throws {
        let from = track.squares(lane: 4, segment: "home")[5]
        let inside = try #require(track.laneChangeTarget(from: from.id, side: .inside))
        let outside = try #require(track.laneChangeTarget(from: from.id, side: .outside))
        #expect((inside.lane, inside.segment, inside.index) == (3, "home", 6))
        #expect((outside.lane, outside.segment, outside.index) == (5, "home", 6))
    }

    @Test func cornerInsideLaneChangeMovesBack() throws {
        let from = track.squares(lane: 5, segment: "turn1")[8]
        let forward = track.square(from.next)
        let target = try #require(track.laneChangeTarget(from: from.id, side: .inside))
        #expect(target.lane == 4)
        #expect(target.span.lower <= forward.span.lower)
    }

    @Test func cornerOutsideLaneChangeMovesForward() throws {
        let from = track.squares(lane: 5, segment: "turn1")[8]
        let forward = track.square(from.next)
        let target = try #require(track.laneChangeTarget(from: from.id, side: .outside))
        #expect(target.lane == 6)
        #expect(target.span.upper >= forward.span.upper - 1e-9)
    }

    @Test func noLaneChangeThroughTheWalls() {
        let innermost = track.squares(lane: 1, segment: "home")[3]
        let outermost = track.squares(lane: 8, segment: "home")[3]
        #expect(track.beside(innermost.id, side: .inside).isEmpty)
        #expect(track.beside(outermost.id, side: .outside).isEmpty)
    }

    @Test func straightSquaresAreParallel() {
        let a = track.squares(lane: 2, segment: "back")[10]
        let b = track.squares(lane: 3, segment: "back")[10]
        #expect(track.relation(of: a.id, to: b.id) == .parallel)
    }

    @Test func cornerSquaresCanBePartiallyBehind() {
        let inner = track.squares(lane: 2, segment: "turn2")[1]
        let relations = track.beside(inner.id, side: .outside).map { track.relation(of: $0.id, to: inner.id) }
        #expect(relations.contains(.partiallyBehind))
        #expect(relations.contains(.partiallyAhead))
    }

    @Test func startBoxesAreBehindTheStartLineStaggered() {
        #expect(track.startPositions.count == 8)
        for start in track.startPositions {
            let car = track.square(start.car)
            #expect(car.isStart && car.segment == "start" && car.span.upper <= 0)
            #expect(car.next == start.team)
        }
        let carPositions = track.startPositions.sorted { $0.lane < $1.lane }.map { track.square($0.car).span.lower }
        #expect(carPositions == carPositions.sorted())
        #expect(carPositions.first! < carPositions.last!)
    }

    @Test func startBoxesLeadOntoTheHomeStraightAndNeverBack() {
        for lane in 1...8 {
            let boxes = track.squares(lane: lane, segment: "start")
            let firstHome = track.squares(lane: lane, segment: "home")[0]
            #expect(track.square(boxes.last!.next).id == firstHome.id)
            #expect(!track.squares.contains { !$0.isStart && track.square($0.next).isStart })
        }
    }

    @Test func startPhaseEndsWhenNoChariotIsInABox() {
        let car = track.startPositions[0].car
        let home = track.squares(lane: 1, segment: "home")[3].id
        #expect(track.isStartPhase(occupied: [car, home]))
        #expect(!track.isStartPhase(occupied: [home]))
    }

    @Test func validatorCatchesBrokenTrack() {
        var broken = track
        broken.squares[10].next = broken.squares[10].id
        #expect(!TrackValidator.problems(in: broken).isEmpty)
    }
}
