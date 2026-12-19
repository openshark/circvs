import Fluent
import Foundation
import RaceEngine
import Vapor

/// A preset team theme (docs/team-themes.md), from Public/data/themes.json.
struct Theme: Codable, Equatable, Sendable {
    struct Emblem: Codable, Equatable, Sendable {
        var charge: String
        var field: Int
    }

    var id: String
    var title: String
    var group: String
    var motto: String
    var emblem: Emblem
    /// The bot type this theme leans towards.
    var bot: BotKind
    /// Keyed by bot type: each name suits how that type drives.
    var names: [String: [String]]

    func names(for kind: BotKind) -> [String] { names[kind.rawValue] ?? [] }

    var tag: ThemeTag { ThemeTag(id: id, title: title) }

    /// Out of 100.
    static let lean = 55

    func weight(_ kind: BotKind) -> Int {
        kind == bot ? Self.lean : (100 - Self.lean) / (BotKind.presets.count - 1)
    }

    /// Names for a bot's chariots, its type's first; never its own name.
    func chariotNames(for kind: BotKind, owner: String, dice: inout some Dice) -> [String] {
        let pools = [names(for: kind), BotKind.presets.filter { $0 != kind }.flatMap(names(for:))]
        return pools.flatMap { dice.shuffled($0) }.map(Theme.marked).filter { $0 != owner }
    }

    /// The whole pool, for a player's chariots: only a bot's names follow its type.
    var allNames: [String] { BotKind.presets.flatMap(names(for:)) }

    static let mark = "*"

    static func marked(_ name: String) -> String { mark + name }

    /// The mark means a bot, so nobody else's name may start with it.
    static func requireUnmarked(_ name: String?) throws {
        guard name?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(mark) == true else { return }
        throw Abort(.badRequest, reason: "Names can't start with \(mark): that marks a bot")
    }
}

/// A team's theme as other players see it.
struct ThemeTag: Content, Hashable {
    var id: String
    var title: String
}

enum Themes {
    struct Pick: Equatable {
        var theme: Theme
        var kind: BotKind
        /// With the bot mark.
        var name: String
    }

    private static let loaded = Result {
        let path = DirectoryConfiguration.detect().publicDirectory + "data/themes.json"
        return try JSONDecoder().decode([Theme].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    }

    static var all: [Theme] { (try? loaded.get()) ?? [] }

    /// A choice of no theme. Names no preset, so it looks up as nil, yet still overrides a default.
    static let none = "none"

    /// What to store for a choice from a browser.
    static func chosen(_ id: String?) throws -> String? {
        guard let id, id != none else { return id }
        guard Themes[id] != nil else { throw Abort(.badRequest, reason: "Unknown theme") }
        return id
    }

    static subscript(id: String?) -> Theme? { id.flatMap { id in all.first { $0.id == id } } }

    /// Stops a server whose theme file is missing or broken.
    static func check() throws {
        for theme in try loaded.get() {
            guard BotKind.presets.allSatisfy({ theme.names(for: $0).count >= 2 }) else {
                throw Abort(.internalServerError, reason: "Theme \(theme.id) needs at least two names for each bot type")
            }
            guard Emblem.charge(theme.emblem.charge) != nil, Emblem.fields.indices.contains(theme.emblem.field) else {
                throw Abort(.internalServerError, reason: "Theme \(theme.id) has an emblem that can't be drawn")
            }
        }
    }

    /// A theme no one in the race has, then a type leaning its way, or for a given type a theme that leans to it.
    static func pick(_ kind: BotKind? = nil, taken: Set<String>, dice: inout some Dice) -> Pick? {
        let free = all.filter { !taken.contains($0.id) }
        guard !free.isEmpty else { return nil }
        let theme = kind.map { k in weighted(free, { $0.weight(k) }, dice: &dice) } ?? free[dice.next(below: free.count)]
        let kind = kind ?? weighted(BotKind.presets, theme.weight, dice: &dice)
        let names = theme.names(for: kind)
        return Pick(theme: theme, kind: kind, name: Theme.marked(names[dice.next(below: names.count)]))
    }

    private static func weighted<T>(_ items: [T], _ weight: (T) -> Int, dice: inout some Dice) -> T {
        var roll = dice.next(below: items.map(weight).reduce(0, +))
        for item in items {
            roll -= weight(item)
            if roll < 0 { return item }
        }
        return items[items.count - 1]
    }
}

struct ThemeRequest: Content {
    /// nil: no theme.
    var theme: String?
}

extension Player {
    /// Takes a seat under its stable's theme where stables race, else its own.
    func member(in rules: RaceRules, on db: any Database) async throws -> Member {
        var member = member
        if rules.stableEntries, let stable = try await Stables.find(of: requireID(), season: rules.season, on: db) {
            member.theme = Themes[stable.theme ?? theme]?.tag
        }
        return member
    }
}

struct AddChosenThemes: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Stable.schema).field("theme", .string).update()
        try await db.schema(RaceResult.schema).field("theme", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(RaceResult.schema).deleteField("theme").update()
        try await db.schema(Stable.schema).deleteField("theme").update()
    }
}

struct AddPlayerTheme: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Player.schema).field("theme", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Player.schema).deleteField("theme").update()
    }
}
