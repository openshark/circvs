/// How hard a bot pushes within its type (ttt, 2026-12-20), so two bots of one type don't drive alike.
/// Each type keeps its car, build, line and way of fighting; the temper moves its nerve.
public enum BotTemper: String, Codable, Sendable, CaseIterable {
    case cautious, even, bold

    public var name: String {
        switch self {
        case .cautious: "Cautious"
        case .even: "Even"
        case .bold: "Bold"
        }
    }
}

extension BotKind {
    /// The preset driven with a temper; nil and Even are the preset as it is, and stand-ins have none.
    public func driver(_ temper: BotTemper?) -> any BotDriver {
        guard let temper, temper != .even, Self.presets.contains(self), let base = driver as? StyleBot else { return driver }
        return base.tempered(temper, as: self)
    }

    /// The Preparation Points a bot of this type and temper spends.
    public func build(_ temper: BotTemper?) -> Preparation { (driver(temper) as? StyleBot)?.build ?? build }

    /// The type for the next bot to join: the one fewest bots in the race have, ties drawn,
    /// so every type races before any type races twice.
    public static func deal(after taken: [BotKind], dice: inout some Dice) -> BotKind {
        let fewest = presets.map { k in taken.count { $0 == k } }.min() ?? 0
        let open = presets.filter { k in taken.count { $0 == k } == fewest }
        return open[dice.next(below: open.count)]
    }

    /// The temper for a new bot of this type: the one fewest bots of this type in the race have, ties drawn.
    public func temper(after taken: [(BotKind, BotTemper?)], dice: inout some Dice) -> BotTemper {
        let mine = taken.filter { $0.0 == self }.map { $0.1 ?? .even }
        let fewest = BotTemper.allCases.map { t in mine.count { $0 == t } }.min() ?? 0
        let open = BotTemper.allCases.filter { t in mine.count { $0 == t } == fewest }
        return open[dice.next(below: open.count)]
    }
}

extension StyleBot {
    /// Tuned with `SimRun probe --tempers` so each temper of a type wins about as often as the others.
    /// The car stays the type's; the other points shift (ttt, 2026-12-20: teams mustn't all look alike).
    func tempered(_ temper: BotTemper, as kind: BotKind) -> StyleBot {
        var bot = self
        bot.courage += temper == .bold ? 25 : temper == .cautious ? -25 : 0
        switch (kind, temper) {
        case (.steady, .cautious):
            bot.wetMargin += 1
            bot.wheelCaution = 3
        case (.steady, .bold):
            bot.whip = .straights
            bot.wetMargin -= 1
        case (.brawler, .cautious):
            bot.risk = 1
            bot.wheelCaution = 3
        case (.veteran, .cautious):
            bot.wheelCaution = 3
        case (_, .cautious):
            bot.extraReserve = 3
            bot.wheelCaution = 3
            bot.ignoresWeather = false
        case (_, .bold):
            bot.risk = risk.map { $0 + 1 }
        default: break
        }
        if let points = Self.points[kind]?[temper] {
            bot.build = Preparation(driver: points.driver, car: points.car ?? build.car, teamSpeed: build.teamSpeed, endurance: points.endurance)
        }
        bot.spec = spec.tempered(temper)
        bot.armedSpec = armedSpec?.tempered(temper)
        return bot
    }

    /// Preparation Points by type and temper; Even keeps the type's own. Team speed stays the type's:
    /// measured, a point of it swung wins far more than any temper should.
    static let points: [BotKind: [BotTemper: (driver: Int, endurance: Int, car: CarType?)]] = [
        .steady: [.bold: (1, 1, nil)],
        .brawler: [.cautious: (0, 1, .normal)],
        .daredevil: [.bold: (2, 0, nil)],
    ]
}

extension Spec {
    /// A cautious build buys 5 endurance with 2 driver hits (or, at the fewest hits, 2 boxes off the right wheel);
    /// a bold one buys 2 hits with 2 boxes off the left wheel. Horses stay the type's.
    /// Falls back to the build as it is where the trade wouldn't make a legal build.
    func tempered(_ temper: BotTemper) -> Spec {
        var s = self
        switch temper {
        case .even: return self
        case .cautious:
            s.endurance += 5
            if s.hits > Self.driverHits.min()! { s.hits -= 2 } else { s.rightWheel -= 2 }
        case .bold:
            s.hits += 2
            s.leftWheel -= 2
        }
        return s.isValid ? s : self
    }
}
