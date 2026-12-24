import Fluent
import NIOConcurrencyHelpers
import Vapor

/// A number, or one of a setting's choices.
enum SettingValue: Content, Equatable, Sendable, CustomStringConvertible {
    case number(Double)
    case choice(String)

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let number = try? c.decode(Double.self) { self = .number(number) } else { self = .choice(try c.decode(String.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let n): try c.encode(n)
        case .choice(let s): try c.encode(s)
        }
    }

    var description: String {
        switch self {
        case .number(let n): n == n.rounded() ? String(Int(n)) : String(n)
        case .choice(let s): s
        }
    }
}

enum SettingKey: String, CaseIterable, Codable, Sendable {
    case turnTimer, turnTimerMax, bookTimer, roundPause, roundPauseMax
    case playback, moveDelay
    case holdLimit, betTimerTurns, betTimerMin, abandonAfter, pauseLength, pausesPerPlayer, hostGrace, firstRaceGrace
    case runawayFirst, runawayPause, runawayChain, attackHold, rollExtra, stepRoll, stepAttack, stepMove, urgentSkip
    case revealCard, winnerCard, weatherBanner, tickSeconds

    var definition: Setting { Setting.byKey[self]! }

    /// The default, for a race made without a server's settings.
    var standardInt: Int { SiteSettings().int(self) }
}

/// One adjustable value. To add one: a `SettingKey` case, a row in `all`, and its fallback in Public/js/site.js.
struct Setting: Sendable {
    enum Section: String, Codable, Sendable { case delays = "Delays" }
    enum Scope: String, Codable, Sendable { case race, player, server, browser }
    enum Unit: String, Codable, Sendable {
        case seconds, minutes, hours, times, pauses, choice

        var inSeconds: Double {
            switch self {
            case .minutes: 60
            case .hours: 3600
            default: 1
            }
        }
    }

    struct Choice: Codable, Equatable, Sendable {
        var value: String
        var label: String
    }

    var key: SettingKey
    var section: Section
    var scope: Scope
    var label: String
    var help: String
    var unit: Unit
    var standard: SettingValue
    var range: ClosedRange<Double>
    var whole: Bool
    var choices: [Choice]

    private static func delay(_ key: SettingKey, _ scope: Scope, _ label: String, _ help: String, _ standard: Double,
                              _ range: ClosedRange<Double>, unit: Unit = .seconds, whole: Bool = true) -> Setting {
        Setting(key: key, section: .delays, scope: scope, label: label, help: help, unit: unit, standard: .number(standard),
                range: range, whole: whole, choices: [])
    }

