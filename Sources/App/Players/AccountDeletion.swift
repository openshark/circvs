import Fluent
import RaceEngine
import Vapor

/// The player row stays, nameless: other players' results, standings and loans point at its ID.
enum AccountDeletion {
    static let name = "Deleted player"

    static func delete(_ player: Player, byAdmin: Bool = false, registry: RoomRegistry, on db: any Database) async throws {
        let id = try player.requireID(), old = player.name
        let seasons = try await unfinishedSeasons(of: id, on: db)
        let races = try await raceCodes(of: id, on: db)
        try await requireNoLiveRace(id, named: byAdmin ? old : nil, races: races, on: db)
        try await Admins.requireAnother(than: player, on: db)

        try await registry.forget(id.uuidString, in: races)
        try await Admins.locking(id, on: db) { db in
            if let now = try await Player.find(id, on: db) { try await Admins.requireAnother(than: now, on: db) }
            try await Season.query(on: db).filter(\.$host == id).filter(\.$name == Seasons.defaultName(host: old))
                .set(\.$name, to: Seasons.defaultName(host: name)).update()
            for season in seasons { try await leave(season.requireID(), id, on: db) }
            try await Stable.query(on: db).filter(\.$player == id).delete()
            try await CoinTransaction.query(on: db).filter(\.$player == id).filter(\.$season == nil).delete()
            try await Logo.query(on: db).filter(\.$player == id).delete()
            try await RaceResult.query(on: db).filter(\.$player == id).set(\.$name, to: name).update()
            try await Passkey.query(on: db).filter(\.$player.$id == id).delete()
            try await Identity.query(on: db).filter(\.$player.$id == id).delete()
            try await RecoveryLink.query(on: db).filter(\.$player.$id == id).delete()
            try await AdminAction.forget(id, on: db)
            try await Player.query(on: db).filter(\.$id == id).set(\.$name, to: name).set(\.$theme, to: nil).set(\.$chariotName, to: nil).set(\.$role, to: .regular).update()
        }
    }

    private static func unfinishedSeasons(of player: UUID, on db: any Database) async throws -> [Season] {
        let entered = try await SeasonEntrant.query(on: db).filter(\.$player == player).all().map(\.season)
        var open: [Season] = []
        for season in try await Season.query(on: db).filter(\.$id ~~ entered).filter(\.$status != .finished).all() {
            // A season is only marked over when someone opens it.
            if try await Seasons.view(season, for: player, on: db).status != .finished { open.append(season) }
        }
        return open
    }

    /// Season bettors are named in a race without being members of it.
    private static func raceCodes(of player: UUID, on db: any Database) async throws -> Set<String> {
        let seasons = try await SeasonEntrant.query(on: db).filter(\.$player == player).all().map(\.season)
        return Set(try await RaceMembership.query(on: db).filter(\.$player == player).all().map(\.race)
            + RaceResult.query(on: db).filter(\.$player == player).all().map(\.race)
            + SeasonRace.query(on: db).filter(\.$season ~~ seasons).all().map(\.race))
    }

    /// Live race state names players by ID and waits on them. `name` is for an admin's eyes; nil speaks to the player.
    private static func requireNoLiveRace(_ player: UUID, named name: String?, races: Set<String>, on db: any Database) async throws {
        let live = [Room.Status.open, .setup, .racing].map(\.rawValue)
        let season = Set(try await SeasonRace.query(on: db).filter(\.$race ~~ races).all().map(\.race))
        for race in try await RaceRecord.query(on: db).filter(\.$id ~~ races).filter(\.$status ~~ live).all() {
            let code = try race.requireID()
            guard season.contains(code) || race.players?.contains(player.uuidString) == true else { continue }
            throw Abort(.conflict, reason: name.map { "\($0) is still in race \(code). End it first." }
                ?? "You're still in race \(code). Delete your account once it has ended.")
        }
    }

    /// In a season under way the purse stays, so a loan can still be collected from it.
    private static func leave(_ id: UUID, _ player: UUID, on db: any Database) async throws {
        let season = try await Seasons.find(id, on: db)
        try await SeasonEntrant.query(on: db).filter(\.$season == id).filter(\.$player == player).delete()
        try await Loan.query(on: db).filter(\.$season == id).filter(\.$state == .offered)
            .group(.or) { $0.filter(\.$lender == player).filter(\.$borrower == player) }.set(\.$state, to: .withdrawn).update()
        if season.status == .forming {
            try await CoinTransaction.query(on: db).filter(\.$player == player).filter(\.$season == id).delete()
        }
        guard season.host == player else { return }
        let heirs = try await SeasonEntrant.query(on: db).filter(\.$season == id).sort(\.$bankrupt).sort(\.$joinedAt).all()
        let bots = Set(try await Player.query(on: db).filter(\.$id ~~ heirs.map(\.player)).filter(\.$bot != nil).all().compactMap(\.id))
        if let next = heirs.first(where: { !bots.contains($0.player) }) {
            season.host = next.player
            try await season.update(on: db)
        } else if season.status == .forming {
            try await season.delete(on: db)
        } else {
            season.status = .finished
            try await season.update(on: db)
        }
    }
}

extension Room.Snapshot {
    mutating func forget(_ player: PlayerID) {
        let old = members.first { $0.id == player }?.name ?? book?.bettors.first { $0.id == player }?.name
        for i in members.indices where members[i].id == player { members[i].name = AccountDeletion.name }
        for i in book?.bettors.indices ?? 0..<0 where book?.bettors[i].id == player { book?.bettors[i].name = AccountDeletion.name }
        for i in pauses?.indices ?? 0..<0 {
            if pauses?[i].by == player { pauses?[i].name = AccountDeletion.name }
            if let old, pauses?[i].resumedBy == old { pauses?[i].resumedBy = AccountDeletion.name }
        }
    }
}

func accountDeletionRoutes(_ app: Application, registry: RoomRegistry, demos: DemoRaces) {
    app.grouped("api").grouped(GuestMiddleware(saving: .never)).delete("me") { req -> HTTPStatus in
        guard req.hasSavedPlayer else { throw Abort(.notFound, reason: "There is no player to delete") }
        let player = try req.player, id = try player.requireID().uuidString
        try await AccountDeletion.delete(player, registry: registry, on: req.db)
        await demos.drop(id)
        try await GuestMiddleware.signOut(req)
        return .noContent
    }
}
