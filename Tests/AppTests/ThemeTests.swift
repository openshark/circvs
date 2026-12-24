@testable import App
import Fluent
@testable import RaceEngine
import Testing
import VaporTesting

@Suite struct ThemeTests {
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

    @Test func everyThemeHasEnoughShortNamesForEachType() throws {
        try Themes.check()
        #expect(Themes.all.count == 32 && Set(Themes.all.map(\.id)).count == 32)
        for theme in Themes.all {
            let names = BotKind.presets.flatMap(theme.names(for:))
            #expect(Set(theme.names.keys) == Set(BotKind.presets.map(\.rawValue)), "\(theme.id)")
            #expect(Set(names).count == names.count && names.allSatisfy { (1...13).contains($0.count) }, "\(theme.id)")
            // A bot rival and its five chariots.
            #expect(names.count >= 14 && (0..<8).contains(theme.emblem.field), "\(theme.id)")
            #expect(BotKind.presets.contains(theme.bot), "\(theme.id)")
        }
    }

    @Test func weightsAddUpAndLeanToTheThemesType() throws {
        for theme in Themes.all {
            #expect(BotKind.presets.map(theme.weight).reduce(0, +) == 100)
            for kind in BotKind.presets { #expect(theme.weight(kind) == (kind == theme.bot ? 55 : 15)) }
        }
    }

    @Test func drawsFollowTheWeightsAndNamesFitTheType() throws {
        var dice = SeededDice(seed: 7)
        let others = Set(Themes.all.map(\.id)).subtracting(["spartans"])
        var count: [BotKind: Int] = [:]
        for _ in 0..<4_000 {
            let pick = try #require(Themes.pick(taken: others, dice: &dice))
            count[pick.kind, default: 0] += 1
            #expect(pick.name.hasPrefix("*") && pick.theme.names(for: pick.kind).contains(String(pick.name.dropFirst())))
        }
        #expect((2_080...2_320).contains(count[.brawler] ?? 0))
        for kind in [BotKind.steady, .veteran, .daredevil] { #expect((500...700).contains(count[kind] ?? 0)) }
    }

    @Test func aChosenTypeIsKeptAndLeansToItsOwnThemes() throws {
        var dice = SeededDice(seed: 3), own = 0
        for _ in 0..<2_000 {
            let pick = try #require(Themes.pick(.brawler, taken: [], dice: &dice))
            #expect(pick.kind == .brawler)
            if pick.theme.bot == .brawler { own += 1 }
        }
        let all = Themes.all.map { $0.weight(.brawler) }.reduce(0, +)
        let expected = 2_000 * Themes.all.filter { $0.bot == .brawler }.count * Theme.lean / all
        #expect(abs(own - expected) < 120)
    }

    @Test func noThemeIsLeftWhenAllAreTaken() {
        var dice = SeededDice(seed: 1)
        #expect(Themes.pick(taken: Set(Themes.all.map(\.id)), dice: &dice) == nil)
    }

    @Test func fillersGetThemesOfTheirOwn() async throws {
        try await withApp { app in
            let ann = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(quick: true)))
            let bots = try #require(try await ann.call(.POST, "api/rooms/\(room.code)/start", Empty())).members.filter { $0.filler == true }
            #expect(bots.count == 7 && Set(bots.map(\.name)).count == 7)
            #expect(Set(bots.compactMap(\.theme)).count == 7)
            #expect(bots.allSatisfy { $0.name.hasPrefix("*") })
            // ttt (2026-12-20): every type before any twice, and one type's bots in different tempers.
            let kinds = bots.compactMap(\.bot)
            #expect(BotKind.presets.allSatisfy { k in (1...2).contains(kinds.count { $0 == k }) })
            for kind in BotKind.presets {
                let tempers = bots.filter { $0.bot == kind }.map(\.temper)
                #expect(tempers.allSatisfy { $0 != nil } && Set(tempers).count == tempers.count)
            }
        }
    }

    @Test func theGuidedRaceKeepsItsBotsPlain() async throws {
        let room = Room(code: "GUIDE1", track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 4, rules: .guided, seed: 1, store: nil)
        for kind in RaceRules.firstRaceBots { try await room.addBot(kind, by: "ann") }
        #expect(await room.members.allSatisfy { $0.temper == nil })
    }

    @Test func aBotWithSeveralChariotsNamesThemFromItsTheme() async throws {
        let room = Room(code: "THEMES", track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 2, rules: RaceRules(teams: .equal), seed: 5, store: nil)
        try await room.addBot(.daredevil, by: "ann")
        try await room.start(by: "ann")
        let bot = try #require(await room.members.last)
        let theme = try #require(Themes[bot.theme?.id])
        guard case .setup(let setup) = await room.snapshot.phase else { Issue.record("not in setup"); return }
        let names = setup.factions(of: bot.id).compactMap { setup.preparations[$0]?.name }
        #expect(names.count == 4 && Set(names).count == 4 && !names.contains(bot.name))
        let known = Set(BotKind.presets.flatMap(theme.names(for:)).map(Theme.marked))
        #expect(Set(names).isSubset(of: known))
    }

