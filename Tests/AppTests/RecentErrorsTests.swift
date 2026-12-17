@testable import App
import Foundation
import Logging
import Testing
import VaporTesting

@Suite struct RecentErrorsTests {
    private struct Quiet: LogHandler {
        var logLevel = Logger.Level.trace
        var metadata: Logger.Metadata = [:]
        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }
        func log(event: LogEvent) {}
    }

    @Test func repeatsAreCountedAndTheOldestFallsOff() {
        let errors = RecentErrors(keep: 2)
        for (i, text) in ["a", "b", "a", "c"].enumerated() { errors.add(text, at: Date(timeIntervalSince1970: Double(i))) }
        #expect(errors.view.total == 4)
        #expect(errors.view.errors.map(\.text) == ["c", "a"])
        #expect(errors.view.errors[1] == .init(first: Date(timeIntervalSince1970: 0), last: Date(timeIntervalSince1970: 2), count: 2, text: "a"))
    }

    @Test func onlyErrorsAreKeptFromTheLog() {
        let errors = RecentErrors(), logger = Logger(label: "test") { _ in RecentErrorsLog(base: Quiet(), errors: errors) }
        logger.warning("wrong move")
        logger.error("broken")
        #expect(errors.view.errors.map(\.text) == ["broken"])
    }

    @Test func theServersOwnFailuresAreLoggedAndPlayersMistakesAreNot() async throws {
        let errors = RecentErrors(), app = try await Application.make(.testing)
        app.logger = Logger(label: "test") { _ in RecentErrorsLog(base: Quiet(), errors: errors) }
        app.middleware.use(ServerErrorMiddleware())
        app.get("broken") { _ -> String in throw CocoaError(.fileNoSuchFile) }
        for (path, status) in [("refused", HTTPStatus.conflict), ("full", .serviceUnavailable)] {
            app.get(.constant(path)) { _ -> String in throw Abort(status) }
        }
        for path in ["broken", "refused", "full", "nowhere"] { try await app.testing().test(.GET, path) { _ in } }
        #expect(errors.view.errors.count == 1)
        #expect(errors.view.errors.first?.text.hasPrefix("500 GET /broken: ") == true)
        try await app.asyncShutdown()
    }
}
