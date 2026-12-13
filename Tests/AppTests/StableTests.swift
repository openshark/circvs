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
            let ann = Client(app)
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
            try await Client(app).call(.POST, "api/stable", CreateStableRequest(builds: [bad]), as: StableView.self, status: .badRequest)
        }
    }

    @Test func aStableChariotRacesAndCarriesItsInjuriesHome() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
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
            let summary = await finished.summary
            let directory = RaceDirectory(db: app.db)
            try await directory.record(summary, host: room.host)
            try await directory.record(summary, host: room.host)

            let home = try #require(try await ann.call(.GET, "api/stable", as: StableView.self)?.entries.first { $0.id == entry.id })
            #expect(home.races == 1 && home.driverKilled && home.carLost)
            #expect(home.chariot.faction == entry.chariot.faction && home.chariot.team.horses[0].damage == 2 && home.chariot.car.leftWheelDamage == 3)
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
            chariot.driver.hitsTaken = 1
            chariot.team.horses[2].damage = 1
            let placing = Placing(entrant: "stable:\(entry.id.uuidString)", player: ann.id!.uuidString, name: "Ann", faction: .red,
                                  place: 2, fate: .finished, halfLaps: 6, state: .init(chariot: chariot, attacksMade: 0, attacksReceived: 0))
            try await Stables.writeBack([placing], on: app.db)
            let home = try #require(try await Stables.view(of: ann.id!, on: app.db)?.entries.first { $0.id == entry.id })
            #expect(home.chariot.car.rightWheelDamage == 0 && !home.carLost && home.injury == 2 && home.chariot.faction == entry.chariot.faction)
            await #expect(throws: Abort.self) { try await Stables.pick([entry.id], of: ann.id!, season: nil, on: app.db) }
            #expect(try await Stables.pick([stable.entries[1].id], of: ann.id!, season: nil, on: app.db).map(\.id) == [stable.entries[1].id])
            #expect(try await Stables.fittest(2, of: ann.id!, season: nil, on: app.db).allSatisfy { $0.id != entry.id })
            let all = stable.entries.map(\.id)
            #expect(try await Stables.pick(all, of: ann.id!, season: nil, on: app.db).count == all.count)
        }
    }

    @Test func normalRacesTakeNoStableChariots() async throws {
        try await withApp { app in
            let ann = Client(app)
            let stable = try #require(try await ann.call(.POST, "api/stable", CreateStableRequest(), as: StableView.self))
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            #expect(room.rules.stableEntries == false && room.rules.teams == .byTheBook)
            try await ann.call(.POST, "api/rooms/\(room.code)/entry", EntryRequest(entries: [stable.entries[0].id]), status: .conflict)
        }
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
