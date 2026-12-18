@testable import App
import Fluent
import RaceEngine
import Testing
import VaporTesting

@Suite struct LimitTests {
    /// Time stands still, so no bucket refills while a busy machine is slow to send the next request.
    private func frozen(_ settings: LimitSettings) -> Limits {
        let start = Date()
        return Limits(settings, clock: { start })
    }

    private func withApp(_ settings: LimitSettings = .off, _ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        app.limits = frozen(settings)
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func settings(_ change: (inout LimitSettings) -> Void) -> LimitSettings {
        var all = LimitSettings.off
        change(&all)
        return all
    }

    private func status(_ app: Application, _ method: HTTPMethod, _ path: String, from address: String = "203.0.113.1",
                        token: String? = nil, body: (any Content)? = nil) async throws -> (status: HTTPStatus, headers: HTTPHeaders, body: String) {
        var result: (HTTPStatus, HTTPHeaders, String) = (.ok, [:], "")
        try await app.testing().test(method, path, beforeRequest: { req in
            req.headers.replaceOrAdd(name: "Fly-Client-IP", value: address)
            if let token { req.headers.replaceOrAdd(name: "X-Admin-Token", value: token) }
            if let body { try req.content.encode(body, as: .json) }
        }, afterResponse: { res async in result = (res.status, res.headers, res.body.string) })
        return result
    }

    // MARK: Guests

    @Test func lookingAroundSavesNoPlayer() async throws {
        try await withApp { app in
            for path in ["api/me", "api/me/stats", "api/lobby", "api/seasons", "api/logo"] {
                let res = try await status(app, .GET, path)
                #expect(res.status == .ok && res.headers.setCookie == nil, "\(path)")
            }
            #expect(try await status(app, .GET, "api/stable").status == .notFound)
            #expect(try await status(app, .GET, "api/demo/race").status == .notFound)
            let report = ClientErrorReport(message: "boom")
            #expect(try await status(app, .POST, "api/client-errors", body: report).status == .noContent)
            #expect(try await Player.query(on: app.db).count() == 0)
            #expect(try await Identity.query(on: app.db).count() == 0)
            #expect(try await SavedRace.query(on: app.db).count() == 0)
        }
    }

    @Test func aNewVisitorGetsAPlayerOnJoining() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            let looking = try #require(try await bo.call(.GET, "api/rooms/\(room.code)"))
            #expect(looking.you == Player.visitorID.uuidString && bo.cookie == nil)
            let joined = try #require(try await bo.call(.POST, "api/rooms/\(room.code)/join", Empty()))
            #expect(joined.you != looking.you && joined.members.map(\.id) == [room.you, joined.you])
            #expect(try await bo.call(.GET, "api/me", as: MeResponse.self)?.id == joined.you)
            #expect(try await Player.query(on: app.db).count() == 2)
        }
    }

    @Test func aStaleCookieIsClearedOnReading() async throws {
        try await withApp { app in
            let ann = Client(app)
            ann.cookie = "\(GuestMiddleware.cookie)=gone"
            let me = try await ann.call(.GET, "api/me", as: MeResponse.self)
            #expect(me?.id == Player.visitorID.uuidString && ann.cookie == "\(GuestMiddleware.cookie)=")
            #expect(try await ann.saved("Ann").name == "Ann")
        }
    }

    @Test func newGuestsPerAddressAreCapped() async throws {
        try await withApp(settings { $0.guestsPerHour = 2 }) { app in
            let rename = RenameRequest(name: "Ann")
            for _ in 0..<2 { #expect(try await status(app, .PATCH, "api/me", body: rename).status == .ok) }
            let refused = try await status(app, .PATCH, "api/me", body: rename)
            #expect(refused.status == .tooManyRequests && refused.body.contains("Try again in 30 minutes."))
            #expect(try await status(app, .GET, "api/me").status == .ok)
            #expect(try await status(app, .PATCH, "api/me", from: "203.0.113.2", body: rename).status == .ok)
            #expect(try await Player.query(on: app.db).count() == 3)
        }
    }

    // MARK: Request rates

    @Test func aBucketRefillsAndIsForgotten() {
        let buckets = TokenBuckets(burst: 2, perSecond: 1), start = Date()
        #expect(buckets.take("a", now: start) == nil && buckets.take("a", now: start) == nil)
        #expect(buckets.take("a", now: start) == 1)
        #expect(buckets.take("b", now: start) == nil)
        #expect(buckets.take("a", now: start.addingTimeInterval(1)) == nil)
        #expect(buckets.take("a", now: start.addingTimeInterval(1)) != nil)
        #expect(buckets.count == 2)
        #expect(buckets.take("c", now: start.addingTimeInterval(120)) == nil)
        #expect(buckets.count == 1)
    }

    @Test func theApiIsLimitedPerAddressButPagesAreNot() async throws {
        try await withApp(settings { $0.apiPerSecond = 1; $0.apiBurst = 3 }) { app async throws in
            for _ in 0..<3 { #expect(try await status(app, .GET, "api/tracks").status == .ok) }
            let refused = try await status(app, .GET, "//api/tracks")
            #expect(refused.status == .tooManyRequests && refused.headers.first(name: "Retry-After") == "1")
            #expect(refused.body.contains("Too many requests from your network. Try again in 1 second."))
            #expect(try await status(app, .GET, "api/logos/bot:steady").status == .ok)
            #expect(try await status(app, .GET, "health").status == .ok)
            #expect(try await status(app, .GET, "api/tracks", from: "203.0.113.2").status == .ok)
        }
    }

    @Test func creatingRacesAndSigningInHaveTheirOwnLimits() async throws {
        try await withApp(settings { $0.createsPerMinute = 1; $0.signInsPerMinute = 1 }) { app async throws in
            #expect(try await status(app, .POST, "api/rooms", body: CreateRoomRequest(seats: 2)).status == .ok)
            #expect(try await status(app, .POST, "api/rooms", body: CreateRoomRequest(seats: 2)).status == .tooManyRequests)
            #expect(try await status(app, .POST, "api/passkeys/signin").status == .ok)
            #expect(try await status(app, .POST, "api/passkeys/register").status == .tooManyRequests)
            #expect(try await status(app, .POST, "api/google").status == .tooManyRequests)
            #expect(try await status(app, .GET, "api/apple/start").status == .tooManyRequests)
            // A refused request leaves no guest behind.
            #expect(try await Player.query(on: app.db).count() == 2)
        }
    }

    @Test func onlyWrongAdminTokensCount() async throws {
        let app = try await Application.make(.testing)
        app.limits = frozen(settings { $0.adminFailuresPerMinute = 2 })
        adminRoutes(app, registry: RoomRegistry(), token: "right")
        do {
            for _ in 0..<5 { #expect(try await status(app, .GET, "api/admin/races", token: "right").status == .ok) }
            for _ in 0..<2 { #expect(try await status(app, .GET, "api/admin/races", token: "wrong").status == .unauthorized) }
            #expect(try await status(app, .GET, "api/admin/races", token: "wrong").status == .tooManyRequests)
            #expect(try await status(app, .GET, "api/admin/races", token: "right").status == .tooManyRequests)
            #expect(try await status(app, .GET, "api/admin/races", from: "203.0.113.2", token: "right").status == .ok)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    // MARK: Races and sockets

    @Test func aPlayerHostsAFewUnfinishedRaces() async throws {
        try await withApp(settings { $0.hostedRaces = 2 }) { app in
            let ann = Client(app)
            let first = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2))
            try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2), status: .conflict)
            try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2))
            try await ann.call(.POST, "api/rooms/\(first.code)/cancel", Empty(), as: String.self, status: .noContent)
            try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2))
        }
    }

    @Test func aPlayerHostsAFewSeasonsThatHaventStarted() async throws {
        try await withApp(settings { $0.hostedSeasons = 2 }) { app in
            let ann = try await Client(app).signedUp()
            let first = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self)
            try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self, status: .conflict)
            try await Client(app).signedUp().call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self)
            try await Season.query(on: app.db).filter(\.$id == first.id).set(\.$status, to: .running).update()
            try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self)
        }
    }

    @Test func racesCreatedAtOnceDontSlipPastTheCaps() async throws {
        for limits in [settings { $0.hostedRaces = 3 }, settings { $0.activeRaces = 3 }] {
            let registry = RoomRegistry(limits: limits)
            let made = await withTaskGroup(of: Bool.self) { group in
                for _ in 0..<12 {
                    group.addTask { (try? await registry.create(track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 2)) != nil }
                }
                return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
            }
            #expect(made <= 3 && made > 0)
        }
    }

    @Test func theSiteHoldsALimitedNumberOfRaces() async throws {
        try await withApp(settings { $0.activeRaces = 1 }) { app in
            try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2))
            try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2), status: .serviceUnavailable)
        }
    }

    @Test func socketsAreCountedPerAddress() {
        let sockets = OpenSockets(limit: 2)
        #expect(sockets.add("a") && sockets.add("a") && !sockets.add("a") && sockets.add("b"))
        sockets.remove("a")
        #expect(sockets.add("a") && !sockets.add("a"))
    }

    // MARK: Settings

    @Test func settingsComeFromTheEnvironment() {
        let env = ["MAX_ACTIVE_RACES": "12", "LIMIT_API_BURST": "junk", "LIMIT_GUESTS_PER_HOUR": "0"]
        let settings = LimitSettings(environment: { env[$0] })
        #expect(settings.activeRaces == 12 && settings.apiBurst == LimitSettings().apiBurst)
        #expect(Limits(settings).guests.take("a") == nil)
    }

    @Test func anIPv6NetworkCountsAsOneAddress() {
        #expect(Request.limitKey("2001:db8:1:2::5") == Request.limitKey("2001:db8:1:2:ffff::9"))
        #expect(Request.limitKey("2001:db8:1:2::5") != Request.limitKey("2001:db8:1:3::5"))
        #expect(Request.limitKey("203.0.113.1") == "203.0.113.1")
    }
}
