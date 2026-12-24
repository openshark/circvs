import Fluent
import RaceEngine
import Vapor

/// A player's campaign stable (docs/rulings.md "Stables"): one standalone, plus one per season entered.
final class Stable: Model, @unchecked Sendable {
    static let schema = "stables"
    static let startingSize = 5
    static let startingCoins = 10_000

    @ID(key: .id) var id: UUID?
    @Field(key: "player_id") var player: UUID
    /// Nil for the standalone stable; nothing carries between seasons (ttt).
    @OptionalField(key: "season_id") var season: UUID?
    @Field(key: "name") var name: String
    /// nil follows the owner's default; `Themes.none` is no theme.
    @OptionalField(key: "theme") var theme: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Children(for: \.$stable) var entries: [StableEntry]

    init() {}

    init(player: UUID, season: UUID?, name: String) {
        self.player = player
        self.season = season
        self.name = name
    }
}

/// One driver, team and car: their parts are never interchanged (20.1, 21.7).
final class StableEntry: Model, @unchecked Sendable {
    static let schema = "stable_entries"

    @ID(key: .id) var id: UUID?
    @Parent(key: "stable_id") var stable: Stable
    @Field(key: "name") var name: String
    /// As it left its last race; `Chariot.carriedOver` gives the next start.
    @Field(key: "chariot") var chariot: Chariot
    @Field(key: "races") var races: Int
    /// Replaced only by buying a driver (21.5).
    @Field(key: "driver_killed") var driverKilled: Bool
    /// Wrecked in a race: lost for good until a car is bought (22.3, 21.6).
    @Field(key: "car_lost") var carLost: Bool
    /// 23.2: kept for driver and team separately; not earned yet.
    @Field(key: "driver_experience") var driverExperience: Int
    @Field(key: "team_experience") var teamExperience: Int
    /// What it was first built from; its results carry this build through replacements and training.
    @OptionalField(key: "preparation") var preparation: Preparation?
    /// Kept, not deleted, so the ledger can still name it.
    @OptionalField(key: "sold") var sold: Bool?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(stable: UUID, name: String, chariot: Chariot, preparation: Preparation? = nil) {
        $stable.id = stable
        self.name = name
        self.chariot = chariot
        self.preparation = preparation
        races = 0
        driverKilled = false
        carLost = false
        driverExperience = 0
        teamExperience = 0
    }

    /// Needs a purchase before it can race again.
    var outOfAction: Bool { driverKilled || carLost || chariot.team.needsHorse }

    /// Races under the stable's name for it unless the build named it.
    var racing: Chariot {
        var c = chariot
        if c.name == nil { c.name = name }
        return c
    }

    /// 22.4: unrepaired driver hits and horse damage.
    var injury: Int { chariot.driver.hitsTaken + chariot.team.horses.reduce(0) { $0 + $1.damage } }

    var entrant: String { "stable:\(id?.uuidString ?? "")" }

    static func id(fromEntrant entrant: String) -> UUID? {
        guard entrant.hasPrefix("stable:") else { return nil }
        return UUID(uuidString: String(entrant.dropFirst("stable:".count)))
    }
}

struct CreateStables: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Stable.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("coins", .int, .required)
            .field("created_at", .datetime)
            .unique(on: "player_id")
            .create()
        try await db.schema(StableEntry.schema)
            .id()
            .field("stable_id", .uuid, .required, .references(Stable.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("chariot", .json, .required)
            .field("races", .int, .required)
            .field("driver_killed", .bool, .required)
            .field("car_lost", .bool, .required)
            .field("driver_experience", .int, .required)
            .field("team_experience", .int, .required)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(StableEntry.schema).delete()
        try await db.schema(Stable.schema).delete()
    }
}

/// Stables never reached production in their first shape, so they are rebuilt rather than altered:
/// SQLite can't drop the old unique constraint on player_id.
struct ScopeStablesBySeason: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(StableEntry.schema).delete()
        try await db.schema(Stable.schema).delete()
        try await db.schema(Stable.schema)
            .id()
            .field("player_id", .uuid, .required, .references(Player.schema, .id, onDelete: .cascade))
            .field("season_id", .uuid, .references(Season.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "player_id", "season_id")
            .create()
        try await db.schema(StableEntry.schema)
            .id()
            .field("stable_id", .uuid, .required, .references(Stable.schema, .id, onDelete: .cascade))
            .field("name", .string, .required)
            .field("chariot", .json, .required)
            .field("races", .int, .required)
            .field("driver_killed", .bool, .required)
            .field("car_lost", .bool, .required)
            .field("driver_experience", .int, .required)
            .field("team_experience", .int, .required)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema(StableEntry.schema).delete()
        try await db.schema(Stable.schema).delete()
        try await CreateStables().prepare(on: db)
    }
}

