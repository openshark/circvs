import Testing
@testable import RaceEngine

struct BotTemperTests {
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6])
    func dealingRacesEveryTypeBeforeAnyTwice(seed: UInt64) {
        var dice = SeededDice(seed: seed), taken: [BotKind] = []
        for _ in 0..<7 { taken.append(BotKind.deal(after: taken, dice: &dice)) }
        #expect(Set(taken.prefix(4)) == Set(BotKind.presets))
        #expect(BotKind.presets.allSatisfy { k in (1...2).contains(taken.count { $0 == k }) })
    }

    @Test func dealingCountsTheBotsAlreadyIn() {
        var dice = SeededDice(seed: 3)
        let next = BotKind.deal(after: [.steady, .brawler, .brawler, .veteran], dice: &dice)
        #expect(next == .daredevil)
    }

    @Test(arguments: [UInt64(1), 2, 3])
    func oneTypeTakesEveryTemperBeforeAnyTwice(seed: UInt64) {
        var dice = SeededDice(seed: seed), taken: [(BotKind, BotTemper?)] = [(.brawler, .bold)]
        for _ in 0..<2 { taken.append((.steady, BotKind.steady.temper(after: taken, dice: &dice))) }
        let mine = taken.filter { $0.0 == .steady }.map(\.1)
        #expect(Set(mine).count == 2)
        // Other types' tempers don't count; a plain bot counts as Even.
        var more = SeededDice(seed: seed)
        let t = BotKind.brawler.temper(after: [(.brawler, nil), (.brawler, .bold)], dice: &more)
        #expect(t == .cautious)
    }

    @Test func evenAndStandInsDriveAsThePreset() throws {
        let even = try #require(BotKind.brawler.driver(.even) as? StyleBot)
        #expect(even.risk == 2 && even.extraReserve == 0)
        #expect(BotKind.holding.driver(.bold) is StyleBot)
        #expect((BotKind.holding.driver(.bold) as? StyleBot)?.risk == 0)
    }

    @Test func eachTemperBuildsItsOwnLegalChariotInTheTypesCar() throws {
        for kind in BotKind.presets {
            let even = try #require(kind.driver as? StyleBot)
            var builds: Set<Preparation> = [], specs: Set<Spec> = [], armed: Set<Spec> = []
            for temper in BotTemper.allCases {
                let bot = try #require(kind.driver(temper) as? StyleBot)
                #expect(bot.build.isValid && bot.build.teamSpeed == even.build.teamSpeed && bot.attacks == even.attacks, "\(kind) \(temper)")
                #expect(bot.spec.isValid && bot.armedSpec?.isValid != false, "\(kind) \(temper)")
                builds.insert(bot.build)
                specs.insert(bot.spec)
                if let a = bot.armedSpec { armed.insert(a) }
            }
            // ttt (2026-12-20): a field of one type mustn't show the same chariot three times.
            // Measured: any Veteran build but its own cost it far more wins than a temper should.
            #expect((kind == .veteran || builds.count >= 2) && specs.count == 3, "\(kind)")
            #expect(even.armedSpec == nil || armed.count == 3, "\(kind)")
        }
        let bold = try #require(BotKind.daredevil.driver(.bold) as? StyleBot)
        #expect(bold.risk == 4)
        let careful = try #require(BotKind.daredevil.driver(.cautious) as? StyleBot)
        #expect(careful.risk == 3 && careful.extraReserve == 3 && !careful.ignoresWeather)
        #expect(BotKind.daredevil.build(.bold) == bold.build && bold.build.driver == 2 && BotKind.daredevil.build(nil) == BotKind.daredevil.build)
    }
}
