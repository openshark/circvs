@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite struct StableTests {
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

    @Test func aPlayerStartsOneStableOfFiveRolledChariots() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            try await ann.call(.GET, "api/stable", as: StableView.self, status: .notFound)
            let build = Preparation(driver: 2, car: .light, teamSpeed: 2, endurance: 0, name: "Lupa")
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(name: "Green Stable", builds: [build]),
                                                        as: StableView.self))
            #expect(stable.name == "Green Stable" && stable.entries.count == Stable.startingSize && stable.coins == 10_000)
            let lupa = try #require(stable.entries.first { $0.name == "Lupa" })
            #expect(lupa.chariot.driver.modifier == 2 && lupa.chariot.car.type == .light && lupa.races == 0 && !lupa.driverKilled)
            #expect(stable.entries.filter { $0.name != "Lupa" }.allSatisfy { $0.chariot.car.type == .normal })
            #expect(try await ann.call(.GET, "api/stable", as: StableView.self) == stable)
            try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self, status: .conflict)
            let bad = Preparation(driver: 2, car: .heavy, teamSpeed: 2, endurance: 2)
            try await Client(app).signedUp().call(.POST, "api/stable", CreateStableRequest(builds: [bad]), as: StableView.self, status: .badRequest)
        }
    }

    @Test func aStableChariotRacesAndCarriesItsInjuriesHome() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            let entry = stable.entries[0]
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2, stableEntries: true)))
            #expect(room.rules.teams == .oneEach)
            let base = "api/rooms/\(room.code)"
            try await bo.call(.POST, "\(base)/join", Empty())
            try await bo.call(.POST, "\(base)/entry", EntryRequest(entries: [entry.id]), status: .notFound)
            let picked = try #require(try await ann.call(.POST, "\(base)/entry", EntryRequest(entries: [entry.id])))
            #expect(picked.members.first { $0.id == room.host }?.stableEntries == [entry.id])

            let setup = try #require(try await ann.call(.POST, "\(base)/start", Empty())?.setup)
            let annFaction = try #require(setup.entrants.first { $0.owner == room.host }).faction
            let boFaction = try #require(setup.entrants.first { $0.owner != room.host }).faction
            #expect(setup.waitingFor == [boFaction])
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            try await bo.call(.POST, "\(base)/prepare", PrepareRequest(faction: boFaction, preparation: prep))

            var saved: Room.Snapshot?
            for _ in 0..<100 {
                if let row = try await SavedRace.find(room.code, on: app.db),
                   let snapshot = try? SnapshotFormat.decode(Room.Snapshot.self, from: row.state), case .racing = snapshot.phase {
                    saved = snapshot
                    break
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            guard var saved, case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            var raced = entry.chariot
            raced.faction = annFaction
            raced.name = raced.name ?? entry.name
            #expect(race.chariot(annFaction).stats == raced)

            // The stable chariot loses its driver; the other wins.
            let i = race.chariots.firstIndex { $0.faction == annFaction }!, j = race.chariots.firstIndex { $0.faction == boFaction }!
            race.chariots[i].status = .flipped
            race.chariots[i].stats.driver.hitsTaken = race.chariots[i].stats.driver.hits
            race.chariots[i].stats.team.horses[0].damage = 2
            race.chariots[i].stats.car.leftWheelDamage = 3
            race.chariots[i].stats.team.endurance = 1
            race.events.append(.driverKilled(annFaction, overWreck: false))
            race.chariots[j].status = .finished
            race.chariots[j].finishRemaining = 1
            race.stage = .over
            saved.phase = .racing(race)
            let finished = try Room(saved, store: nil)
            let carry = try #require(await finished.view(for: room.host, since: nil).carryOver)
            #expect(carry.count == 1 && carry[0].faction == annFaction && carry[0].entry == entry.id && carry[0].owner == room.host)
            #expect(carry[0].driverKilled && carry[0].carLost && carry[0].bench == [.driverKilled, .carLost, .injured])
            #expect(carry[0].horses[0].hurt == 2 && carry[0].horses[0].damage == 1 && carry[0].healed == 1)
            #expect(carry[0].experience == 0 && carry[0].driverExperience == 0 && carry[0].teamExperience == 0)
            let summary = await finished.summary
            let directory = RaceDirectory(db: app.db)
            try await directory.record(summary, host: room.host)
            try await directory.record(summary, host: room.host)

            let home = try #require(try await ann.call(.GET, "api/stable", as: StableView.self)?.entries.first { $0.id == entry.id })
            #expect(home.races == 1 && home.driverKilled && home.carLost)
            #expect(home.chariot.faction == entry.chariot.faction && home.chariot.team.horses[0].damage == 1 && home.chariot.car.leftWheelDamage == 3)
            #expect(home.chariot.carriedOver.team.endurance == home.chariot.team.startingEndurance)
            let row = try #require(try await RaceResult.query(on: app.db).filter(\.$race == room.code).filter(\.$entrant == "stable:\(entry.id.uuidString)").first())
            #expect(row.player?.uuidString == room.host && row.fate == .driverKilled)

            let owner = try #require(UUID(uuidString: room.host))
            await #expect(throws: Abort.self) { try await Stables.pick([entry.id], of: owner, season: nil, on: app.db) }
        }
    }

    @Test func aRunningCarIsRepairedAndAnInjuredChariotWaitsForAHealthierOne() async throws {
        try await withApp { app in
            let ann = Player(name: "Ann")
            try await ann.create(on: app.db)
            let stable = try await Stables.create(for: ann, CreateStableRequest(), on: app.db)
            let entry = stable.entries[0]
            var chariot = entry.chariot
            chariot.car.rightWheelDamage = 4
            chariot.driver.hitsTaken = 2
            chariot.team.horses[2].damage = 2
            let placing = Placing(entrant: "stable:\(entry.id.uuidString)", player: ann.id!.uuidString, name: "Ann", faction: .red,
                                  place: 2, fate: .finished, halfLaps: 6, state: .init(chariot: chariot, attacksMade: 0, attacksReceived: 0), margin: 7)
            try await Stables.writeBack([placing], on: app.db)
            let home = try #require(try await Stables.view(of: ann.id!, on: app.db)?.entries.first { $0.id == entry.id })
            // 22.2: one point back on each after the race.
            #expect(home.chariot.car.rightWheelDamage == 0 && !home.carLost && home.injury == 2 && home.recovery == 1)
            #expect(home.chariot.faction == entry.chariot.faction && home.driverExperience == 10 && home.teamExperience == 10)
            await #expect(throws: Abort.self) { try await Stables.pick([entry.id], of: ann.id!, season: nil, on: app.db) }
            #expect(try await Stables.pick([stable.entries[1].id], of: ann.id!, season: nil, on: app.db).map(\.id) == [stable.entries[1].id])
            #expect(try await Stables.fittest(2, of: ann.id!, season: nil, on: app.db).allSatisfy { $0.id != entry.id })
            let all = stable.entries.map(\.id)
            #expect(try await Stables.pick(all, of: ann.id!, season: nil, on: app.db).count == all.count)
        }
    }

    @Test func experienceIsSpentOnTheChariotThatEarnedIt() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            let entry = stable.entries[0], path = "api/stable/entries/\(entry.id)"
            try await ann.call(.POST, "\(path)/train", TrainRequest(target: .driver), as: StableView.self, status: .conflict)
            let row = try #require(try await StableEntry.find(entry.id, on: app.db))
            row.driverExperience = 30
            row.teamExperience = 20
            try await row.update(on: app.db)

            let trained = try #require(try await ann.call(.POST, "\(path)/train", TrainRequest(target: .driver), as: StableView.self))
            let t = try #require(trained.entries.first { $0.id == entry.id })
            #expect(t.chariot.driver.modifier == entry.chariot.driver.modifier + 1 && t.driverExperience == 5 && t.chariot.driver.hits == entry.chariot.driver.hits)
            let horse = try #require(try await ann.call(.POST, "\(path)/train", TrainRequest(target: .horse, horse: 1), as: StableView.self))
            #expect(horse.entries.first { $0.id == entry.id }?.chariot.team.horses[1].speed == entry.chariot.team.horses[1].speed + 1)
            let endurance = try #require(try await ann.call(.POST, "\(path)/train", TrainRequest(target: .endurance), as: StableView.self))
            let e = try #require(endurance.entries.first { $0.id == entry.id })
            #expect((2...12).contains(e.chariot.team.startingEndurance - entry.chariot.team.startingEndurance) && e.teamExperience == 0)
        }
    }

    @Test func replacementsAreBoughtFromThePurseOnlyForWhatWasLost() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            let entry = stable.entries[0], path = "api/stable/entries/\(entry.id)"
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .car), as: StableView.self, status: .conflict)
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .driver), as: StableView.self, status: .conflict)

            let row = try #require(try await StableEntry.find(entry.id, on: app.db))
            row.carLost = true
            row.driverKilled = true
            row.driverExperience = 9
            row.chariot.team.horses[3].damage = row.chariot.team.horses[3].speed
            try await row.update(on: app.db)

            let car = try #require(try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .car), as: StableView.self))
            #expect(car.coins == 9_500 && car.entries.first { $0.id == entry.id }?.carLost == false)
            let driver = try #require(try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .driver, modifier: 2), as: StableView.self))
            let d = try #require(driver.entries.first { $0.id == entry.id })
            #expect(driver.coins == 5_500 && !d.driverKilled && d.chariot.driver.modifier == 2 && d.driverExperience == 0)
            #expect(d.chariot.team.startingEndurance < entry.chariot.team.startingEndurance)
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .horse, horse: 3, spend: 750), as: StableView.self, status: .badRequest)
            let horse = try #require(try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .horse, horse: 3, spend: 4_000), as: StableView.self))
            let h = try #require(horse.entries.first { $0.id == entry.id })
            #expect(horse.coins == 1_500 && !h.chariot.team.hasDeadHorse && h.chariot.team.horses[3].speed >= 5)
            // 21.3: never overdrawn.
            row.chariot = h.chariot
            row.chariot.team.horses[0].damage = row.chariot.team.horses[0].speed
            try await row.update(on: app.db)
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .horse, horse: 0, spend: 2_000), as: StableView.self, status: .conflict)
        }
    }

    @Test func aSeasonChariotSellsForHalfItsPriceBetweenRaces() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let own = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            try await ann.call(.POST, "api/stable/entries/\(own.entries[0].id)/sell", Empty(), as: StableView.self, status: .conflict)
            #expect(own.entries.allSatisfy { $0.saleValue == nil })

            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            let stable = try #require(try await ann.call(.GET, "api/stable?season=\(season.id)", as: StableView.self))
            let first = stable.entries[0], value = try #require(first.saleValue)
            #expect(value == first.chariot.saleValue(driverKilled: false, carLost: false) && value > 0)
            let sold = try #require(try await ann.call(.POST, "api/stable/entries/\(first.id)/sell", Empty(), as: StableView.self))
            #expect(sold.coins == 10_000 + value && sold.entries.count == 4 && !sold.entries.contains { $0.id == first.id })
            try await ann.call(.POST, "api/stable/entries/\(first.id)/sell", Empty(), as: StableView.self, status: .notFound)
            #expect(stable.rebuildable && !sold.rebuildable)
            try await ann.call(.PUT, "api/stable?season=\(season.id)", CreateStableRequest(), as: StableView.self, status: .conflict)
            try await ann.call(.POST, "api/stable/entries/\(first.id)/buy", BuyRequest(item: .car), as: StableView.self, status: .notFound)
            let ledger = try #require(try await ann.call(.GET, "api/seasons/\(season.id)/ledger", as: LedgerView.self))
            #expect(ledger.rows.last?.kind == "sale" && ledger.rows.last?.entry == first.name && ledger.sales == value)
            #expect(try await ann.call(.GET, "api/seasons/\(season.id)", as: SeasonView.self)?.standings[0].ready == 4)

            for entry in sold.entries.dropFirst() { try await ann.call(.POST, "api/stable/entries/\(entry.id)/sell", Empty(), as: StableView.self) }
            try await ann.call(.POST, "api/stable/entries/\(sold.entries[0].id)/sell", Empty(), as: StableView.self, status: .conflict)

            // 21.3: not while a race of the season is open.
            let again = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(races: 2, bots: 0), as: SeasonView.self))
            let entries = try #require(try await ann.call(.GET, "api/stable?season=\(again.id)", as: StableView.self)).entries
            try await ann.call(.POST, "api/seasons/\(again.id)/next", Empty())
            try await ann.call(.POST, "api/stable/entries/\(entries[0].id)/sell", Empty(), as: StableView.self, status: .conflict)
        }
    }

    @Test func aWholeTeamIsFourHorsesBoughtTogether() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            let entry = stable.entries[0], path = "api/stable/entries/\(entry.id)"
            let row = try #require(try await StableEntry.find(entry.id, on: app.db))
            row.teamExperience = 12
            try await row.update(on: app.db)
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .team, spends: [4_000, 4_000, 4_000]), as: StableView.self, status: .badRequest)
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .team, spends: [4_000, 4_000, 4_000, 750]), as: StableView.self, status: .badRequest)
            let bought = try #require(try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .team, spends: [4_000, 4_000, 1_000, 500]), as: StableView.self))
            let e = try #require(bought.entries.first { $0.id == entry.id })
            #expect(bought.coins == 500 && e.teamExperience == 0 && e.chariot.driver == entry.chariot.driver)
            #expect(e.chariot.team.horses[0].speed >= 5 && e.chariot.team.horses.allSatisfy { $0.damage == 0 })
            #expect(SetupTables.endurance[1].contains(e.chariot.team.startingEndurance))
            // 21.3: never overdrawn.
            try await ann.call(.POST, "\(path)/buy", BuyRequest(item: .team, spends: [500, 500, 500, 500]), as: StableView.self, status: .conflict)
        }
    }

    @Test func normalRacesTakeNoStableChariots() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp()
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            #expect(room.rules.stableEntries == false && room.rules.teams == .byTheBook)
            try await ann.call(.POST, "api/rooms/\(room.code)/entry", EntryRequest(entries: [stable.entries[0].id]), status: .conflict)
        }
    }

    @Test func modifierLossesLastTheRaceOnly() {
        var dice = SeededDice(seed: 3)
        let stable = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1).roll(for: .red, dice: &dice)
        var raced = stable
        raced.driver.modifier = -2
        raced.driver.currentModifier = -4
        let home = Stables.afterRace(raced, from: stable, fate: .finished).chariot
        #expect(home.driver.modifier == 1 && home.driver.currentModifier == 1)
    }

    @Test func carryingOverRestoresSpentEnduranceButKeepsDamage() {
        var dice = SeededDice(seed: 3)
        var c = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1).roll(for: .red, dice: &dice)
        c.team.endurance = 0
        c.team.fatigue = 2
        c.team.weather = 1
        c.driver.daze = Daze(straightThrough: 4)
        c.driver.hitsTaken = 2
        c.driver.hasWhip = false
        c.team.horses[1].damage = 3
        let next = c.carriedOver
        #expect(next.team.endurance == c.team.startingEndurance && next.team.fatigue == 0 && next.team.weather == nil && next.driver.daze == nil)
        #expect(next.driver.hitsTaken == 2 && next.driver.hasWhip && next.team.horses[1].damage == 3)
    }

    @Test func signingInBringsTheGuestStableAlong() async throws {
        try await withApp { app in
            let guest = Player(name: "Guest"), account = Player(name: "Ann")
            try await guest.create(on: app.db)
            try await account.create(on: app.db)
            let stable = try await Stables.create(for: guest, CreateStableRequest(), on: app.db)
            try await Stables.move(from: guest.id!, to: account.id!, on: app.db)
            try await Ledger.move(from: guest.id!, to: account.id!, on: app.db)
            #expect(try await Stables.view(of: account.id!, on: app.db)?.id == stable.id)
            #expect(try await Stables.view(of: guest.id!, on: app.db) == nil)
            #expect(try await Ledger.balance(of: account.id!, season: nil, on: app.db) == Stable.startingCoins)
        }
    }

    @Test func signingInKeepsTheAccountMoneyOverTheGuests() async throws {
        try await withApp { app in
            let guest = Player(name: "Guest"), account = Player(name: "Ann")
            try await guest.create(on: app.db)
            try await account.create(on: app.db)
            _ = try await Stables.create(for: guest, CreateStableRequest(), on: app.db)
            _ = try await Stables.create(for: account, CreateStableRequest(), on: app.db)
            try await Ledger.post(.starting, 500, to: guest.id!, on: app.db)
            try await Ledger.move(from: guest.id!, to: account.id!, on: app.db)
            #expect(try await Ledger.balance(of: account.id!, season: nil, on: app.db) == Stable.startingCoins)
        }
    }
}