struct StableView: Content, Equatable {
    struct Entry: Content, Equatable {
        var id: UUID
        var name: String
        var chariot: Chariot
        var races: Int
        var driverKilled: Bool
        var carLost: Bool
        var injury: Int
        /// Races until recovered (22.2).
        var recovery: Int
        var driverExperience: Int
        var teamExperience: Int
        /// What selling it fetches; nil outside a season.
        var saleValue: Int?
    }

    var id: UUID
    var name: String
    var theme: ThemeTag?
    var coins: Int
    /// Never raced, and nothing sold.
    var rebuildable: Bool
    var entries: [Entry]
}

struct CreateStableRequest: Content {
    var name: String?
    /// One per entry, up to the starting size; the rest use the default build.
    var builds: [Preparation]?
    /// nil leaves it as it is; `Themes.none` is no theme.
    var theme: String?
}

struct TrainRequest: Content {
    enum Target: String, Codable { case driver, horse, endurance }
    var target: Target
    /// Index in the team, for `horse`.
    var horse: Int?
}

struct ArrangeRequest: Content {
    /// For each place from the inside, the horse's index now.
    var order: [Int]
}

struct BuyRequest: Content {
    enum Item: String, Codable { case car, driver, horse, team }
    var item: Item
    /// Driver Modifier, for `driver`.
    var modifier: Int?
    /// Index of the dead horse, for `horse`.
    var horse: Int?
    /// Sesterces, for `horse`.
    var spend: Int?
    /// Sesterces for each of the four horses, for `team`.
    var spends: [Int]?
}

struct EntryRequest: Content {
    /// None enters a freshly prepared chariot instead.
    var entries: [UUID]?
}

enum Stables {
    /// 20.1: five chariots made as in the Basic Game (3.6).
    static let defaultBuild = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
    static let entryNames = ["Aquila", "Fulmen", "Ventus", "Sagitta", "Procella"]

    /// The standalone stable when `season` is nil. A nil season_id is never equal in a unique index, so code keeps it to one.
    static func find(of player: UUID, season: UUID?, on db: any Database) async throws -> Stable? {
        guard let stable = try await Stable.query(on: db).filter(\.$player == player).filter(\.$season == season).with(\.$entries).first() else { return nil }
        stable.$entries.value = stable.entries.filter { $0.sold != true }
        return stable
    }

    static func view(of player: UUID, season: UUID? = nil, on db: any Database) async throws -> StableView? {
        guard let stable = try await find(of: player, season: season, on: db) else { return nil }
        let entries = stable.entries.sorted { ($0.name, $0.id?.uuidString ?? "") < ($1.name, $1.id?.uuidString ?? "") }
        let coins = try await Ledger.balance(of: player, season: season, on: db)
        let sold = try await StableEntry.query(on: db).filter(\.$stable.$id == stable.requireID()).filter(\.$sold == true).count()
        let theme = if let own = stable.theme { own } else { try await Player.find(player, on: db)?.theme }
        return StableView(id: try stable.requireID(), name: stable.name, theme: Themes[theme]?.tag, coins: coins, rebuildable: sold == 0 && entries.allSatisfy { $0.races == 0 }, entries: try entries.map {
            .init(id: try $0.requireID(), name: $0.name, chariot: $0.chariot, races: $0.races, driverKilled: $0.driverKilled,
                  carLost: $0.carLost, injury: $0.injury, recovery: $0.chariot.racesToRecover, driverExperience: $0.driverExperience, teamExperience: $0.teamExperience,
                  saleValue: season == nil ? nil : $0.chariot.saleValue(driverKilled: $0.driverKilled, carLost: $0.carLost))
        })
    }

