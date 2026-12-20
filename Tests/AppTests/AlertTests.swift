@testable import App
import Fluent
import Foundation
import Logging
import NIOConcurrencyHelpers
import Testing
import VaporTesting

@Suite struct AlertTests {
    private final class Outbox: Sendable {
        private let box = NIOLockedValueBox([AlertMessage]())
        var sent: [AlertMessage] { box.withLockedValue { $0 } }
        func add(_ message: AlertMessage) { box.withLockedValue { $0.append(message) } }
    }

    private func alerts(_ outbox: Outbox, failing: Bool = false) -> Alerts {
        Alerts(window: 600, logger: Logger(label: "test"), flushesItself: false) { message in
            if failing { throw Abort(.badGateway) }
            outbox.add(message)
        }
    }

    // MARK: Channel

    @Test func theAddressSaysWhichServiceItIs() throws {
        #expect(AlertChannel(url: nil) == nil)
        #expect(AlertChannel(url: "  ") == nil)
        #expect(AlertChannel(url: "http://ntfy.sh/plain") == nil)
        #expect(AlertChannel(url: "https://ntfy.sh/circvs-x7")?.kind == .ntfy)
        #expect(AlertChannel(url: "https://discord.com/api/webhooks/1/abc")?.kind == .discord)
        #expect(AlertChannel(url: "https://hooks.slack.com/services/T/B/x")?.kind == .slack)
        #expect(AlertChannel(url: "https://ntfy.sh/t", email: " ")?.email == nil)
    }

    @Test func eachServiceGetsItsOwnShape() throws {
        let message = AlertMessage(title: "circvs: server error", text: "500 GET /api/x: broken", level: .problem)
        let ntfy = try AlertChannel(url: "https://ntfy.sh/t", email: "me@example.com", link: "https://site/admin#errors")!.request(for: message)
        #expect(ntfy.method == .POST)
        #expect(ntfy.headers.first(name: "Title") == "circvs: server error")
        #expect(ntfy.headers.first(name: "Priority") == "high")
        #expect(ntfy.headers.first(name: "Email") == "me@example.com")
        #expect(ntfy.headers.first(name: "Click") == "https://site/admin#errors")
        #expect(ntfy.body.map { String(buffer: $0) } == "500 GET /api/x: broken")

        let discord = try AlertChannel(url: "https://discord.com/api/webhooks/1/abc")!.request(for: message)
        let content = try JSONDecoder().decode([String: String].self, from: Data(String(buffer: discord.body!).utf8))
        #expect(content == ["content": "**circvs: server error**\n500 GET /api/x: broken"])

        let slack = try AlertChannel(url: "https://hooks.slack.com/services/T/B/x")!.request(for: message)
        #expect(try JSONDecoder().decode([String: String].self, from: Data(String(buffer: slack.body!).utf8))["text"]?.hasPrefix("*circvs") == true)
    }

    @Test func ntfyHeadersStayOnOneLine() throws {
        let message = AlertMessage(title: "two\nlines é", text: "", level: .info)
        let request = try AlertChannel(url: "https://ntfy.sh/t")!.request(for: message)
        #expect(request.headers.first(name: "Title") == "two lines  ")
        #expect(request.headers.first(name: "Priority") == "low")
    }

    // MARK: Throttling

    @Test func theFirstErrorGoesAtOnceAndTheRestWaitForTheWindow() async {
        let outbox = Outbox(), alerts = alerts(outbox), start = Date(timeIntervalSince1970: 0)
        await alerts.error("first", at: start)
        await alerts.error("second", at: start.addingTimeInterval(10))
        await alerts.error("third\nwith detail", at: start.addingTimeInterval(20))
        #expect(outbox.sent.map(\.text) == ["first"])
        await alerts.flush(at: start.addingTimeInterval(600))
        #expect(outbox.sent.count == 2)
        #expect(outbox.sent[1].title == "circvs: 2 more errors")
        #expect(outbox.sent[1].text == "The latest:\nthird\nwith detail")
        // Nothing waits, so nothing more goes.
        await alerts.flush(at: start.addingTimeInterval(1_200))
        #expect(outbox.sent.count == 2)
        // A window after the last message, an error goes at once again.
        await alerts.error("later", at: start.addingTimeInterval(1_300))
        #expect(outbox.sent.last?.text == "later")
    }

    @Test func playersBrowserErrorsAreNotSent() {
        #expect(!Alerts.wanted("Client error [TypeError] x is undefined"))
        #expect(Alerts.wanted("500 GET /api/rooms: broken"))
    }

    @Test func longErrorsAreCut() {
        let text = (1...10).map { "line \($0)" }.joined(separator: "\n")
        #expect(Alerts.firstLines(text) == "line 1\nline 2\nline 3\nline 4")
        #expect(Alerts.firstLines(String(repeating: "x", count: 1_000)).count == 400)
    }

    @Test func aFailedSendIsOnlyAWarning() async {
        let outbox = Outbox(), errors = RecentErrors()
        let alerts = Alerts(logger: Logger(label: "test") { _ in RecentErrorsLog(base: SwiftLogNoOpLogHandler(), errors: errors) },
                            flushesItself: false) { _ in throw Abort(.badGateway) }
        await alerts.error("broken")
        #expect(outbox.sent.isEmpty)
        #expect(errors.view.total == 0)
    }

    @Test func theLogsErrorsReachTheObserver() {
        let errors = RecentErrors(), seen = NIOLockedValueBox([String]())
        errors.onAdd { text in seen.withLockedValue { $0.append(text) } }
        errors.add("a")
        errors.add("a")
        #expect(seen.withLockedValue { $0 } == ["a", "a"])
    }

    // MARK: Starts and stops

    @Test func startsSayHowTheRunBeforeEnded() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            // configure recorded this test's own start.
            let first = try #require(try await ServerRun.query(on: app.db).first())
            #expect(first.stoppedAt == nil)

            let next = ServerRuns(db: app.db)
            #expect(try await next.start(version: "0.2.0 (b)", at: Date().addingTimeInterval(60)) == .unclean(started: first.startedAt, version: first.version))
            try await next.stop()
            #expect(try await ServerRuns(db: app.db).start(version: "0.2.0 (c)", at: Date().addingTimeInterval(120)) == .clean)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @Test func aStartAlertWarnsOnlyAfterACrash() async {
        let outbox = Outbox(), alerts = alerts(outbox)
        await alerts.started("0.2.0 (a)", after: .clean)
        await alerts.started("0.2.0 (a)", after: .unclean(started: Date(timeIntervalSince1970: 0), version: "0.1.9 (z)"))
        #expect(outbox.sent.map(\.level) == [.info, .problem])
        #expect(outbox.sent[1].title == "circvs restarted after a crash")
        #expect(outbox.sent[1].text.contains("0.1.9 (z)"))
    }

    @Test func adminsSeeWhetherAlertsAreOn() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let staff = try await Client(app).admin()
            let view = try #require(try await staff.call(.GET, "api/admin/alerts", as: AlertsView.self))
            #expect(view.channel == nil)
            try await staff.call(.POST, "api/admin/alerts/test", as: String.self, status: .conflict)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}
