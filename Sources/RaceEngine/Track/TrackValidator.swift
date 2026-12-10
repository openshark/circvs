/// Checks a track meets every assumption the rules make about the board.
public enum TrackValidator {
    public static func problems(in track: Track) -> [String] {
        var problems: [String] = []
        let lanes = 1...track.laneCount

        for (i, square) in track.squares.enumerated() where square.id != i {
            problems.append("square at position \(i) has id \(square.id)")
        }
        guard problems.isEmpty else { return problems }

        let segmentIDs = Set(track.segments.map(\.id))
        for segment in track.segments where !segmentIDs.contains(segment.next) {
            problems.append("segment \(segment.id) continues into unknown segment \(segment.next)")
        }
        if !segmentIDs.contains(track.finishSegment) {
            problems.append("finish segment \(track.finishSegment) does not exist")
        }

        var looped = Set<SquareID>()
        for start in track.squares where !start.isStart && !looped.contains(start.id) {
            var id = start.id
            repeat {
                guard looped.insert(id).inserted else {
                    problems.append("square \(id) is reached twice going forward")
                    break
                }
                let square = track.square(id)
                let next = track.square(square.next)
                if next.isStart { problems.append("square \(id) runs back into the start boxes") }
                if next.previous != id { problems.append("square \(next.id) does not point back to \(id)") }
                if next.lane != square.lane {
                    let flips = track.segment(next.segment)?.insideOnLeft != track.segment(square.segment)?.insideOnLeft
                    if !flips || next.lane != track.laneCount + 1 - square.lane {
                        problems.append("square \(id) leaves lane \(square.lane) going forward")
                    }
                }
                id = square.next
            } while id != start.id && problems.count < 50
        }

        for lane in lanes {
            for segment in track.segments {
                let run = track.squares(lane: lane, segment: segment.id)
                if run.isEmpty { problems.append("lane \(lane) has no squares in \(segment.id)") }
                for (a, b) in zip(run, run.dropFirst()) where abs(a.span.upper - b.span.lower) > 1e-9 {
                    problems.append("lane \(lane) has a gap or overlap in \(segment.id) at index \(b.index)")
                }
                if segment.kind.isCurved {
                    let speeds = Set(run.map(\.safeSpeed))
                    if speeds.count != 1 || speeds.first! == nil {
                        problems.append("lane \(lane) in \(segment.id) needs one safe speed on every square")
                    }
                } else if run.contains(where: { $0.safeSpeed != nil }) {
                    problems.append("lane \(lane) has a safe speed on straight \(segment.id)")
                }
            }
        }

        for segment in track.segments where segment.kind.isCurved {
            let speeds = lanes.compactMap { track.squares(lane: $0, segment: segment.id).first?.safeSpeed }
            if speeds != speeds.sorted() {
                problems.append("safe speeds in \(segment.id) must not fall from inside to outside")
            }
        }

        for square in track.squares {
            // Sides are those of the square stepped into first (6.4.1).
            let lane = track.square(square.next).lane
            if lane > 1, track.laneChangeTarget(from: square.id, side: .inside) == nil {
                problems.append("square \(square.id) has no inside lane change target")
            }
            if lane < track.laneCount, track.laneChangeTarget(from: square.id, side: .outside) == nil {
                problems.append("square \(square.id) has no outside lane change target")
            }
        }

        for square in track.squares {
            if let twin = square.coincident, track.square(twin).coincident != square.id {
                problems.append("square \(square.id) and \(twin) must coincide both ways")
            }
        }

        let startLanes = track.startPositions.map(\.lane)
        if startLanes.sorted() != Array(lanes) {
            problems.append("need exactly one start position per lane")
        }
        for start in track.startPositions {
            let car = track.square(start.car)
            if !car.isStart || car.lane != start.lane || car.previous != nil {
                problems.append("lane \(start.lane) car must start on its rearmost gray square")
            }
            var id = start.car
            for _ in track.squares where track.square(id).isStart { id = track.square(id).next }
            if track.square(id).isStart { problems.append("lane \(start.lane) start boxes never reach the track") }
            if car.next != start.team { problems.append("lane \(start.lane) team must start directly ahead of the car") }
        }

        return problems
    }
}

extension SegmentKind {
    public var isCurved: Bool { self == .corner || self == .bend }
}
