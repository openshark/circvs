@testable import App
@testable import RaceEngine
import Fluent
import Foundation
import Testing
import VaporTesting

/// Issue 294 (ttt, 2026-12-20/21): a private season is left out of season lists and its races out of the lobby;
/// one shared invite link lets players join; anyone with a race link can watch; fixed at creation.
@Suite struct PrivateSeasonTests {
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

    @Test func aPrivateSeasonIsUnlistedAndJoinedOnlyWithItsInvite() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let cy = try await Client(app).signedUp(), dee = try await Client(app).signedUp()
            var body = CreateSeasonRequest(name: "Friends only", races: 2, bots: 0)
            body.isPrivate = true
            let season = try #require(try await ann.call(.POST, "api/seasons", body, as: SeasonView.self))
            let base = "api/seasons/\(season.id)"
            #expect(season.isPrivate)
            let invite = try #require(season.invite)

            // Listed only to its own players.
            #expect(try await ann.call(.GET, "api/seasons", as: [SeasonSummary].self)?.first { $0.id == season.id }?.isPrivate == true)
            #expect(try await bo.call(.GET, "api/seasons", as: [SeasonSummary].self)?.contains { $0.id == season.id } == false)
            // The season's own link shows it, without the invite.
            #expect(try await bo.call(.GET, base, as: SeasonView.self)?.invite == nil)

            try await bo.call(.POST, "\(base)/join", Empty(), as: SeasonView.self, status: .forbidden)
            try await bo.call(.POST, "\(base)/join", JoinSeasonRequest(invite: "nope"), as: SeasonView.self, status: .forbidden)
            let joined = try #require(try await bo.call(.POST, "\(base)/join", JoinSeasonRequest(invite: invite), as: SeasonView.self))
            #expect(joined.joined && joined.invite == invite && joined.standings.count == 2)
            #expect(try await bo.call(.GET, "api/seasons", as: [SeasonSummary].self)?.contains { $0.id == season.id } == true)

            // A new link shuts out the old one.
            try await bo.call(.POST, "\(base)/invite/reset", Empty(), as: SeasonView.self, status: .forbidden)
            let fresh = try #require(try await ann.call(.POST, "\(base)/invite/reset", Empty(), as: SeasonView.self)?.invite)
            #expect(fresh != invite)
            try await cy.call(.POST, "\(base)/join", JoinSeasonRequest(invite: invite), as: SeasonView.self, status: .forbidden)
            try await cy.call(.POST, "\(base)/join", JoinSeasonRequest(bettor: true, invite: fresh), as: SeasonView.self)

            // The host takes a player out before the first race, with their stable and purse.
            let cyMe = try #require(try await cy.call(.GET, "api/me", as: MeResponse.self))
            let cyID = try #require(UUID(uuidString: cyMe.id))
            try await bo.call(.POST, "\(base)/remove", RemoveEntrantRequest(player: cyID), as: SeasonView.self, status: .forbidden)
            let removed = try #require(try await ann.call(.POST, "\(base)/remove", RemoveEntrantRequest(player: cyID), as: SeasonView.self))
            #expect(!removed.standings.contains { $0.player == cyID })
            #expect(try await CoinTransaction.query(on: app.db).filter(\.$player == cyID).filter(\.$season == season.id).count() == 0)
            #expect(try await cy.call(.GET, base, as: SeasonView.self)?.joined == false)

            // Its races are private: not in the lobby, but anyone with the race link can watch.
            let race = try #require(try await ann.call(.POST, "\(base)/next", Empty()))
            #expect(race.rules.isPrivate && race.rules.season == season.id && race.invite == nil)
            let lobby = try #require(try await dee.call(.GET, "api/lobby", as: LobbyView.self))
            #expect(!(lobby.open + lobby.running).contains { $0.code == race.code })
            #expect(try await dee.call(.GET, "api/rooms/\(race.code)")?.code == race.code)
            try await dee.call(.POST, "api/rooms/\(race.code)/join", Empty(), status: .forbidden)

            let boMe = try #require(try await bo.call(.GET, "api/me", as: MeResponse.self))
            let boID = try #require(UUID(uuidString: boMe.id))
            try await ann.call(.POST, "\(base)/remove", RemoveEntrantRequest(player: boID), as: SeasonView.self, status: .conflict)
        }
    }

    @Test func anOpenSeasonIsListedAndNeedsNoInvite() async throws {
        try await withApp { app in
            let ann = try await Client(app).signedUp(), bo = try await Client(app).signedUp()
            let season = try #require(try await ann.call(.POST, "api/seasons", CreateSeasonRequest(name: "Open", bots: 0), as: SeasonView.self))
            #expect(!season.isPrivate && season.invite == nil)
            #expect(try await bo.call(.GET, "api/seasons", as: [SeasonSummary].self)?.contains { $0.id == season.id } == true)
            try await bo.call(.POST, "api/seasons/\(season.id)/join", Empty(), as: SeasonView.self)
            try await ann.call(.POST, "api/seasons/\(season.id)/invite/reset", Empty(), as: SeasonView.self, status: .conflict)
        }
    }
}
