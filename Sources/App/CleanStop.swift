import NIOConcurrencyHelpers
import Vapor

/// Open live connections, so a restart can close them.
final class LiveSockets: Sendable {
    private let state = NIOLockedValueBox((open: [ObjectIdentifier: (socket: WebSocket, player: UUID?)](), stopping: false))

    /// false once the server is stopping.
    func add(_ ws: WebSocket, player: UUID? = nil) -> Bool {
        let id = ObjectIdentifier(ws)
        guard state.withLockedValue({
            if !$0.stopping { $0.open[id] = (ws, player) }
            return !$0.stopping
        }) else { return false }
        ws.onClose.whenComplete { _ in self.state.withLockedValue { $0.open[id] = nil } }
        return true
    }

    var count: Int { state.withLockedValue { $0.open.count } }

    /// Their pages reconnect as whoever the browser's cookie says by then.
    func close(player: UUID) {
        let theirs = state.withLockedValue { $0.open.values.filter { $0.player == player }.map(\.socket) }
        for ws in theirs { ws.close(code: .goingAway, promise: nil) }
    }

    /// Pages reconnect by themselves. Waits for their goodbyes, but not for one that vanished.
    func closeAll(within limit: Duration = .seconds(2)) async {
        let open = state.withLockedValue {
            $0.stopping = true
            return $0.open.values.map(\.socket)
        }
        for ws in open { ws.close(code: .goingAway, promise: nil) }
        let deadline = ContinuousClock.now + limit
        while count > 0, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }
}

private struct LiveSocketsKey: StorageKey {
    typealias Value = LiveSockets
}

extension Application {
    var liveSockets: LiveSockets {
        if let sockets = storage[LiveSocketsKey.self] { return sockets }
        let sockets = LiveSockets()
        storage[LiveSocketsKey.self] = sockets
        return sockets
    }
}

/// Runs before the server stops: an open socket holds it until Fly kills the machine, and the last saves with it.
/// The limits here and `shutdownTimeout` together stay under `kill_timeout` in fly.toml.
struct CleanStop: LifecycleHandler {
    let store: RaceStore
    var runs: ServerRuns?

    func shutdownAsync(_ app: Application) async {
        await app.liveSockets.closeAll()
        await store.flush(within: .seconds(3))
        // Last, so a stop cut short by Fly counts as a crash at the next start.
        do {
            try await runs?.stop()
        } catch {
            app.logger.warning("Couldn't record a clean stop: \(error)")
        }
    }
}
