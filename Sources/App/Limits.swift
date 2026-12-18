import Foundation
import NIOConcurrencyHelpers
import NIOCore
import NIOWebSocket
import Vapor

/// Abuse limits, each set by the environment variable beside it. 0 turns one off.
struct LimitSettings: Sendable {
    var apiPerSecond = 20
    var apiBurst = 60
    var logosPerSecond = 50
    var logosBurst = 300
    var createsPerMinute = 10
    var signInsPerMinute = 10
    var adminFailuresPerMinute = 5
    var guestsPerHour = 30
    var socketsPerAddress = 40
    var hostedRaces = 3
    var hostedSeasons = 3
    var activeRaces = 300

    static let variables: [(String, WritableKeyPath<LimitSettings, Int> & Sendable)] = [
        ("LIMIT_API_PER_SECOND", \.apiPerSecond), ("LIMIT_API_BURST", \.apiBurst),
        ("LIMIT_LOGOS_PER_SECOND", \.logosPerSecond), ("LIMIT_LOGOS_BURST", \.logosBurst),
        ("LIMIT_CREATES_PER_MINUTE", \.createsPerMinute), ("LIMIT_SIGNINS_PER_MINUTE", \.signInsPerMinute),
        ("LIMIT_ADMIN_FAILURES_PER_MINUTE", \.adminFailuresPerMinute), ("LIMIT_GUESTS_PER_HOUR", \.guestsPerHour),
        ("LIMIT_SOCKETS_PER_ADDRESS", \.socketsPerAddress),
        ("MAX_HOSTED_RACES", \.hostedRaces), ("MAX_HOSTED_SEASONS", \.hostedSeasons), ("MAX_ACTIVE_RACES", \.activeRaces),
    ]

    init() {}

    init(environment get: (String) -> String?) {
        for (name, path) in Self.variables {
            if let value = get(name).flatMap(Int.init) { self[keyPath: path] = value }
        }
    }

    static var off: LimitSettings {
        var all = LimitSettings()
        for (_, path) in variables { all[keyPath: path] = 0 }
        return all
    }
}

/// Token buckets in memory, one per client address. One machine serves the site, so nothing is shared.
final class TokenBuckets: Sendable {
    private struct State {
        var buckets: [String: (tokens: Double, at: Date)] = [:]
        var swept = Date.distantPast
    }

    private let burst: Double
    private let perSecond: Double
    private let clock: @Sendable () -> Date
    private let state = NIOLockedValueBox(State())

    init(burst: Int, perSecond: Double, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
        self.burst = Double(burst)
        self.perSecond = perSecond
    }

    var count: Int { state.withLockedValue { $0.buckets.count } }

    /// nil when allowed, else the seconds until it would be. `spending: false` only looks.
    func take(_ key: String, spending: Bool = true, now: Date? = nil) -> TimeInterval? {
        guard burst > 0, perSecond > 0 else { return nil }
        let now = now ?? clock()
        return state.withLockedValue { state in
            if now.timeIntervalSince(state.swept) > 60 {
                // A bucket that has refilled says nothing a new one wouldn't.
                state.buckets = state.buckets.filter { $0.value.tokens + now.timeIntervalSince($0.value.at) * perSecond < burst }
                state.swept = now
            }
            let last = state.buckets[key] ?? (burst, now)
            let tokens = min(burst, last.tokens + max(0, now.timeIntervalSince(last.at)) * perSecond)
            guard tokens >= 1 else { return (1 - tokens) / perSecond }
            if spending { state.buckets[key] = (tokens - 1, now) }
            return nil
        }
    }

    func spend(_ key: String, _ what: String, spending: Bool = true) throws {
        guard let wait = take(key, spending: spending) else { return }
        let seconds = max(1, Int(wait.rounded(.up)))
        let time = seconds < 90 ? "\(seconds) second\(seconds == 1 ? "" : "s")" : "\((seconds + 59) / 60) minutes"
        throw Abort(.tooManyRequests, headers: ["Retry-After": "\(seconds)"], reason: "\(what) Try again in \(time).")
    }
}

final class OpenSockets: Sendable {
    private let limit: Int
    private let open = NIOLockedValueBox<[String: Int]>([:])

    init(limit: Int) { self.limit = limit }