    static let all: [Setting] = [
        delay(.turnTimer, .race, "Turn timer", "What host setup starts on, and what season races use. 0 is off.", 20, 0...1800),
        delay(.turnTimerMax, .race, "Longest turn timer", "The most a host can pick.", 600, 5...1800),
        delay(.bookTimer, .race, "Turn timer, by the book", "What host setup starts on once By the book is ticked.", 5, 1...1800),
        delay(.roundPause, .race, "End-of-turn pause", "What host setup starts on, and what season races use. 0 is off.",
              Double(RaceRules.defaultRoundPause), 0...300),
        delay(.roundPauseMax, .race, "Longest end-of-turn pause", "The most a host can pick.", 60, 0...300),

        Setting(key: .playback, section: .delays, scope: .player, label: "Replay mode",
                help: "How other chariots' turns appear, for players who haven't chosen.", unit: .choice, standard: .choice("highlights"),
                range: 0...0, whole: false, choices: [.init(value: "instant", label: "Instant"), .init(value: "highlights", label: "Highlights"),
                                                      .init(value: "steps", label: "Step by step")]),
        delay(.moveDelay, .player, "Pause between moves", "How long each move of a replay stays up, for players who haven't chosen.", 2, 0...15, whole: false),

        delay(.holdLimit, .server, "Wait for slow browsers", "The longest a turn timer waits for a browser still replaying, on top of the end-of-turn pause.", 60, 5...600),
        delay(.betTimerTurns, .server, "Betting timer", "As a multiple of the race's turn timer.", 3, 1...20, unit: .times),
        delay(.betTimerMin, .server, "Shortest betting timer", "Betting gets at least this long, whatever the turn timer.", 60, 0...1800),
        delay(.abandonAfter, .server, "Taken to have left after", "How long a timed race waits on one player before it goes on without them.", 5, 1...120, unit: .minutes),
        delay(.pauseLength, .server, "Length of a pause", "A player's pause ends by itself after this. Not when they race alone against bots.", 10, 1...240, unit: .minutes),
        delay(.pausesPerPlayer, .server, "Pauses per player", "In each race. 0 stops players pausing. No limit for one player alone against bots.", 2, 0...20, unit: .pauses),
        delay(.hostGrace, .server, "Quiet season host", "After a season race ends, or once its lobby opens, only the host can start it for this long.", 10, 0...1440, unit: .minutes),
        delay(.firstRaceGrace, .server, "Quiet season host, first race", "The same, before a season's first race.", 24, 0...336, unit: .hours),

        delay(.runawayFirst, .browser, "First runaway", "How long the rules stay up the first time a team runs off.", 5, 0...30, whole: false),
        delay(.runawayPause, .browser, "Runaway's move", "The most a runaway gets of the pause between moves.", 0.6, 0...15, whole: false),
        delay(.runawayChain, .browser, "Runaway after runaway", "The most a runaway's move stays up when another runaway is next.", 0.15, 0...15, whole: false),
        delay(.attackHold, .browser, "Attack, in Highlights", "The least a replay stops on each attack.", 1.5, 0...15, whole: false),
        delay(.rollExtra, .browser, "Extra for dice, in Highlights", "Added to a stop where dice were rolled. A runaway's move gets half.", 0.8, 0...15, whole: false),
        delay(.stepRoll, .browser, "Dice, in Step by step", "How long each roll stays up.", 1.3, 0...15, whole: false),
        delay(.stepAttack, .browser, "Attack, in Step by step", "How long each attack without dice stays up.", 0.9, 0...15, whole: false),
        delay(.stepMove, .browser, "Step, in Step by step", "How long each square of a move stays up.", 0.25, 0...5, whole: false),
        delay(.urgentSkip, .browser, "Skip the replay when time is short", "A replay is cut when the player's own decision has less than this left. 0 never cuts it.", 10, 0...120),
        delay(.revealCard, .browser, "Field card", "The chariots side by side before the first turn. A click closes it sooner.", 15, 1...120),
        delay(.winnerCard, .browser, "Winner card", "The winner scene at the end. A click closes it sooner.", 8, 1...120),
        delay(.weatherBanner, .browser, "Weather banner", "Over the board when a race starts wet or the sky changes; a click or key closes it sooner.", 10, 1...60, whole: false),
        delay(.tickSeconds, .browser, "Countdown ticks", "How many of the last seconds tick, for players with sound on. 0 is silent.", 5, 0...60),
    ]

    static let byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    /// What is wrong with a value for this setting, in words for the admin page.
    func problem(with value: SettingValue) -> String? {
        switch value {
        case .choice(let choice):
            return choices.contains { $0.value == choice } ? nil : choices.isEmpty ? "\(label) must be a number" : "\(label) must be one of its options"
        case .number(let n):
            guard choices.isEmpty else { return "\(label) must be one of its options" }
            guard range.contains(n) else {
                return "\(label) must be \(SettingValue.number(range.lowerBound)) to \(SettingValue.number(range.upperBound))" + (unit == .times || unit == .pauses ? "" : " \(unit.rawValue)")
            }
            return whole && n != n.rounded() ? "\(label) must be a whole number" : nil
        }
    }
}

final class SavedSetting: Model, @unchecked Sendable {
    static let schema = "site_settings"

    @ID(custom: "key", generatedBy: .user) var id: String?
    /// JSON.
    @Field(key: "value") var value: String
    /// A player's ID, not a name: names change, and go when the account is deleted.
    @OptionalField(key: "updated_by") var updatedBy: UUID?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(key: SettingKey, value: String, by player: UUID?) {
        id = key.rawValue
        self.value = value
        updatedBy = player
    }
}

struct CreateSiteSettings: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(SavedSetting.schema)
            .field("key", .string, .identifier(auto: false))
            .field("value", .string, .required)
            .field("updated_by", .uuid)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(SavedSetting.schema).delete()
    }
}

/// The settings in force, read on every decision: a change counts at once, in races under way too.
final class SiteSettings: Sendable {
    private let changed: NIOLockedValueBox<[SettingKey: SettingValue]>

    init(_ changed: [SettingKey: SettingValue] = [:]) { self.changed = .init(changed) }

    subscript(_ key: SettingKey) -> SettingValue { changed.withLockedValue { $0[key] } ?? key.definition.standard }

    func number(_ key: SettingKey) -> Double {
        guard case .number(let n) = self[key] else { preconditionFailure("\(key) isn't a number") }
        return n
    }

    func int(_ key: SettingKey) -> Int { Int(number(key)) }

    func seconds(_ key: SettingKey) -> TimeInterval { number(key) * key.definition.unit.inSeconds }

    /// nil when host setup starts with the timer off.
    var defaultTurnTimer: Int? { int(.turnTimer) > 0 ? int(.turnTimer) : nil }

