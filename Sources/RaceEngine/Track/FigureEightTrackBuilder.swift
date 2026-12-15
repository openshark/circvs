import Foundation

/// Two ovals joined where the course crosses itself (28). Lane 1 is always the lane next to
/// the spina being raced round, so a lane's number changes at the middle of each crossing.
public struct FigureEightTrackSpec: Codable, Sendable {
    public var id: String
    public var name: String
    public var laneCount: Int
    public var straightLength: Int
    public var innerRadius: Double
    /// End turns, innermost lane first.
    public var safeSpeeds: [Int]
    public var cornerSquaresPerLane: [Int]
    /// The eighth-turns either side of each crossing, innermost lane first.
    public var bendSafeSpeeds: [Int]
    public var bendSquaresPerLane: [Int]
    /// Gray start boxes per lane, innermost first.
    public var startBoxesPerLane: [Int]

    public init(
        id: String, name: String, laneCount: Int, straightLength: Int, innerRadius: Double, safeSpeeds: [Int],
        cornerSquaresPerLane: [Int], bendSafeSpeeds: [Int], bendSquaresPerLane: [Int], startBoxesPerLane: [Int]
    ) {
        self.id = id
        self.name = name
        self.laneCount = laneCount
        self.straightLength = straightLength
        self.innerRadius = innerRadius
        self.safeSpeeds = safeSpeeds
        self.cornerSquaresPerLane = cornerSquaresPerLane
        self.bendSafeSpeeds = bendSafeSpeeds
        self.bendSquaresPerLane = bendSquaresPerLane
        self.startBoxesPerLane = startBoxesPerLane
    }

    /// Squares from a bend to the middle of the crossing: the crossing's centre lies on the
    /// lanes' boundary there, so both ways share one grid.
    var legHalf: Int { Int(innerRadius) + laneCount / 2 }
}

