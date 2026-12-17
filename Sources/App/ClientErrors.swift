import Vapor

struct ClientErrorReport: Content {
    var message: String
    var kind: String?
    var stack: String?
    var page: String?
    var race: String?
    var version: Int?
    var userAgent: String?
}

/// Caps reports per player (per address before there is one) so a loop in the browser can't flood the log.
actor ReportBudget {
    private var spent: [String: (window: Date, count: Int)] = [:]
    private let perMinute: Int

    init(perMinute: Int = 20) { self.perMinute = perMinute }

    func allow(_ player: String, now: Date = Date()) -> Bool {
        var entry = spent[player] ?? (now, 0)
        if now.timeIntervalSince(entry.window) > 60 { entry = (now, 0) }
        entry.count += 1
        spent[player] = entry
        if spent.count > 10_000 { spent = spent.filter { now.timeIntervalSince($0.value.window) <= 60 } }
        return entry.count <= perMinute
    }
}

func clientErrorRoutes(_ app: Application) {
    let budget = ReportBudget()
    app.grouped("api").grouped(GuestMiddleware(saving: .never)).on(.POST, "client-errors", body: .collect(maxSize: "32kb")) { req -> HTTPStatus in
        let report = try req.content.decode(ClientErrorReport.self)
        let player = try req.player.member
        guard await budget.allow(req.hasSavedPlayer ? player.id : req.clientAddress) else { return .tooManyRequests }
        let clip = { (s: String?, n: Int) in s.map { String($0.prefix(n)) } ?? "-" }
        req.logger.error("""
            Client error [\(clip(report.kind, 40))] \(clip(report.message, 500))
              player \(player.id) (\(clip(player.name, 40))) race \(clip(report.race, 12)) v\(report.version.map(String.init) ?? "-") page \(clip(report.page, 200))
              agent \(clip(report.userAgent, 200))
              \(clip(report.stack, 4000).replacingOccurrences(of: "\n", with: "\n  "))
            """)
        return .noContent
    }
}