    private static func rolled(_ request: CreateStableRequest, theme: Theme?, for player: Player) throws -> (name: String, chariots: [(String, Chariot, Preparation)]) {
        let builds = request.builds ?? []
        guard builds.count <= Stable.startingSize, builds.allSatisfy({ $0.isValid && $0.detail == nil }) else {
            throw Abort(.badRequest, reason: "Up to \(Stable.startingSize) builds of \(Preparation.totalPoints) Preparation Points")
        }
        let name = request.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard name.fits(24) else { throw Abort(.badRequest, reason: "Stable names are up to 24 characters") }
        if player.bot == nil { for given in [name] + builds.compactMap(\.name) { try Theme.requireUnmarked(given) } }
        var dice = SeededDice(seed: .random(in: 1 ... .max))
        let given = builds.compactMap(\.name)
        var pool = theme.map { dice.shuffled($0.allNames.filter { !given.contains($0) }) } ?? entryNames
        let unnamed = builds.firstIndex { $0.name == nil } ?? builds.count
        if let own = player.chariotName, !given.contains(own), unnamed < Stable.startingSize {
            pool.removeAll { $0 == own }
            pool.insert(own, at: unnamed)
        }
        return (name, (0..<Stable.startingSize).map { i in
            let build = i < builds.count ? builds[i] : defaultBuild
            return (build.name ?? pool[i], build.roll(for: .yellow, dice: &dice), build)
        })
    }

    static func create(for player: Player, season: UUID? = nil, _ request: CreateStableRequest, on db: any Database) async throws -> StableView {
        let id = try player.requireID(), theme = try Themes.chosen(request.theme)
        let (name, chariots) = try rolled(request, theme: player.bot == nil ? Themes[theme ?? player.theme] : nil, for: player)
        try await Ledger.locking([id], on: db) { db in
            guard try await Stable.query(on: db).filter(\.$player == id).filter(\.$season == season).count() == 0 else {
                throw Abort(.conflict, reason: "You already have a stable")
            }
            let stable = Stable(player: id, season: season, name: name.isEmpty ? "\(player.name)'s stable" : name)
            stable.theme = theme
            try await stable.create(on: db)
            try await Ledger.post(.starting, Stable.startingCoins, to: id, stable: stable.requireID(), season: season, on: db)
            for (entryName, chariot, build) in chariots {
                try await StableEntry(stable: try stable.requireID(), name: entryName, chariot: chariot, preparation: build).create(on: db)
            }
        }
        return try await view(of: id, season: season, on: db)!
    }

    /// A stable that has never raced is built again from scratch; its purse is untouched.
    static func rebuild(for player: Player, season: UUID?, _ request: CreateStableRequest, directory: RaceDirectory?, on db: any Database) async throws -> StableView {
        let id = try player.requireID()
        guard let stable = try await find(of: id, season: season, on: db) else { throw Abort(.notFound, reason: "No stable yet") }
        guard try await view(of: id, season: season, on: db)?.rebuildable == true else {
            throw Abort(.conflict, reason: "Only a stable that hasn't raced or sold a chariot can be rebuilt")
        }
        if let race = try await directory?.current(id.uuidString) {
            throw Abort(.conflict, reason: "Change your stable once race \(race) is over")
        }
        let theme = try Themes.chosen(request.theme) ?? stable.theme
        let (name, chariots) = try rolled(request, theme: Themes[theme ?? player.theme], for: player)
        let entries = stable.entries.sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
        try await db.transaction { db in
            if !name.isEmpty { stable.name = name }
            stable.theme = theme
            try await stable.update(on: db)
            for (row, (entryName, chariot, build)) in zip(entries, chariots) {
                row.name = entryName
                row.chariot = chariot
                row.preparation = build
                try await row.update(on: db)
            }
        }
        return try await view(of: id, season: season, on: db)!
    }

