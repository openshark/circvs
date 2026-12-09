import Foundation

/// Parameters for an oval: home straight, turn, back straight, turn.
public struct OvalTrackSpec: Codable, Sendable {
    public var id: String
    public var name: String
    public var laneCount: Int
    public var straightLength: Int
    /// Spina half-width in squares; sets each lane's corner radius.
    public var innerRadius: Double
    /// Corner safe speed per lane, innermost first.
    public var safeSpeeds: [Int]
    /// Squares in each turn per lane, innermost first. Nil: roughly square squares.
    public var cornerSquaresPerLane: [Int]?
    /// Gray start boxes per lane, innermost first. Nil: one fewer per lane outward, ending at 1.
    public var startBoxesPerLane: [Int]?

    public init(
        id: String, name: String, laneCount: Int, straightLength: Int, innerRadius: Double, safeSpeeds: [Int],
        cornerSquaresPerLane: [Int]? = nil, startBoxesPerLane: [Int]? = nil
    ) {
        self.id = id
        self.name = name
        self.laneCount = laneCount
        self.straightLength = straightLength
        self.innerRadius = innerRadius
        self.safeSpeeds = safeSpeeds
        self.cornerSquaresPerLane = cornerSquaresPerLane
        self.startBoxesPerLane = startBoxesPerLane
    }

    public func cornerSquares(lane: Int) -> Int {
        cornerSquaresPerLane?[lane - 1] ?? Int((Double.pi * (innerRadius + Double(lane) - 0.5)).rounded())
    }

    public func startBoxes(lane: Int) -> Int {
        startBoxesPerLane?[lane - 1] ?? laneCount + 1 - lane
    }
}

public enum OvalTrackBuilder {
    static let home = "home"
    static let turn1 = "turn1"
    static let back = "back"
    static let turn2 = "turn2"
    static let start = "start"

    public static func build(_ spec: OvalTrackSpec) -> Track {
        let segments = [
            Segment(id: home, kind: .straight, next: turn1),
            Segment(id: turn1, kind: .corner, next: back),
            Segment(id: back, kind: .straight, next: turn2),
            Segment(id: turn2, kind: .corner, next: home),
            Segment(id: start, kind: .start, next: home),
        ]
        let length = Double(spec.straightLength)
        let r0 = spec.innerRadius

        var squares: [Square] = []
        var startPositions: [StartPosition] = []

        for lane in 1...spec.laneCount {
            let inner = r0 + Double(lane - 1)
            let outer = inner + 1
            let cornerCount = spec.cornerSquares(lane: lane)
            let safeSpeed = spec.safeSpeeds[lane - 1]
            let laneStart = squares.count

            func add(_ segment: String, _ index: Int, _ span: Span, _ shape: Shape, safeSpeed: Int? = nil, isStart: Bool = false) {
                squares.append(Square(
                    id: squares.count, lane: lane, segment: segment, index: index, span: span,
                    next: -1, previous: nil, safeSpeed: safeSpeed, isStart: isStart, shape: shape
                ))
            }

            for j in 0..<spec.straightLength {
                add(home, j, Span(Double(j), Double(j + 1)),
                    .rect(origin: Point(Double(j), inner), width: 1, height: 1))
            }

            for j in 0..<cornerCount {
                let a0 = Double.pi / 2 - Double.pi * Double(j) / Double(cornerCount)
                let a1 = Double.pi / 2 - Double.pi * Double(j + 1) / Double(cornerCount)
                add(turn1, j, Span(Double(j) / Double(cornerCount), Double(j + 1) / Double(cornerCount)),
                    .sector(center: Point(length, 0), innerRadius: inner, outerRadius: outer, startAngle: a0, endAngle: a1),
                    safeSpeed: safeSpeed)
            }
            for j in 0..<spec.straightLength {
                add(back, j, Span(Double(j), Double(j + 1)),
                    .rect(origin: Point(length - Double(j + 1), -outer), width: 1, height: 1))
            }
            for j in 0..<cornerCount {
                let a0 = -Double.pi / 2 - Double.pi * Double(j) / Double(cornerCount)
                let a1 = -Double.pi / 2 - Double.pi * Double(j + 1) / Double(cornerCount)
                add(turn2, j, Span(Double(j) / Double(cornerCount), Double(j + 1) / Double(cornerCount)),
                    .sector(center: Point(0, 0), innerRadius: inner, outerRadius: outer, startAngle: a0, endAngle: a1),
                    safeSpeed: safeSpeed)
            }

            let loopEnd = squares.count
            for id in laneStart..<loopEnd {
                squares[id].next = id + 1 < loopEnd ? id + 1 : laneStart
                squares[id].previous = id > laneStart ? id - 1 : loopEnd - 1
            }

            // Behind the start line, overlapping the end of turn 2 on the drawing. Inner
            // lanes start further back to offset their shorter corners (3.2).
            let boxes = spec.startBoxes(lane: lane)
            for j in 0..<boxes {
                let x = Double(j - boxes)
                add(start, j, Span(x, x + 1), .rect(origin: Point(x, inner), width: 1, height: 1), isStart: true)
            }
            let startEnd = squares.count
            for id in loopEnd..<startEnd {
                squares[id].next = id + 1 < startEnd ? id + 1 : laneStart
                squares[id].previous = id > loopEnd ? id - 1 : nil
            }
            startPositions.append(StartPosition(lane: lane, car: loopEnd, team: squares[loopEnd].next))
        }

        let spina: [Shape] = [
            .rect(origin: Point(0, -r0), width: length, height: 2 * r0),
            .sector(center: Point(length, 0), innerRadius: 0, outerRadius: r0, startAngle: .pi / 2, endAngle: -.pi / 2),
            .sector(center: Point(0, 0), innerRadius: 0, outerRadius: r0, startAngle: -.pi / 2, endAngle: -3 * .pi / 2),
        ]

        return Track(
            id: spec.id, name: spec.name, laneCount: spec.laneCount, segments: segments,
            squares: squares, startPositions: startPositions, finishSegment: back, spina: spina
        )
    }
}
