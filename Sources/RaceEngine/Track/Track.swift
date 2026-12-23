public typealias SquareID = Int

public enum SegmentKind: String, Codable, Sendable {
    case straight
    case corner
    /// Gray start boxes behind the start line; left behind once the race is under way (3.8).
    case start
    /// Curved like a corner, with safe speeds, but no lap marker (10.1).
    case bend
}

public struct Segment: Codable, Sendable, Hashable {
    public var id: String
    public var kind: SegmentKind
    public var next: String
    /// Lane 1 is on the driver's left. False where the course loops the other way round a
    /// second spina, so wheels and horses keep their physical side.
    public var insideOnLeft: Bool

    public init(id: String, kind: SegmentKind, next: String, insideOnLeft: Bool = true) {
        self.id = id
        self.kind = kind
        self.next = next
        self.insideOnLeft = insideOnLeft
    }
}

/// Position along a segment, shared by all lanes of that segment: square units on a
/// straight, fraction of the turn in a corner. Squares in neighbouring lanes are compared
/// by span to decide "beside", "partially behind" and "parallel".
public struct Span: Codable, Sendable, Hashable {
    public var lower: Double
    public var upper: Double

    public init(_ lower: Double, _ upper: Double) {
        self.lower = lower
        self.upper = upper
    }

    public var mid: Double { (lower + upper) / 2 }

    public func contains(_ x: Double) -> Bool { x >= lower - Span.epsilon && x < upper - Span.epsilon }

    public func overlaps(_ other: Span) -> Bool {
        lower < other.upper - Span.epsilon && other.lower < upper - Span.epsilon
    }

    /// Squares sharing a rear or front edge across the lane line, e.g. on a corner's
    /// wedge boundaries (6.4.2.3).
    public func isParallel(to other: Span) -> Bool {
        abs(lower - other.lower) < Span.epsilon || abs(upper - other.upper) < Span.epsilon
    }

    static let epsilon = 1e-9
}

public struct Point: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// Drawing geometry only; rules never read it.
public enum Shape: Codable, Sendable, Hashable {
    case rect(origin: Point, width: Double, height: Double)
    /// Annular sector, angles in radians, SVG orientation (y down).
    case sector(center: Point, innerRadius: Double, outerRadius: Double, startAngle: Double, endAngle: Double)
    case polygon(points: [Point])
}

public struct Square: Codable, Sendable, Identifiable, Hashable {
    public var id: SquareID
    /// 1 is the innermost lane, next to the spina.
    public var lane: Int
    public var segment: String
    public var index: Int
    public var span: Span
    public var next: SquareID
    /// Nil for the rearmost start box of each lane.
    public var previous: SquareID?
    /// Printed maximum safe speed; corner squares only (6.3.1.1).
    public var safeSpeed: Int?
    /// Gray start square (3.8).
    public var isStart: Bool
    public var shape: Shape
    /// The other way's square on the same ground where the course crosses itself (28).
    public var coincident: SquareID? = nil
}

public struct StartPosition: Codable, Sendable, Hashable {
    public var lane: Int
    public var car: SquareID
    public var team: SquareID
}

public struct Track: Codable, Sendable {
    public var id: String
    public var name: String
    public var laneCount: Int
    public var segments: [Segment]
    public var squares: [Square] { didSet { index() } }
    public var startPositions: [StartPosition]
    /// The race ends when the last stretch of this segment is completed (3.8, 10.2).
    public var finishSegment: String
    public var spina: [Shape]
    /// Lane runs by segment, so `beside` doesn't scan the whole track on every move.
    private var runs: [String: [Int: [Square]]] = [:]
    private var besides: [[[SquareID]]] = []
    /// [corners entered][square]: fewest MFs still needed to finish, which ranks chariots during and after a race.
    public private(set) var finishMFs: [[Int]] = []

    private enum CodingKeys: String, CodingKey {
        case id, name, laneCount, segments, squares, startPositions, finishSegment, spina
    }