    /// The chariots `player` may enter from their stable, in the order given.
    static func pick(_ ids: [UUID], of player: UUID, season: UUID?, on db: any Database) async throws -> [Room.StablePick] {
        guard Set(ids).count == ids.count else { throw Abort(.badRequest, reason: "Pick each chariot once") }
        guard let stable = try await find(of: player, season: season, on: db) else {
            throw Abort(.notFound, reason: "No stable yet")
        }
        let ready = stable.entries.filter { !$0.outOfAction }
        let left = ready.filter { !ids.contains($0.id!) }
        return try ids.map { id in
            guard let row = stable.entries.first(where: { $0.id == id }) else { throw Abort(.notFound, reason: "No such chariot in your stable") }
            guard !row.driverKilled else { throw Abort(.conflict, reason: "\(row.name)'s driver was killed") }
            guard !row.carLost else { throw Abort(.conflict, reason: "\(row.name)'s car was wrecked") }
            guard !row.chariot.team.needsHorse else { throw Abort(.conflict, reason: "\(row.name)'s team lost a horse") }
            // 22.4: an injured chariot races only when no fitter one is left out.
            if let fitter = left.map(\.injury).min(), row.injury > fitter {
                throw Abort(.conflict, reason: "\(row.name) is still injured; race a healthier chariot")
            }
            return Room.StablePick(id: id, chariot: row.racing, driverExperience: row.driverExperience, teamExperience: row.teamExperience,
                                   preparation: row.preparation)
        }
    }

    /// 22.4: the fittest chariots that can race, up to `count`.
    static func fittest(_ count: Int, of player: UUID, season: UUID?, on db: any Database) async throws -> [Room.StablePick] {
        guard let stable = try await find(of: player, season: season, on: db) else { return [] }
        return stable.entries.filter { !$0.outOfAction }
            .sorted { ($0.injury, $0.name) < ($1.injury, $1.name) }
            .prefix(count).map {
                Room.StablePick(id: $0.id!, chariot: $0.racing, driverExperience: $0.driverExperience, teamExperience: $0.teamExperience,
                                preparation: $0.preparation)
            }
    }

    /// `stable`: the chariot as the stable entered it.
    static func afterRace(_ chariot: Chariot, from stable: Chariot, fate: ChariotOutcome.Fate) -> (chariot: Chariot, driverKilled: Bool, carLost: Bool) {
        var chariot = chariot
        // 8.4.4, 13: modifier losses last the race only.
        chariot.driver.modifier = stable.driver.modifier
        chariot.driver.currentModifier = stable.driver.modifier
        // 24.4.3: drugged horses recover, even a collapsed one; a bribe lasts the race.
        for h in chariot.team.horses.indices {
            chariot.team.horses[h].damage -= chariot.team.horses[h].drugged ?? 0
            chariot.team.horses[h].drugged = nil
        }
        chariot.team.bribed = nil
        chariot.team.cutLoose = nil
        chariot.team.cutSpeed = nil
        // 22.3: a car still running is fully repaired; a wrecked one is lost.
        let lost = [.flipped, .wrecked, .driverKilled].contains(fate)
        if !lost {
            chariot.car.leftWheelDamage = 0
            chariot.car.rightWheelDamage = 0
        }
        return (chariot, fate == .driverKilled, lost)
    }

    /// After a finished race: the end state and experience go back to each stable chariot that raced,
    /// then every chariot in those stables (in a season, every entrant's) recovers a point (22.2).
    static func writeBack(_ results: [Placing], on db: any Database) async throws {
        var stables: Set<UUID> = []
        for placing in results {
            guard let id = StableEntry.id(fromEntrant: placing.entrant), let row = try await StableEntry.find(id, on: db) else { continue }
            let after = afterRace(placing.state.chariot, from: row.chariot, fate: placing.fate)
            var chariot = after.chariot
            chariot.faction = row.chariot.faction
            row.races += 1
            if after.driverKilled { row.driverKilled = true }
            if after.carLost { row.carLost = true }
            let points = Experience.points(place: placing.place, margin: placing.margin)
            row.driverExperience += points
            row.teamExperience += points
            row.chariot = chariot
            try await row.update(on: db)
            stables.insert(row.$stable.id)
        }
        guard !stables.isEmpty else { return }
        let seasons = try await Stable.query(on: db).filter(\.$id ~~ stables).all().compactMap(\.season)
        if !seasons.isEmpty {
            for stable in try await Stable.query(on: db).filter(\.$season ~~ seasons).all() { stables.insert(try stable.requireID()) }
        }
        for row in try await StableEntry.query(on: db).filter(\.$stable.$id ~~ stables).all() {
            row.chariot = row.chariot.recovered
            try await row.update(on: db)
        }
    }

