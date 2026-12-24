import RaceEngine
import Vapor

struct CreateRoomRequest: Content {
    var seats: Int?
    var track: String?
    var undo: Bool?
    var teams: TeamShare?
    var ruleset: Ruleset?
    var optionals: [OptionalRule]?
    var walkAway: WalkAway?
    var fillLanes: Bool?
    var turnTimer: Int?
    var byTheBook: Bool?
    var quick: Bool?
    var stableEntries: Bool?
    var roundPause: Int?
    /// Hidden from the lobby; players join with the invite link.
    var isPrivate: Bool?
    /// The guided race: ignores the other fields, adds its bots and starts.
    var firstRace: Bool?
}

/// A browser done replaying, for the decision whose timer is held.
struct ReadyRequest: Content {
    var key: String
}

struct NextTurnRequest: Content {
    var turn: Int
    /// Play the race out instead of stopping at each turn.
    var finish: Bool?
}

struct MulliganRequest: Content {
    var step: Int
}

struct JoinRequest: Content {
    /// A private race's invite token, from the invite link.
    var invite: String?
}

struct RemovePlayerRequest: Content {
    var player: PlayerID
}

struct BotRequest: Content {
    var kind: BotKind?
    var id: PlayerID?
}

struct BetsRequest: Content {
    var bets: [BetSlip]
    /// 24, 25: written with the pre-race bets.
    var plot: Plot? = nil
}

struct HandOverRequest: Content {
    var player: PlayerID
}

struct PrepareRequest: Content {
    var faction: Faction
    var preparation: Preparation
}

struct MeResponse: Content {
    var id: PlayerID
    var name: String
    /// Their default, for races and stables that don't set another.
    var theme: ThemeTag?
    /// Their default for the first chariot in each new race or stable.
    var chariotName: String?
    /// The oldest of `races`.
    var race: String?
    var races: [String]
    var passkeys: Int
    var google: Bool
    /// nil: Google sign-in is not configured on this server.
    var googleClientID: String?
    var googlePicture: String?
    var apple: Bool
    /// false: Apple sign-in is not configured on this server.
    var appleSignIn: Bool
    /// May open the admin page, end any race and hand over its chariots.
    var admin: Bool
}

struct ChariotNameRequest: Content {
    /// nil or blank: no default.
    var name: String?
}

struct RenameRequest: Content {
    var name: String
}

extension Player {
    var member: Member { Member(id: id!.uuidString, name: name, bot: bot, theme: Themes[theme]?.tag, temper: botTemper) }
}

