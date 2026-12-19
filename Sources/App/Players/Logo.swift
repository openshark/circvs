import Crypto
import Fluent
import RaceEngine
import Vapor

/// A round team logo. A row belongs to a player or to one stable, whose logo wins in its own races and standings.
final class Logo: Model, @unchecked Sendable {
    static let schema = "logos"

    enum Source: String, Codable, Sendable { case emblem, upload, gravatar, google }

    @ID(key: .id) var id: UUID?
    @OptionalField(key: "player_id") var player: UUID?
    @OptionalField(key: "stable_id") var stable: UUID?
    @Field(key: "source") var source: Source
    /// Both nil for an emblem.
    @OptionalField(key: "type") var type: String?
    @OptionalField(key: "image") var image: Data?

    init() {}

    init(player: UUID?, stable: UUID?, source: Source, picture: LogoPicture?) {
        self.player = player
        self.stable = stable
        self.source = source
        type = picture?.type
        image = picture?.data
    }
}

struct CreateLogos: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema(Logo.schema)
            .id()
            .field("player_id", .uuid, .references(Player.schema, .id, onDelete: .cascade))
            .field("stable_id", .uuid, .references(Stable.schema, .id, onDelete: .cascade))
            .field("source", .string, .required)
            .field("type", .string)
            .field("image", .data)
            .unique(on: "player_id")
            .unique(on: "stable_id")
            .create()
        try await db.schema(Identity.schema).field("picture", .string).update()
    }

    func revert(on db: Database) async throws {
        try await db.schema(Identity.schema).deleteField("picture").update()
        try await db.schema(Logo.schema).delete()
    }
}

struct LogoPicture: Equatable, Sendable {
    static let maxBytes = 256 * 1024
    static let maxSide = 512

    var type: String
    var data: Data