    /// One of `player`'s chariots, while none of theirs is in a race.
    private static func ownEntry(_ id: UUID, of player: UUID, directory: RaceDirectory?, on db: any Database) async throws -> (StableEntry, Stable) {
        guard let row = try await StableEntry.find(id, on: db), row.sold != true, let stable = try await Stable.find(row.$stable.id, on: db), stable.player == player else {
            throw Abort(.notFound, reason: "No such chariot in your stable")
        }
        if let race = try await directory?.current(player.uuidString) {
            throw Abort(.conflict, reason: "Change your stable once race \(race) is over")
        }
        // 21.3: an entrant sitting the race out may have staked this money.
        if let season = stable.season, let race = try await Seasons.live(season, on: db) {
            throw Abort(.conflict, reason: "Change your stable once race \(race) is over")
        }
        return (row, stable)
    }

    /// 23.4–23.6: spends the driver's or the team's own experience.
    static func train(_ id: UUID, _ request: TrainRequest, of player: UUID, directory: RaceDirectory?, on db: any Database) async throws -> StableView {
        try await Ledger.locking([player], on: db) { db in
            let (row, stable) = try await ownEntry(id, of: player, directory: directory.map { _ in RaceDirectory(db: db) }, on: db)
            guard !row.driverKilled || request.target != .driver else { throw Abort(.conflict, reason: "\(row.name)'s driver was killed") }
            var chariot = row.chariot
            switch request.target {
            case .driver:
                guard row.driverExperience >= Experience.driverCost else { throw Abort(.conflict, reason: "Needs \(Experience.driverCost) driver experience") }
                chariot.trainDriver()
                row.driverExperience -= Experience.driverCost
            case .horse, .endurance:
                guard row.teamExperience >= Experience.teamCost else { throw Abort(.conflict, reason: "Needs \(Experience.teamCost) team experience") }
                if request.target == .horse {
                    do throws(Experience.Failure) { try chariot.trainHorse(request.horse ?? -1) } catch {
                        let reason = switch error {
                        case .horseAtTen: "No horse goes above 10"
                        case .othersBelowSix: "No horse goes above 8 until every horse is 6 or more"
                        case .horseDead: "That horse is dead"
                        default: "Pick a horse"
                        }
                        throw Abort(.conflict, reason: reason)
                    }
                } else {
                    var dice = SeededDice(seed: .random(in: 1 ... .max))
                    chariot.trainEndurance(dice: &dice)
                }
                row.teamExperience -= Experience.teamCost
            }
            row.chariot = chariot
            try await row.update(on: db)
            return try await view(of: player, season: stable.season, on: db)!
        }
    }

    /// 21.4–21.6: replacements, paid from the stable's purse; it may never go below zero (21.3).
    static func buy(_ id: UUID, _ request: BuyRequest, of player: UUID, directory: RaceDirectory?, on db: any Database) async throws -> StableView {
        try await Ledger.locking([player], on: db) { db in
            let (row, stable) = try await ownEntry(id, of: player, directory: directory.map { _ in RaceDirectory(db: db) }, on: db)
            var chariot = row.chariot
            var dice = SeededDice(seed: .random(in: 1 ... .max))
            let cost: Int
            switch request.item {
            case .car:
                guard row.carLost else { throw Abort(.conflict, reason: "Cars are bought only to replace a wrecked one") }
                cost = Purchase.car
                chariot.replaceCar()
            case .driver:
                guard row.driverKilled || chariot.driver.hitsTaken > 0 else {
                    throw Abort(.conflict, reason: "Drivers are bought only to replace a killed or injured one")
                }
                let modifier = request.modifier ?? 0
                guard let price = Purchase.drivers[modifier] else { throw Abort(.badRequest, reason: "Drivers come at +0, +1 or +2") }
                cost = price
                try? chariot.replaceDriver(modifier: modifier, dice: &dice)
            case .horse:
                let spend = request.spend ?? 0
                guard Purchase.horseSpends.contains(spend) else { throw Abort(.badRequest, reason: "Spend 500 to 4,000 in steps of 500") }
                do { try chariot.replaceHorse(request.horse ?? -1, spend: spend, dice: &dice) } catch {
                    throw Abort(.conflict, reason: "Horses are bought only to replace a lost one")
                }
                cost = spend
            case .team:
                let spends = request.spends ?? []
                guard spends.count == 4, spends.allSatisfy(Purchase.horseSpends.contains) else {
                    throw Abort(.badRequest, reason: "A team is four horses, each 500 to 4,000 in steps of 500")
                }
                try? chariot.replaceTeam(spends: spends, dice: &dice)
                cost = spends.reduce(0, +)
            }
            guard try await Ledger.balance(of: player, season: stable.season, on: db) >= cost else {
                throw Abort(.conflict, reason: "Not enough sesterces")
            }
            try await Ledger.post(.purchase, -cost, to: player, stable: stable.requireID(), season: stable.season,
                                  reference: "\(request.item.rawValue):\(id.uuidString)", on: db)
            switch request.item {
            case .car: row.carLost = false
            case .driver:
                row.driverKilled = false
                row.driverExperience = 0
            case .horse: break
            // The experience was the old team's (23.5, 23.6).
            case .team: row.teamExperience = 0
            }
            row.chariot = chariot
            try await row.update(on: db)
            return try await view(of: player, season: stable.season, on: db)!
        }
    }