    init(id: String, name: String, laneCount: Int, segments: [Segment], squares: [Square], startPositions: [StartPosition],
         finishSegment: String, spina: [Shape]) {
        self.id = id
        self.name = name
        self.laneCount = laneCount
        self.segments = segments
        self.squares = squares
        self.startPositions = startPositions
        self.finishSegment = finishSegment
        self.spina = spina
        index()
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  laneCount: try c.decode(Int.self, forKey: .laneCount), segments: try c.decode([Segment].self, forKey: .segments),
                  squares: try c.decode([Square].self, forKey: .squares),
                  startPositions: try c.decode([StartPosition].self, forKey: .startPositions),
                  finishSegment: try c.decode(String.self, forKey: .finishSegment), spina: try c.decode([Shape].self, forKey: .spina))
    }

    private mutating func index() {
        runs = Dictionary(grouping: squares, by: \.segment).mapValues {
            Dictionary(grouping: $0, by: \.lane).mapValues { $0.sorted { $0.index < $1.index } }
        }
        besides = squares.map { s in
            [Side.inside, .outside].map { side in
                (runs[s.segment]?[s.lane + side.laneDelta] ?? []).filter { $0.span.overlaps(s.span) }.map(\.id)
            }
        }
        finishMFs = finishTable()
    }

    public func square(_ id: SquareID) -> Square { squares[id] }

    /// Start boxes matter only while some chariot still occupies one (3.8).
    public func isStartPhase(occupied: some Sequence<SquareID>) -> Bool {
        occupied.contains { square($0).isStart }
    }

    public func segment(_ id: String) -> Segment? { segments.first { $0.id == id } }

    /// One id per patch of ground: a crossing square and its coincident twin share it.
    public func cell(_ id: SquareID) -> SquareID { min(id, square(id).coincident ?? id) }

    /// House rule (ttt, 2026-12-22), by the book too: the squares both ways share have no inside or outside.
    public func isNeutral(_ id: SquareID) -> Bool { square(id).coincident != nil }

    /// MFs for a step landing its team on `target`: a lane change onto neutral ground costs 1 either way.
    public func cost(of action: MoveAction, to target: SquareID) -> Int {
        if case .laneChange = action, isNeutral(target) { return 1 }
        return action.cost
    }

    public func isLeft(_ side: Side, at id: SquareID) -> Bool {
        (side == .inside) == (segment(square(id).segment)?.insideOnLeft ?? true)
    }

    public func squares(lane: Int, segment: String) -> [Square] {
        runs[segment]?[lane] ?? []
    }

    public enum Side: String, Codable, Sendable, Hashable {
        case inside
        case outside

        var laneDelta: Int { self == .inside ? -1 : 1 }
    }

    /// Squares in the neighbouring lane whose span overlaps this square's.
    public func beside(_ id: SquareID, side: Side) -> [Square] {
        besideIDs(id, side: side).map(square)
    }

    func besideIDs(_ id: SquareID, side: Side) -> [SquareID] {
        besides[id][side == .inside ? 0 : 1]
    }

    /// Where a lane change starting from `id` lands: one square forward, then sideways
    /// (6.4.1). In a corner the inside move goes sideways and back, the outside move
    /// sideways and forward (6.4.2.1–6.4.2.2); on parallel squares straight sideways (6.4.2.3).
    public func laneChangeTarget(from id: SquareID, side: Side) -> Square? {
        let forward = square(square(id).next)
        let candidates = beside(forward.id, side: side)
        if let parallel = candidates.first(where: { $0.span.isParallel(to: forward.span) }) { return parallel }
        switch side {
        case .inside: return candidates.first { $0.span.contains(forward.span.lower) }
        case .outside: return candidates.last { $0.span.overlaps(forward.span) }
        }
    }

    public enum Relation: Sendable, Equatable {
        case parallel
        case partiallyBehind
        case partiallyAhead
        case notBeside
    }

    /// Relation of `a` to `b`, for squares in neighbouring lanes of the same segment.
    public func relation(of a: SquareID, to b: SquareID) -> Relation {
        let sa = square(a), sb = square(b)
        guard sa.segment == sb.segment, abs(sa.lane - sb.lane) == 1, sa.span.overlaps(sb.span) else {
            return .notBeside
        }
        if sa.span.isParallel(to: sb.span) { return .parallel }
        return sa.span.mid < sb.span.mid ? .partiallyBehind : .partiallyAhead
    }
}
