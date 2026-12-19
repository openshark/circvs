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
    private static let chargeNames = ["wheel", "column", "amphora", "trident", "helmet", "tower", "horseshoe", "wreath"]

    /// Kept out of `charges`: its length picks every player's emblem, so adding to it would redraw them all.
    private static let themeCharges = [
        "fang": solid("M16 19H48L45.5 26C45 35 43 42 39.5 49C36 43 34.5 36 34 28H30C29.5 36 28 43 24.5 49C21 42 19 35 18.5 26Z"),
        "footprint": solid("M32 10L37 22L36 32L45 19L50 16L50 23L41 40L36.5 49C34.5 53 29.5 53 27.5 49L23 40L14 23L14 16L19 19L28 32L27 22Z"),
        "dragon": #"<path fill="currentColor" fill-rule="evenodd" d="M13 49C12 40 15 34 21 30L9 24C16 20 23 20 28 21L22 10C31 12 37 16 40 21L52 28L54 34L49 35L47 40L44 35L36 36L48 43L44 48L35 46L31 51ZM37 25L38 29.5L43.5 29.5Z"/>"#,
        "fin": solid("M17 40C26 36 31 26 43 13C40 24 42 33 47 40Z") + line("M15 47C19 43 23 43 27 47C31 51 35 51 39 47C42 44 46 44 49 47", 4),
        "talon": solid("M20 15C28 24 28 38 17 49C20 38 19 27 13 20ZM34 15C42 24 42 38 31 49C34 38 33 27 27 20ZM48 15C56 24 56 38 45 49C48 38 47 27 41 20Z"),
        "paw": solid("M32 31C39 31 45 39 43 44C41 49 36 46 32 46C28 46 23 49 21 44C19 39 25 31 32 31Z")
            + #"<g fill="currentColor"><ellipse cx="17.5" cy="29" rx="4" ry="5.5"/><ellipse cx="27" cy="21" rx="4.2" ry="6"/><ellipse cx="37" cy="21" rx="4.2" ry="6"/><ellipse cx="46.5" cy="29" rx="4" ry="5.5"/></g>"#,
        "sword": solid("M32 9L36 15V37H28V15Z") + line("M21 38H43", 5) + line("M32 40V49", 5) + #"<circle cx="32" cy="52" r="3.5" fill="currentColor"/>"#,
        "tank": solid("M24 21H38L41 24H54V28H41V32H50L52 37H12L14 32H21V24Z") + line("M18 43H46", 9),
        "hat": solid("M21 36C21 25 23 17 28 18C31 19 33 19 36 18C41 17 43 25 43 36ZM10 38C20 42 44 42 54 38C51 47 42 49 32 49C22 49 13 47 10 38Z"),
        "witchhat": solid("M21 37C26 29 28 20 30 11L44 16L37.5 20C38.5 27 40 32 43 37ZM10 44C19 39 45 39 54 44C45 52 19 52 10 44Z"),
        "badge": #"<circle cx="32" cy="32" r="19" fill="none" stroke="currentColor" stroke-width="3.5"/>"#
            + solid("M32 17.5L35.6 27.1L45.8 27.5L37.8 33.9L40.5 43.7L32 38L23.5 43.7L26.2 33.9L18.2 27.5L28.4 27.1Z"),
        "hammer": solid("M16 16H48L51 21V30L48 33H16L13 30V21Z") + line("M32 34V49", 6),
        "pyramid": solid("M30.5 15V47H10ZM34 15L54 47H34Z"),
        "temple": solid("M27 14H37V21H42V29H47V37H52V47H36V36H28V47H12V37H17V29H22V21H27Z"),
        "skull": #"<path fill="currentColor" fill-rule="evenodd" d="M32 13C43 13 49 20 49 29C49 35 46 38 42 40V49H36V44H34V49H30V44H28V49H22V40C18 38 15 35 15 29C15 20 21 13 32 13ZM25 25A4.5 4.5 0 1 0 25 34A4.5 4.5 0 1 0 25 25ZM39 25A4.5 4.5 0 1 0 39 34A4.5 4.5 0 1 0 39 25Z"/>"#,
        "robot": #"<path fill="currentColor" fill-rule="evenodd" d="M30 12H34V19H47V47H17V19H30ZM22 26V33H29V26ZM35 26V33H42V26ZM23 38V42H41V38ZM11 27H14.5V39H11ZM49.5 27H53V39H49.5Z"/>"#,
        "ship": solid("M13 38H51L45 49H19Z") + line("M32.5 12V38", 3.5) + solid("M29 15V34H14C21 29 26 22 29 15ZM36 13C45 18 50 26 50 34H36Z"),
        "saucer": solid("M22 28C22 13 42 13 42 28ZM10 34C10 28 54 28 54 34C54 41 43 43 32 43C21 43 10 41 10 34Z") + line("M22 47L19 51M32 48V52M42 47L45 51", 4),
    ]

    static func charge(_ name: String) -> String? {
        themeCharges[name] ?? chargeNames.firstIndex(of: name).map { charges[$0] }
    }

    static let fields = [("#7c2f2a", "#5d211e"), ("#2f4a6b", "#22374f"), ("#3f5a3a", "#2e432b"), ("#5b3f68", "#432e4d"),
                                 ("#8a5a24", "#6a441a"), ("#2f5f5f", "#224747"), ("#4a4640", "#34312c"), ("#8c4a3a", "#6b372b")]
    private static let divisions = ["", "M32 0H64V64H32Z", "M0 32H64V64H0Z", "M32 0H64V32H32ZM0 32H32V64H0Z", "M0 0L64 64H0Z",
                                    "M0 64L32 30L64 64Z", "M22 0H42V64H22Z"]

    private struct Pick {
        var hash: UInt64

        init(_ seed: String) {
            // FNV-1a: Swift's own hash changes with every launch.
            hash = seed.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
            hash ^= hash >> 32
        }

        mutating func callAsFunction<T>(_ options: [T]) -> T {
            defer { hash /= UInt64(options.count) }
            return options[Int(hash % UInt64(options.count))]
        }
    }

    static func svg(_ seed: String) -> String {
        var pick = Pick(seed)
        let charge = pick(charges), field = pick(fields), division = pick(divisions)
        return drawn(charge, field, division)
    }

    static func svg(_ theme: Theme) -> String {
        var pick = Pick(theme.id)
        return drawn(charge(theme.emblem.charge) ?? charges[0], fields[theme.emblem.field], pick(divisions))
    }

    private static func drawn(_ charge: String, _ field: (String, String), _ division: String) -> String {
        #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><clipPath id="c"><circle cx="32" cy="32" r="32"/></clipPath><g clip-path="url(#c)">"#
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