    @Test func onlyBotsMayCarryTheMark() async throws {
        try await withApp { app in
            let ann = Client(app)
            try await ann.call(.PATCH, "api/me", RenameRequest(name: " *Loki"), as: MeResponse.self, status: .badRequest)
            try await ann.saved("Lo*ki")
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(quick: true)))
            let setup = try #require(try await ann.call(.POST, "api/rooms/\(room.code)/start", Empty())?.setup)
            let mine = try #require(setup.entrants.first { $0.owner == room.host }).faction
            let named = { Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1, name: $0) }
            try await ann.call(.POST, "api/rooms/\(room.code)/prepare", PrepareRequest(faction: mine, preparation: named("*Thor")), status: .badRequest)
            try await ann.call(.POST, "api/rooms/\(room.code)/prepare", PrepareRequest(faction: mine, preparation: named("Thor")))
        }
    }

    @Test func seasonRivalsCarryTheirThemes() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 7), as: SeasonView.self))
            let me = try #require(try await ann.call(.GET, "api/me", as: MeResponse.self))
            let host = try #require(UUID(uuidString: me.id))
            let row = try #require(try await Season.find(season.id, on: app.db))
            try await SeasonBots.join(row, racers: 1, on: app.db)
            let view = try await Seasons.view(row, for: host, on: app.db)
            let bots = view.standings.filter { $0.bot != nil }
            #expect(bots.count == 7 && Set(bots.compactMap(\.theme)).count == 7)
            #expect(BotKind.presets.allSatisfy { k in (1...2).contains(bots.count { $0.bot == k }) })
            #expect(bots.allSatisfy { $0.temper != nil })
            for bot in bots {
                #expect(bot.name.hasPrefix("*") && bot.stable == bot.theme?.title)
                let stable = try #require(try await Stables.find(of: bot.player, season: season.id, on: app.db))
                #expect(Set(stable.entries.map(\.name)).count == 5 && stable.entries.allSatisfy { $0.name.hasPrefix("*") && $0.name != bot.name })
            }
        }
    }

    private func theme(_ app: Application, of player: String, _ query: String = "") async throws -> Data {
        var data = Data()
        try await app.testing().test(.GET, "api/logos/\(player)\(query)") { res async in data = Data(buffer: res.body) }
        return data
    }

    @Test func aPlayersDefaultThemeGoesIntoTheirNewRaces() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let me = try #require(try await ann.call(.PUT, "api/me/theme", ThemeRequest(theme: "sharks"), as: MeResponse.self))
            #expect(me.theme?.title == "Sharks")
            try await ann.call(.PUT, "api/me/theme", ThemeRequest(theme: "user:1"), as: MeResponse.self, status: .badRequest)
            #expect(try await ann.call(.GET, "api/me", as: MeResponse.self)?.theme?.id == "sharks")

            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 3, teams: .oneEach)))
            let base = "api/rooms/\(room.code)"
            #expect(room.members[0].theme?.id == "sharks")
            let joined = try #require(try await bo.call(.POST, "\(base)/join", Empty()))
            #expect(joined.members[1].theme == nil)

            // The race's choice leaves the default alone, and outlasts a second join.
            try await ann.call(.POST, "\(base)/theme", ThemeRequest(theme: "asgard"))
            try await ann.call(.POST, "\(base)/theme", ThemeRequest(theme: "nope"), status: .badRequest)
            let seen = try #require(try await ann.call(.POST, "\(base)/join", Empty()))
            #expect(seen.members[0].theme?.id == "asgard")
            #expect(try await ann.call(.GET, "api/me", as: MeResponse.self)?.theme?.id == "sharks")
            try await Client(app).call(.POST, "\(base)/theme", ThemeRequest(theme: "asgard"), status: .notFound)

            let none = try #require(try await ann.call(.POST, "\(base)/theme", ThemeRequest()))
            #expect(none.members[0].theme == nil)
            try await ann.call(.POST, "\(base)/start", Empty())
            let late = try #require(try await bo.call(.POST, "\(base)/theme", ThemeRequest(theme: "the-coven")))
            #expect(late.phase == .setup && late.members[1].theme?.title == "The Coven")
        }
    }

    @Test func themesAreSettledOnceTheRaceStarts() async throws {
        let room = Room(code: "SETTLE", track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 2, rules: RaceRules(teams: .oneEach), seed: 5, store: nil)
        try await room.addBot(.steady, by: "ann")
        try await room.setTheme(Themes["sharks"], by: "ann")
        try await room.start(by: "ann")
        guard case .setup(let setup) = await room.snapshot.phase else { Issue.record("not in setup"); return }
        try await room.prepare(Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1), for: setup.factions(of: "ann")[0], by: "ann")
        await #expect(throws: Abort.self) { try await room.setTheme(nil, by: "ann") }

        var saved = await room.snapshot
        guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
        race.stage = .over
        saved.phase = .racing(race)
        let results = try #require(try await Room(saved, store: nil).summary.results)
        #expect(results.count == 2 && results.first { $0.name == "Ann" }?.theme == "sharks")
        #expect(results.compactMap { RaceResult(race: "SETTLE", placing: $0).theme }.count == 2)
    }

    @Test func aStableFollowsItsOwnerUntilItPicksATheme() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            try await ann.call(.PUT, "api/me/theme", ThemeRequest(theme: "sharks"), as: MeResponse.self)
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            let path = "api/stable?season=\(season.id)"
            let first = try #require(try await ann.call(.GET, path, as: StableView.self))
            #expect(first.theme?.id == "sharks" && Set(first.entries.map(\.name)).isSubset(of: Set(Themes["sharks"]!.allNames)))
            #expect(Set(first.entries.map(\.name)).count == 5)

            let build = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1, name: "Lupa")
            let own = try #require(try await ann.call(.PUT, path, CreateStableRequest(builds: [build], theme: "asgard"), as: StableView.self))
            #expect(own.theme?.id == "asgard" && own.entries.contains { $0.name == "Lupa" })
            #expect(Set(own.entries.map(\.name)).subtracting(["Lupa"]).isSubset(of: Set(Themes["asgard"]!.allNames)))
            try await ann.call(.PUT, path, CreateStableRequest(theme: "nope"), as: StableView.self, status: .badRequest)
            let kept = try #require(try await ann.call(.PUT, path, CreateStableRequest(), as: StableView.self))
            #expect(kept.theme?.id == "asgard")
            let view = try #require(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self))
            #expect(view.standings.first?.theme?.id == "asgard")

            let me = try #require(try await ann.call(.GET, "api/me", as: MeResponse.self)).id
            #expect(try await theme(app, of: me) == Data(Emblem.svg(Themes["sharks"]!).utf8))
            #expect(try await theme(app, of: me, "?season=\(season.id)") == Data(Emblem.svg(Themes["asgard"]!).utf8))
            #expect(try await theme(app, of: me, "?theme=the-coven") == Data(Emblem.svg(Themes["the-coven"]!).utf8))
            #expect(try await theme(app, of: me, "?theme=none") == Data(Emblem.svg(me).utf8))

            let player = try #require(try await Player.find(UUID(uuidString: me), on: app.db))
            let rules = RaceRules(stableEntries: true, season: season.id)
            #expect(try await player.member(in: rules, on: app.db).theme?.id == "asgard")
            let cleared = try #require(try await ann.call(.PUT, path, CreateStableRequest(theme: Themes.none), as: StableView.self))
            #expect(cleared.theme == nil)
            #expect(try await player.member(in: rules, on: app.db).theme == nil)
            #expect(try await player.member(in: RaceRules(), on: app.db).theme?.id == "sharks")
        }
    }

    @Test func aDefaultChariotNameIsKeptAndNamesOneChariotOfANewStable() async throws {
        try await withApp { app in
            let guest = Client(app)
            let set = try #require(try await guest.call(.PUT, "api/me/chariot-name", ChariotNameRequest(name: "  Lupa "), as: MeResponse.self))
            #expect(set.chariotName == "Lupa")
            try await guest.call(.PUT, "api/me/chariot-name", ChariotNameRequest(name: "*Loki"), as: MeResponse.self, status: .badRequest)
            try await guest.call(.PUT, "api/me/chariot-name", ChariotNameRequest(name: String(repeating: "x", count: 25)), as: MeResponse.self, status: .badRequest)
            #expect(try await guest.call(.GET, "api/me", as: MeResponse.self)?.chariotName == "Lupa")
            let cleared = try #require(try await guest.call(.PUT, "api/me/chariot-name", ChariotNameRequest(name: " "), as: MeResponse.self))
            #expect(cleared.chariotName == nil)

            let ann = try await Client(app).signedUp()
            try await ann.call(.PUT, "api/me/chariot-name", ChariotNameRequest(name: "Lupa"), as: MeResponse.self)
            try await ann.call(.PUT, "api/me/theme", ThemeRequest(theme: "sharks"), as: MeResponse.self)
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 1, bots: 0), as: SeasonView.self))
            let path = "api/stable?season=\(season.id)"
            let names = try #require(try await ann.call(.GET, path, as: StableView.self)).entries.map(\.name)
            #expect(Set(names).count == 5 && names.count { $0 == "Lupa" } == 1)
            #expect(Set(names).subtracting(["Lupa"]).isSubset(of: Set(Themes["sharks"]!.allNames)))

            // Named builds keep their names; the default takes the first one left open.
            let build = { Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1, name: $0) }
            let mixed = try #require(try await ann.call(.PUT, path, CreateStableRequest(builds: [build("Vesper"), build(nil)]), as: StableView.self))
            #expect(Set(mixed.entries.map(\.name)).isSuperset(of: ["Vesper", "Lupa"]) && Set(mixed.entries.map(\.name)).count == 5)
        }
    }

    @Test func aSeasonRaceTakesItsThemeFromTheStable() async throws {
        let room = Room(code: "SEASON", track: Tracks.oval, host: Member(id: "ann", name: "Ann"), seats: 2,
                        rules: RaceRules(teams: .oneEach, stableEntries: true, season: UUID()), seed: 5, store: nil)
        await #expect(throws: Abort.self) { try await room.setTheme(Themes["sharks"], by: "ann") }
    }
}