    var values: [String: SettingValue] { Dictionary(uniqueKeysWithValues: SettingKey.allCases.map { ($0.rawValue, self[$0]) }) }

    /// Saved rows this version can't use, such as a setting since removed, leave the default in force.
    func load(on db: any Database, logger: Logger) async throws {
        var loaded: [SettingKey: SettingValue] = [:]
        for row in try await SavedSetting.query(on: db).all() {
            guard let key = row.id.flatMap(SettingKey.init), let value = try? JSONDecoder().decode(SettingValue.self, from: Data(row.value.utf8)),
                  key.definition.problem(with: value) == nil else {
                logger.warning("Saved setting \(row.id ?? "?") ignored: \(row.value)")
                continue
            }
            loaded[key] = value
        }
        changed.withLockedValue { [loaded] in $0 = loaded }
    }

    /// nil puts a setting back to its default. All of the changes are made, or none.
    /// Returns each change in words, such as "Turn timer from 20 to 30", for the admin action log.
    @discardableResult
    func change(_ changes: [String: SettingValue?], by player: Player, on db: any Database) async throws -> [String] {
        var next = changed.withLockedValue { $0 }
        var known: [SettingKey: SettingValue?] = [:]
        for (name, value) in changes {
            guard let key = SettingKey(rawValue: name) else { throw Abort(.badRequest, reason: "There is no setting \(name)") }
            if let value, let problem = key.definition.problem(with: value) { throw Abort(.badRequest, reason: problem) }
            known[key] = .some(value)
            next[key] = value
        }
        let after = SiteSettings(next)
        for (key, most) in [(SettingKey.turnTimer, SettingKey.turnTimerMax), (.bookTimer, .turnTimerMax), (.roundPause, .roundPauseMax)]
        where after.number(key) > after.number(most) {
            throw Abort(.badRequest, reason: "\(key.definition.label) (\(after[key])) can't be more than \(most.definition.label) (\(after[most]))")
        }
        let id = try player.requireID(), changes = known
        try await db.transaction { db in
            for (key, value) in changes {
                let row = try await SavedSetting.find(key.rawValue, on: db)
                guard let value else { try await row?.delete(on: db); continue }
                let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                if let row {
                    row.value = json
                    row.updatedBy = id
                    try await row.update(on: db)
                } else {
                    try await SavedSetting(key: key, value: json, by: id).create(on: db)
                }
            }
        }
        let said = changes.sorted { $0.key.rawValue < $1.key.rawValue }.map { key, value in
            let unit = key.definition.unit == .choice ? "" : " \(key.definition.unit.rawValue)"
            return "\(key.definition.label) from \(self[key])\(unit) to \(value.map(\.description) ?? "its default, \(key.definition.standard)")\(unit)"
        }
        changed.withLockedValue { now in for (key, value) in changes { now[key] = value } }
        return said
    }
}

private struct SiteSettingsKey: StorageKey {
    typealias Value = SiteSettings
}

extension Application {
    /// Set by `configure` before any request.
    var siteSettings: SiteSettings {
        get { storage[SiteSettingsKey.self] ?? SiteSettings() }
        set { storage[SiteSettingsKey.self] = newValue }
    }
}

struct SettingView: Content {
    var key: SettingKey
    var section: Setting.Section
    var scope: Setting.Scope
    var label: String
    var help: String
    var unit: Setting.Unit
    var value: SettingValue
    var standard: SettingValue
    var min: Double
    var max: Double
    var whole: Bool
    var choices: [Setting.Choice]
    /// nil while the default is in force.
    var changedBy: String?
    var changedAt: Date?
}

struct SettingsChange: Content {
    /// null puts a setting back to its default.
    var changes: [String: SettingValue?]
}

extension SiteSettings {
    func view(on db: any Database) async throws -> [SettingView] {
        let rows = Dictionary(try await SavedSetting.query(on: db).all().compactMap { row in row.id.map { ($0, row) } }, uniquingKeysWith: { a, _ in a })
        let names = Dictionary(try await Player.query(on: db).filter(\.$id ~~ rows.values.compactMap(\.updatedBy)).all()
            .compactMap { p in p.id.map { ($0, p.name) } }, uniquingKeysWith: { a, _ in a })
        return Setting.all.map { s in
            let row = rows[s.key.rawValue]
            return SettingView(key: s.key, section: s.section, scope: s.scope, label: s.label, help: s.help, unit: s.unit, value: self[s.key],
                               standard: s.standard, min: s.range.lowerBound, max: s.range.upperBound, whole: s.whole, choices: s.choices,
                               changedBy: row?.updatedBy.flatMap { names[$0] }, changedAt: row?.updatedAt)
        }
    }
}
