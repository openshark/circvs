/// Every random outcome in the engine goes through a `Dice`, so a race replays exactly
/// from its seed and tests can script each roll.
public protocol Dice {
    mutating func next(below bound: Int) -> Int
}

extension Dice {
    public mutating func d6() -> Int { next(below: 6) + 1 }

    public mutating func roll(_ count: Int) -> Int {
        (0..<count).reduce(0) { total, _ in total + d6() }
    }

    public mutating func shuffled<T>(_ items: [T]) -> [T] {
        var items = items
        for i in stride(from: items.count - 1, to: 0, by: -1) {
            items.swapAt(i, next(below: i + 1))
        }
        return items
    }
}

/// SplitMix64.
public struct SeededDice: Dice, Codable, Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next(below bound: Int) -> Int {
        precondition(bound > 0)
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Int(z % UInt64(bound))
    }
}

public struct ScriptedDice: Dice {
    public private(set) var faces: [Int]

    public init(_ faces: [Int]) {
        self.faces = faces
    }

    public var isExhausted: Bool { faces.isEmpty }

    public mutating func next(below bound: Int) -> Int {
        precondition(!faces.isEmpty, "ScriptedDice ran out of faces")
        return (faces.removeFirst() - 1) % bound
    }
}