func roomRoutes(_ app: Application, registry: RoomRegistry) {
    let api = app.grouped("api").grouped(GuestMiddleware())

    api.get("me") { req in try await MeResponse(try req.player, on: req, directory: registry.directory) }
    api.patch("me") { req -> MeResponse in
        let p = try req.player
        p.name = try Player.checkedName(try req.content.decode(RenameRequest.self).name)
        try await p.save(on: req.db)
        return try await MeResponse(p, on: req, directory: registry.directory)
    }

    api.put("me", "theme") { req -> MeResponse in
        let p = try req.player, theme = try Themes.chosen(try req.content.decode(ThemeRequest.self).theme)
        p.theme = Themes[theme]?.id
        try await p.save(on: req.db)
        return try await MeResponse(p, on: req, directory: registry.directory)
    }

    api.put("me", "chariot-name") { req -> MeResponse in
        let p = try req.player
        p.chariotName = try Player.checkedChariotName(try req.content.decode(ChariotNameRequest.self).name)
        try await p.save(on: req.db)
        return try await MeResponse(p, on: req, directory: registry.directory)
    }

    api.post("rooms", ":code", "stop") { req in
        let code = try req.parameters.require("code"), me = try req.player.member.id, admin = try await req.isAdmin
        try await registry.stop(code, by: me, admin: admin)
        if admin { try await req.noteAdmin(.endRace, race: code.uppercased()) }
        return HTTPStatus.noContent
    }
    api.get("lobby") { req in try await registry.lobby(for: try req.player.member.id) }
    api.webSocket("lobby", "live") { req, ws in
        guard await ws.admit(req) else { return }
        let id = UUID()
        await registry.listen(id) { version in ws.send("\(version)") }
        ws.onClose.whenComplete { _ in Task { await registry.stopListening(id) } }
    }

    let rooms = api.grouped("rooms")
    app.grouped("api").grouped(RouteLimitMiddleware.creates, GuestMiddleware()).post("rooms") { req -> RoomView in
        let body = try req.content.decode(CreateRoomRequest.self)
        if body.firstRace == true {
            let me = try req.player.member
            let room = try await registry.create(track: Tracks.oval, host: me, seats: RaceRules.firstRaceBots.count + 1, rules: .guided)
            for kind in RaceRules.firstRaceBots { try await room.addBot(kind, by: me.id) }
            try await room.start(by: me.id)
            return await room.view(for: me.id, since: nil)
        }
        guard let track = Tracks.track(id: body.track ?? "oval") else { throw Abort(.badRequest, reason: "Unknown track") }
        let settings = req.application.siteSettings, longest = settings.int(.turnTimerMax), longestPause = settings.int(.roundPauseMax)
        guard (0...longest).contains(body.turnTimer ?? 0) else { throw Abort(.badRequest, reason: "Turn timer is 0 to \(longest) seconds") }
        guard (0...longestPause).contains(body.roundPause ?? 0) else { throw Abort(.badRequest, reason: "End-of-turn pause is 0 to \(longestPause) seconds") }
        let book = body.byTheBook ?? false, timer = (body.turnTimer ?? 0) > 0 ? body.turnTimer : nil
        let rules = RaceRules(undo: body.undo ?? true, teams: body.teams ?? .byTheBook, ruleset: body.ruleset ?? .standard,
                              optionals: Set(body.optionals ?? []), walkAway: body.walkAway ?? .bot, fillLanes: body.fillLanes ?? false,
                              turnTimer: timer ?? (book ? settings.int(.bookTimer) : nil), byTheBook: book,
                              quick: body.quick ?? false, stableEntries: body.stableEntries ?? false,
                              roundPause: body.roundPause ?? settings.int(.roundPause), isPrivate: body.isPrivate ?? false)
        // Quick race: no field size up front; players join until the host starts, up to one per lane.
        let seats = rules.quick ? track.startPositions.count : body.seats ?? 8
        guard (2...8).contains(seats) else { throw Abort(.badRequest, reason: "2 to 8 players") }
        let me = try await req.player.member(in: rules, on: req.db)
        let room = try await registry.create(track: track, host: me, seats: seats, rules: rules)
        return await room.view(for: me.id, since: nil)
    }

    let room = rooms.grouped(":code")
    @Sendable func handle<T: Sendable>(_ req: Request, _ body: (Room, PlayerID) async throws -> T) async throws -> T {
        let room = try await registry.room(req.parameters.get("code") ?? "")
        return try await body(room, try req.player.member.id)
    }

    room.get { req in
        try await handle(req) { room, me in await room.view(for: me, since: req.query[Int.self, at: "since"]) }
    }
    room.post("join") { req in
        try await handle(req) { room, me in
            guard await room.welcomes(me) else { throw Abort(.forbidden, reason: "Only the season's racers can join this race. You can still watch it.") }
            let invite = (try? req.content.decode(JoinRequest.self))?.invite
            guard await room.admits(me, invite: invite) else {
                throw Abort(.forbidden, reason: "This is a private race. Ask one of its players for the invite link. You can still watch it.")
            }
            try await registry.join(room, try await req.player.member(in: room.rules, on: req.db))
            return await room.view(for: me, since: nil)
        }
    }
    room.post("invite", "reset") { req in
        try await handle(req) { room, me in
            try await room.resetInvite(by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("remove") { req in
        try await handle(req) { room, me in
            try await registry.remove(try req.content.decode(RemovePlayerRequest.self).player, from: room, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("theme") { req in
        try await handle(req) { room, me in
            try await room.setTheme(Themes[try Themes.chosen(try req.content.decode(ThemeRequest.self).theme)], by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("entry") { req in
        try await handle(req) { room, me in
            let player = try req.player.requireID()
            let rules = await room.rules
            let ids = try req.content.decode(EntryRequest.self).entries ?? []
            guard ids.count <= rules.chariotsEach ?? 1 else { throw Abort(.badRequest, reason: "Up to \(rules.chariotsEach ?? 1) chariots each") }
            let picks = try await Stables.pick(ids, of: player, season: rules.season, on: req.db)
            try await registry.requireFree(picks.map(\.id), of: me, except: room.code)
            try await room.enter(picks, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("bets") { req in
        _ = try await req.account
        return try await handle(req) { room, me in
            let body = try req.content.decode(BetsRequest.self)
            return try await room.bet(body.bets, plot: body.plot, by: me)
        }
    }
    room.post("sidebets") { req in
        _ = try await req.account
        return try await handle(req) { room, me in
            try await room.offerSideBet(try req.content.decode(SideBetOffer.self), by: me)
        }
    }
    for (path, action) in [("accept", Room.SideBetAction.accept), ("decline", .decline), ("withdraw", .withdraw)] {
        room.post("sidebets", ":bet", PathComponent(stringLiteral: path)) { req in
            _ = try await req.account
            guard let id = req.parameters.get("bet", as: UUID.self) else { throw Abort(.badRequest) }
            return try await handle(req) { room, me in try await room.sideBet(id, action, by: me) }
        }
    }
    room.post("bribe") { req in
        _ = try await req.account
        return try await handle(req) { room, me in try await room.revealBribe(by: me) }
    }
    room.post("leave") { req in
        try await handle(req) { room, me in
            try await registry.leave(room, me)
            return HTTPStatus.noContent
        }
    }
    room.post("bots") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(BotRequest.self)
            guard let kind = body.kind else { throw Abort(.badRequest, reason: "Which bot?") }
            try await room.addBot(kind, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("bots", "remove") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(BotRequest.self)
            try await room.removeBot(body.id ?? "", by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("handover") { req in
        try await handle(req) { room, me in
            let player = try req.content.decode(HandOverRequest.self).player, admin = try await req.isAdmin
            try await room.handOver(player, by: me, admin: admin)
            // A host handing over in their own race isn't an admin action.
            if admin, room.host != me { try await req.noteAdmin(.handOver, target: UUID(uuidString: player), race: room.code) }
            return await room.view(for: me, since: nil)
        }
    }
    room.post("timeout") { req in
        try await handle(req) { room, me in
            try await room.setOnTimeout(try req.content.decode(BotRequest.self).kind, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("pause") { req in
        try await handle(req) { room, me in
            try await room.pause(by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("resume") { req in
        try await handle(req) { room, me in
            try await room.resume(by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("next") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(NextTurnRequest.self)
            try await room.nextTurn(body.turn, finish: body.finish ?? false, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("mulligan") { req in
        try await handle(req) { room, me in
            let undone = try await room.mulligan(try req.content.decode(MulliganRequest.self).step, by: me)
            var view = await room.view(for: me, since: nil)
            view.undone = undone
            return view
        }
    }
    room.post("ready") { req in
        try await handle(req) { room, me in
            await room.ready(me, key: try req.content.decode(ReadyRequest.self).key)
            return HTTPStatus.noContent
        }
    }
    room.post("away") { req in
        try await handle(req) { room, me in
            try await room.stepAway(try req.content.decode(BotRequest.self).kind, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("back") { req in
        try await handle(req) { room, me in
            try await room.back(me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("cancel") { req in
        try await handle(req) { room, me in
            try await registry.cancel(room, by: me)
            return HTTPStatus.noContent
        }
    }
    room.post("start") { req in
        try await handle(req) { room, me in
            try await room.start(by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("rematch") { req in
        try await handle(req) { room, me in
            try await registry.rematch(room, by: me).view(for: me, since: nil)
        }
    }
    room.post("prepare") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(PrepareRequest.self)
            try await room.prepare(body.preparation, for: body.faction, by: me)
            return await room.view(for: me, since: nil)
        }
    }
    room.post("orders") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(OrdersRequest.self)
            return try await room.orders(body.speeds, strain: body.strain ?? [], by: me)
        }
    }
    room.post("begin") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(BeginRequest.self)
            return try await room.begin(strain: body.strain, boost: body.boost ?? false, by: me)
        }
    }
    room.post("preview") { req in
        try await handle(req) { room, me in try await room.preview(try req.content.decode(PathRequest.self).path, by: me) }
    }
    room.post("route") { req in
        try await handle(req) { room, me in
            let body = try req.content.decode(RouteRequest.self)
            return try await room.route(from: body.path, to: body.to, by: me)
        }
    }
    room.post("reach") { req in
        try await handle(req) { room, me in try await room.reach(from: try req.content.decode(PathRequest.self).path, by: me) }
    }
    room.post("commit") { req in
        try await handle(req) { room, me in try await room.commit(try req.content.decode(PathRequest.self).path, by: me) }
    }
    room.post("undo") { req in
        try await handle(req) { room, me in try await room.undo(by: me) }
    }
    room.post("attack") { req in
        try await handle(req) { room, me in try await room.attack(try req.content.decode(AttackRequest.self), by: me) }
    }
    room.post("weapon") { req in
        try await handle(req) { room, me in try await room.weapon(try req.content.decode(WeaponRequest.self), by: me) }
    }
    room.post("cutloose") { req in
        try await handle(req) { room, me in try await room.cutLoose(try req.content.decode(CutLooseRequest.self), by: me) }
    }
    room.post("foot") { req in
        try await handle(req) { room, me in try await room.sendOnFoot(try req.content.decode(FootRequest.self), by: me) }
    }
    room.post("foot", "options") { req in
        try await handle(req) { room, me in try await room.footOptions(try req.content.decode(FootRequest.self), by: me) }
    }
    room.post("swerve") { req in
        try await handle(req) { room, me in try await room.swerve(try req.content.decode(SwerveRequest.self), by: me) }
    }
    room.post("defend") { req in
        try await handle(req) { room, me in try await room.defend(try req.content.decode(DefendRequest.self), by: me) }
    }

    // Pushes the room's version; clients refetch their own view, so hidden information
    // never goes over the socket.
    room.webSocket("live") { req, ws in
        guard await ws.admit(req) else { return }
        guard let room = try? await registry.room(req.parameters.get("code") ?? "") else {
            try? await ws.close(code: .policyViolation)
            return
        }
        let id = UUID()
        // Whose browser this is: a timed decision waits for its replay to finish.
        await room.listen(id, player: try? req.player.member.id) { version in ws.send("\(version)") }
        ws.onClose.whenComplete { _ in Task { await room.stopListening(id) } }
    }

    // The client is one page; room links load it and read the code from the path.
    let index = app.directory.publicDirectory + "index.html"
    app.get("r", ":code") { req in try await req.fileio.asyncStreamFile(at: index) }
    app.get("r", ":code", "replay") { req in try await req.fileio.asyncStreamFile(at: index) }
    app.get("r", ":code", "results") { req in try await req.fileio.asyncStreamFile(at: index) }
    app.get("lobby") { req in try await req.fileio.asyncStreamFile(at: index) }
    app.get("rules") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "rules.html") }
    for page in ["controls", "combat", "advanced", "figure8", "seasons"] {
        app.get("rules", .constant(page)) { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "rules-\(page).html") }
    }
    app.get("rules", "moving") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "moving.html") }
    app.get("rules", "setup") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "setup-preview.html") }
    app.get("rules", "rulings") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "rulings.html") }
    app.get("about") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "about.html") }
    app.get("privacy") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "privacy.html") }
    app.get("tos") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "tos.html") }
    app.get("news") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "news.html") }
    app.get("screenshots") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "screenshots.html") }
    app.get("feedback") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "feedback.html") }
    app.get("colophon") { req in try await req.fileio.asyncStreamFile(at: app.directory.publicDirectory + "colophon.html") }
    app.get("demo") { req in try await req.fileio.asyncStreamFile(at: index) }
}
