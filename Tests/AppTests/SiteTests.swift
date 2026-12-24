@testable import App
import Testing
import VaporTesting

@Suite struct SiteTests {
    private func withApp(origin: String? = nil, _ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        app.publicOrigin = origin.flatMap(SiteOrigin.init)
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func send(_ app: Application, _ method: HTTPMethod, _ path: String, _ headers: HTTPHeaders = [:]) async throws -> TestingHTTPResponse {
        var result: TestingHTTPResponse?
        try await app.testing().test(method, path, headers: headers) { res async in result = res }
        return try #require(result)
    }

    @Test func anOriginIsSchemeAndHostOnly() {
        #expect(SiteOrigin("https://Circvs.example.com/")?.description == "https://circvs.example.com")
        #expect(SiteOrigin("http://localhost:8095")?.description == "http://localhost:8095")
        #expect(SiteOrigin("http://localhost:8095")?.name == "localhost")
        for bad in ["circvs.example.com", "https://circvs.example.com/lobby", "ftp://example.com", "https://", "https://a@example.com"] {
            #expect(SiteOrigin(bad) == nil, "\(bad)")
        }
    }

    @Test func productionNeedsItsAddress() async throws {
        let app = try await Application.make(.production)
        #expect(throws: Abort.self) { try app.readPublicOrigin(nil) }
        #expect(throws: Abort.self) { try app.readPublicOrigin("circvs") }
        #expect(throws: Never.self) { try app.readPublicOrigin("https://circvs.example.com") }
        #expect(app.publicOrigin?.host == "circvs.example.com")
        try await app.asyncShutdown()
    }

    @Test func productionNeedsItsDatabase() async throws {
        let app = try await Application.make(.production)
        #expect(throws: Abort.self) { try app.databaseURL(nil) }
        #expect(throws: Abort.self) { try app.databaseURL("") }
        #expect(try app.databaseURL("postgres://db/circvs") == "postgres://db/circvs")
        try await app.asyncShutdown()
    }

    @Test(arguments: [Environment.development, .testing]) func onlyProductionNeedsADatabase(_ environment: Environment) async throws {
        let app = try await Application.make(environment)
        #expect(try app.databaseURL(nil) == nil)
        try await app.asyncShutdown()
    }

    @Test func everyResponseCarriesTheHeaders() async throws {
        try await withApp(origin: "https://circvs.example.com") { app async throws in
            for path in ["health", "js/main.js", "about", "api/tracks", "api/nowhere", "nowhere"] {
                let res = try await send(app, .GET, path, ["Host": "circvs.example.com"])
                let policy = res.headers.first(name: "Content-Security-Policy") ?? ""
                #expect(policy.contains("frame-ancestors 'none'") && policy.contains("wss://circvs.example.com"), "\(path)")
                #expect(!policy.contains("script-src 'self' 'unsafe"))
                #expect(res.headers.first(name: "X-Frame-Options") == "DENY")
                #expect(res.headers.first(name: "X-Content-Type-Options") == "nosniff")
                #expect(res.headers.first(name: "Referrer-Policy") == "strict-origin-when-cross-origin")
                #expect(res.headers.first(name: "Strict-Transport-Security") == nil)
            }
        }
    }

    @Test func onlyProductionAsksForHTTPSFromNowOn() async throws {
        let app = try await Application.make(.testing)
        app.middleware.use(SecurityHeadersMiddleware(origin: nil, production: true))
        app.get("ping") { _ in "ok" }
        let res = try await send(app, .GET, "ping")
        #expect(res.headers.first(name: "Strict-Transport-Security") == "max-age=31536000")
        try await app.asyncShutdown()
    }

    @Test func noPageHoldsAnInlineScript() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Public").standardized
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
        let pages = files.filter { $0.pathExtension == "html" }
        #expect(pages.count >= 7)
        for page in pages {
            let html = try String(contentsOf: page, encoding: .utf8)
            for tag in html.matches(of: /<script[^>]*>/) { #expect(tag.output.contains("src="), "\(page.lastPathComponent)") }
        }
    }

    /// `createRoom` in api.js names its fields one by one, so a house option left out is silently the default.
    @Test func theBrowserSendsEveryHouseOption() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Public/js/api.js").standardized
        let line = try #require(String(contentsOf: file, encoding: .utf8).split(separator: "\n").first { $0.contains("createRoom:") })
        let sent = try #require(line.components(separatedBy: "\"/api/rooms\"").last)
        let fields = Mirror(reflecting: CreateRoomRequest()).children.compactMap(\.label)
        #expect(fields.contains("roundPause"))
        for field in fields where !["stableEntries", "firstRace"].contains(field) {
            #expect(sent.contains(try Regex("\\b\(field)\\b")), "\(field)")
        }
    }

