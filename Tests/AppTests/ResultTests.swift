@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite struct ResultTests {
    /// Finished races leave memory once idle, and come back from the store for their summary and replay.
    @Test func finishedRacesArePrunedAndReloadOnDemand() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let ann = Player(name: "Ann")
            try await ann.create(on: app.db)
            let id = ann.id!.uuidString
            let room = try await RoomRegistry(store: store, directory: directory)
                .create(track: Tracks.oval, host: Member(id: id, name: "Ann"), seats: 2, rules: RaceRules(teams: .oneEach))
            try await room.addBot(.steady, by: id)
            try await room.start(by: id)
            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in try #require(await room.view(for: id, since: nil).setup).entrants where e.owner == id {
                try await room.prepare(prep, for: e.faction, by: e.owner)
            }
            await store.flush()
            let code = await room.code
            var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(code)))
            guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, BotKind.steady.driver) })
            try race.play(bots: bots, dice: &saved.dice, limit: 20_000)
            saved.phase = .racing(race)
            try await SavedRace.query(on: app.db).filter(\.$id == code).set(\.$state, to: JSONEncoder().encode(saved)).update()

            let registry = RoomRegistry(store: store, directory: directory)
            #expect(try await registry.restore() == 0)
            #expect(await (try registry.room(code)).status == .finished)
            // Over is over: a loser can't void the result.
            await #expect(throws: Abort.self) { try await registry.stop(code, by: id) }
            await registry.prune(now: Date().addingTimeInterval(RoomRegistry.finishedKeep - 60))
            #expect(await registry.adminList().count == 1)
            await registry.prune(now: Date().addingTimeInterval(RoomRegistry.finishedKeep + 60))
            #expect(await registry.adminList().isEmpty)
            #expect(await (try registry.room(code)).status == .finished)
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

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

            var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(await room.code)))
            guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            let bots = Dictionary(uniqueKeysWithValues: race.chariots.map { ($0.faction, BotKind.steady.driver) })
            let running = await (try Room(saved, store: nil)).summary
            try race.play(bots: bots, dice: &saved.dice, limit: 20_000)
            #expect(race.stage == .over)
            // The first finisher keeps the win; the others leave the race in other ways.
            let winner = try #require(race.standings.first)
            let others = race.chariots.indices.filter { race.chariots[$0].faction != winner }
            for i in others { race.chariots[i].status = .flipped; race.chariots[i].finishRemaining = nil }
            // One is still on the track, a square into the last stretch.
            let last = others[2]
            race.chariots[last].status = .racing
            race.chariots[last].cornersEntered = LapMarkers.total - 1
            race.chariots[last].team = race.track.squares(lane: 1, segment: "back")[0].id
            race.events.append(.driverKilled(race.chariots[others[0]].faction, overWreck: false))
            saved.phase = .racing(race)
            let finished = try Room(saved, store: nil)
            let summary = await finished.summary
            try await directory.waitUntilRacing(summary.code)
            try await directory.record(summary, host: ann)

            let rows = try await RaceResult.query(on: app.db).filter(\.$race == summary.code).all()
            #expect(rows.count == 4)
            let botRows = rows.filter { $0.entrant == "bot:steady" }
            #expect(botRows.count == 2 && botRows.allSatisfy { $0.player == nil } && Set(botRows.map(\.name)) == Set(summary.players.suffix(2)))
            #expect(Set(rows.compactMap(\.player)) == Set(players.compactMap(\.id)))
            #expect(rows.filter { $0.place == 1 }.map(\.faction) == [winner.rawValue])
            #expect(rows.filter { $0.fate == .finished }.count == 1 && rows.filter { $0.fate == .driverKilled }.count == 1)
            #expect(rows.filter { $0.fate == .flipped }.count == 1)
            let stillOut = try #require(rows.first { $0.fate == .running })
            #expect(stillOut.place == nil && stillOut.mfToFinish == 34 && stillOut.finalOrder == 2)
            #expect(rows.filter { $0.mfToFinish != nil }.count == 1 && rows.filter { $0.finalOrder != nil }.count == 2)
            for row in rows {
                let chariot = race.chariot(try #require(Faction(rawValue: row.faction)))
                #expect(row.state.chariot == chariot.stats)
                #expect(row.halfLaps == (row.fate == .finished ? LapMarkers.total : chariot.cornersEntered))
            }

            let record = try #require(try await RaceRecord.find(summary.code, on: app.db))
            #expect(record.players == [ann, bo, "bot:steady", "bot:steady"])
            let winnerRow = try #require(rows.first { $0.place == 1 })
            #expect(record.winner == winnerRow.player?.uuidString ?? "bot:steady")
            let past = try #require(try await directory.recent().first { $0.code == summary.code })
            #expect(past.players.prefix(2) == ["Ann", "Bo"] && Set(past.players) == Set(summary.players) && past.winner == "\(winnerRow.name) (\(winnerRow.faction))")
            #expect(past.track == "Oval" && past.ruleset == .standard && past.optionals == [] && past.byTheBook == false)
            // Races from before the row kept its kind take it from their results; which optional rules they had isn't known.
            record.ruleset = nil
            record.optionals = nil
            record.byTheBook = nil
            try await record.save(on: app.db)
            let older = try #require(try await directory.recent().first { $0.code == summary.code })
            #expect(older.ruleset == .standard && older.optionals == nil && older.byTheBook == false)

            // A late summary can't take the win away, even while the finish is still being recorded.
            for status in [Room.Status.finished, .racing] {
                record.status = status.rawValue
                try await record.save(on: app.db)
                try await directory.record(running, host: ann)
                #expect(try await RaceRecord.find(summary.code, on: app.db)?.winner == record.winner)
            }

            #expect(rows.allSatisfy { $0.buildCode == "b1111" && $0.preparation == prep || $0.bot == .steady && BotTemper.allCases.map { BotKind.steady.build($0).buildCode }.contains($0.buildCode) })
            #expect(rows.allSatisfy { $0.trackID == Tracks.oval.id && $0.ruleset == .standard && $0.byTheBook == false && $0.season == nil && $0.money == nil })
            #expect(rows.filter { $0.bot == .steady }.count == 2 && rows.allSatisfy { $0.endedAt == record.endedAt })

            // Ann and Bo are guests: each sees the bots and their own row only. Other tests may share a Postgres database.
            let board = try await Leaderboard.view(build: nil, for: players[0].id!, on: app.db)
            let annRow = try #require(board.rows.first { $0.entrant == ann })
            #expect(annRow.you && annRow.races == 1 && annRow.wins + annRow.losses == 1 && annRow.money == nil)
            #expect(!board.rows.contains { $0.entrant == bo } && board.rows.contains { $0.entrant == "bot:steady" && $0.bot })
            let brawlers = try await Leaderboard.view(build: "b0220", for: players[0].id!, on: app.db).rows
            #expect(!brawlers.contains { $0.entrant == ann || $0.entrant == "bot:steady" })
            #expect(try await Leaderboard.view(build: "b1111", for: players[0].id!, on: app.db).rows.contains { $0.entrant == ann })

            let annRows = rows.filter { $0.player == players[0].id }
            let stats = try await App.stats(for: players[0].id!, on: app.db)
            #expect(stats.races == 1 && stats.wins == (annRows.contains { $0.place == 1 } ? 1 : 0))

            // Ann's history: her race with its field, winner and a settled bet of hers.
            let bet = BetRecord()
            bet.race = summary.code; bet.bettor = ann; bet.market = "win"; bet.selections = [winner.rawValue]
            bet.stake = 100; bet.timing = "before"; bet.odds = 3; bet.payout = 300
            try await bet.create(on: app.db)
            let history = try await History.view(for: players[0].id!, on: app.db)
            #expect(history.name == "Ann" && history.guest && history.seasons.isEmpty)
            let line = try #require(history.races.first { $0.code == summary.code })
            #expect(history.races.count == 1 && line.field == 4 && line.track == record.track && line.trackID == Tracks.oval.id)
            #expect(line.mine.count == annRows.count && line.mine.allSatisfy { $0.buildCode == "b1111" })
            #expect(line.won == annRows.contains { $0.place == 1 } && line.place == annRows.compactMap(\.place).min())
            #expect(line.winner == winnerRow.name && line.season == nil && line.money == nil && line.ruleset == .standard && !line.byTheBook)
            #expect(line.bets == .init(placed: 1, won: 1, staked: 100, returned: 300, sideBets: 0, sideBetsWon: 0))
            #expect(try await History.view(for: players[1].id!, on: app.db).races.first?.bets == nil)
            #expect(try await History.view(for: UUID(), on: app.db).name == nil)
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

extension RaceDirectory {
    /// The live room's own records are queued; one still on its way could land on top of a result the test records.
    func waitUntilRacing(_ code: String) async throws {
        for _ in 0..<1_500 {
            if try await RaceRecord.find(code, on: db)?.status == Room.Status.racing.rawValue { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw Abort(.internalServerError, reason: "race \(code) was never recorded as racing")
    }
}
