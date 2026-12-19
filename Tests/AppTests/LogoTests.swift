@testable import App
import Fluent
import Foundation
import RaceEngine
import Testing
import VaporTesting

@Suite struct LogoTests {
    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await test(app)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    /// Only the header is read, so the pixels can be anything.
    private func png(_ width: UInt32 = 192, _ height: UInt32 = 192, filler: UInt8 = 0) -> Data {
        func bytes(_ n: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (24 - 8 * $0)) } }
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13] + Array("IHDR".utf8) + bytes(width) + bytes(height) + [filler])
    }

    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + [UInt8](repeating: 7, count: 20))

    private func served(_ app: Application, _ path: String) async throws -> (type: String?, data: Data) {
        var got: (String?, Data) = (nil, Data())
        try await app.testing().test(.GET, "api/logos/\(path)") { res async in
            #expect(res.status == .ok)
            #expect(res.headers.first(name: "X-Content-Type-Options") == "nosniff")
            got = (res.headers.first(name: .contentType), Data(buffer: res.body))
        }
        return got
    }

    @Test func everyoneStartsWithTheirOwnEmblem() async throws {
        try await withApp { app in
            let players = try await Player.query(on: app.db).count()
            let a = UUID().uuidString, first = try await served(app, a)
            #expect(first.type == "image/svg+xml")
            #expect(try await served(app, a.lowercased()).data == first.data)
            #expect(Set((0..<40).map { Emblem.svg("player-\($0)") }).count > 30)
            #expect(try await Player.query(on: app.db).count() == players)
        }
    }

    @Test func everyBotKindHasItsOwnFramedIcon() async throws {
        let icons = BotKind.allCases.map(BotIcon.svg)
        #expect(Set(BotKind.allCases.map { BotIcon.symbol($0).mark }).count == BotKind.allCases.count)
        // The cog rim is the bots' alone.
        #expect(icons.allSatisfy { $0.contains("stroke-dasharray") })
        #expect((0..<200).allSatisfy { !Emblem.svg("player-\($0)").contains("stroke-dasharray") })
        try await withApp { app in
            let icon = try await served(app, "bot:veteran")
            #expect(icon.data == Data(BotIcon.svg(.veteran).utf8))
        }
    }

    @Test func everyThemeHasItsOwnEmblemAndNoBotSymbol() async throws {
        let symbols = BotKind.allCases.map { BotIcon.symbol($0).mark }
        #expect(Set(Themes.all.map { "\($0.emblem)" }).count == Themes.all.count)
        for theme in Themes.all {
            let charge = try #require(Emblem.charge(theme.emblem.charge), "\(theme.id)")
            #expect(!symbols.contains(charge) && !Emblem.svg(theme).contains("stroke-dasharray"))
        }
        try await withApp { app in
            let sharks = try #require(Themes["sharks"]), player = Player(name: "*Mako")
            player.theme = "sharks"
            try await player.create(on: app.db)
            let id = try player.requireID(), emblem = Data(Emblem.svg(sharks).utf8)
            #expect(try await served(app, "theme:sharks").data == emblem)
            #expect(try await served(app, id.uuidString).data == emblem)
            try await Logo(player: id, stable: nil, source: .upload, picture: LogoPicture(upload: png())).create(on: app.db)
            #expect(try await served(app, id.uuidString).data == png())
        }
    }

    /// A changed hash here redraws the emblem of every player without a picture.
    @Test func playersEmblemsStayAsTheyWere() {
        let all = (0..<50).map { Emblem.svg("PLAYER-\($0)") }.joined()
        #expect(SHA256.hash(data: Data(all.utf8)).hex == "5a8e05b5f429bc7e3ffbe696a1cf3944036f5f36834e6fd6f131079ce34e6313")
    }

    @Test func anUploadReplacesTheEmblemAndBack() async throws {
        try await withApp { app in
            let ann = Client(app), me = try await ann.saved()
            let emblem = try await served(app, me.id)
            #expect(try await ann.call(.PUT, "api/logo", LogoRequest(source: .upload, image: png()), as: LogoView.self)?.source == .upload)
            let logo = try await served(app, me.id)
            #expect(logo.type == "image/png" && logo.data == png())
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .upload, image: png(filler: 1)), as: LogoView.self)
            #expect(try await served(app, me.id).data == png(filler: 1))
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .emblem), as: LogoView.self)
            #expect(try await served(app, me.id).data == emblem.data)
            #expect(try await Logo.query(on: app.db).count() == 1)
        }
    }

    @Test func onlySmallSquarePNGsUpload() async throws {
        try await withApp { app in
            let ann = Client(app)
            let refused: [(Data?, HTTPStatus)] = [
                (nil, .badRequest), (Data("<svg onload='x'/>".utf8), .unsupportedMediaType), (jpeg, .unsupportedMediaType),
                (png(192, 100), .badRequest), (png(20_000, 20_000), .badRequest), (png() + Data(count: LogoPicture.maxBytes), .payloadTooLarge),
            ]
            for (image, status) in refused {
                try await ann.call(.PUT, "api/logo", LogoRequest(source: .upload, image: image), as: LogoView.self, status: status)
            }
            #expect(try await ann.call(.GET, "api/logo", as: LogoView.self)?.source == nil)
        }
    }

    @Test func gravatarAndGoogleAreFetchedOnceAndCopied() async throws {
        try await withApp { app in
            let picture = jpeg
            app.logoFetch = { _, url in
                let known = [Logos.gravatarURL("ann@example.com").string, "https://lh3.googleusercontent.com/a/ann=s256-c"]
                return known.contains(url.string) ? picture : nil
            }
            app.googleSignIn = GoogleSignIn(clientID: "test") { _, token in
                GoogleProfile(subject: token, picture: "https://lh3.googleusercontent.com/a/\(token)=s96-c")
            }
            let ann = Client(app)
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .google), as: LogoView.self, status: .notFound)
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .gravatar, email: "nobody@example.com"), as: LogoView.self, status: .notFound)
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .gravatar, email: " Ann@Example.com "), as: LogoView.self)

            let me = try #require(try await ann.call(.POST, "api/google", GoogleSignInRequest(credential: "ann"), as: MeResponse.self))
            #expect(me.googlePicture == "https://lh3.googleusercontent.com/a/ann=s256-c")
            // Signing in doesn't show the account picture by itself.
            #expect(try await ann.call(.GET, "api/logo", as: LogoView.self)?.source == .gravatar)
            #expect(try await served(app, me.id).data == picture)
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .google), as: LogoView.self)
            #expect(try await served(app, me.id).type == "image/jpeg")
            #expect(Logos.googleURL("https://evil.example/googleusercontent.com") == nil)
        }
    }

    @Test func aStablesLogoWinsOnlyForThatStable() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let me = try #require(try await ann.call(.GET, "api/me", as: MeResponse.self))
            let mine = png(), theirs = png(filler: 9)
            try await ann.call(.PUT, "api/logo", LogoRequest(source: .upload, image: mine), as: LogoView.self)
            try await ann.call(.PUT, "api/logo?stable", LogoRequest(source: .upload, image: theirs), as: LogoView.self, status: .notFound)
            try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self)
            #expect(try await served(app, "\(me.id)?stable").data == mine)

            try await ann.call(.PUT, "api/logo?stable", LogoRequest(source: .upload, image: theirs), as: LogoView.self)
            #expect(try await served(app, "\(me.id)?stable").data == theirs)
            #expect(try await served(app, me.id).data == mine)
            #expect(try await served(app, "\(me.id)?season=\(UUID())").data == mine)

            try await ann.call(.DELETE, "api/logo?stable", as: LogoView.self)
            #expect(try await served(app, "\(me.id)?stable").data == mine)
        }
    }

    @Test func aGuestsLogoFollowsToAnAccountWithoutOne() async throws {
        try await withApp { app in
            app.googleSignIn = GoogleSignIn(clientID: "test") { _, token in GoogleProfile(subject: token) }
            let laptop = Client(app), phone = Client(app), tablet = Client(app)
            let ann = try #require(try await laptop.call(.POST, "api/google", GoogleSignInRequest(credential: "ann"), as: MeResponse.self))
            try await phone.call(.PUT, "api/logo", LogoRequest(source: .upload, image: png(filler: 1)), as: LogoView.self)
            try await phone.call(.POST, "api/google", GoogleSignInRequest(credential: "ann"), as: MeResponse.self)
            #expect(try await served(app, ann.id).data == png(filler: 1))
            try await tablet.call(.PUT, "api/logo", LogoRequest(source: .upload, image: png(filler: 2)), as: LogoView.self)
            try await tablet.call(.POST, "api/google", GoogleSignInRequest(credential: "ann"), as: MeResponse.self)
            #expect(try await served(app, ann.id).data == png(filler: 1))
        }
    }
}
