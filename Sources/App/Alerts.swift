import Fluent
import NIOConcurrencyHelpers
import Vapor

/// One message for the site's owner.
struct AlertMessage: Equatable, Sendable {
    enum Level: Equatable, Sendable { case info, problem }

    var title: String
    var text: String
    var level: Level
}

/// Where alerts go, from `ALERT_URL`: an ntfy topic (`https://ntfy.sh/<secret topic>`), or a Discord or Slack webhook.
/// `ALERT_EMAIL` asks ntfy to copy each alert to that address as well.
struct AlertChannel: Equatable, Sendable {
    enum Kind: String, Equatable, Sendable { case ntfy, discord, slack }

    var url: String
    var kind: Kind
    var email: String?
    /// Opened from an ntfy notification.
    var link: String?

    /// nil when `url` is missing or not an https address, so alerts are off.
    init?(url: String?, email: String? = nil, link: String? = nil) {
        guard let url = url?.trimmingCharacters(in: .whitespacesAndNewlines), let parts = URLComponents(string: url),
              parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(), !host.isEmpty, parts.user == nil else { return nil }
        self.url = url
        if ["discord.com", "discordapp.com"].contains(host), parts.path.hasPrefix("/api/webhooks/") {
            kind = .discord
        } else if host == "hooks.slack.com" {
            kind = .slack
        } else {
            kind = .ntfy
        }
        self.email = email.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) }
        self.link = link
    }

    /// Both Discord and Slack cut long messages, Discord at 2,000 characters.
    func request(for message: AlertMessage) throws -> ClientRequest {
        var headers = HTTPHeaders()
        let body: ByteBuffer
        switch kind {
        case .ntfy:
            // ntfy reads its options from headers, which must stay on one line of plain text.
            let plain = { (s: String) in String(s.unicodeScalars.map { $0.isASCII && $0.value >= 32 ? Character($0) : " " }) }
            headers.add(name: "Title", value: plain(message.title))
            headers.add(name: "Priority", value: message.level == .problem ? "high" : "low")
            headers.add(name: "Tags", value: message.level == .problem ? "warning" : "white_check_mark")
            if let email { headers.add(name: "Email", value: plain(email)) }
            if let link { headers.add(name: "Click", value: plain(link)) }
            headers.contentType = .plainText
            body = ByteBuffer(string: message.text)
        case .discord:
            headers.contentType = .json
            body = ByteBuffer(data: try JSONEncoder().encode(["content": String("**\(message.title)**\n\(message.text)".prefix(1_900))]))
        case .slack:
            headers.contentType = .json
            body = ByteBuffer(data: try JSONEncoder().encode(["text": String("*\(message.title)*\n\(message.text)".prefix(3_000))]))
        }
        return ClientRequest(method: .POST, url: URI(string: url), headers: headers, body: body)
    }
}

/// Tells the site's owner when the server logs an error, and each time it starts.
/// At most one error message goes out per `window`: the errors after it wait, and go out together when the window ends.
actor Alerts {
    typealias Send = @Sendable (AlertMessage) async throws -> Void

    private let send: Send
    private let window: TimeInterval
    private let logger: Logger
    /// Off in tests, which call `flush` themselves.
    private let flushesItself: Bool
    private var lastSent: Date?
    private var held: (count: Int, latest: String)?
    private var flushing = false

    init(window: TimeInterval = 600, logger: Logger, flushesItself: Bool = true, send: @escaping Send) {
        self.window = window
        self.logger = logger
        self.flushesItself = flushesItself
        self.send = send
    }

    /// Errors that come from players' browsers stay on the admin page: an extension or an old phone can make them by the hundred.
    static func wanted(_ text: String) -> Bool { !text.hasPrefix("Client error") }

    func error(_ text: String, at now: Date = Date()) async {
        let text = Self.firstLines(text)
        if let lastSent, now.timeIntervalSince(lastSent) < window {
            held = (count: (held?.count ?? 0) + 1, latest: text)
            if flushesItself, !flushing {
                flushing = true
                let wait = window - now.timeIntervalSince(lastSent)
                Task {
                    try? await Task.sleep(for: .seconds(wait))
                    await self.flush()
                }
            }
            return
        }
        lastSent = now
        await deliver(AlertMessage(title: "circvs: server error", text: text, level: .problem))
    }

    /// Sends the errors that waited, if any.
    func flush(at now: Date = Date()) async {
        flushing = false
        guard let held else { return }
        self.held = nil
        lastSent = now
        let count = held.count == 1 ? "1 more error" : "\(held.count) more errors"
        await deliver(AlertMessage(title: "circvs: \(count)", text: "The latest:\n\(held.latest)", level: .problem))
    }

    func started(_ version: String, after last: ServerRuns.LastStop) async {
        let message = switch last {
        case .none:
            AlertMessage(title: "circvs started", text: "\(version), the first start recorded.", level: .info)
        case .clean:
            AlertMessage(title: "circvs started", text: "\(version), after a clean stop (a deploy or restart).", level: .info)
        case .unclean(let started, let before):
            AlertMessage(title: "circvs restarted after a crash",
                         text: "\(version) is up. The run before it (\(before), started \(ISO8601DateFormatter().string(from: started))) never stopped cleanly: a crash, running out of memory, or the machine failing. `fly logs` has the end of it.",
                         level: .problem)
        }
        await deliver(message)
    }

    func test(by admin: String) async throws {
        try await send(AlertMessage(title: "circvs: test alert", text: "Sent from the admin page by \(admin). Alerts work.", level: .info))
    }

    private func deliver(_ message: AlertMessage) async {
        do {
            try await send(message)
        } catch {
            // A warning, not an error: an error would raise another alert.
            logger.warning("Couldn't send an alert: \(String(reflecting: error))")
        }
    }

    /// The first few lines, enough to say what broke; the admin page and `fly logs` have the rest.
    static func firstLines(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(4).joined(separator: "\n")
        return String(lines.prefix(400))
    }
}

