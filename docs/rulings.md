# Rulings

Data and readings that settle what the rulebook text leaves open. Each entry names its rule and source. Where the rulebook is ambiguous, [player-notes.md](player-notes.md) decides (ttt, 2026-12-09).

Players read these on the site at `/rules/rulings` (`Public/rulings.html`). Add every new ruling or house option there too, in the same change, and update its date (see [Keeping the docs in step](prototype-plan.md#keeping-the-docs-in-step)).

## 3.6 Preparation Point Performance Chart

Source: the printed Chariot Race Log sheet (not in the rulebook PDF).

| Category | 0 points | 1 point | 2 points |
|---|---|---|---|
| Driver modifier | 0 | +1 | +2 |
| Car | Light | Normal | Heavy |
| Team speed | Slow (row 0) | Normal (row 1) | Fast (row 2) |
| Endurance | Low (row 0) | Normal (row 1) | High (row 2) |

Exactly one column per category; the four costs sum to 4. Team speed and endurance rows index the 3.6.3 and 3.6.4 charts.

Car effects, per the log: Light −3 to the opponent's damage roll, Heavy +3 (matches 9.5 and 9.5.5).

## Race log limits (consistent with the rules, recorded for the UI)

- Driver hits: at most 10 boxes (3.6.1).
- Horse damage boxes: up to 10 per horse (speed above 8 only via Campaign experience, 23.5).
- Wheel damage: 10 boxes per wheel (3.6.2). Flip check per 7.4.3: damage > 2d6 roll flips, damage = roll adds one point.
- Endurance track runs to −3 below zero; below-zero values have no extra effect (8.5). Team speed loss at zero endurance per 8.4.3.

## Board charts check

Every table printed on the mapboard (3.6.1, 3.6.3, 3.6.4, 7.3.2, 9.4.2, 9.5, 9.5.4, 9.5.5, 12.2, 13.1, 14.3) matches the rulebook's collected tables. The rulebook is the data source.

## Track: board-matched geometry, own presentation

Decision (2026-12-09, ttt): the oval's square counts and connections match the published mapboard, from ttt's count of the physical board. Colours, labels and artwork are our own.

- 8 lanes; corner safe speeds 8, 9, 12, 15, 17, 20, 24, 28 (inner to outer).
- Corner squares per lane: 6, 9, 12, 15, 18, 21, 24, 27. Each turn is three 60-degree wedges; every lane is divided evenly within a wedge, so the two wedge boundaries are radial lines across all lanes. Squares meeting at those lines, and at the turn's ends, are the parallel corner squares of 6.4.2.3.
- Start grid per lane: 16, 15, 14, 13, 12, 11, 10, 9 gray boxes behind the start line, overlapping the end of turn 2 on the drawing. Car on the rearmost ("Lane N") box, team on the box ahead (3.2). Boxes lead only onto the home straight. The board shows them on top while any chariot is in one, then fades them (3.8).
- Straights: 34 squares.
- Finish (3.8): end of the back straight.

## 6.4.2 Corner lane change landing square

Move one square forward to F, then:
- parallel: a neighbouring square sharing F's rear or front edge (straight sideways, 6.4.2.3);
- inside, otherwise: the inner-lane square containing F's rear edge (sideways and back, 6.4.2.1);
- outside, otherwise: the furthest-forward outer-lane square overlapping F (sideways and forward, 6.4.2.2).

Neighbouring squares sharing an edge are "parallel"; otherwise "partially behind" (6.7.3, 9.2) compares square midpoints along the turn.

## Setup (3.2–3.6)

- Faction draw: every player draws one colour in turn order; with 2, 4 or 8 players the turns repeat until all 8 are taken. Otherwise each player rolls 3 dice (ties re-roll among themselves) and the leftover colours go out in roll order, cycling.
- Start lanes: factions are placed in the start lanes at random (3.2).
- House options, not book rules: the host may pick **One team each** (every player draws one colour) or **Equal teams** (8 ÷ players each, rounded down, no roll-off). Undrawn colours never race; the chariots that do are still placed at random across all eight lanes, so empty lanes fall where the draw puts them. Bots fill the empty lanes only if the host ticks **Fill empty lanes with bots**; a Quick race always fills them. Host setup starts on a Quick race (ttt, 2026-12-20), unless the host has a saved preset. By the book sets the teams to the book's share, unless Quick race is also on.
- House option, not a book rule (ttt, 2026-12-21): a one-off race can be **private**: left out of the lobby's open, running and recent lists, and joined only with its invite link (`/r/CODE?invite=TOKEN`, a 22-character token in the race's save). Anyone with the plain race link can watch. Fixed at creation; the host can replace the link and remove a player before the start; a rematch stays private with a new token. Results still count on the leaderboard. A private season (issue 294, ttt 2026-12-20/21) works the same way: `Season.isPrivate`/`invite`, left out of `Seasons.list` for anyone not in it, joined with `/s/ID?invite=TOKEN`; its races carry `RaceRules.isPrivate` with no invite of their own (the season seats its entrants). Before the first race the host can remove an entrant (stable, purse and offered loans go; refused if they have a loan). Allowed by the book, as it changes no rule.
- House option, not a book rule: the host may allow **undo** of steps that only moved the mover's own chariot. Any roll, attack, marker or other effect ends what can be undone. The same option allows the **reachability map** (every square the move can reach, with its cheapest route and strain checks). By the book, both are off (11.2, 11.4).
- Not a book rule (ttt, 2026-12-20): bots that fill lanes, Quick race bots and season bot rivals are dealt by type, the type fewest bots in the race have, ties drawn, so every type races before any races twice. Each bot has a temper (`BotTemper`: Cautious, Even or Bold) that nudges its nerve and, for some, its Preparation Points (`StyleBot.points`; team speed always stays the type's); with 27.1 builds, Cautious trades 2 driver hits for 5 endurance and Bold 2 left-wheel boxes for 2 hits. A new bot gets the temper fewest bots of its type have, ties drawn. A host's chosen type gets a temper the same way. The guided first race's bots stay Even. Tempers were tuned with `SimRun probe --tempers` so each wins about as often as the others of its type.
- Not a book rule (ttt, 2026-12-22): bots avoid obvious blunders in traffic (`StyleBot.pullingOut`, `Race.keepsWayClear`). One about to step up directly behind a chariot (where only a sideslip or brake gets it out) or a wreck, or to drive onto a wreck, changes lane instead if the new lane isn't blocked and costs no more strain. A blocked one sideslips to the side with a way on, and back to a square it has been on this phase only if there is no other. Steady heads for lane 6 only when that lane is at least as clear for the MFs left, and not straight after a sideslip. Daredevil may still cut back in when its corner dive calls for it. A wreck further along the lane counts too (`StyleBot.dodgesWreck`): a bot changes lane, or picks its sideslip, while there is still a way round. If every way round costs strain, it takes one when that is no likelier to go wrong, or to flip it, than running over the wreck (14.3), on at least 8 endurance (`StyleBot.beatsWreck`). Even Steady does. A bot that can finish this move ignores wrecks further on. Hold speed, Coast and by-the-book stand-ins keep their lane. Small shifts in wins don't call for a rebalance; Steady gained too much, so it stays under a corner's safe speed (`StyleBot.dryMargin`, `wetMargin`): 2 in the dry and 3 in the wet since the braking change below (2026-12-23).
- Not a book rule (ttt, 2026-12-23): when only braking would avoid a corner strain beyond its usual risk, a bot takes the safest strain instead if that saves at least twice the endurance it costs and is at least as likely as not to do nothing (`StyleBot.beatsBraking`, 7.3.2 chart). One without the endurance to brake every MF left takes the safest strain whatever the odds, as it would flip anyway (8.4.1). A bot barred from straining still brakes. Hold speed and Coast stand-ins do the same; by-the-book stand-ins are unchanged.
- Not a book rule (ttt, 2026-12-22): bots never attack a runaway team (`StyleBot.pickAttack`). 15.2.5 allows it, and players still can.
- Not a book rule (ttt, 2026-12-22): on its last two moves a bot of any type drives to win (`LastMoves.swift`). They start once a forecast (`Race.sprint`: top speed, corners and an average whip on a clear track, with written speeds kept secret) has it or a rival over the line by the end of the next turn.
  - Whip: on the move before last if the worst roll leaves some endurance; on the last with whatever is left, since spent endurance is worth nothing after the race, in a season too (22.2). With a corner in reach it also needs the endurance and nerve for the corner.
  - Way home: on the last leg, the route that costs the fewest MFs, if a lane change adds no corner strain.
  - Corner risk: the least that should still win, up to 6 over the safe speed and a 25% chance of flipping. A damaged wheel is spared on the same terms.
  - Attack: one that can't win even on a whip of 6 goes for the rivals forecast to beat it, likeliest first, and steers to get level with them. If it can cross the line this move, it attacks only on spare MFs, and not at all when a chariot already home has more MFs left. A finisher can't gain by waiting: the first to cross ends the race with that turn (10.2).
  - Season: `Race.placesPay` keeps a bot on course for first to fourth (23.1) from extra risk or such attacks.
- Not a book rule: bots always race as themed teams, with names and emblems to match, also by the book (ttt, 2026-12-19: no setting to turn it off). Players may pick a theme too. Themes change no rule or roll.
- House option, not a book rule: the **end-of-turn pause** (`RaceRules.roundPause`, 10 s by default, also by the book) holds replays on the finished turn; no timer runs during it. A player who is away skips it, and with everyone away so do watchers (ttt, 2026-12-22).
- A pause freezes the whole race: timers, bots, the browser's replay of moves already made and the end-of-turn countdown.
- House rule (ttt, 2026-12-24): a **solo race**, one player against bots and not by the book (`Room.soloPlayer`), goes at that player's pace. The host's turn timer is ignored, so nobody times out or is abandoned. Pauses have no limit and don't end by themselves. The browser keeps a finished turn up until Next turn is pressed, unless the end-of-turn pause is off. Once the player's chariot is out, the server holds each new turn (`Room.waitsForNext`) until they press Next turn or Play to the finish; if they stepped away, it goes on at the everyone-away pace instead. Someone who joined and then left still counts as a second player, since they may come back, and so does another person in a season, who bets on the race. By the book nothing changes, for practice.
- House rule (ttt, 2026-12-24): a **mulligan** is an undo past a **final event** (anything that ends plain undo) in a solo race. It takes back one event at a time: the player's last decision and all that came of it, as far as turn 1; never a jump. Undo greys out where it ends; the mulligan is a quiet link at the foot of the pane, and a button once the player's chariot is wrecked (ttt, 2026-12-31). No limit. The dice are reseeded; the bots choose again only when the player's Turn Speed is taken back. Starting a move that rolled nothing isn't final here. A race with a mulligan does not count: it is left out of history, the leaderboard and the lobby's recent results, bots included. It still counts as having raced: once finished, it hides the lobby's "New here?" offer. It goes with undo (`Room.mulliganer`), so there are none by the book, and none in a season or with stable chariots, which carry over. None once the race is over.
- House rule (ttt, 2026-12-17): only the race's host or an admin ends a race or hands over another player's chariots. A season race is ended by the season's host or an admin, even one another player hosts because the season's host had no fit chariot (20.2.1); that race's own host can't end it (ruling, 2026-12-18: it is played for money). An active player's go to a Steady bot, an absent player's to the race's walk-away choice, and the player can take them back. By the book, and in a season race unless an admin does it, only an absent player's can be handed over, to the closest book reading (11.3, 11.7).
- Preparation Points are secret until every faction has submitted; then all are revealed and rolled in faction order (yellow, red, blue, green, purple, black, brown, white): driver hits, team speed, endurance.
- Lap markers start at 3 eggs and 3 dolphins (3.7).

## Movement (5–6)

- Standing start (first turn, special rule after 6.9): the die comes off the written Turn Speed for that phase, not below zero. Straining is announced first, then the standing-start die, then the whip die.
- The car always ends directly behind the team: after a forward step in the square the team left; after a lane change or sideslip in the new lane's square behind the team (6.4.5). A lane change whose new car square does not exist (rearmost start box) is not possible.
- Blocked (6.7.1): the square ahead of the team holds a team or car. That also rules out both lane changes, which begin with that step forward.
- Sideslip (6.7.3) is allowed while blocked, and also when the chariot would be forced into a blocked position later in its move (ttt, 2026-12-17): no route of forward steps and lane changes, as the move would allow them, spends every MF left. A route that only works by braking doesn't count, so having to brake counts as being forced. Finishing spends the rest; a route that flips for certain (stopping on a wreck, or an exhausted team over a corner's safe speed, 8.4.1) doesn't count. Strain checks are taken as risks, not refusals, but a strain ban still rules a step out, and so does a corner the route itself would reach exhausted (the endurance its own earlier checks cost counts). Evasion MFs carried into the phase count toward its strain speed (6.5.1.1), not toward the MFs left to spend. Sideslips aren't part of the search. Applies by the book too. This replaces the "only if a chariot is in the preceding space" reading in [player-notes.md](player-notes.md).
- Sideslip target in a corner: the parallel square beside the team if there is one, else the furthest-forward square partially behind it.
- A chariot that cannot spend its remaining MFs (6.7.4) loses all remaining endurance, then takes an involuntary ram on its horses from the chariot ahead before its phase ends.
- Lane changes into the spina or outer wall (6.4.4) flip the chariot. Until flips exist (milestone 4) they are refused.

## Corners and endurance (6.5.1, 7, 8)

- Corner Strain Chart (7.3.2), from the printed board (ttt, 2026-12-14): rows are 3 dice minus the CDM (4 or less to 18 or more), columns are strain points (1 to 9+).
- A strain check is due when the team or car enters a corner square whose safe speed is below the MFs the chariot will use this phase (used plus remaining), and below any safe speed already checked this phase (7.2.1, 7.2.2). Strain points and endurance loss use the lowest safe speed entered (6.5.1.1).
- A committed path runs until a check gives anything but "no effect"; the player then plots the rest from the new position. Previews assume "no effect" and show the odds.
- Corner-strain horse injuries roll two dice on the 9.5 table with no car modifier. "Left outside" is horse 1, "right outside" horse 4.
- A double sideslip from lane 7 moves to lane 8, then flips against the wall (7.3.4).
- While straining is banned (J, SS, negative CDM), moves that would need a new strain check are refused. An exhausted chariot with CDM 0 or more may still take a corner too fast and flips (8.4.1); with a negative CDM the move is refused instead. Braking is never refused by the ban and never triggers a check, since it enters no square; a chariot that starts its move in a corner over the safe speed while barred brakes its MFs one endurance each (6.6.1) instead of being stuck (6.7.4), which applies only when it cannot brake them.
- Single jeopardy (7.2.1): once a corner strain check has been made, going on in that corner lane is legal until another check is due, also after a jostle or while straining is otherwise barred (ttt, 2026-12-12).
- An evade into a corner lane in the evader's own phase is strain-checked at once (9.3.1.2), but that check doesn't count as the lane's: going on in the lane is checked again as for any entry (7.2.1; ttt, 2026-12-18).
- Running out of endurance lowers both the permanent driver modifier and the CDM by one at once (8.4.4); the team loses one speed at the start of each later turn (8.4.3).
- Damaged wheels are checked at the start of a phase of 14 or more MFs (after the standing-start and whip dice) and with every corner strain check (7.4.1).

## Combat (9)

- Attacks are made between plotted steps: the path so far is committed, then the attack is announced. The defender answers before any die is rolled.
- Beside (9.2): the attacker's car square shares a span with the defender's team or car square in the next lane, and is parallel to it or partly ahead, never partly behind. On a straight that means directly abreast.
- Lash team (9.4.1): one die each plus CDM. Lash driver (9.4.2): two dice each for the factor, then two dice on the chart (ttt, 2026-12-09).
- Lash MF (9.4.1) land on the defender's next movement phase. If they have not moved yet this turn, that is this turn, on top of the Turn Speed already written, and it can push them over a corner's safe speed. If they have moved, it is next turn and they can write a lower speed to absorb it. Ways out mid-move: spend MFs on lane changes, brake (one endurance per MF, 6.6), or brake or evade when the attack is declared (ttt, 2026-12-09).
- Defensive brake (6.6.2) needs two endurance. Defensive evasion is a normal lane change (9.3.1). It is refused when the move to the inside is banned (7.3.3 S), or when it would take the chariot over a corner's safe speed while straining is barred or endurance is gone.
- Speed for a forced or defensive move to the inside (9.3.1.2, 9.4.3 S) is the MFs the chariot used in its last movement phase; during its own phase it is the current phase speed.
- Combat effects on the next movement phase (evasion cost, M and W losses, 9.6.3) lower the speed available, capped by the written Turn Speed. Lash gains are added on top. A forced gain is always taken. A gain the defender earned by holding off a lash is offered when it begins to move.
- Involuntary rams (9.6): when the forced chariot's car would enter an occupied square, its car rams whatever is there (9.6.2, with the CDM penalty). Otherwise its team ran into the other chariot, which counts as the other car ramming its horses (9.6.1, also used when team meets team). The forced chariot loses one speed next phase (9.6.3). A dead horse shields its side of the team from a forced ram too (9.5.2): the forced chariot stays put and no ram is made (ttt, 2026-12-15). A ram from the chariot ahead of a stuck chariot (6.7.4) carries no penalty. The book lets the defender pick the horse; that holds by the book, but in casual races (and seasons) every ram on the horses from ahead, including 12.4 falling wrecks, hits a random living horse (ttt, 2026-12-21; `Race.randomRamHorse`). A timed-out or bot defender by the book takes it on the outside horse.
- Wounds (9.4.3 W): the modifier drops once when half or more of the hit boxes are gone, and once more at one third or fewer left. The current modifier drops with it.
- Dead horses (9.5.2, 9.5.3): a death stops the chariot for the rest of its phase. Cutting free is rolled automatically at the start of the next movement phase. One dead horse is removed per success, and the next horse becomes the outside one. A forced brake (lash B) on a chariot held by a dead horse costs its two endurance without moving. A chariot that cuts its last horse free is out of the race; in the Advanced Game its car stays as a wreck. The rules stop at a third lost horse; when the last one dies, the team loses all the endurance it has left (ttt, 2026-12-15).
- Cut-free turn (9.5.2, 6.7.4): the chariot can't brake that turn, so MFs it can't spend are lost, with no endurance loss and no ram (ttt, 2026-12-14).
- Lash MFs after a horse injury (9.4.1, 9.5.1): an injury that cuts the Turn Speed discards any lash MFs owed in that phase (ttt, 2026-12-14).

## Race end (10)

- Half laps (10.1): each chariot counts the corners it enters in race order, alternating from turn 1. Turn 1 takes a dolphin and turn 2 an egg, so after five corners the dolphins are gone and one egg remains (10.2). Backing out of a corner and re-entering it does not count twice.
- A marker comes down only for the first chariot to reach that count.
- Finishing (10.2, 10.3): a chariot that has entered five corners finishes when its team leaves the back straight. That removes the last egg if it is still up, so the first finisher makes the current turn the final turn. Nothing else is needed: the corner after it is not taken, and no strain check is due on that step.
- MFs left are counted after paying for the crossing step. A defensive or forced move over the line finishes with 0 left.
- The race ends when the final turn ends, or when no chariot is still racing. Finishers are placed by MFs left, then by draw order in that turn (10.4, 10.5). Every other chariot is unplaced.
- Not in the book (ttt, 2026-12-22): chariots running at the end are ranked after the finishers by the fewest MFs they still needed to finish (`Race.unfinished`): the cheapest forward steps and lane changes (6.3, 6.4) on a clear track, the step over the line included, ignoring other chariots, wrecks, corner speeds, team speed and endurance, as the winner's count of MFs left does. Chariots needing the same MFs are tied and share a position (ttt, 2026-12-22); the inner lane is listed first, only so rows don't jump with each draw, and a tie isn't a lead change. Finishers' ties still go by draw order (10.5). Places during the race, the replay and the recap use the same ranking (`Track.finishMFs`, sent to the page with the track). The win odds keep `Track.progress`, which they were fitted to. It is for show and for records: official places, season points, experience and bets don't use it.

## Timeouts (11)

- By the book: a missed move goes straight ahead (11.3) and a missed Turn Speed repeats the last one written, capped by the maximum (11.7), even into a corner the chariot is barred from straining in.
- Other races: a missed Turn Speed for a chariot barred from straining whose team or car is in a corner is capped at the lowest safe speed under it (ttt, 2026-12-12).
- A race is over once nobody left can ever finish (ttt, 2026-12-15). A chariot still racing is out of it only when it can never move again:
  - its team is exhausted, and its horses, less fatigue, plus the driver's own modifier come to 0 or less (8.4.3; ttt, 2026-12-14);
  - it has a dead horse and its driver has no knife left (27.2.2; ttt, 2026-12-15);
  - it has a dead horse and no roll can cut it free, even a 1 for every live horse (9.5.3);
  - its highest possible Turn Speed is 0, it is owed no lash MFs, and it can't strain.
  A jostle wears off and rain can stop, so neither counts; mud does. A driver dragged behind a runaway team is out of it once the team has no speed left, or is shut in behind others that can never move. Runaway teams that block only each other, such as two meeting head-on, can never move either (ttt, 2026-12-18).
  A chariot that can still move keeps the race going, even if it isn't getting anywhere.
- A missed move forfeits the rest of that movement phase (11.3, 11.6). Weapons count as attacks, so none are thrown. Braking is allowed only when no step is open. With the way ahead blocked, it sideslips outside if it can, otherwise inside, and never back onto a square it has been on this phase (ttt, 2026-12-18). With voluntary straining (27.6), an S already written still counts; a missed Turn Speed writes none.
- The maximum for 11.7 is the most the player could have written when the orders were due.
- Abandoned (ttt): in a timed race, a player the race has waited on for 5 minutes (the default; see Admins in `prototype-plan.md`), including one marked away after two timeouts in a row, is taken to have left. Casual: the host's walk-away choice applies, as for a player who leaves (ruling, 2026-12-18): Hold speed, Coast or Retire as chosen; with Bot, the stand-in from their own Settings if it is a bot, otherwise Steady. By the book, the chariots miss every countdown (11.3, 11.7). Untimed races never abandon anyone.
- A missed Turn Speed after a written 0 repeats the 0 (11.7). A player who has left can't restart a stopped chariot, so a walk-away stand-in (Hold speed, or By the book) never stays at 0: it writes the most it can instead (ttt, 2026-12-17).
- Said away (ttt, 2026-12-22): a player may say they're away during a race and pick who drives, by the book or a bot (`Member.awayPick`, `Room.stepAway`). The pick is for that race only and drives until they're back, to the end of the race if need be. They are never abandoned, so the host's walk-away choice never applies, and their chariots can't be handed over. By the book there is no pick: every countdown is missed. As they may be gone for good, a By the book stand-in doesn't stay at 0, as for a leaver. If every player still racing is away, through this or timeouts, the race goes on at its normal pace: each turn waits about as long as the last takes to watch (`Room.resting`), and "I'm back" takes effect from the next turn. Once nobody is left who could come back, the race finishes at once. In a season's opening bets, a player away bets as one who ran out of time.

## Figure 8 track (28)

- Layout adapted from a reference board: two end turns like the oval, a 45° bend into each side of the crossing, and diagonal legs that share an 8×8 crossing. Bend squares were read off the reference image and are approximate. Bend safe speeds are the end turn's safe speed in that lane + 3 (ttt, 2026-12-11; analysis in issue #43).
- Lanes are numbered from the spina being raced round, so lane 1 becomes lane 8 halfway through the crossing. Every lane is the same length per lap. The start grid is the oval's: 16 boxes in Lane 1 down to 9 in Lane 8, as on the board (ttt, 2026-12-14).
- Neutral ground (house rule, ttt, 2026-12-22; `Track.isNeutral`, by the book too): the 64 shared squares have no inside or outside. The square the team lands on decides (`Track.cost(of:to:)`): a lane change onto one costs 1 MF either way instead of 2 inside (6.4). That covers evasion's cost (9.3.1.1) and a runaway's swerve, so the reachability map, bots and MFs to the finish (final order) follow it. The ban on moving inside (7.3.3 S) and a dazed driver's outside-first (27.2.1) don't apply there. Sideslips stay 3 MF (6.7.3), a strain result still slides outward, and lanes still renumber halfway.
- Only the two end turns count for laps (10.1). Bends need strain checks but drop no markers.
- The ribbon edges on the crossing legs are walls.
- Rear attack (28.1, 28.2): the attacker's car is on the square directly behind the defender's car, across the crossing. Ram only; the defender cannot brake and evades at −2, outside first, then inside. Where both ways cost the same, on neutral ground, the defender picks (`Race.evadeOptions`), and against a falling wreck there too; a bot or timeout that evades goes outside first. The defender picks a wheel or the driver for the damage; the default is the less damaged wheel. Hits on the driver roll no movement loss, unlike a lash wound (ttt, 2026-12-15). When both cars are hurt, the defender's damage comes first, as in a side ram.
- Front attack (28.3, 28.5): the attacker's car is on the square directly ahead of the defender's team. The attacker's car fills the square ahead, so the defender can't evade (6.7.1).
- Front ram, "chicken" (28.5; ttt, 2026-12-23; house rule in every Figure 8 race, by the book included). It replaces hold, brake and evade. Both drivers secretly pick stay, left or right (`Showdown.swift`):
  - Face to face, one's left is the other's right. Both stay, or one left and one right: a crash (3 of 9). Both left or both right: a miss (2 of 9). Otherwise one swerves alone (4 of 9).
  - Crash: the defender first, then the attacker, each takes a horse injury on a random living horse (critical horse hits apply) and wheel damage on a random wheel, both at +2 plus the other car's modifier. Then both check the spear.
  - Lone swerve: 4 strain points on the Corner Strain Chart at the CDM, and 4 endurance (or all it has left), with the usual wheel checks. S and SS go the way of the swerve. A flip is recorded as `swerve`. The other is unhurt. A driver barred from straining may still swerve.
  - No square changes: the swerve is aside and back, so all three picks are always open. A team held by a dead horse stays (9.5.2).
  - A timeout, an absent player and every stand-in stay. Bots stay by courage: Steady 40%, Veteran 50%, Daredevil 65%, Brawler 70%; Bold +25, Cautious −25.
  - The two pick on one shared clock; by the book there is none (11.5). The view says who has still to pick, never what was picked.
- Front lash: one die each plus CDM. A miss does nothing. A hit is not a strain; the defender then rolls 5d6 + CDM and flips unless it beats the MFs for this turn (the speed used if it has already moved, otherwise the written speed).
- Bolting (28.4): a runaway rolls a die each time its team enters the crossing's shared squares. On a 1 or 6 it turns 90° left or right onto the other leg on the same square, at no MF cost, and runs on that way, against the race direction if that is where it points. A wrong-way team counts no corners and takes no lap markers, however it is moved.
- A team that reaches the crossing while finishing its flipped chariot's move rolls at the start of its own next move, if it is still there.

## Advanced Game

- One switch, chosen by the host at creation. Rules join it as they are built; Race info lists what is in play.
- Critical hits (13.1) follow any W from a driver lash, including a forced brake that could not be taken.
- Pulled out of the car (13.1 rolls 2 and 12): 16.7 (ttt, 2026-12-17). No wreck falls; the team runs away as in 15 with the empty car still behind it and the dragged driver on the car. The car holds its square. A team rams the driver (16.5) from the square directly behind the car. Dragging damage and cutting free (16.2, 16.3) work as for any dragged driver; a driver who cuts free leaves the car with the team.
- The empty car checks corners like a chariot (7.2): the lowest safe speed entered and not yet checked, against the phase's speed, at CDM 0 (16.5's dragged-driver modifier). Ruling: only a flip counts, as there is no driver to jostle and the team ignores the rest (15.2.4); the worst check of the move is rolled once the move is over. A flip, or (ruling, by 16.6) running over a wreck, wrecks the car (12): it falls from the car's square, and a driver still tied stays dragged behind the team. A team that goes down with a dead horse (15.2.5) leaves the car where it stands as a wreck. A wreck that falls on the empty car rams the driver on it (16.5); with no driver on it, it does nothing. A team held by a dead horse when the driver is pulled out can't run, so the car falls as for any flip.
- Whip tangle (13.1 roll 12): a tie pulls nobody out. The attacker loses the whip either way.
- Surprise (13.1 roll 6): the repeat keeps the original lash factor less one and rolls the chart again. It costs no MF and can crit again.
- Eye wound (13.1 roll 5): the blind side is the side of the car the lash came from, fixed for the race.
- When the moving chariot flips in a ram, the rest of the ram is resolved first: the other car's damage and both spear slips. Then its team runs on and its phase ends (ttt, 2026-12-15).
- A wreck lands (12.2) just before the next roll that needs it, which is the next mover's start or the next turn's draw. Nothing can happen in between. The last mover's wrecks land in the turn just ended (12.1): turn-long bans still hold, and modifiers recover (7.3.5.4) only after they land.
- The wreck chart's squares forward are counted first, then the lane shift.
- Lane shifts on the wreck chart are the driver's left and right. On a track that loops the other way round, left and right swap with inside and outside.
- Running over a wreck (14.2): the endurance die is paid as far as the team can; the rest is added to the jump roll. 14.3 lists 11 as car damaged and 17 as a flip, so 12–16 are read as car damaged too.
- A wreck landing on a chariot rams its team or car (12.4) before anything else happens. The wreck rolls 2 dice with no modifier against a brake or evade. A chariot still on the wreck at the start of its move jumps it, not an older wreck or carcass under its other counter. If it dodged onto another wreck or carcass, it jumps that one, at its own modifier. If that flips it, no wheel check follows (7.4.1). On the team, the horse is picked as for any ram from ahead: by the book the defender picks, as the wreck falls from above; otherwise a random living horse (ttt, 2026-12-21).
- A jostle from running over a wreck (14.3) cuts the phase like a strain jostle: MFs over the new maximum are lost (7.3.5.3), also for a team that runs on after a flip later in the same move (ttt, 2026-12-18).
- A team that ends its move on a wreck square flips (14.2). One that skids or is forced sideways off the wreck jumps it at once instead, before any strain check for the square it moves into (ttt, 2026-12-18). A car passing over a wreck behind its team is not checked.
- Runaway teams (15) need nothing from their owner to move: the server runs them as soon as they are drawn, with no button and no timer, and the panel lists the rules they run by. The first time a team runs off, its rules stay up for 5 s by default. After that, replays give it at most 0.6 s (also a default) of the pause between moves, and back-to-back runaways barely pause (ttt, 2026-12-19). They run at team speed with no driver modifier. They go straight on and swerve to the outside first, then the inside, only round a chariot or wreck directly ahead.
- A runaway that can't swerve runs over a wreck (there is no car to flip), but stops behind a chariot.
- A team held by a dead horse doesn't run away; it leaves the race where it flipped.
- A runaway with no driver behind it takes no lap marker, can't start the final turn and leaves the track at the finish. A dragged driver killed on the step that takes his team over the finish, or into a corner, is gone first: he doesn't finish and takes no marker (ttt, 2026-12-15). The race ends when no chariot is racing and no dragged driver is left.
- Cutting loose (16.2) subtracts the driver's current modifier.
- 16.2 says the driver *can* attempt to cut free, so his owner chooses: cut free or hang on. Hanging on is final, as there is only the one try. Bots, timeouts and players marked away always try (ttt, 2026-12-20). In code: `Race.driverChoices` (set by rooms; off in the hot-seat demo and unit tests, which keep the automatic choice), `chooseCutLoose`, the `.cutLoose` bot decision and the `heldOn` event.
- A driver gets one try at cutting loose (16.2), after the phase his chariot flipped in. If he comes free, or the team didn't move after the flip, he takes no drag damage that phase. He comes free as many squares along the car's track from where it flipped as his adjusted roll, at most to where it is now; an evasion since the flip counts as a square of that track.
- A runaway team (15.2.5) defends at modifier 0 and may hold or evade, never brake, even in the turn its driver cut a horse free. Its owner chooses, as for any chariot.
- A runaway team with a dead horse becomes a wreck jumped at +3. A driver still tied to it comes free on foot in his square. The rule's "horse injuries to both teams" on such a jump is not modelled.
- A dragged driver doesn't block his square, so a team can come onto it to ram him (16.5).
- A chariot that leaves a wreck's square twice in one phase jumps it twice. Wrecks sharing a square, a horse carcass included, are jumped at the worst modifier among them (ttt, 2026-12-14).
- A driver on foot (17) moves at the end of each turn, from the turn after he came free, before the next turn's Turn Speeds. 17.2 says he moves "as he desires", so his owner plots the path (ttt, 2026-12-20): up to one square per two unmarked hit boxes, in any direction but never diagonally (forward, back, or sideways to a square beside), and standing still is allowed. Every owner sends theirs at once, on one timer (17.6); none moves until all are sent. Bots, timeouts and players marked away take the automatic run: sideways to the nearer wall, then forward along it. On the figure 8 he keeps to the same wall where the lane numbering flips. He goes past chariots and wrecks as if they weren't there.
- Climbing (17.3): each step from one wall square to the next along the same wall (Lane 1 or Lane 8, on the same hand) is one climb roll, even escapes. Once he moves along a wall he can't reverse while he stays in an edge lane; leaving it frees him to choose again.
- A chariot running down a driver on foot loses its die of MFs before its next step; the plotted path stops there. A runaway team that runs one down loses nothing.
- Optional rules (27) are picked by the host and only apply in the Advanced Game.
- First-turn acceleration (27.5) replaces the standing-start die on turn 1.
- Critical horse hits (27.4) follow rams on the team, including a falling wreck's. A roll of 12 kills the horse.
- A horse carcass (27.3) is left in the team's square when the dead horse is cut free. The cutting chariot never jumps it, because the jump is only made on entering a square.
- Strain on the order (27.6): the S is written with the Turn Speed, and the team strains as its move starts. The S is shown once that faction is drawn. If the whip, endurance or a dead horse rules out straining by then, the S lapses.
- Weather (27.7) is rolled as turn 1's draw is made, and again at each later draw that's due: every even turn while it rains, and at the leader's new lap after an initial 2. Only a chariot still in the race leads a lap: not a runaway, nor one that has flipped or left.
- Weather rolled at a draw applies at once, to Turn Speeds already written. Mud's −3 off corner safe speeds (27.9.3) can put a chariot already in a corner over the safe speed; it checks on its first step (race TZZ67F, turn 12).
- Corner strain result cards show the speed (Turn Speed, whip, lash and evasion MFs) against the corner speed after weather, and the row as roll + rain/mud + lopsided car − CDM. The plotting forecast and reachability odds count the weather and lopsided modifiers too.
- Rain turns to mud at a turn's draw once any chariot has entered three corners since the rain began and is back on a straight.
- Rain costs team speed 1 and mud 2, not both. In mud, the rain strain modifier gets +1 (light 4, normal 3, heavy 2).
- Skids (27.8.4) apply to the mover's own lane changes, not to evading or forced moves. A skid stops the plotted path. A skidding lane change is strain-checked once, after the skid, at the slowest corner square reached. The endurance for the lane change's own square is given back, and the skid's check charges its own (6.5.1.1). A wheel damaged by a wreck jumped on the step that brings a strain check is checked with it (7.4.1).
- In mud, a dragged driver takes a third of the die and a driver on foot moves one square per three hits, both rounded up.
- Detailed chariots (27.1): up to 32 points, and unspent points are lost. Every car is a normal car, since the chart has no car type. Nothing is rolled.
- Mixed blades with one regular and one long cost 4 + 6. Blades add to damage rolls from the attacker's wheel facing the target in side rams on the car or team. Rear rams get no blade bonus, and neither do team rams from the chariot ahead, head-on rams at the figure 8 crossing (28.5) or any ram from a falling wreck.
- A long whip adds 2 to the Lash Factor on lashes at the driver only. A grabbed long whip stays long.
- Long whip and the factor cap (ttt, 2026-12-18): cap first, then add 2. The Lash Factor from the two totals is clamped to −4…+5, the long whip adds 2, and the sum is clamped again at +5. A badly lost lash reads −2, not −4.
- Special weapons (27.2) are bought out of Detailed chariots' 32 points. Without Detailed chariots, only the small knife is in play.
- Dust and the spear reach a driver or team the thrower's car is beside, as for attacks. A knife reaches up to 3 squares plus the thrower's modifier, counted forward, back or sideways. On the figure 8, a crossing square counts as one patch of ground for that range.
- Table rolls are clamped to 2–12. Knife and spear results apply as listed whether the driver or the team was the target. The wounded horse is the one nearest the thrower.
- A driver thrown out by dust, or killed by a knife or spear, leaves the car with the team, so no wreck falls. A killed driver is cut loose at once.
- A dust sideslip (9–10) into an inner corner lane is strain-checked as a swerve is. A team held by a dead horse isn't moved.
- If that strain check throws the chariot back out into a ram, the ram is resolved first, with the chariot staying put (9.6.3). Then the rest of the push carries on from where it stands, with any strain check that brings, unless the ram wrecked it (ttt, 2026-12-15).
- The push ends at once if that strain check flips the chariot or kills one of its horses.
- Blinded (dust 11): the Turn Speed is half the team speed at the time, with no voluntary strain. The die to recover is rolled at the start of each later move.
- The spear check runs before a corner strain roll and after each ram the carrier is in.

