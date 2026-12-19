export const BOTS = {
  steady: ["Steady", "Light car, heads for lane 6 and keeps to corner safe speeds. Never whips or attacks. Extra careful in the wet."],
  brawler: ["Brawler", "Heavy car, keeps its lane, takes corners up to 2 over the safe speed, whips only within that or when it has no speed left, and attacks anyone it draws level with."],
  veteran: ["Veteran", "Light car, whips when no corner is in reach, and takes corners up to 2 over the safe speed. Rams horses on the straights and lashes drivers in the corners."],
  daredevil: ["Daredevil", "Normal car, flat out and whipping, takes corners up to 3 over the safe speed, and cuts to the inside lane in corners. Ignores the weather."],
  holding: ["Holding speed", "Repeats its last Turn Speed in its lane."],
  coasting: ["Coasting", "Slows each turn and stays in its lane."],
  book: ["By the book", "Repeats its last Turn Speed, straight ahead, with no attacks."],
};

export const PRESET_BOTS = ["steady", "brawler", "veteran", "daredevil"];

export const WALK_AWAY = {
  bot: ["A bot takes over", "a Steady bot drives their chariots, or their own pick if they stopped answering"],
  hold: ["Hold speed", "their chariots repeat their last Turn Speed in lane"],
  coast: ["Coast", "their chariots slow each turn and keep their lane"],
  retire: ["Retire", "their chariots leave the race where they stand"],
  book: ["By the book", "their chariots miss every countdown: last Turn Speed, straight ahead, no attacks"],
};
