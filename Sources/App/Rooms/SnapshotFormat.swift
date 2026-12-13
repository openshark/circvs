import Foundation

/// Saved races outlive the code that wrote them (docs/prototype-plan.md: Saved races across deploys).
enum SnapshotFormat {
    /// Bump with an upgrade step whenever a change is not additive.
    static let current = 1

    /// Step N turns a schema-N snapshot into schema N+1, on the raw JSON.
    typealias Upgrade = @Sendable (inout [String: Any]) throws -> Void
    static let upgrades: [Int: Upgrade] = [
        // Schema 0 is every snapshot written before the field existed; it reads as schema 1 unchanged.
        0: { _ in },
    ]

    enum Failure: Error, CustomStringConvertible {
        case notAnObject
        case newer(Int)
        case noUpgrade(from: Int)

        var description: String {
            switch self {
            case .notAnObject: "not a JSON object"
            case .newer(let schema): "schema \(schema) is newer than this server's \(SnapshotFormat.current)"
            case .noUpgrade(let schema): "no upgrade from schema \(schema)"
            }
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data, current: Int = current,
                                     upgrades: [Int: Upgrade] = upgrades) throws -> T {
        guard var json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.notAnObject }
        let schema = json["schema"] as? Int ?? 0
        guard schema <= current else { throw Failure.newer(schema) }
        guard schema < current else { return try JSONDecoder().decode(type, from: data) }
        for step in schema..<current {
            guard let upgrade = upgrades[step] else { throw Failure.noUpgrade(from: step) }
            try upgrade(&json)
        }
        json["schema"] = current
        return try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: json))
    }
}