public enum FigureEightTrackBuilder {
    public static func build(_ spec: FigureEightTrackSpec) -> Track {
        let n = spec.laneCount
        let r0 = spec.innerRadius
        let L = Double(spec.straightLength)
        let h = Double(spec.legHalf)
        let s = 0.5.squareRoot()
        let crossing = Point(L + h * 2.squareRoot(), 0)
        let rightX = L + 2 * h * 2.squareRoot()
        let q = { (p: Int) in n + 1 - p }

        // Race order from the start line: left spina first, then right, crossing twice.
        let segments = [
            Segment(id: "home", kind: .straight, next: "bend1"),
            Segment(id: "bend1", kind: .bend, next: "cross1a"),
            Segment(id: "cross1a", kind: .straight, next: "cross1b"),
            Segment(id: "cross1b", kind: .straight, next: "bend2", insideOnLeft: false),
            Segment(id: "bend2", kind: .bend, next: "far", insideOnLeft: false),
            Segment(id: "far", kind: .straight, next: "turn1", insideOnLeft: false),
            Segment(id: "turn1", kind: .corner, next: "farBack", insideOnLeft: false),
            Segment(id: "farBack", kind: .straight, next: "bend3", insideOnLeft: false),
            Segment(id: "bend3", kind: .bend, next: "cross2a", insideOnLeft: false),
            Segment(id: "cross2a", kind: .straight, next: "cross2b", insideOnLeft: false),
            Segment(id: "cross2b", kind: .straight, next: "bend4"),
            Segment(id: "bend4", kind: .bend, next: "back"),
            Segment(id: "back", kind: .straight, next: "turn2"),
            Segment(id: "turn2", kind: .corner, next: "home"),
            Segment(id: "start", kind: .start, next: "home"),
        ]

        var squares: [Square] = []
        var startPositions: [StartPosition] = []

        func add(_ segment: String, lane: Int, _ index: Int, _ span: Span, _ shape: Shape, safeSpeed: Int? = nil, isStart: Bool = false) {
            squares.append(Square(
                id: squares.count, lane: lane, segment: segment, index: index, span: span,
                next: -1, previous: nil, safeSpeed: safeSpeed, isStart: isStart, shape: shape
            ))
        }
        func arc(_ segment: String, lane: Int, count: Int, center: Point, from a: Double, to b: Double, safe: Int) {
            let inner = r0 + Double(lane - 1)
            for j in 0..<count {
                let f0 = Double(j) / Double(count), f1 = Double(j + 1) / Double(count)
                add(segment, lane: lane, j, Span(f0, f1),
                    .sector(center: center, innerRadius: inner, outerRadius: inner + 1, startAngle: a + (b - a) * f0, endAngle: a + (b - a) * f1),
                    safeSpeed: safe)
            }
        }
        func rect(_ segment: String, lane: Int, _ j: Int, x: Double, y: Double) {
            add(segment, lane: lane, j, Span(Double(j), Double(j + 1)), .rect(origin: Point(x, y), width: 1, height: 1))
        }
        /// Unit squares of a diagonal: `along` from the crossing's centre, `across` toward `side`.
        func leg(_ segment: String, lane: Int, from: Double, heading u: Point, side v: Point, across: Double) {
            for j in 0..<spec.legHalf {
                let a = from + Double(j)
                let corners = [(a, across), (a + 1, across), (a + 1, across + 1), (a, across + 1)].map { along, off in
                    Point(crossing.x + u.x * along + v.x * off, crossing.y + u.y * along + v.y * off)
                }
                add(segment, lane: lane, j, Span(Double(j), Double(j + 1)), .polygon(points: corners))
            }
        }

        /// A run of one lane's start boxes, rearmost box 0.
        func addBoxes(lane: Int, _ range: Range<Int>, leadingTo next: SquareID) {
            let first = squares.count
            for j in range {
                let x = Double(j - spec.startBoxesPerLane[lane - 1])
                add("start", lane: lane, j, Span(x, x + 1), .rect(origin: Point(x, r0 + Double(lane) - 1), width: 1, height: 1), isStart: true)
            }
            for id in first..<squares.count {
                squares[id].next = id + 1 < squares.count ? id + 1 : next
                squares[id].previous = id > first ? id - 1 : nil
            }
        }

        // Saved races hold square ids, so the boxes past the old level grid go after every other square.
        let level = spec.startBoxesPerLane.min()!
        let upRight = Point(s, -s), upLeft = Point(-s, -s), downRight = Point(s, s)
        var loops: [[SquareID]] = []
        for p in 1...n {
            let start = squares.count
            let lane = Double(p), far = Double(q(p))
            for j in 0..<spec.straightLength { rect("home", lane: p, j, x: Double(j), y: r0 + lane - 1) }
            arc("bend1", lane: p, count: spec.bendSquaresPerLane[p - 1], center: Point(L, 0), from: .pi / 2, to: .pi / 4,
                safe: spec.bendSafeSpeeds[p - 1])
            leg("cross1a", lane: p, from: -h, heading: upRight, side: upLeft, across: Double(n / 2) - lane)
            leg("cross1b", lane: q(p), from: 0, heading: upRight, side: upLeft, across: far - Double(n / 2) - 1)
            arc("bend2", lane: q(p), count: spec.bendSquaresPerLane[q(p) - 1], center: Point(rightX, 0),
                from: -3 * .pi / 4, to: -.pi / 2, safe: spec.bendSafeSpeeds[q(p) - 1])
            for j in 0..<spec.straightLength { rect("far", lane: q(p), j, x: rightX + Double(j), y: -(r0 + far)) }
            arc("turn1", lane: q(p), count: spec.cornerSquaresPerLane[q(p) - 1], center: Point(rightX + L, 0),
                from: -.pi / 2, to: .pi / 2, safe: spec.safeSpeeds[q(p) - 1])
            for j in 0..<spec.straightLength {
                rect("farBack", lane: q(p), j, x: rightX + L - Double(j + 1), y: r0 + far - 1)
            }
            arc("bend3", lane: q(p), count: spec.bendSquaresPerLane[q(p) - 1], center: Point(rightX, 0),
                from: .pi / 2, to: 3 * .pi / 4, safe: spec.bendSafeSpeeds[q(p) - 1])
            leg("cross2a", lane: q(p), from: -h, heading: upLeft, side: upRight, across: Double(n / 2) - far)
            leg("cross2b", lane: p, from: 0, heading: upLeft, side: upRight, across: lane - Double(n / 2) - 1)
            arc("bend4", lane: p, count: spec.bendSquaresPerLane[p - 1], center: Point(L, 0), from: -.pi / 4, to: -.pi / 2,
                safe: spec.bendSafeSpeeds[p - 1])
            for j in 0..<spec.straightLength { rect("back", lane: p, j, x: L - Double(j + 1), y: -(r0 + lane)) }
            arc("turn2", lane: p, count: spec.cornerSquaresPerLane[p - 1], center: Point(0, 0), from: -.pi / 2,
                to: -3 * .pi / 2, safe: spec.safeSpeeds[p - 1])

            let end = squares.count
            for id in start..<end {
                squares[id].next = id + 1 < end ? id + 1 : start
                squares[id].previous = id > start ? id - 1 : end - 1
            }
            loops.append(Array(start..<end))

            addBoxes(lane: p, (spec.startBoxesPerLane[p - 1] - level)..<spec.startBoxesPerLane[p - 1], leadingTo: start)
        }
        for p in 1...n {
            let front = loops[p - 1].last! + 1
            let extra = 0..<(spec.startBoxesPerLane[p - 1] - level)
            let rear = extra.isEmpty ? front : squares.count
            addBoxes(lane: p, extra, leadingTo: front)
            if !extra.isEmpty { squares[front].previous = squares.count - 1 }
            startPositions.append(StartPosition(lane: p, car: rear, team: squares[rear].next))
        }

        let legSquares = squares.indices.filter { squares[$0].segment.hasPrefix("cross") }
        for a in legSquares where squares[a].segment.hasPrefix("cross1") {
            let ca = centre(squares[a].shape)
            if let b = legSquares.first(where: {
                squares[$0].segment.hasPrefix("cross2") && hypot(centre(squares[$0].shape).x - ca.x, centre(squares[$0].shape).y - ca.y) < 1e-6
            }) {
                squares[a].coincident = b
                squares[b].coincident = a
            }
        }

        func tip(_ cx: Double, _ dir: Double) -> Shape {
            .polygon(points: [
                Point(cx, -r0), Point(cx + dir * r0 * s, -r0 * s), Point(cx + dir * r0 * 2.squareRoot(), 0),
                Point(cx + dir * r0 * s, r0 * s), Point(cx, r0),
            ])
        }
        let spina: [Shape] = [
            .rect(origin: Point(0, -r0), width: L, height: 2 * r0),
            .sector(center: Point(0, 0), innerRadius: 0, outerRadius: r0, startAngle: -.pi / 2, endAngle: -3 * .pi / 2),
            .sector(center: Point(L, 0), innerRadius: 0, outerRadius: r0, startAngle: -.pi / 2, endAngle: .pi / 2),
            tip(L, 1),
            .rect(origin: Point(rightX, -r0), width: L, height: 2 * r0),
            .sector(center: Point(rightX + L, 0), innerRadius: 0, outerRadius: r0, startAngle: -.pi / 2, endAngle: .pi / 2),
            .sector(center: Point(rightX, 0), innerRadius: 0, outerRadius: r0, startAngle: .pi / 2, endAngle: 3 * .pi / 2),
            tip(rightX, -1),
        ]

        return Track(
            id: spec.id, name: spec.name, laneCount: n, segments: segments,
            squares: squares, startPositions: startPositions, finishSegment: "back", spina: spina
        )
    }

    static func centre(_ shape: Shape) -> Point {
        switch shape {
        case .rect(let o, let w, let h): Point(o.x + w / 2, o.y + h / 2)
        case .sector(let c, let ri, let ro, let a0, let a1):
            Point(c.x + (ri + ro) / 2 * cos((a0 + a1) / 2), c.y + (ri + ro) / 2 * sin((a0 + a1) / 2))
        case .polygon(let points):
            Point(points.map(\.x).reduce(0, +) / Double(points.count), points.map(\.y).reduce(0, +) / Double(points.count))
        }
    }
}
