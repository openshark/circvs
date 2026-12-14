@testable import App
import Foundation

/// Time moves only on `advance`, which runs every timer that falls due and waits for it.
final class ManualClock: TurnClock, @unchecked Sendable {
    private struct Pending {
        var deadline: Date
        var action: @Sendable () async -> Void
    }

    private let lock = NSLock()
    private var state = (now: Date(timeIntervalSinceReferenceDate: 0), pending: [Pending]())

    private func locked<T>(_ body: (inout (now: Date, pending: [Pending])) -> T) -> T {
        lock.withLock { body(&state) }
    }

    var now: Date { locked { $0.now } }

    func schedule(at deadline: Date, _ action: @escaping @Sendable () async -> Void) {
        locked { $0.pending.append(Pending(deadline: deadline, action: action)) }
    }

    func advance(by seconds: Double) async {
        let end = now.addingTimeInterval(seconds)
        while let next = locked({ s -> Pending? in
            guard let i = s.pending.indices.filter({ s.pending[$0].deadline <= end }).min(by: { s.pending[$0].deadline < s.pending[$1].deadline })
            else { return nil }
            s.now = max(s.now, s.pending[i].deadline)
            return s.pending.remove(at: i)
        }) {
            await next.action()
        }
        locked { $0.now = end }
    }
}