    /// The crowd dresses for each team's theme; a preset with no entry in fans.js would get plain clothes.
    @Test func everyThemeHasFans() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Public").standardized
        let fans = try String(contentsOf: folder.appendingPathComponent("js/fans.js"), encoding: .utf8)
        struct Preset: Decodable { var id: String }
        let presets = try JSONDecoder().decode([Preset].self, from: Data(contentsOf: folder.appendingPathComponent("data/themes.json")))
        #expect(!presets.isEmpty)
        for preset in presets { #expect(fans.contains("\n  \"\(preset.id)\": {"), "\(preset.id)") }
    }

    @Test func theVersionIsOnHealthAndTheApi() async throws {
        try await withApp { app async throws in
            let expected = SiteVersion(directory: app.directory)
            #expect(expected.version.wholeMatch(of: /\d+\.\d+\.\d+/) != nil)
            #expect(try await send(app, .GET, "health").body.string == "ok \(expected)")
            let shown = try await send(app, .GET, "api/version").content.decode(SiteVersion.self)
            #expect(shown.version == expected.version && shown.build == expected.build)
            #expect(SiteVersion(directory: app.directory, build: "abc1234").build == "abc1234")
            #expect(SiteVersion(directory: app.directory, build: "").build == "dev")
        }
    }

