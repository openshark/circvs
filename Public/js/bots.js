export const BOTS = {
  steady: ["Steady", "Light car, heads for lane 6 when the way is clear and stays 1 under corner safe speeds. Doesn't whip or attack before its last two moves. Extra careful in the wet."],
  brawler: ["Brawler", "Heavy car, keeps its lane unless blocked, takes corners up to 2 over the safe speed, whips only within that or when it has no speed left, and attacks any driver it draws level with."],
  veteran: ["Veteran", "Light car, whips when no corner is in reach, and takes corners up to 2 over the safe speed. Rams horses on the straights and lashes drivers in the corners."],
  daredevil: ["Daredevil", "Normal car, flat out and whipping, takes corners up to 3 over the safe speed, and cuts to the inside lane in corners. Ignores the weather."],
  holding: ["Holding speed", "Repeats its last Turn Speed in its lane."],
  coasting: ["Coasting", "Slows each turn and stays in its lane."],
  book: ["By the book", "Repeats its last Turn Speed, straight ahead, with no attacks."],
};

/// On every type's card.
export const LAST_MOVES = "On its last two moves, any type drives to win: it whips if it has the endurance, takes a corner faster if only that can win, and attacks the likely winner if it can't win by driving.";

/// How each temper changes a type's driving (BotTemper.swift); Even is the type as described above.
/// With detailed specifications, Cautious also trades 2 driver hits for 5 endurance, and Bold 2 left-wheel boxes for 2 hits.
export const TEMPERS = {
  cautious: ["Cautious", {
    steady: "Leaves a wider margin in the wet and nurses a damaged wheel sooner.",
    brawler: "Drives a normal car with more endurance, takes corners only 1 over the safe speed and nurses a damaged wheel sooner.",
    veteran: "Nurses a damaged wheel sooner.",
    daredevil: "Keeps more stamina in hand before it whips, nurses a damaged wheel sooner and drives for the weather.",
  }],
  even: ["Even", {}],
  bold: ["Bold", {
    steady: "Trades a point of driver for endurance, whips when no corner is in reach and leaves a smaller margin in the wet.",
    brawler: "Takes corners up to 3 over the safe speed.",
    veteran: "Takes corners up to 3 over the safe speed.",
    daredevil: "Puts its endurance point into its driver and takes corners up to 4 over the safe speed.",
  }],
};

export const temperNote = (bot, temper) => TEMPERS[temper]?.[1][bot] ?? "";

export const PRESET_BOTS = ["steady", "brawler", "veteran", "daredevil"];

export const WALK_AWAY = {
  bot: ["A bot takes over", "a Steady bot drives their chariots, or their own pick if they stopped answering"],
  hold: ["Hold speed", "their chariots repeat their last Turn Speed in lane"],
  coast: ["Coast", "their chariots slow each turn and keep their lane"],
  retire: ["Retire", "their chariots leave the race where they stand"],
  book: ["By the book", "their chariots miss every countdown: last Turn Speed, straight ahead, no attacks"],
};
