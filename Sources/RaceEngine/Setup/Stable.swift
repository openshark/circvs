/// A stable's chariot between races (docs/rulings.md "Stables").
extension Chariot {
    /// What the next race starts from: driver and horse injuries carry over (22.2);
    /// spent endurance, fatigue, weather, dazes and a lost whip do not.
    public var carriedOver: Chariot {
        var c = self
        c.team.endurance = c.team.startingEndurance
        c.team.fatigue = 0
        c.team.weather = nil
        c.driver.daze = nil
        c.driver.hasWhip = true
        return c
    }
}
