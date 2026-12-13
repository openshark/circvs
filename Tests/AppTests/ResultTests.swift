@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite struct ResultTests {
    @Test func aFinishedRaceRecordsEveryChariotWithBotsAsTheirPreset() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let players = [Player(name: "Ann"), Player(name: "Bo")]
            for p in players { try await p.create(on: app.db) }
            let ann = players[0].id!.uuidString, bo = players[1].id!.uuidString
            let registry = RoomRegistry(store: store, directory: directory)
            let room = try await registry.create(track: Tracks.oval, host: Member(id: ann, name: "Ann"), seats: 4,
                                                 rules: RaceRules(teams: .oneEach))
            try await registry.join(room, Member(id: bo, name: "Bo"))
            try await room.addBot(.steady, by: ann)
            try await room.addBot(.steady, by: ann)
            try await room.start(by: ann)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in try #require(await room.view(for: ann, since: nil).setup).entrants where e.owner == ann || e.owner == bo {
                try await room.prepare(prep, for: e.faction, by: e.owner)
            }
            await store.flush()

            var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(.room).first).1)
            guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, BotKind.steady.driver) })
            try race.play(bots: bots, dice: &saved.dice, limit: 20_000)
            #expect(race.stage == .over)
            // The first finisher keeps the win; the others leave the race in other ways.
            let winner = try #require(race.standings.first)
            let others = race.chariots.indices.filter { race.chariots[$0].faction != winner }
            for i in others { race.chariots[i].status = .flipped; race.chariots[i].finishRemaining = nil }
            race.events.append(.driverKilled(race.chariots[others[0]].faction, overWreck: false))
            saved.phase = .racing(race)
            let finished = try Room(saved, store: nil)
            let summary = await finished.summary
            try await directory.record(summary, host: ann)

            let rows = try await RaceResult.query(on: app.db).filter(\.$race == summary.code).all()
            #expect(rows.count == 4)
            let botRows = rows.filter { $0.entrant == "bot:steady" }
            #expect(botRows.count == 2 && botRows.allSatisfy { $0.player == nil } && Set(botRows.map(\.name)) == ["Steady bot", "Steady bot 2"])
            #expect(Set(rows.compactMap(\.player)) == Set(players.compactMap(\.id)))
            #expect(rows.filter { $0.place == 1 }.map(\.faction) == [winner.rawValue])
            #expect(rows.filter { $0.fate == .finished }.count == 1 && rows.filter { $0.fate == .driverKilled }.count == 1)
            #expect(rows.filter { $0.fate == .flipped }.count == 2)
            for row in rows {
                let chariot = race.chariot(try #require(Faction(rawValue: row.faction)))
                #expect(row.state.chariot == chariot.stats)
                #expect(row.halfLaps == (row.fate == .finished ? LapMarkers.total : chariot.cornersEntered))
            }

            let record = try #require(try await RaceRecord.find(summary.code, on: app.db))
            let members = await finished.members
            #expect(record.entrants == [ann, bo, "bot:steady", "bot:steady"] && record.players == members.map(\.name))
            let winnerRow = try #require(rows.first { $0.place == 1 })
            #expect(record.winnerEntrant == winnerRow.entrant)

            let annRows = rows.filter { $0.player == players[0].id }
            let stats = try await App.stats(for: players[0].id!, on: app.db)
            #expect(stats.races == 1 && stats.wins == (annRows.contains { $0.place == 1 } ? 1 : 0))
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @Test func aPlayerWhoLeftKeepsTheirEntrantWhileABotDrives() {
        let id = UUID().uuidString
        #expect(Member(id: id, name: "Ann", bot: .steady, left: true).entrant == id)
        #expect(Member(id: "bot-1a2b3c4d", name: "Brawler bot", bot: .brawler).entrant == "bot:brawler")
        #expect(Member(id: id, name: "Ann").entrant == id)
    }
}
