/// Stable short codes for a team build; the format is specified in docs/build-codes.md and must not change meaning.
extension Preparation {
    /// "b" + Driver, Car (carCost), Speed, Endurance points; "s1" + the 27.1 Spec fields.
    public var buildCode: String { detail?.buildCode ?? "b\(driver)\(carCost)\(teamSpeed)\(endurance)" }

    /// Basic builds are their own class.
    public var buildClass: String { detail?.buildClass ?? buildCode }

    /// The build a code names, valid or nil; a parsed build has no name.
    public init?(buildCode code: String) {
        if code.first == "s" {
            guard let spec = Spec(buildCode: code) else { return nil }
            self.init(detail: spec)
            return
        }
        let digits = code.dropFirst().compactMap(\.wholeNumberValue)
        guard code.first == "b", code.count == 5, digits.count == 4, (0...2).contains(digits[1]) else { return nil }
        self.init(driver: digits[0], car: CarType.allCases[digits[1]], teamSpeed: digits[2], endurance: digits[3])
        guard isValid, buildCode == code else { return nil }
    }
}

extension Spec {
    public static let codeVersion = 1
    private static let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")

    private static func blades(_ b: Blades?) -> Int { b == .regular ? 1 : b == .long ? 2 : 0 }
    private static func blades(_ n: Int) -> Blades? { n == 1 ? .regular : n == 2 ? .long : nil }

    public var buildCode: String {
        let weapons = (dust == true ? 1 : 0) + (knife == true ? 2 : 0) + (spear == true ? 4 : 0)
        let fields = horses + [driver, hits / 2, whip == .regular ? 1 : whip == .long ? 2 : 0, leftWheel / 2, rightWheel / 2,
                               (endurance - 20) / 5, Self.blades(leftBlades), Self.blades(rightBlades), weapons]
        return "s\(Self.codeVersion)" + String(fields.map { Self.digits[$0] })
    }

    /// Horse speed total in bands of four, driver modifier, and whether any 27.2 weapon is bought.
    public var buildClass: String {
        let band = horses.reduce(0, +) / 4 * 4
        return "s-h\(band)-d\(driver)" + (armed ? "-armed" : "")
    }

    public init?(buildCode code: String) {
        let body = Array(code.dropFirst(2))
        guard code.hasPrefix("s\(Self.codeVersion)"), body.count == 13 else { return nil }
        let n = body.compactMap { Self.digits.firstIndex(of: $0) }
        guard n.count == 13, (0...2).contains(n[6]), (0...2).contains(n[10]), (0...2).contains(n[11]), n[12] < 8 else { return nil }
        self.init(horses: Array(n[0..<4]), driver: n[4], hits: n[5] * 2, whip: [.none, .regular, .long][n[6]],
                  leftWheel: n[7] * 2, rightWheel: n[8] * 2, endurance: 20 + n[9] * 5,
                  leftBlades: Self.blades(n[10]), rightBlades: Self.blades(n[11]))
        if n[12] != 0 { self = .armed(self, dust: n[12] & 1 != 0, knife: n[12] & 2 != 0, spear: n[12] & 4 != 0) }
        guard isValid, buildCode == code else { return nil }
    }
}
