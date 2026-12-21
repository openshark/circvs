@testable import App
import Fluent
@testable import RaceEngine
import Testing
import VaporTesting

/// ttt (2026-12-21): "I want to race with just my friends." A private race stays out of the lobby and takes
/// new players only through its invite link; anyone with the race link can still watch.
@Suite struct PrivateRaceTests {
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

    @Test func aPrivateRaceIsLeftOutOfTheLobbyAndJoinedOnlyWithItsInvite() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app), cy = Client(app), dee = Client(app)
            var body = CreateRoomRequest(seats: 4)
            body.isPrivate = true
            let room = try #require(try await ann.call(.POST, "api/rooms", body))
            let base = "api/rooms/\(room.code)"
            #expect(room.rules.isPrivate)
            let invite = try #require(room.invite)
            #expect(invite.count == 22)

            // Not listed, but the host's own list has it.
            let lobby = try #require(try await bo.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(!lobby.open.contains { $0.code == room.code })
            #expect(try await ann.call(.GET, "api/lobby", as: LobbyView.self)?.yours.map(\.code) == [room.code])

            // The race link alone lets you look, not join, and doesn't show the invite.
            let looking = try #require(try await bo.call(.GET, base))
            #expect(looking.invite == nil && looking.rules.isPrivate)
            try await bo.call(.POST, "\(base)/join", Empty(), status: .forbidden)
            try await bo.call(.POST, "\(base)/join", JoinRequest(invite: "wrong"), status: .forbidden)
            try await bo.call(.POST, "\(base)/join", JoinRequest(invite: String(invite.dropLast()) + "?"), status: .forbidden)

            let joined = try #require(try await bo.call(.POST, "\(base)/join", JoinRequest(invite: invite)))
            #expect(joined.members.count == 2 && joined.invite == invite)

            // A new link shuts out the old one; players already in stay.
            try await bo.call(.POST, "\(base)/invite/reset", Empty(), status: .forbidden)
            let reset = try #require(try await ann.call(.POST, "\(base)/invite/reset", Empty()))
            let fresh = try #require(reset.invite)
            #expect(fresh != invite && reset.members.count == 2)
            try await cy.call(.POST, "\(base)/join", JoinRequest(invite: invite), status: .forbidden)
            try await cy.call(.POST, "\(base)/join", JoinRequest(invite: fresh))

            // The host takes a player out before the start; nobody else can.
            let cyID = try #require(try await cy.call(.GET, "api/me", as: MeResponse.self)).id
            let boID = try #require(try await bo.call(.GET, "api/me", as: MeResponse.self)).id
            try await bo.call(.POST, "\(base)/remove", RemovePlayerRequest(player: cyID), status: .forbidden)
            let removed = try #require(try await ann.call(.POST, "\(base)/remove", RemovePlayerRequest(player: cyID)))
            #expect(!removed.members.contains { $0.id == cyID })
            #expect(try await cy.call(.GET, "api/me", as: MeResponse.self)?.races.isEmpty == true)
            #expect(try await cy.call(.GET, base)?.invite == nil)

            try await ann.call(.POST, "\(base)/start", Empty())
            let running = try #require(try await dee.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(!running.running.contains { $0.code == room.code })
            try await ann.call(.POST, "\(base)/remove", RemovePlayerRequest(player: boID), status: .conflict)
            // A spectator still watches by the race link.
            #expect(try await dee.call(.GET, base)?.phase == .setup)

            try await ann.call(.POST, "api/rooms/\(room.code)/stop", Empty(), as: String.self, status: .noContent)
            let ended = try #require(try await dee.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(!ended.recent.contains { $0.code == room.code })
        }
    }

    @Test func anOpenRaceNeedsNoInviteAndHasNone() async throws {
        try await withApp { app in
            let ann = Client(app), bo = Client(app)
            let room = try #require(try await ann.call(.POST, "api/rooms", CreateRoomRequest(seats: 2)))
            #expect(!room.rules.isPrivate && room.invite == nil)
            try await bo.call(.POST, "api/rooms/\(room.code)/join", Empty())
            try await ann.call(.POST, "api/rooms/\(room.code)/invite/reset", Empty(), status: .conflict)
        }
    }

    @Test func aPrivateRaceKeepsItsInviteAcrossARestartAndARematchGetsANewOne() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let store = RaceStore(db: app.db), directory = RaceDirectory(db: app.db)
            let players = [Player(name: "Ann"), Player(name: "Bo")]
            for p in players { try await p.create(on: app.db) }
            let ann = players[0].id!.uuidString, bo = players[1].id!.uuidString
            let rules = RaceRules(teams: .oneEach, isPrivate: true)
            let registry = RoomRegistry(store: store, directory: directory)
            let room = try await registry.create(track: Tracks.oval, host: Member(id: ann, name: "Ann"), seats: 2, rules: rules)
            let invite = try #require(await room.invite)
            #expect(await room.admits(bo, invite: invite))
            #expect(await room.admits(bo, invite: nil) == false)
            try await registry.join(room, Member(id: bo, name: "Bo"))
            try await room.start(by: ann)

            await store.flush()
            var saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(.room).first).1)
            #expect(saved.invite == invite && saved.rules?.isPrivate == true)
            #expect(try await Room(saved, store: nil).invite == invite)

            // A private season's race is private, but has no invite of its own.
            #expect(RaceRules(season: UUID(), isPrivate: true).isPrivate)

            let prep = Preparation(driver: 1, car: .normal, teamSpeed: 1, endurance: 1)
            for e in try #require(await room.view(for: ann, since: nil).setup).entrants {
                try await room.prepare(prep, for: e.faction, by: e.owner)
            }
            await store.flush()
            saved = try JSONDecoder().decode(Room.Snapshot.self, from: try #require(try await store.load(.room).first).1)
            guard case .racing(var race) = saved.phase else { Issue.record("not racing"); return }
            race.stage = .over
            saved.phase = .racing(race)
            let finished = try Room(saved, store: nil)
            let next = try await registry.rematch(finished, by: ann)
            #expect(await next.rules.isPrivate)
            let nextInvite = try #require(await next.invite)
            #expect(nextInvite != invite)
            #expect(await next.members.map(\.id) == [ann, bo])
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}
