export const BOTS = {
  steady: ["Steady", "Keeps to corner safe speeds and its lane. Never whips or attacks."],
  brawler: ["Brawler", "Heavy car. Safe speeds, and attacks anyone it draws level with."],
  veteran: ["Veteran", "Whips on the straights, rams horses on the straights and lashes drivers in the corners."],
  daredevil: ["Daredevil", "Flat out in a straight line, whipping every turn."],
  holding: ["Holding speed", "Repeats its last Turn Speed in its lane."],
  coasting: ["Coasting", "Slows each turn and stays in its lane."],
};

export const PRESET_BOTS = ["steady", "brawler", "veteran", "daredevil"];

export const WALK_AWAY = {
  bot: ["A bot takes over", "a Steady bot drives their chariots"],
  hold: ["Hold speed", "their chariots repeat their last Turn Speed in lane"],
  coast: ["Coast", "their chariots slow each turn and keep their lane"],
  retire: ["Retire", "their chariots leave the race where they stand"],
};
