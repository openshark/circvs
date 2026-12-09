import RaceEngine
import Vapor

extension RaceSetup: Content {}

/// A rolled setup with random preparations, until real races exist (milestone 7).
func demoSetup(seed: UInt64) throws -> RaceSetup {
    var dice = SeededDice(seed: seed)
    var setup = try RaceSetup(track: Tracks.oval, players: ["Player 1", "Player 2", "Player 3"], dice: &dice)
    for entrant in setup.entrants {
        let preparation = Preparation.allValid[dice.next(below: Preparation.allValid.count)]
        try setup.submit(preparation, for: entrant.faction, by: entrant.owner)
    }
    setup.revealIfComplete(dice: &dice)
    return setup
}

func demoRoutes(_ app: Application) {
    app.get("api", "demo", "setup") { req -> RaceSetup in
        let seed = req.query[UInt64.self, at: "seed"] ?? UInt64.random(in: 1...UInt64(UInt32.max))
        return try demoSetup(seed: seed)
    }
}
