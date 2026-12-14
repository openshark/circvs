import Foundation
import Vapor

/// Turn timers read and wait on this, so tests can move time instead of sleeping.
protocol TurnClock: Sendable {
    var now: Date { get }
    func schedule(at deadline: Date, _ action: @escaping @Sendable () async -> Void)
}

struct LiveClock: TurnClock {
    var now: Date { Date() }

    func schedule(at deadline: Date, _ action: @escaping @Sendable () async -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0)))
            await action()
        }
    }
}

extension Application {
    private struct TurnClockKey: StorageKey { typealias Value = any TurnClock }

    var turnClock: any TurnClock {
        get { storage[TurnClockKey.self] ?? LiveClock() }
        set { storage[TurnClockKey.self] = newValue }
    }
}
