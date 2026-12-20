import Logging
import NIOConcurrencyHelpers
import Vapor

/// What went wrong since the server started, for the admin page. Held in memory: the server's log keeps the rest.
final class RecentErrors: Sendable {
    struct Entry: Content, Equatable {
        var first: Date
        var last: Date
        var count: Int
        var text: String
    }

    struct View: Content {
        var since: Date
        var total: Int
        /// Newest first.
        var errors: [Entry]
    }

    /// The log is set up once for the whole process, so its errors are too.
    static let shared = RecentErrors()

    private let keep: Int
    private let started: Date
    private let state = NIOLockedValueBox((total: 0, entries: [Entry]()))
    private let observer = NIOLockedValueBox<(@Sendable (String) -> Void)?>(nil)

    init(keep: Int = 50, started: Date = Date()) {
        self.keep = keep
        self.started = started
    }

    /// Called with each error as it is added, such as to send an alert.
    func onAdd(_ observe: @escaping @Sendable (String) -> Void) {
        observer.withLockedValue { $0 = observe }
    }

    func add(_ text: String, at now: Date = Date()) {
        let text = String(text.prefix(2_000))
        defer { observer.withLockedValue { $0 }?(text) }
        state.withLockedValue { state in
            state.total += 1
            var entry = Entry(first: now, last: now, count: 1, text: text)
            if let i = state.entries.firstIndex(where: { $0.text == text }) {
                let seen = state.entries.remove(at: i)
                entry.first = seen.first
                entry.count += seen.count
            }
            state.entries.insert(entry, at: 0)
            if state.entries.count > keep { state.entries.removeLast() }
        }
    }

    var view: View { state.withLockedValue { View(since: started, total: $0.total, errors: $0.entries) } }
}

/// Passes everything on, and keeps what was logged as an error.
struct RecentErrorsLog: LogHandler {
    var base: any LogHandler
    var errors = RecentErrors.shared

    var logLevel: Logger.Level {
        get { base.logLevel }
        set { base.logLevel = newValue }
    }
    var metadata: Logger.Metadata {
        get { base.metadata }
        set { base.metadata = newValue }
    }
    var metadataProvider: Logger.MetadataProvider? {
        get { base.metadataProvider }
        set { base.metadataProvider = newValue }
    }
    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { base[metadataKey: key] }
        set { base[metadataKey: key] = newValue }
    }

    func log(event: LogEvent) {
        base.log(event: event)
        if event.level >= .error { errors.add(event.message.description) }
    }
}

/// Vapor logs a failed request as a warning, whoever's fault it was. This logs the server's own as errors.
struct ServerErrorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: req)
        } catch {
            // 503 is the site being full, not broken.
            let status = (error as? any AbortError)?.status ?? .internalServerError
            if status.code >= 500, status != .serviceUnavailable, !(error is CancellationError) {
                req.logger.error("\(status.code) \(req.method) \(req.url.path): \(String(reflecting: error))")
            }
            throw error
        }
    }
}