    /// Ruling on 21.3's "sale of material": a whole chariot, since 21.7 keeps its parts together; a stable keeps at least one.
    static func sell(_ id: UUID, of player: UUID, directory: RaceDirectory?, on db: any Database) async throws -> StableView {
        try await Ledger.locking([player], on: db) { db in
            let (row, stable) = try await ownEntry(id, of: player, directory: directory.map { _ in RaceDirectory(db: db) }, on: db)
            guard let season = stable.season else { throw Abort(.conflict, reason: "Chariots are sold only in a season") }
            let kept = try await StableEntry.query(on: db).filter(\.$stable.$id == stable.requireID()).all().filter { $0.sold != true }
            guard kept.count > 1 else { throw Abort(.conflict, reason: "Keep at least one chariot") }
            try await Ledger.post(.sale, row.chariot.saleValue(driverKilled: row.driverKilled, carLost: row.carLost), to: player, stable: stable.requireID(),
                                  season: season, reference: "chariot:\(id.uuidString)", on: db)
            row.sold = true
            try await row.update(on: db)
            return try await view(of: player, season: season, on: db)!
        }
    }

    /// 21.4.2: free, and after the roll, so the owner places the horse knowing its speed.
    static func arrange(_ id: UUID, _ request: ArrangeRequest, of player: UUID, directory: RaceDirectory?, on db: any Database) async throws -> StableView {
        try await Ledger.locking([player], on: db) { db in
            let (row, stable) = try await ownEntry(id, of: player, directory: directory.map { _ in RaceDirectory(db: db) }, on: db)
            var chariot = row.chariot
            do throws(Purchase.Failure) { try chariot.arrangeHorses(request.order) } catch {
                throw error == .badOrder ? Abort(.badRequest, reason: "Name each horse once")
                    : Abort(.conflict, reason: "Horses change places only after buying a new one")
            }
            row.chariot = chariot
            try await row.update(on: db)
            return try await view(of: player, season: stable.season, on: db)!
        }
    }

    /// A guest signing in brings each stable along unless the account has one for the same season (ttt: account wins).
    static func move(from guest: UUID, to account: UUID, on db: any Database) async throws {
        let taken = Set(try await Stable.query(on: db).filter(\.$player == account).all().map(\.season))
        for stable in try await Stable.query(on: db).filter(\.$player == guest).all() where !taken.contains(stable.season) {
            stable.player = account
            try await stable.update(on: db)
        }
    }
}

func stableRoutes(_ app: Application, directory: RaceDirectory?) {
    let api = app.grouped("api", "stable").grouped(GuestMiddleware())
    api.get { req -> StableView in
        let season = try req.query.get(UUID?.self, at: "season")
        guard let view = try await Stables.view(of: try req.player.requireID(), season: season, on: req.db) else {
            throw Abort(.notFound, reason: "No stable yet")
        }
        return view
    }
    api.post { req -> StableView in
        try await Stables.create(for: try await req.account, try req.content.decode(CreateStableRequest.self), on: req.db)
    }
    api.put { req -> StableView in
        let season = try req.query.get(UUID?.self, at: "season")
        return try await Stables.rebuild(for: try await req.account, season: season, try req.content.decode(CreateStableRequest.self),
                                         directory: directory, on: req.db)
    }
    let entry = api.grouped("entries", ":entry")
    entry.post("train") { req -> StableView in
        guard let id = req.parameters.get("entry", as: UUID.self) else { throw Abort(.notFound) }
        return try await Stables.train(id, try req.content.decode(TrainRequest.self), of: try await req.account.requireID(), directory: directory, on: req.db)
    }
    entry.post("buy") { req -> StableView in
        guard let id = req.parameters.get("entry", as: UUID.self) else { throw Abort(.notFound) }
        return try await Stables.buy(id, try req.content.decode(BuyRequest.self), of: try await req.account.requireID(), directory: directory, on: req.db)
    }
    entry.post("sell") { req -> StableView in
        guard let id = req.parameters.get("entry", as: UUID.self) else { throw Abort(.notFound) }
        return try await Stables.sell(id, of: try await req.account.requireID(), directory: directory, on: req.db)
    }
    entry.post("arrange") { req -> StableView in
        guard let id = req.parameters.get("entry", as: UUID.self) else { throw Abort(.notFound) }
        return try await Stables.arrange(id, try req.content.decode(ArrangeRequest.self), of: try await req.account.requireID(), directory: directory, on: req.db)
    }
}