/// Each start of the server, so the next one can tell whether it stopped cleanly.
final class ServerRun: Model, @unchecked Sendable {
    static let schema = "server_runs"

    @ID(key: .id) var id: UUID?
    @Field(key: "version") var version: String
    @Field(key: "started_at") var startedAt: Date
    /// Set only by a clean stop.
    @OptionalField(key: "stopped_at") var stoppedAt: Date?

    init() {}

    init(version: String, startedAt: Date) {
        self.version = version
        self.startedAt = startedAt
    }
}

struct CreateServerRuns: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(ServerRun.schema)
            .id()
            .field("version", .string, .required)
            .field("started_at", .datetime, .required)
            .field("stopped_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(ServerRun.schema).delete()
    }
}

final class ServerRuns: Sendable {
    enum LastStop: Equatable, Sendable {
        case none
        case clean
        case unclean(started: Date, version: String)
    }

    private let db: any Database
    private let current = NIOLockedValueBox<UUID?>(nil)

    init(db: any Database) { self.db = db }

    /// Records this start, and says how the run before it ended. Keeps the last 200 runs.
    func start(version: String, at now: Date = Date()) async throws -> LastStop {
        let last = try await ServerRun.query(on: db).sort(\.$startedAt, .descending).first()
        let run = ServerRun(version: version, startedAt: now)
        try await run.save(on: db)
        current.withLockedValue { $0 = run.id }
        // SQLite refuses an offset without a limit.
        let old = try await ServerRun.query(on: db).sort(\.$startedAt, .descending).offset(200).limit(1_000).all().compactMap(\.id)
        if !old.isEmpty { try await ServerRun.query(on: db).filter(\.$id ~~ old).delete() }
        guard let last else { return .none }
        return last.stoppedAt == nil ? .unclean(started: last.startedAt, version: last.version) : .clean
    }

    /// The last thing a clean stop does.
    func stop(at now: Date = Date()) async throws {
        guard let id = current.withLockedValue({ $0 }) else { return }
        try await ServerRun.query(on: db).filter(\.$id == id).set(\.$stoppedAt, to: now).update()
    }
}

private struct AlertsKey: StorageKey {
    typealias Value = Alerts
}

private struct AlertChannelKey: StorageKey {
    typealias Value = AlertChannel
}

extension Application {
    /// nil when `ALERT_URL` isn't set.
    var alerts: Alerts? { storage[AlertsKey.self] }
    var alertChannel: AlertChannel? { storage[AlertChannelKey.self] }

    /// Sends the log's errors to `channel` from now on.
    func useAlerts(_ channel: AlertChannel, errors: RecentErrors = .shared) {
        let client = self.client
        let alerts = Alerts(logger: logger) { message in
            var request = try channel.request(for: message)
            request.timeout = .seconds(10)
            let res = try await client.send(request)
            guard (200..<300).contains(res.status.code) else { throw Abort(.badGateway, reason: "The alert service answered \(res.status.code)") }
        }
        storage[AlertsKey.self] = alerts
        storage[AlertChannelKey.self] = channel
        errors.onAdd { text in
            guard Alerts.wanted(text) else { return }
            Task { await alerts.error(text) }
        }
    }
}