    /// The type comes from the bytes: a declared one could pass off a page or script as a picture.
    init(_ data: Data) throws {
        guard data.count <= Self.maxBytes else { throw Abort(.payloadTooLarge, reason: "That picture is too large") }
        let b = [UInt8](data.prefix(12))
        if b.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            type = "image/png"
        } else if b.starts(with: [0xFF, 0xD8, 0xFF]) {
            type = "image/jpeg"
        } else if b.count == 12, b.starts(with: Array("RIFF".utf8)), b[8...].elementsEqual("WEBP".utf8) {
            type = "image/webp"
        } else {
            throw Abort(.unsupportedMediaType, reason: "Logos are PNG, JPEG or WebP pictures")
        }
        self.data = data
    }

    /// Uploads are the square PNG the browser cropped; the size check keeps a tiny file from unpacking into a huge picture.
    init(upload data: Data) throws {
        try self.init(data)
        let head = [UInt8](data.prefix(24))
        guard type == "image/png", head.count == 24 else { throw Abort(.unsupportedMediaType, reason: "Uploads are PNG pictures") }
        func side(_ at: Int) -> Int { head[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        guard side(16) == side(20), (1...Self.maxSide).contains(side(16)) else {
            throw Abort(.badRequest, reason: "Logos are square, up to \(Self.maxSide) pixels")
        }
    }
}

/// Fetches a Gravatar or Google picture; nil when there is none. Tests swap in their own.
typealias LogoFetch = @Sendable (Request, URI) async throws -> Data?

private struct LogoFetchKey: StorageKey {
    typealias Value = LogoFetch
}

extension Application {
    var logoFetch: LogoFetch {
        get {
            storage[LogoFetchKey.self] ?? { req, url in
                let res = try await req.client.get(url) { $0.timeout = .seconds(8) }
                if res.status == .notFound { return nil }
                guard res.status == .ok, let body = res.body else { throw Abort(.badGateway, reason: "Couldn't fetch that picture. Try again.") }
                return Data(buffer: body)
            }
        }
        set { storage[LogoFetchKey.self] = newValue }
    }
}

struct LogoRequest: Content {
    var source: Logo.Source
    /// For `upload`.
    var image: Data?
    /// For `gravatar`: used for one lookup, never stored.
    var email: String?
}

struct LogoView: Content, Equatable {
    /// nil: nothing chosen, so a stable shows its owner's logo and a player an emblem.
    var source: Logo.Source?
}

/// Which stable a logo is for: `?season=<id>`, or `?stable` for the standalone one. Neither means the player's own.
private struct LogoScope {
    var ofStable: Bool
    var season: UUID?

    init(_ req: Request) throws {
        season = try req.query.get(UUID?.self, at: "season")
        ofStable = season != nil || req.url.query?.split(separator: "&").contains { $0 == "stable" || $0 == "stable=1" } == true
    }

    func stable(of player: UUID, on db: any Database) async throws -> UUID? {
        guard ofStable else { return nil }
        return try await Stables.find(of: player, season: season, on: db)?.requireID()
    }
}

enum Logos {
    static func find(player: UUID, on db: any Database) async throws -> Logo? {
        try await Logo.query(on: db).filter(\.$player == player).first()
    }

    static func find(stable: UUID, on db: any Database) async throws -> Logo? {
        try await Logo.query(on: db).filter(\.$stable == stable).first()
    }

    /// Google serves 96 pixels unless the address asks for more.
    static func googleURL(_ picture: String) -> URI? {
        guard let url = URL(string: picture), url.scheme == "https", url.host?.hasSuffix(".googleusercontent.com") == true else { return nil }
        return URI(string: picture.replacingOccurrences(of: "=s96-c", with: "=s256-c"))
    }

    static func gravatarURL(_ email: String) -> URI {
        let hash = SHA256.hash(data: Data(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)).hex
        return URI(string: "https://gravatar.com/avatar/\(hash)?s=256&d=404&r=pg")
    }

    static func picture(for body: LogoRequest, of player: UUID, on req: Request) async throws -> LogoPicture? {
        switch body.source {
        case .emblem:
            return nil
        case .upload:
            guard let image = body.image else { throw Abort(.badRequest, reason: "Pick a picture") }
            return try LogoPicture(upload: image)
        case .gravatar:
            guard let email = body.email, email.contains("@") else { throw Abort(.badRequest, reason: "Type the email your Gravatar uses") }
            guard let data = try await req.application.logoFetch(req, gravatarURL(email)) else {
                throw Abort(.notFound, reason: "No Gravatar for that email")
            }
            return try LogoPicture(data)
        case .google:
            let identity = try await Identity.query(on: req.db).filter(\.$player.$id == player).filter(\.$kind == .google).first()
            guard let url = identity?.picture.flatMap(googleURL), let data = try await req.application.logoFetch(req, url) else {
                throw Abort(.notFound, reason: "No Google picture for this player")
            }
            return try LogoPicture(data)
        }
    }

    /// The guest's logo comes along only when the account has none.
    static func move(from guest: UUID, to account: UUID, on db: any Database) async throws {
        guard try await find(player: account, on: db) == nil, let logo = try await find(player: guest, on: db) else { return }
        logo.player = account
        try await logo.update(on: db)
    }
}

func logoRoutes(_ app: Application) {
    // Outside GuestMiddleware: a picture request without a cookie must not create a player.
    app.get("api", "logos", ":owner") { req -> Response in
        let owner = try req.parameters.require("owner")
        var logo: Logo?, seed = owner.uppercased()
        var ofStable: String?
        var theme = owner.hasPrefix("theme:") ? Themes[String(owner.dropFirst(6))] : nil
        if let player = UUID(uuidString: owner) {
            if let stable = try await LogoScope(req).stable(of: player, on: req.db) {
                logo = try await Logos.find(stable: stable, on: req.db)
                if logo != nil { seed = stable.uuidString }
                ofStable = try await Stable.find(stable, on: req.db)?.theme
            }
            if logo == nil { logo = try await Logos.find(player: player, on: req.db) }
            if logo?.image == nil {
                // A race names its team's theme, which may not be the player's default.
                if let raced = req.query[String.self, at: "theme"] { theme = Themes[raced] }
                else if let ofStable { theme = Themes[ofStable] }
                else { theme = Themes[try await Player.find(player, on: req.db)?.theme] }
            }
        }
        let bot = owner.hasPrefix("bot:") ? BotKind(rawValue: String(owner.dropFirst(4))) : nil
        let data = logo?.image ?? Data((bot.map(BotIcon.svg) ?? theme.map(Emblem.svg) ?? Emblem.svg(seed)).utf8)
        let tag = "\"\(SHA256.hash(data: data).hex.prefix(32))\""
        let headers: HTTPHeaders = ["Cache-Control": "private, max-age=300", "ETag": tag, "X-Content-Type-Options": "nosniff"]
        if req.headers.first(name: .ifNoneMatch) == tag { return Response(status: .notModified, headers: headers) }
        let res = Response(headers: headers, body: .init(data: data))
        res.headers.replaceOrAdd(name: .contentType, value: logo?.image == nil ? "image/svg+xml" : logo?.type ?? "application/octet-stream")
        return res
    }

    let api = app.grouped("api").grouped(GuestMiddleware())

    @Sendable func target(_ req: Request) async throws -> (player: UUID, stable: UUID?) {
        let player = try req.player.requireID(), scope = try LogoScope(req)
        let stable = try await scope.stable(of: player, on: req.db)
        if scope.ofStable, stable == nil { throw Abort(.notFound, reason: "No stable yet") }
        return (player, stable)
    }
    @Sendable func current(_ player: UUID, _ stable: UUID?, on db: any Database) async throws -> Logo? {
        if let stable { return try await Logos.find(stable: stable, on: db) }
        return try await Logos.find(player: player, on: db)
    }

    api.get("logo") { req -> LogoView in
        let (player, stable) = try await target(req)
        return LogoView(source: try await current(player, stable, on: req.db)?.source)
    }
    // Base64 in JSON is a third larger than the picture.
    api.on(.PUT, "logo", body: .collect(maxSize: "400kb")) { req -> LogoView in
        let (player, stable) = try await target(req)
        let body = try req.content.decode(LogoRequest.self)
        let picture = try await Logos.picture(for: body, of: player, on: req)
        try await req.db.transaction { db in
            try await current(player, stable, on: db)?.delete(on: db)
            try await Logo(player: stable == nil ? player : nil, stable: stable, source: body.source, picture: picture).create(on: db)
        }
        return LogoView(source: body.source)
    }
    api.delete("logo") { req -> LogoView in
        let (player, stable) = try await target(req)
        try await current(player, stable, on: req.db)?.delete(on: req.db)
        return LogoView(source: nil)
    }
}