    @Test func theNewestNewsEntryIsThisVersion() async throws {
        try await withApp { app async throws in
            let news = try await send(app, .GET, "news")
            #expect(news.status == .ok)
            let newest = news.body.string.firstMatch(of: /<article class="release" id="v([^"]+)">/)?.output.1
            #expect(newest.map(String.init) == SiteVersion(directory: app.directory).version)
            #expect(news.body.string.contains("<p class=\"teaser\">"))
            #expect(news.body.string.contains("href=\"/colophon\""))
            #expect(try await send(app, .GET, "colophon").status == .ok)
            #expect(try await send(app, .GET, "privacy").status == .ok)
            #expect(news.body.string.contains("href=\"/privacy\""))
        }
    }

    /// Google's sign-in review reads the home page as served, so the links must not wait for lobby.js.
    @Test func theHomePageItselfLinksToPrivacyAndTerms() async throws {
        try await withApp { app async throws in
            let terms = try await send(app, .GET, "tos")
            #expect(terms.status == .ok)
            #expect(terms.body.string.contains("href=\"/privacy\""))
            let home = try await send(app, .GET, "lobby").body.string
            for link in ["/privacy", "/tos"] { #expect(home.contains("href=\"\(link)\""), "\(link)") }
        }
    }

    @Test func everyScreenshotIsThereAndNewsLinksToRealOnes() async throws {
        try await withApp { app async throws in
            let page = try await send(app, .GET, "screenshots")
            #expect(page.status == .ok)
            let files = Set(page.body.string.matches(of: /\/img\/screenshots\/[a-z0-9-]+\.jpg/).map { String($0.output) })
            #expect(!files.isEmpty)
            for file in files { #expect(try await send(app, .GET, String(file.dropFirst())).status == .ok, "\(file)") }
            let news = try await send(app, .GET, "news").body.string
            #expect(news.contains("href=\"/screenshots\""))
            for link in news.matches(of: /\/screenshots#([a-z0-9-]+)/) {
                #expect(page.body.string.contains("id=\"\(link.output.1)\""), "\(link.output.1)")
            }
        }
    }

    @Test func theFeedbackPageHoldsTheKnownIssues() async throws {
        try await withApp { app async throws in
            let feedback = try await send(app, .GET, "feedback")
            #expect(feedback.status == .ok)
            #expect(feedback.body.string.contains("id=\"known-issues\""))
            #expect(feedback.body.string.contains("id=\"tell-us\""))
            #expect(try await send(app, .GET, "news").body.string.contains("href=\"/feedback#known-issues\""))
        }
    }

    @Test func theRulingsPageIsLinkedFromRulesAndNews() async throws {
        try await withApp { app async throws in
            let rulings = try await send(app, .GET, "rules/rulings")
            #expect(rulings.status == .ok)
            #expect(rulings.body.string.contains("By the book"))
            #expect(try await send(app, .GET, "rules").body.string.contains("href=\"/rules/rulings\""))
            #expect(try await send(app, .GET, "news").body.string.contains("href=\"/rules/rulings\""))
        }
    }

    @Test func everyRulesPageLinksEveryOther() async throws {
        let pages = ["rules", "rules/controls", "rules/combat", "rules/advanced", "rules/figure8", "rules/seasons"]
        try await withApp { app async throws in
            for page in pages {
                let res = try await send(app, .GET, page)
                #expect(res.status == .ok, "\(page)")
                for other in pages + ["rules/rulings"] {
                    #expect(res.body.string.contains("href=\"/\(other)\""), "\(page) → \(other)")
                }
            }
        }
    }

    @Test func stoppingClosesLiveConnectionsFirst() async throws {
        let app = try await Application.make(.testing)
        try await configure(app)
        try await app.server.start(address: .hostname("127.0.0.1", port: 0))
        let port = try #require(app.http.server.shared.localAddress?.port)
        let closed = app.eventLoopGroup.next().makePromise(of: Bool.self)
        try await WebSocket.connect(to: "ws://127.0.0.1:\(port)/api/lobby/live", on: app.eventLoopGroup) { ws in
            ws.onClose.whenComplete { _ in closed.succeed(ws.closeCode == .goingAway) }
        }.get()
        while app.liveSockets.count == 0 { try await Task.sleep(for: .milliseconds(5)) }
        let took = await ContinuousClock().measure {
            await app.liveSockets.closeAll()
            await app.server.shutdown()
        }
        let saidGoodbye = try await closed.futureResult.get()
        #expect(saidGoodbye)
        #expect(took < .seconds(2))
        try await app.asyncShutdown()
    }

    @Test func theDatabaseCheckAnswersWithoutMakingAPlayer() async throws {
        try await withApp { app async throws in
            let res = try await send(app, .GET, "api/health")
            #expect(res.status == .ok && res.body.string.hasPrefix("ok "))
            #expect(res.headers.setCookie == nil)
        }
    }

    @Test func pagesMoveToThePublicAddress() async throws {
        try await withApp(origin: "https://circvs.example.com") { app async throws in
            let old: HTTPHeaders = ["Host": "circvs.fly.dev"]
            for (path, target) in [("r/ABC123?tote", "/r/ABC123?tote"), ("/", "/")] {
                let res = try await send(app, .GET, path, old)
                #expect(res.status == .movedPermanently && res.headers.first(name: .location) == "https://circvs.example.com\(target)")
            }
            #expect(try await send(app, .GET, "health", old).status == .ok)
            #expect(try await send(app, .GET, "api/tracks", old).status == .ok)
            #expect(try await send(app, .GET, "about", ["Host": "circvs.example.com"]).status == .ok)
        }
    }

    @Test func anotherSiteCannotActForAPlayer() async throws {
        try await withApp(origin: "https://circvs.example.com") { app async throws in
            for origin in ["https://other.example.com", "http://circvs.example.com", "null"] {
                for path in ["api/rooms", "//api/rooms"] {
                    let res = try await send(app, .POST, path, ["Origin": origin])
                    #expect(res.status == .forbidden && res.body.string.contains("circvs.example.com"), "\(origin) \(path)")
                }
                #expect(try await send(app, .DELETE, "api/logo", ["Origin": origin]).status == .forbidden)
                #expect(try await send(app, .GET, "api/lobby", ["Origin": origin]).status == .ok)
            }
            #expect(try await send(app, .DELETE, "api/logo", ["Origin": "https://circvs.example.com"]).status == .ok)
            #expect(try await send(app, .DELETE, "api/logo").status == .ok)
            #expect(try await send(app, .POST, "api/apple/callback", ["Origin": "https://appleid.apple.com"]).status == .seeOther)
        }
    }

    @Test func anotherSiteCantOpenTheLiveSockets() async throws {
        try await withApp(origin: "https://circvs.example.com") { app async throws in
            let room = try #require(try await Client(app).call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            for path in ["api/lobby/live", "api/rooms/\(room.code)/live"] {
                let upgrade: HTTPHeaders = ["Connection": "Upgrade", "Upgrade": "websocket", "Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": "dGhlIHNhbXBsZSBub25jZQ=="]
                var other = upgrade, own = upgrade
                other.add(name: .origin, value: "https://other.example.com")
                own.add(name: .origin, value: "https://circvs.example.com")
                #expect(try await send(app, .GET, path, other).status == .forbidden, "\(path)")
                #expect(try await send(app, .GET, path, own).status == .switchingProtocols, "\(path)")
                #expect(try await send(app, .GET, path, upgrade).status == .switchingProtocols, "\(path)")
            }
        }
    }

    @Test func withoutAPublicAddressTheRequestsOwnHostCounts() async throws {
        try await withApp { app async throws in
            #expect(try await send(app, .DELETE, "api/logo", ["Host": "localhost:8095", "Origin": "http://localhost:8095"]).status == .ok)
            #expect(try await send(app, .DELETE, "api/logo", ["Host": "localhost:8095", "Origin": "http://localhost:3000"]).status == .forbidden)
            #expect(try await send(app, .GET, "about", ["Host": "anything.test"]).status == .ok)
        }
    }

    @Test func aForgedHostDoesNotReachSignIn() async throws {
        try await withApp(origin: "https://circvs.example.com") { app async throws in
            let forged: HTTPHeaders = ["Host": "evil.example", "X-Forwarded-Proto": "http"]
            let passkey = try await send(app, .POST, "api/passkeys/signin", forged)
            #expect(passkey.body.string.contains(#""rpId":"circvs.example.com""#), "\(passkey.body.string)")
            app.appleSignIn = try FakeApple().signIn()
            let apple = try await send(app, .GET, "api/apple/start", forged)
            #expect(apple.headers.first(name: .location)?.contains("redirect_uri=https://circvs.example.com/api/apple/callback") == true)
        }
    }

    @Test func theClearedCookieMatchesTheRealOne() async throws {
        try await withApp { app async throws in
            let ann = try await Client(app).signedUp()
            let cookie = try #require(ann.cookie)
            let real = try await send(app, .GET, "api/me")
            let cleared = try await send(app, .POST, "api/signout", ["Cookie": cookie])
            #expect(cleared.status == .noContent)
            let value = try #require(cleared.headers.setCookie?[GuestMiddleware.cookie])
            #expect(value.string.isEmpty && value.maxAge == 0 && value.isHTTPOnly && value.sameSite == .lax && value.path == "/")
            if let issued = real.headers.setCookie?[GuestMiddleware.cookie] {
                #expect(issued.isHTTPOnly == value.isHTTPOnly && issued.isSecure == value.isSecure && issued.sameSite == value.sameSite)
            }
        }
    }
}
