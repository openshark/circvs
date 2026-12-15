import RaceEngine

/// The generated logo of a player or stable with no picture: one charge on a divided field, always the same for a seed.
enum Emblem {
    fileprivate static func line(_ d: String, _ width: Double = 4) -> String {
        #"<path d="\#(d)" fill="none" stroke="currentColor" stroke-width="\#(width)" stroke-linecap="round" stroke-linejoin="round"/>"#
    }

    fileprivate static func solid(_ d: String) -> String { #"<path d="\#(d)" fill="currentColor"/>"# }

    private static let charges = [
        // wheel
        #"<circle cx="32" cy="32" r="14" fill="none" stroke="currentColor" stroke-width="4"/><circle cx="32" cy="32" r="3.5" fill="currentColor"/>"#
            + line("M32 18V46M18 32H46M22.1 22.1L41.9 41.9M41.9 22.1L22.1 41.9", 2.4),
        // column
        solid("M20 16H44V21H20ZM20 43H44V48H20Z") + line("M25.5 23V41M32 23V41M38.5 23V41"),
        // amphora
        solid("M27 15H37V19H35V23C41 26 42 34 38 41L34 47V49H30V47L26 41C22 34 23 26 29 23V19H27Z")
            + line("M28 21C20 20 19 28 24 31M36 21C44 20 45 28 40 31", 2.6),
        // trident
        line("M32 49V18M21 20V26C21 35 43 35 43 26V20") + solid("M32 12L36 20H28ZM21 14L24.5 21H17.5ZM43 14L46.5 21H39.5Z"),
        // helmet
        solid("M18 36C18 24 25 20 33 20C42 20 46 27 46 35V47H39V37H32L30 42L24 43V36Z") + line("M19 21C24 12 40 11 47 22", 4.5),
        // tower
        solid("M20 16H25V20H29.5V16H34.5V20H39V16H44V27H41V48H35V40C35 36 29 36 29 40V48H23V27H20Z"),
        // horseshoe
        line("M23 46C14 32 19 17 32 17C45 17 50 32 41 46", 6.5),
        // wreath
        line("M20 40C14 28 20 18 28 16M44 40C50 28 44 18 36 16M22 44C28 49 36 49 42 44", 3.4)
            + solid("M18 24L11 21L15 29ZM46 24L53 21L49 29ZM19 33L11 33L18 39ZM45 33L53 33L46 39ZM24 18L19 11L28 13ZM40 18L45 11L36 13Z"),
    ]
    private static let fields = [("#7c2f2a", "#5d211e"), ("#2f4a6b", "#22374f"), ("#3f5a3a", "#2e432b"), ("#5b3f68", "#432e4d"),
                                 ("#8a5a24", "#6a441a"), ("#2f5f5f", "#224747"), ("#4a4640", "#34312c"), ("#8c4a3a", "#6b372b")]
    private static let divisions = ["", "M32 0H64V64H32Z", "M0 32H64V64H0Z", "M32 0H64V32H32ZM0 32H32V64H0Z", "M0 0L64 64H0Z",
                                    "M0 64L32 30L64 64Z", "M22 0H42V64H22Z"]

    static func svg(_ seed: String) -> String {
        // FNV-1a: Swift's own hash changes with every launch.
        var hash = seed.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        hash ^= hash >> 32
        func pick<T>(_ options: [T]) -> T {
            defer { hash /= UInt64(options.count) }
            return options[Int(hash % UInt64(options.count))]
        }
        let charge = pick(charges), field = pick(fields), division = pick(divisions)
        return #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><clipPath id="c"><circle cx="32" cy="32" r="32"/></clipPath><g clip-path="url(#c)">"#
            + ##"<path fill="\##(field.0)" d="M0 0H64V64H0Z"/><path fill="\##(field.1)" d="\##(division)"/><g color="#f1e6cd">\##(charge)</g></g>"##
            + ##"<circle cx="32" cy="32" r="30.5" fill="none" stroke="#c99a4b" stroke-width="3"/></svg>"##
    }
}

/// Bot icons follow a standard (docs/prototype-plan.md "Team logos"): the frame says bot, the symbol says strategy.
enum BotIcon {
    /// Symbols stay inside a circle of radius 17 and are never reused as a player's charge.
    static func symbol(_ kind: BotKind) -> (color: String, mark: String) {
        let standIn = "#b4bac2"
        return switch kind {
        // shield: stays safe
        case .steady: ("#8fd0c0", Emblem.solid("M32 17C36 20 41 21 45 21V32C45 40 39 45 32 48C25 45 19 40 19 32V21C23 21 28 20 32 17Z"))
        // crossed swords: attacks anyone level with it
        case .brawler: ("#ef8672", Emblem.line("M21 20L42 43M43 20L22 43", 4.5) + Emblem.line("M35.5 44.5L44.5 35.5M28.5 44.5L19.5 35.5", 3.5))
        // service stripes: pushes corners and picks its attacks
        case .veteran: ("#f2c14e", Emblem.line("M20 28L32 19L44 28M20 37L32 28L44 37M20 46L32 37L44 46", 4.5))
        // bolt: flat out
        case .daredevil: ("#f59a3c", Emblem.solid("M37 14L19 35H30L26 50L45 28H34Z"))
        // level bars: the same speed again
        case .holding: (standIn, Emblem.line("M22 27H42M22 37H42", 5.5))
        // shrinking bars: slower each turn
        case .coasting: (standIn, Emblem.line("M20 23H44M25 32H39M30 41H34", 5))
        // open book
        case .book: (standIn, Emblem.solid("M30.5 23C27 20 22 19 17 20V41C22 40 27 41 30.5 44ZM33.5 23C37 20 42 19 47 20V41C42 40 37 41 33.5 44Z"))
        }
    }

    static func svg(_ kind: BotKind) -> String {
        let (color, mark) = symbol(kind)
        // 12 teeth: the dash is a 24th of the circle.
        return ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><circle cx="32" cy="32" r="29" fill="none" stroke="#98a2ae" stroke-width="6" stroke-dasharray="7.592"/>"##
            + ##"<circle cx="32" cy="32" r="25.5" fill="#23272e" stroke="#98a2ae" stroke-width="4"/><g color="\##(color)">\##(mark)</g></svg>"##
    }
}