    func add(_ key: String) -> Bool {
        open.withLockedValue {
            guard limit <= 0 || $0[key, default: 0] < limit else { return false }
            $0[key, default: 0] += 1
            return true
        }
    }

    func remove(_ key: String) {
        open.withLockedValue {
            let left = $0[key, default: 0] - 1
            $0[key] = left > 0 ? left : nil
        }
    }
}

final class Limits: Sendable {
    /// Closes a socket over the cap; the client waits longer before it tries again ("try again later", RFC 6455 registry).
    static let tooManySockets = WebSocketErrorCode.unknown(1013)

    let settings: LimitSettings
    let api, logos, creates, signIns, adminFailures, guests: TokenBuckets
    let sockets: OpenSockets

    init(_ settings: LimitSettings, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.settings = settings
        let perMinute = { (n: Int) in TokenBuckets(burst: n, perSecond: Double(n) / 60, clock: clock) }
        api = TokenBuckets(burst: settings.apiBurst, perSecond: Double(settings.apiPerSecond), clock: clock)
        logos = TokenBuckets(burst: settings.logosBurst, perSecond: Double(settings.logosPerSecond), clock: clock)
        creates = perMinute(settings.createsPerMinute)
        signIns = perMinute(settings.signInsPerMinute)
        adminFailures = perMinute(settings.adminFailuresPerMinute)
        guests = TokenBuckets(burst: settings.guestsPerHour, perSecond: Double(settings.guestsPerHour) / 3600, clock: clock)
        sockets = OpenSockets(limit: settings.socketsPerAddress)
    }
}

private struct LimitsKey: StorageKey {
    typealias Value = Limits
}

extension Application {
    /// Off in tests that don't set their own before `configure`.
    var limits: Limits {
        get {
            if let limits = storage[LimitsKey.self] { return limits }
            let limits = Limits(environment == .testing ? .off : LimitSettings(environment: Environment.get))
            storage[LimitsKey.self] = limits
            return limits
        }
        set { storage[LimitsKey.self] = newValue }
    }
}

extension Request {
    /// Fly's proxy sets Fly-Client-IP and drops a client's own; on another host anyone could forge it.
    var clientAddress: String {
        Self.limitKey(headers.first(name: "Fly-Client-IP") ?? remoteAddress?.ipAddress ?? "unknown")
    }

    /// One IPv6 customer holds a whole /64, so its addresses count as one.
    static func limitKey(_ address: String) -> String {
        guard case .v6(let v6)? = try? SocketAddress(ipAddress: address, port: 0) else { return address }
        return withUnsafeBytes(of: v6.address.sin6_addr) { $0.prefix(8).map { String(format: "%02x", $0) }.joined() } + "/64"
    }
}

struct RateLimitMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        // The matched route, not the path: "//api/x" reaches the same handler.
        let path = (req.route?.path ?? []).map(\.description)
        guard path.first == "api" else { return try await next.respond(to: req) }
        let limits = req.application.limits
        let buckets = path.dropFirst().first == "logos" ? limits.logos : limits.api
        try buckets.spend(req.clientAddress, "Too many requests from your network.")
        return try await next.respond(to: req)
    }
}

/// An extra, tighter limit on one route. Goes before GuestMiddleware, so a refused request makes no guest.
struct RouteLimitMiddleware: AsyncMiddleware {
    let buckets: KeyPath<Limits, TokenBuckets> & Sendable
    let message: String

    static var creates: Self { .init(buckets: \.creates, message: "That's a lot of new races and seasons from your network.") }
    static var signIns: Self { .init(buckets: \.signIns, message: "Too many sign-ins from your network.") }

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        try req.application.limits[keyPath: buckets].spend(req.clientAddress, message)
        return try await next.respond(to: req)
    }
}

extension WebSocket {
    /// Counts the socket against its client's cap. False: over it, and the socket is closing.
    func admit(_ req: Request) async -> Bool {
        guard req.application.liveSockets.add(self) else {
            try? await close(code: .goingAway)
            return false
        }
        let sockets = req.application.limits.sockets, key = req.clientAddress
        guard sockets.add(key) else {
            try? await close(code: Limits.tooManySockets)
            return false
        }
        onClose.whenComplete { _ in sockets.remove(key) }
        // A client that vanished without closing would hold its place until TCP gave up.
        pingInterval = .seconds(30)
        return true
    }
}