## Stables (Campaign, 19–26)

Read from rules 20–26. Sesterces are a ledger.

- **20.1 Starting stable**: 10,000 sesterces and five chariots made as in the Basic Game, 4 Preparation Points each (3.6). A player may send their own builds; the default is driver +1, normal car, team +1, endurance +1.
- **20.1, 21.7 One record per chariot**: driver, team and car are never interchanged, so a stable entry keeps them together (ttt, 2026-12-13: no split; a split would need a cost and quality economy).
- **22.2 Injuries carry over and heal**: driver hits and horse damage stay after a race, then one point comes back to the driver and to each living horse. Every chariot in a stable that raced heals, benched ones too; in a season, every entrant's stable heals after each counted race, sat out or not. Dead horses don't heal.
- **Not in the book, ruled here**: 13.1 arm and eye wounds heal with the driver's last hit.
- **Modifier between races**: the losses for passing a hit threshold, a severe wound (13.1) and exhaustion (8.4.4) last the race. The stable keeps the driver's own modifier, and a driver who starts with carried hits past a threshold starts with that threshold's −1 (ttt, 2026-12-14).
- **22.3 Cars**: a car still running at the end (finished, still racing, or retired) is fully repaired; a car that flipped or was wrecked is lost and the entry can't race until a car is bought (21.6).
- **21.5 Killed drivers**: the entry can't race until a driver is bought. A team that lost a horse, dead or cut free, waits for a replacement horse (21.4) the same way.
- **22.4 Injured chariots**: a player may enter an injured chariot only if no fitter one can race, and then the least injured (driver hits plus horse damage).
- **Not in the book, ruled here**: spent endurance, fatigue, weather and dazes reset between races; a lost whip is replaced (there is no whip purchase).
- **23.1, 23.2 Experience**: first to fourth earn 14, 8, 4 or 1, plus the 6+ and 11+ square gap bonuses, for the driver and the team alike. The gap is in MFs to the next finisher. With no chariot left behind the bonuses apply. A chariot still short of the line counts as one square behind the last finisher's leftover MFs (not in the book).
- **23.2 example**: the book gives the team 20 where the driver gets 22 for the same win; read as a misprint, and both get 22.
- **23.4–23.6 Spending**: 25 driver points for +1 modifier (hits unchanged); 10 team points for +1 to one horse (none above 8 until all are 6, none above 10) or for two dice of endurance. Spent from the season (or standalone) stable page, never while the player is in a race.
- **21.4–21.6 Replacements**: a lost car 500 (same class); a killed or injured driver 1,500 / 2,500 / 4,000 for +0 / +1 / +2, hits rolled as at setup, the team loses a die of endurance; a dead horse 500–4,000 in steps of 500 on the New Horse Speed Chart, the team loses a die of endurance. Paid from that stable's purse, never overdrawn (21.3).
- **21.4.1 chart**: the column headed 4,500 sits between 3,000 and 4,000 and is read as 3,500.
- **21.4.2 Placing a new horse**: after a horse or a whole team is bought, its owner may move the team's horses to any places until that chariot's next race. The places are chosen after the roll, so the new horse's speed is known, as at the table. Each horse keeps its speed and injuries. Without a new horse the order is fixed, and horses never change teams (21.4, 21.7).
- **21.4 Whole teams**: a chariot's team can be replaced by four new horses at any time between races, each bought for 500–4,000 and rolled on the New Horse Speed Chart. The book gives a new team no endurance: it rolls one die on the middle row of the Team Endurance Chart (3.6.4), as for one Preparation Point. The old team leaves the stable and its team experience goes with it.
- **21.2 Loans**: between any two season players, racers or bettors, at terms they agree: the sum lent, the sum repaid (no less), and the race after which it is due. Offered by either side, accepted or declined by the other, made and repaid only between races. Money moves on acceptance, and the borrower may repay early. An offer lapses once its due race is opened or either side is bankrupt, and each player may have 20 open offers.
- **21.2 Default** (ttt, 2026-12-14): a loan falls due when its race finishes (or, if that race is void, when the next one is opened). A default is immediate disqualification, with no auction: the lender takes everything the borrower has, the borrower's other loans are lost, and the borrower races and bets no more and ranks below every other player.
- **Not in the book, ruled here**: a new driver starts with no experience; endurance never drops below 1 from replacements.
- **Races with stable chariots** give each player one team; a season race allows two (20.2.2, see Seasons).
- **One standalone stable per player**, for races outside a season; each season gives its entrants their own (see Seasons).
- **Guest to account** (ttt, 2026-12-13): signing in keeps the account's stables, seasons and money; each of the guest's (standalone, or per season) moves over only if the account has none there, otherwise it is dropped with the guest.

