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

        for lane in lanes {
            let laneSquares = track.squares.filter { $0.lane == lane && !$0.isStart }
            guard let first = laneSquares.first else {
                problems.append("lane \(lane) has no squares")
                continue
            }
            var visited = Set<SquareID>()
            var id = first.id
            repeat {
                guard visited.insert(id).inserted else { break }
                let square = track.square(id)
                let next = track.square(square.next)
                if next.lane != lane { problems.append("square \(id) leaves lane \(lane) going forward") }
                if next.previous != id { problems.append("square \(next.id) does not point back to \(id)") }
                id = square.next
            } while id != first.id
            if visited.count != laneSquares.count {
                problems.append("lane \(lane) is not a single loop")
            }

            for segment in track.segments {
                let run = track.squares(lane: lane, segment: segment.id)
                if run.isEmpty { problems.append("lane \(lane) has no squares in \(segment.id)") }
                for (a, b) in zip(run, run.dropFirst()) where abs(a.span.upper - b.span.lower) > 1e-9 {
                    problems.append("lane \(lane) has a gap or overlap in \(segment.id) at index \(b.index)")
                }
                if segment.kind == .corner {
                    let speeds = Set(run.map(\.safeSpeed))
                    if speeds.count != 1 || speeds.first! == nil {
                        problems.append("lane \(lane) in \(segment.id) needs one safe speed on every square")
                    }
                } else if run.contains(where: { $0.safeSpeed != nil }) {
                    problems.append("lane \(lane) has a safe speed on straight \(segment.id)")
                }
            }
        }

        for segment in track.segments where segment.kind == .corner {
            let speeds = lanes.compactMap { track.squares(lane: $0, segment: segment.id).first?.safeSpeed }
            if speeds != speeds.sorted() {
                problems.append("safe speeds in \(segment.id) must not fall from inside to outside")
            }
        }

        for square in track.squares {
            if square.lane > 1, track.laneChangeTarget(from: square.id, side: .inside) == nil {
                problems.append("square \(square.id) has no inside lane change target")
            }
            if square.lane < track.laneCount, track.laneChangeTarget(from: square.id, side: .outside) == nil {
                problems.append("square \(square.id) has no outside lane change target")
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
