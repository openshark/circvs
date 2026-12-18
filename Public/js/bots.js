export const BOTS = {
  steady: ["Steady", "Light car, keeps to corner safe speeds and its lane. Never whips or attacks."],
  brawler: ["Brawler", "Heavy car, keeps to safe speeds and its lane, whips only within them or when it has no speed left, and attacks anyone it draws level with."],
  veteran: ["Veteran", "Light car, whips and takes corners up to 2 over the safe speed. Rams horses on the straights and lashes drivers in the corners."],
  daredevil: ["Daredevil", "Light car, flat out and whipping, and takes corners up to 3 over the safe speed."],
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