struct CarryOver: Content, Equatable {
    struct Horse: Content, Equatable {
        var speed: Int
        /// Taken in this race.
        var hurt: Int
        /// Left after the 22.2 recovery.
        var damage: Int
        var dead: Bool
    }

    enum Bench: String, Codable, Equatable {
        case driverKilled, carLost, horseKilled, injured
    }

    var faction: Faction
    var entry: UUID
    var name: String
    var owner: PlayerID
    var place: Int?
    var fate: ChariotOutcome.Fate
    var driverHits: Int
    /// Left after the 22.2 recovery.
    var driverHitsTaken: Int
    var driverHitBoxes: Int
    var armWound: Bool
    var eyeWound: Bool
    var horses: [Horse]
    var driverKilled: Bool
    var carLost: Bool
    /// Points restored by 22.2.
    var healed: Int
    var racesToRecover: Int
    var bench: [Bench]
    var experience: Int
    var gapBonus: Int
    /// Nil for a race saved before the totals were kept.
    var driverExperience: Int?
    var teamExperience: Int?

    init(_ outcome: ChariotOutcome, entry: UUID, start pick: Room.StablePick) {
        let start = pick.chariot.carriedOver
        let after = Stables.afterRace(outcome.state.chariot, from: pick.chariot, fate: outcome.fate)
        let home = after.chariot.recovered
        let injury = { (c: Chariot) in (after.driverKilled ? 0 : c.driver.hitsTaken) + c.team.horses.filter { !$0.isDead }.reduce(0) { $0 + $1.damage } }
        faction = outcome.faction
        self.entry = entry
        name = pick.chariot.name ?? ""
        owner = outcome.owner
        place = outcome.place
        fate = outcome.fate
        driverHits = max(after.chariot.driver.hitsTaken - start.driver.hitsTaken, 0)
        driverHitsTaken = home.driver.hitsTaken
        driverHitBoxes = home.driver.hits
        armWound = home.driver.armWound
        eyeWound = home.driver.blindLeft != nil
        let places = outcome.state.chariot.team.places
        horses = start.team.horses.enumerated().map { i, s in
            // Cut free in the race.
            guard let at = places.firstIndex(of: i) else {
                return .init(speed: s.speed, hurt: s.speed - s.damage, damage: s.speed, dead: true)
            }
            let raced = after.chariot.team.horses[at], now = home.team.horses[at]
            return .init(speed: now.speed, hurt: max(raced.damage - s.damage, 0), damage: now.damage, dead: now.isDead)
        }
        driverKilled = after.driverKilled
        carLost = after.carLost
        healed = injury(after.chariot) - injury(home)
        racesToRecover = home.racesToRecover
        bench = [driverKilled ? .driverKilled : nil, carLost ? .carLost : nil, home.team.needsHorse ? .horseKilled : nil,
                 home.racesToRecover > 0 ? .injured : nil].compactMap { $0 }
        experience = Experience.points(place: outcome.place, margin: outcome.margin)
        gapBonus = experience - Experience.points(place: outcome.place, margin: 0)
        driverExperience = pick.driverExperience.map { $0 + experience }
        teamExperience = pick.teamExperience.map { $0 + experience }
    }
}

struct AddStableSales: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(StableEntry.schema).field("sold", .bool).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(StableEntry.schema).deleteField("sold").update()
    }
}