## Seasons (20)

- **20.2 Length**: ten races; the host may plan fewer. A race that is stopped, cancelled or ended by a server update is void: it isn't counted, writes nothing back to stables, and the season runs until the planned number have finished.
- **20.2.1 Sitting out** (ttt, 2026-12-15): an entrant with no chariot fit to race sits the race out. One who is busy in another race is still seated, and plays the season race in another tab. This replaces the old sit-out for busy entrants, which relied on the one-race limit.
- **Host who can't race** (ruling): a season's host who is bankrupt or has no chariot fit to race still opens each race; the first entrant who can race, in joining order, starts it.
- **Host who goes quiet** (ruling): ten minutes (the default) after a season race ends, finished or void, any entrant who isn't bankrupt may open the next one, racer or bettor. Before the first race it takes 24 hours, by default, from the season's creation, since the first race closes it to new players. Whoever opens the race hosts it; if they have no chariot fit to race, the first other entrant who can race does, the season's host last. A season race still in its lobby after ten minutes may be started by any racer in it. The season's host stays the same.
- **Bot rivals** (ttt, 2026-12-17: the host chooses how many, filling the lanes by default): bots join as entrants when the first race opens, up to eight racers in all, after everyone who joined with a stable. Each has five chariots built to its preset, 10,000 sesterces and a place in the standings, and can win the season. Seasons from before this keep none.
- **What bot rivals do between races** (ruling): as the next race opens they spend all their experience (driver +1, then +1 to the slowest horse, or endurance when no horse can rise). With fewer than three chariots fit to race they buy back lost ones, cheapest first: a car, a +0 driver, horses at 1,000 each. They keep 1,000 for the next stake, unless that leaves them nothing to race.
- **What bot rivals don't do** (ruling): run a season or its races, enter a second chariot, lend or borrow. A season whose last player deletes their account is over, whatever bots are left.
- **Handing a season over** (ruling): the host may pass hosting to any other player who isn't bankrupt, until the season is over. The new host isn't asked first.
- **Selling** (ttt, 2026-12-17: the book gives no prices, only 21.3's "sale of material", so half the purchase price): a season entrant may sell a whole chariot between races, never a horse or driver on its own, since 21.7 keeps a chariot's parts together. It fetches half of what its parts cost, rounded down to 100s: the price paid for any bought driver or horse, 500 for the car. Parts the stable started with are priced as the book sells them: a driver by modifier (21.5, below +0 as +0, above +2 as +2), a horse at the least spend on the New Horse Speed Chart (21.4.1) that could give its speed, 4,000 for one faster than the chart goes. A dead horse, killed driver or wrecked car fetches nothing. A stable keeps at least one chariot, and standalone stables can't sell. The sold chariot leaves the stable.
- **Bot rivals selling** (ruling): after buying back, a bot rival left with less than 1,000 sells chariots it can't race, dearest first, until it has 1,000.
- **Purchases** (ruling): a season stable can't be changed while one of the season's races is open, even by an entrant sitting it out, whose money may be staked (21.3).
- **20.2.2 Two chariots**: each entrant may race up to two stable chariots; second chariots take lanes only after every entrant has one, bot rivals included, so a full field leaves none. Bots from outside the season, with no stable or purse, fill the lanes left. Entrants are seated with their fittest chariot (22.4) and may change it or add a second before the start.
- **20.3 Advanced Game**: every season race uses the Advanced Game without optional rules, the host default turn timer (20 s), and a bot for anyone who leaves. An absent player's decisions time out to their chosen stand-in, and after 5 minutes, by default, a bot takes over (see Timeouts).
- **Joining**: entrants join while the season is forming; the first race starts it. Only its racers can join a season race; bettors, entrants sitting it out and everyone else watch.
- **No carry-over** (ttt, 2026-12-13): joining a season gives the entrant a fresh stable and 10,000 sesterces for that season alone (20.1). Season races enter and write back that stable only; the standalone stable and money are untouched, and a player can be in several seasons at once.
- **20.4 and standings**: the book pays nothing but bets and names the winner by fortune (26.5). Standings rank by sesterces, then by points (14, 8, 4 and 1 for first to fourth, the Experience Point Chart's place values, 23.1), then wins. Points stay as the tie-break now that bets move money.
- **21.1 Ledger**: sesterces are a ledger of typed transactions per player, tagged with the season (each season is its own purse) and with the stable when one is involved (starting money, bets, payouts, side bets, purchases, loans, skullduggery and security); the balance is their sum. Keyed by player so a bettor need not own a stable (spectator bets in an advanced betting module).
- **Signing in**: per season, a guest's money moves to the account unless the account already has some there; then the guest's is dropped, as with stables (ttt).

## Betting (26)

Season races only.

- **26.1 Who bets**: every player racing bets before the race: at least 100 on each of their chariots, in 100s, and the total on other chariots can't exceed the total on their own. Season entrants sitting the race out, and players who joined as bettors (26.5, with their own 10,000), may bet on any chariot but aren't waited for.
- **26.2 Secret, then revealed**: no one moves until every racer has bet; then all bets show and the odds are fixed. The timer allows three times the turn timer, at least a minute, by default: a racer who lets it run out stakes 100 on each of their chariots if they can afford it, nothing otherwise (ruling).
- **Bots bet** (ruling), and their money counts in the pool and the odds. A bot rival plays its season purse under the same rules as a player: it judges each chariot's chance from what anyone can see, backs its own with more the better that chance, and may put less on a favourite it likes better. In a lap window it bets again only where the fixed odds, and a pool that can pay them, beat the chance. It never sees sealed bets or plans. Each preset bets its own way: Steady stakes least and Daredevil most, Brawler backs only itself, and Veteran judges best. One sitting the race out doesn't bet. A bot from outside the season stakes a flat 1,000 on its chariot from no purse, and its winnings go nowhere.
- **26.3 During the race**: a window opens at the end of the game turn in which the leader completes lap one, and again for lap two, and stays open through the next game turn; the race doesn't wait (ruling). One round per window; on each chariot at most the bettor's pre-race bet on it, at the pre-race odds.
- **26.4.1 Shortfall**: payoffs come from all money bet; the player owed least, over all their winning bets, is cut first.
- **Money moves at the finish**: stakes and payoffs post to each player's season purse when the race finishes; a void race moves nothing (ruling). Purses are read when the race opens and checked against each bet (21.3).
- **26.5 Winning**: the richest player wins the season, bettors included.

- **26.4 Payout** (ttt, 2026-12-13): a winning bet pays odds × stake; the stake is not returned on top.
- **No bet on the winner** (ttt, 2026-12-13): the book's odds are undefined; nothing pays and the whole pool goes to the money-changers (26.4.2).
- **Extensible markets** (ttt, 2026-12-13): the book's win bets with rounded-down pool odds (26.2) are the first market. Every bet carries a bettor (player id, not necessarily racing), market, ordered selections, stake, timing and odds; markets price and settle behind one interface, so place, show, exacta, trifecta, exact odds or spectator bets can be added as an optional module.

### Side bets (26.1)

The book allows side bets "between themselves" and sets no terms; these are rulings.

- **Who**: any two of the race's season players, racers or bettors (26.5), bot rivals included.
- **Bot rivals' side bets** (ruling): bots answer between turns, so nobody can trade on a half-played one: at once while speeds are being written, otherwise as the next turn starts. They take an offer open to anyone only after it has stood into the next turn, so people get first refusal. They never bet against their own chariot, nor on a chariot beating one the offerer drives, nor after the leader completes lap two. Each risks at most 5 to 15% of its purse on them in a race. All but Steady may offer one a race, on their own chariot finishing ahead of another, to its driver if that is a person and otherwise to anyone; they withdraw it once they no longer like it.
- **What**: one chariot wins, or one chariot finishes ahead of another. A finisher beats a non-finisher; if neither finishes the bet is void and no money moves.
- **Terms**: the offerer sets both stakes, in 100s, at any ratio, to one player or to anyone in the race. The money at risk is held against the purse (21.3) from the offer until the finish.
- **When**: from the start (the field is known) until the finish, between turns too; the race never waits for an answer. An offer can be withdrawn or, when made to one player, declined; an offer nobody takes lapses at the finish. Once taken it can't be withdrawn (26.1). Each player may make up to 50 offers a race.
- **Settling**: at the finish the loser pays the winner the amount the loser risked, through the ledger; a void race moves nothing. Only the two players see a side bet; open offers show to everyone who could take them.

### Skullduggery and security (24, 25)

Season races only. Rulings where online play needs one:

- **When it's planned**: with the pre-race bets, in the same secret window and on the same timer (25.1). It is optional and nobody waits for it; a racer whose bets default on the timer plans nothing.
- **Who**: any season player, racer or bettor (26.5). Bot rivals plot too; bots from outside the season don't. A bettor can bribe a driver to slow down but not to spare them, having no chariot to spare (24.3.2.1).
- **Bot rivals** (ruling): one that would have 5,000 left after its bets plots in about one race in four, against a rival with at least an even share of the chances, picked at random by how likely it is to win: Brawler spends 1,000 on sabotage, Daredevil 500 or 1,000 on drugs, and Veteran 1,500 or 2,000 on a bribe to slow down, revealed from turn two once that rival is the likelier winner. Steady never plots. Steady and Veteran pay 200 for each kind of security when their own chariot is a favourite.
- **Sums**: in 100s. A bribe is at least 500, since nothing less can take (24.3.2); drugs at least 500 (24.4); sabotage at least 1,000 (24.5).
- **Security** is bought per type and covers all of the player's chariots in the race (25.2, 25.5).
- **Drugs and sabotage** resolve as soon as the bets are revealed, before anyone writes a Turn Speed: the book's "just before the first move" without stopping the race to ask. The drugger names the horse, or spreads the points round all four; the saboteur names the wheel. Both are chosen when planned.
- **Bribes** wait for their briber, who can reveal one at any moment in the race with a button; the race doesn't stop for it. An attack the bribed driver has announced on the briber and not yet resolved is cancelled (24.3.2.1). Not revealed by the finish, it is spent for nothing (24.3.2).
- **"The faction which bribed him"** is all of the briber's chariots in the race; any of them attacking the bribed driver, by lash, ram or weapon, calls the bribe off.
- **Drug injury** is part of the horse's damage in the race (a horse can collapse) and is taken off again when the stable is written back (24.4.3). A speed bribe ends with the race.
- **24.5.3 Sabotage damage** (ttt, 2026-12-14): it lasts the race; a car still running at the end is fully repaired, sabotage included (22.3).
- **Money**: everything planned is spent whatever happens (24.3.1, 25.4), posted to the ledger when the race finishes, like bets; a void race moves nothing.
