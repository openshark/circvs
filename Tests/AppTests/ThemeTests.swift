@testable import App
import Fluent
import RaceEngine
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
        #expect(Themes.all.count == 34 && Set(Themes.all.map(\.id)).count == 34)
        for theme in Themes.all {
            let names = BotKind.presets.flatMap(theme.names(for:)) + (theme.chariots ?? [])
            #expect(Set(theme.names.keys) == Set(BotKind.presets.map(\.rawValue)), "\(theme.id)")
            #expect(Set(names).count == names.count && names.allSatisfy { (1...13).contains($0.count) }, "\(theme.id)")
            // A bot rival and its five chariots.
            #expect(names.count >= 14 && (0..<8).contains(theme.emblem.field), "\(theme.id)")
            #expect(theme.bot.map(BotKind.presets.contains) ?? (theme.id == "circus-legends"), "\(theme.id)")
        }
    }

    @Test func weightsAddUpAndLeanToTheThemesType() throws {
        for theme in Themes.all {
            #expect(BotKind.presets.map(theme.weight).reduce(0, +) == 100)
            for kind in BotKind.presets { #expect(theme.weight(kind) == (theme.bot == nil ? 25 : kind == theme.bot ? 55 : 15)) }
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

    @Test func fillersGetThemesOfTheirOwnUnlessTheHostTurnsThemOff() async throws {
        try await withApp { app in
            for on in [true, false] {
                let ann = Client(app)
                let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(quick: true, botThemes: on)))
                #expect(room.rules.botThemes == on)
                let bots = try #require(try await ann.call(.POST, "api/rooms/\(room.code)/start", Empty())).members.filter { $0.filler == true }
                #expect(bots.count == 7 && Set(bots.map(\.name)).count == 7)
                #expect(Set(bots.compactMap(\.theme)).count == (on ? 7 : 0))
                #expect(bots.allSatisfy { $0.name.hasPrefix("*") == on })
            }
        }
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
        let known = Set((BotKind.presets.flatMap(theme.names(for:)) + (theme.chariots ?? [])).map(Theme.marked))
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
            for bot in bots {
                #expect(bot.name.hasPrefix("*") && bot.stable == bot.theme?.title)
                let stable = try #require(try await Stables.find(of: bot.player, season: season.id, on: app.db))
                #expect(Set(stable.entries.map(\.name)).count == 5 && stable.entries.allSatisfy { $0.name.hasPrefix("*") && $0.name != bot.name })
            }
        }
    }
}
