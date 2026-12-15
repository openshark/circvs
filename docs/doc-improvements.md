# Doc improvements

Running list for the player docs (`/rules`, `/rules/moving`, `/about`). Add items as they turn up; strike them when done.

## Linking

- "Draw" wording for turn order is gone from the player pages (it's set at random each turn). `dice-demo.html` still says "Tie for draw order"; it's a demo page, low priority.

- Charts live only in the in-game drawer. Rules links open it with `/lobby#charts` but can't jump to one chart. A standalone `/charts` page, or per-chart anchors in the drawer, would let "Corner Strain chart" go straight to that chart.
- Rule numbers in the text (6.4, 9.5…) aren't links. Anchors per numbered rule would make the "trace any roll back to its rule" promise clickable from results cards too.

## Screens to link from the rules

Done: chariot setup (`/rules/setup`, and `?detailed` for 27.1), hot-seat demo from Controls. Candidates:

- Race setup (host options: game, by the book, teams, undo, bots, timers): a preview like `/rules/setup` built on `renderHostSetup`, linked from By the book and the Advanced/optional sections.
- Race info drawer ("Rules in force") and the results card, from the overview's rule-number promise.
- A sample replay of a race with wrecks and runaways, from the Advanced Game section.
- Tote board, bets, side bets and loans, from a future campaign-game section.
- In-game check: on the detailed setup preview the weapon checkboxes' labels run together ("Pouch Of Dust · 1 I…"); confirm whether the real screen does the same.

## Rules gaps

- Figure 8 starting grid: the game starts every lane level (9 boxes, `figureEightSpec`), while ttt's photo of the board (2026-12-14) shows the oval's staggered grid, 16 boxes in Lane 1 down to 9 in Lane 8. The rules show the game's grid. If the game changes, update the course map and `docs/rulings.md`.

- **Defences** (hold, brake back, evade): no costs, no conditions for evading, no example.
- **Braking and sideslip**: endurance cost and when sideslip is allowed aren't stated.
- **Corner strain**: no worked example from strain points to the chart roll and its results.
- **Wheel checks** "before very fast moves": the threshold isn't stated.
- **Tired teams**: how much the driver modifier and team speed drop isn't stated.
- **Finish**: no example of placing chariots by MF left on the last turn.
- **Advanced Game** (critical hits, wrecks, runaways, drivers on foot): one line each.
- **Optional rules**: weapons (dust, knife, spear) have no range or use rules; the detailed-chariot chart isn't shown.
- **Figure 8**: the bend safe speed ruling (end-turn safe speed + 3) and bolting rules are only in `docs/rulings.md`.
- **Rulings players will hit** are only in `docs/rulings.md`. Bring the common ones onto the rules page where they apply: braked MFs still count for corner strain, and brake-or-stuck when straining is barred; single jeopardy in corners (7.2.1); the strain chart reads dice minus the current modifier (7.3.2); cutting a dead horse free and then being blocked loses the leftover MFs; lash MFs are discarded after a horse injury; cutting loose uses the current modifier (16.2); the wreck chart moves forward first, then the lane shift; a carcass plus a wreck uses the worse jump modifier; blades only side-on, including the front ram at the Figure 8 crossing; lash MF timing; lash dice (1 per side on horses, 2 on the driver); stable modifier losses last one race; exhausted immobile teams stand and end the race; loan default means bankruptcy.
- **Long whip** (open, needs a ruling): are its two columns added after the lash factor is capped, so −5 becomes −2? Document once ruled.
- **By the book vs casual**: one clear section comparing timeouts, undo, bots in empty lanes, and what happens to an abandoned chariot (a bot takes over, except by the book, which follows the closest book reading). Today it's split between Controls, By the book and the host setup screen.
- **Campaign game** (seasons, stables, betting, side bets, skullduggery, loans): no rules page section; only explained in-game.

## Examples and figures

- Rules the QA sims never triggered (3.4, 7.4.4, 8.5): players rarely see them, so worked examples would carry their weight.
- Wreck on the track: jumping it, and the risk to your car.
- Runaway team and dragged driver.
- Figure 8 crossing: attacks from behind and head-on, and a bolting team.
- Defence choices against a ram and a lash.
- Lap counting with the eggs and dolphins.
- `/rules/moving`: a keyboard example at a 60° line, and touch-only examples for phones.
