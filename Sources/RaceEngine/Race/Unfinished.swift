/// A chariot still running when the race ended, and how far short it was.
public struct Unfinished: Codable, Sendable, Hashable {
    public var faction: Faction
    /// Fewest MFs still needed to finish.
    public var mfToFinish: Int
}

extension Track {
    /// Fewest MFs from a team's square over the finish line on a clear track, by forward steps and lane
    /// changes. The step over the line counts (10.4); other chariots, wrecks and corner speeds don't.
    func mfToFinish(from team: SquareID, cornersEntered: Int) -> Int {
        cornersEntered < finishMFs.count ? finishMFs[cornersEntered][team] : 0
    }

    /// `mfToFinish` for every square, by corners entered so far. Worked back from the finish one corner at a time.
    func finishTable() -> [[Int]] {
        let corners = segments.filter { $0.kind == .corner }.map(\.id)
        guard !corners.isEmpty else { return [] }
        var into: [[(from: SquareID, cost: Int)]] = Array(repeating: [], count: squares.count)
        for s in squares {
            into[s.next].append((s.id, MoveAction.forward.cost))
            for side in [Side.outside, .inside] {
                if let target = laneChangeTarget(from: s.id, side: side) { into[target.id].append((s.id, cost(of: .laneChange(side), to: target.id))) }
            }
        }
        var table: [[Int]] = []
        var beyond = Array(repeating: 0, count: squares.count)
        for entered in (0..<LapMarkers.total).reversed() {
            let corner = corners[entered % corners.count]
            var best = Array(repeating: Int.max, count: squares.count)
            // `due[n]` holds squares that may need n MFs.
            var due: [[SquareID]] = []
            func reach(_ target: SquareID, at mfs: Int) {
                for (from, cost) in into[target] where mfs + cost < best[from] {
                    best[from] = mfs + cost
                    while due.count <= mfs + cost { due.append([]) }
                    due[mfs + cost].append(from)
                }
            }
            for s in squares where s.segment == corner { reach(s.id, at: beyond[s.id]) }
            var n = 0
            while n < due.count {
                // Stepping into the corner counts it, so no route within this half lap runs through its squares.
                for id in due[n] where best[id] == n && squares[id].segment != corner { reach(id, at: n) }
                n += 1
            }
            table.insert(best, at: 0)
            beyond = best
        }
        return table
    }
}

extension Race {
    /// Chariots running at the end, nearest the finish first. Equal counts are a tie, listed from the inner lane.
    public var unfinished: [Unfinished] {
        guard stage == .over else { return [] }
        let key = { (c: RaceChariot) in
            (track.mfToFinish(from: c.team, cornersEntered: c.cornersEntered), track.square(c.team).lane, c.faction)
        }
        return chariots.filter { $0.status == .racing }.sorted { key($0) < key($1) }
            .map { Unfinished(faction: $0.faction, mfToFinish: key($0).0) }
    }
}
