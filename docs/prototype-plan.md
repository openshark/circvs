# Prototype plan

Goal: a browser game that implements the rulebook's mechanics ([rules-summary.md](rules-summary.md)) exactly, on a board with the published board's geometry. Own name, art and UI text.

## Releases

- **Release 1: Basic Game, fully rules-conformant.** Rules 1–10 of the second edition, with the rulebook's tables as data.  Online play between machines.
- **Later:** Advanced Game (11–18), optional rules (27), Campaign (19–26), the figure-8 variant (28) and further tracks.

Release 1 is built so these are additions, not rewrites (see Extensibility).

## Stack

- **Swift 6.3**, Swift Package Manager, macOS host.
- **Vapor 4** (4.122.x) as the server. Vapor 5 is in beta; Vapor 4 is the stable target.
- **Browser client**: static HTML, an SVG board and plain JavaScript modules, served by Vapor from `Public/`. No front-end build step.
- **Tests**: Swift Testing.

## Architecture

One Swift package, three targets:

- `RaceEngine` (library): the whole rule set as pure Swift value types. `apply(_ action:, to state:) -> (State, [Event])`, seeded RNG, no Vapor import.
- `App` (Vapor executable): holds race state per game, validates and applies player actions, pushes updates to browsers over **WebSockets**. JSON via `Codable`.
- `Public/`: the client. Renders state, sends actions, never decides rule outcomes.

Server-authoritative, so hidden information (secret Turn Speeds, preparation allocations, later bets and skullduggery) stays on the server. Online and shared-screen play use the same code path.

## Rules conformance

- Every rulebook table (driver hits, team speed, endurance, corner strain, lash, horse injury, car damage, wheel damage, …) lives as a data file with its rule number, checked by tests against the printed values.
- A conformance test suite organised by rule number (6.4.5, 7.3.4, 9.3.2, …), using a scripted dice source to force each branch.
- Every rule needs a player decision at the exact moment the book gives it: defender choosing hold/brake/evade mid-move, announcing voluntary strain before moving, cutting a horse free. The engine models these as pending decisions, not auto-resolved defaults.
- `docs/rulings.md` records each place where the text is ambiguous and the reading we chose, so "conformant" is checkable.

## Gaps the rulebook leaves

1. **Track.** Not in the PDF. The oval's square counts and connections match the published board (from the owner's count); presentation is ours. See [rulings.md](rulings.md).
2. **Preparation Point Performance Chart** (rule 3.6). Not in the PDF; settled from the printed race log, see [rulings.md](rulings.md).

## Extensibility

- **Tracks as data**: a graph of squares with forward, inside and outside neighbours, corner flags, safe speed per lane, parallel-square markers, start and finish. Not a fixed lanes × length grid, so the figure-8 crossing and other layouts fit. A validator checks a track satisfies the rules' assumptions.
- **Rule set as configuration**: `RuleSet { advanced, optional: Set<OptionalRule>, campaign }`. Advanced and optional behaviour plugs into named hook points that Release 1 already has: chariot flip, end of turn, move start, attack resolution.
- **State shaped for later layers**: drivers, teams and cars are separate entities from day one (they split apart in the Advanced Game), and a race result is a value the Campaign can consume.

## Move input

Decision (2026-12-09, ttt): plot the move one square at a time, then commit.

- Click squares one at a time; only legal next squares are highlighted. Show MFs left, and lane-change and corner-strain costs, as the path grows. Clicking the last square undoes it. Commit when every MF is spent (6.2.2).
- Keyboard does the same: Up forward, Left/Right lane change, Backspace undo, Enter commit.
- Clicking a square further ahead fills in the cheapest legal path to it, then adjustable. No drag, no direction gadget.
- Attacks interrupt the path: beside a rival, Lash or Ram appears on that square. Choosing one sends the path so far; the server pauses for the defender to hold, brake or evade, then the attacker plots the rest.
- MF list (2026-12-30, ttt): the Move panel lists every MF the move has spent or lost, sent and plotted, and the list plus the MF left always equals the total. The engine books it in `MovementPhase.ledger` and `sources` (`MFLedger.swift`); anything new that changes `remaining` or the starting speed must be booked there too. A dashed line in the list, "The die is cast" with a bone die (2027-01-01, ttt), marks the point undo can't go past: `RaceView.finalSpends` counts the lines undo can't reach.
- Reachability map (2026-12-15, ttt): on by default and goes with undo, so off where the host turns undo off and by the book. Every square the rest of the move can reach is shaded, with strain and spend-all marks; hovering draws the cheapest route and its cost, clicking plots it. R or Settings hides it. Squares over the finish line are marked; a click further into the corner past it plots the crossing with the most MF left (`Race.route(to:)`), and the panel shows the MF to spare.
- The server decides legality and cost; the client only previews. A committed path is applied atomically, all or nothing.
- Confirmed by ttt over the alternatives (lane plan with auto-advance, drag, move menu).

## Tables and charts

Decision (2026-12-09, ttt): the engine does every lookup, so players see what a table means for them, in three tiers.

1. Always visible: a docked race-log panel for your chariot (Turn Speed, endurance, driver hits, wheel and horse damage, whip), plus a compact strip per rival.
2. In context: while plotting through a corner, strain risk shows on the path (strain points, flip chance) with the corner strain chart row highlighted. Attack, damage and wreck lookups appear as a result card with the roll and the row it hit. The card boxes each event with its consequences (`OPENERS` in `Public/js/events.js`), edged in the acting chariot's colour. Names are tags in the team colours over their own dice, an attack is named between the two rolls, the loser's dice are dimmed, and results are gold with ✓ or coral with ✗ from the side of the chariot named, never the attacker's (`toneOf`) (ttt, 2026-12-21).
3. On demand: a reference drawer with every table, readable and searchable.

Not doing for now: fixed chart positions on the board, or free-floating windows; add later if players ask.

## Dice

Decision (2026-12-09, ttt): bone dice with a 3D cube roll.

- Look: ivory dice with drilled pips. Original art, drawn as inline SVG.
- Motion: a CSS 3D cube turns to the server's value in about 560 ms, plus a short stagger per extra die. Then the total pops and the chart row it hit flashes. Clicking the card skips to the result.
- The client only plays back server rolls; the animation never picks a value. The server sends each event's dice faces (`eventDice`), so modified rolls show the faces plus the modifier.
- Each player picks, in Settings: style Bone, Enamel (the roller's faction colour) or Bronze (I–VI); roll Cube 3D, Tumble 2D (about 420 ms) or Off (openshark/circvs#4). Stored in `localStorage` until accounts can be claimed.
- Motion Low / High (openshark/circvs#55). Low: dice fade in over 120 ms and other animation is instant or a brief fade. The default follows `prefers-reduced-motion`; an explicit High overrides it.

## Sound

- Off by default; Settings > Sound has the switch and the volume, kept per browser.
- `Public/js/sound.js` synthesises every sound with Web Audio. No audio files, so no licences to track.
- `cues` maps race events to sounds: hooves, whip, ram, skid, crash and the crowd. The same events drive live play, playback and replays.
- The last 5 seconds (a site setting) of a turn timer tick while the race waits on this player.
- Dice clatter when a result card's dice roll; with Roll set to Off they are silent.
- Browsers start audio only after a click or key, so a replay opened from a link is silent until then.

## Counters

Decision (2026-12-09, ttt): top-down figures in faction colour (style A). Art in `Public/js/counters.js`.

- Car (2026-12-15, ttt): the body shows the type: small rounded shell (light), D shape (normal), D shape with a bronze rim and wider wheels (heavy). The faction emblem fills it and stays upright round the track. Scythe blades are spikes on the wheels.
- Team: four grey horses (clear of team brown) with a faction yoke; a faster horse is drawn bigger, a horse cut free leaves a gap. A number shows team speed, its frame the starting quality: circle slow, box average, double box fast.
- Red means hurt or lost, so a fresh chariot stays plain: a dot per hit on a horse or behind the car for the driver, a cross on a dead horse, the lost part of a wheel, a crossed-out whip, reduced team speed, and the driver modifier once it drops. An endurance gauge appears at half.
- The chariots table marks every driver's whip before the modifier: a grey whip in a grey box (regular), a gold, longer whip in a gold box (long), or a red crossed-out whip (none, from the start or lost). The board counter only marks a missing whip.
- In the chariots table a finisher has a laurel-green row with a gold wreath beside its place; a chariot that is out is greyed (ttt, 2026-12-31). The gold row is only for whoever is moving.
- The rules page has the key ("Reading the counters"), drawn with the same art; keep it in step with `counters.js`.
- Numbers hide when a square is under 15 screen pixels (a phone showing the whole board) and return on zooming in.
- Hovering a chariot shows its full race log; phones have the Chariots tab instead.
- Team speeds (chariots table, race log) and the "/ max" beside a Turn Speed are underlined: hover, click or tap shows how the number adds up (`Public/js/speedtip.js`). An open tip follows its number through redraws. The browser's own `title` tooltip was too slow to find and absent on touch, so don't hang underlined detail on it.
- Eggs and dolphins on stands along the spina.
- Each counter fills one square and turns to face from car to team, so it follows the corners.
- Wrecks keep their car's type and dead horses their team art; both are in the rules key.
- `Public/js/figures.js` draws the rules figures from the board's counters, over `Public/img/arena-sand.webp`.
- Replay bar: move steps (◀ ▶), game-turn jumps (⏪ ⏩, Shift+arrows) that land on the end of a turn, ⏮ / ⏭ (Home / End; ⏭ shows the final board without opening the results). Play holds an extra ~2 s at 1× (2 s ÷ √speed) at the end of each game turn.
- Whose turn it is: a bright gold halo with a wide amber glow pulses under the active chariot (the mover, or a defender who must answer), in live play, replays and rewind. It lies under every chariot, and redraws don't restart the pulse. Steady under low motion; Settings, Show whose turn it is, hides it (per browser, default on).
- Attacks: while one is being settled (live, and in playback of other chariots' turns), the attacker gets a gold halo and the defender a red one, out of step, whatever the turn halo setting says. Highlights playback adds a stop on each attack once settled; Step by step adds one at the declaration. Settings, Zoom in on attacks (per browser, default on), closes in on both chariots and goes back to the whole track after, unless the player holds the view.
- Runaway teams: the server moves them as soon as they are drawn, like a bot. The panel lists the rules they run by, held for 5 s the first time each team runs off, then at most 0.6 s a move. Pacing is in `Public/js/main.js`.
- Weather: `Race.conditions()` feeds the start banner (once per race and weather per browser), the weather board on the spina (a strip over the board on phones), the status-line badge, Conditions now in Race info, the race log rows and the tooltips (`Public/js/conditions.js`). Mud lowers the corner labels, and the track is tinted in the wet.
- Corner strain cards read `StrainDetail` on the `cornerStrain` event: the speed and its parts, the corner speed after weather, and what was added to the roll. What was added to the roll is the first line of the open chart ("14 −1 CDM = 13"). Races logged before `StrainDetail` get the CDM from the table snapshots (`withCdm`).
- Roll modifiers (ttt, 2026-12-21): a result card shows only the total beside the dice. The parts are the first line of the roll's chart, or of a Modifiers fold when it has none, so Expand charts in results opens them too (`modifierTerms` in `Public/js/events.js`). The parts are worked out in the browser from the attack and the cars. The hit row or cell of a chart is red when the result line is. `horseInjured` carries `left`, the horse's health after; older races get it from the table snapshots in replays (`withHealth`).
- Replay and rewind panel (ttt, 2026-12-21): every move shows Turn Speed written, max and driven, then place, lane, corner, braking and endurance (`Public/js/movecard.js`). The max comes from the table snapshots, so races without them show none of it. No corner line in races with weather: the log doesn't say how wet it was at each move.
- Pause: the browser's replay and the end-of-turn countdown freeze with the server's timers.
- Solo races (ttt, 2026-12-24): `RoomView.solo` tells the page that nothing is timed. The end-of-turn frame then has no countdown, and with the player's chariot out the pane offers Next turn and Play to the finish (`POST /api/rooms/CODE/next`). The rules are in `rulings.md`.
- Undo and mulligans (ttt, 2026-12-24, openshark/circvs#349): `Room.undoable` is a stack of the mover's decisions, each with a `RaceCheckpoint` from just before it. A checkpoint is the race without its logs, plus their lengths. Most races keep only the plain steps of the current move. A solo race keeps every decision, saved with it, and marks one `final` once anything rolled or anyone else acted. `POST /api/rooms/CODE/undo` takes back a plain one; `POST /api/rooms/CODE/mulligan` a final one, and reseeds the dice. `RoomView.mulligan` is the final decision next in line and `mulligans` how many were taken; when that goes up, the page drops what it remembered (`startOver` in `main.js`). A finished race with a mulligan writes no `race_results` rows, which history and the leaderboard read, and `races.mulligan` keeps it out of recent results. `ProfileStats.uncounted` still tells the lobby the player has raced, so it hides the "New here?" offer.
- Away (ttt, 2026-12-22): "Step away…" sits at the foot of the decision pane (`Public/js/presence.js`) and opens the driver picker. "I'm back" shows at the top of the pane instead, on the other side, so a double tap can't toggle it (ttt, 2026-12-22). The pick is kept apart from the Settings choice (`onTimeout`), which the page keeps in step with Settings. The chariots table and Race info tag players away, left or abandoned with who drives.
- Each player can switch to Chits in Settings: faction discs with an upright emblem and a notch for heading (openshark/circvs#6).

## Phones

iPhone Safari and Chrome, both ways up. Audit and what's left: [mobile-audit.md](mobile-audit.md).

- The view belongs to the player once they pinch, drag or use + and −. Only Fit, `0` or a double-tap hands it back. Until then the board may slide to keep the mover in sight but never changes the zoom, the walkthrough included.
- The view survives a reload for the same race and tab, because iOS drops background tabs and loads them again.
- Not held: the board closes in on the player's own move, or on the chariots when the player has to defend. The walkthrough still shows the whole track first, then closes in for an example.
- The zoomed view takes the shape of the board area, not of the track, so an upright phone uses its height.
- Upright: board, tabs, then one panel. On its side: board at full height, a column beside it. Before the race there is no board and the page scrolls as one.
- Text is at least 13px, fields at least 16px (smaller ones make iOS zoom the page), buttons at least 40px.
- A phone is the same query in `style.css` and `zoom.js`.

## Track art and emblems

Decision (2026-12-15, ttt): the **Realistic** arena is the default board, replacing Sunlit sand (2026-12-09), with faction emblems.

- Raked sand lanes, marble spina with turning posts in the rounded ends, a mid-wall obelisk and statues on columns, a low stone wall round the course, and stone seating tiers that follow its outline. The start boxes are a walled yard cut into the stands. Original art.
- Each faction has an emblem (yellow sun, red flame, blue wave, green laurel, purple grapes, black crescent, brown horns, white star), so factions stay distinct without colour. It appears on the car counter and on every faction swatch (`Public/js/emblems.js`).
- Realistic (`Public/js/realtrack.js`): an aerial view with worn sand, wheel ruts, stone stands, pools on the oval's spina, and shadows. It is painted in the browser into one image under the squares, so the grid, numbers and highlights stay crisp on top.
- The crowd (ttt, 2026-12-22, replacing empty stands): each block between two stairs backs one team in the race, about 72% in its colour, dressed for its theme (`Public/js/fans.js`, one entry per theme). Teams take turns round the arena. Before the race starts, all eight colours turn out in plain clothes. `Public/js/crowd.js` places the people. The Realistic arena paints them into its image; the flat arenas draw shoulders and heads as strokes. They don't move, but their mood follows the race (ttt, 2026-12-22): from the first corner entered, the leader's fans wave arms and flags, and last place's sit in shadow with those of teams that are out. That is a light layer over the crowd (`setMood`), in step with the chariots table, replays included. The seats beside the start boxes stay empty for the lane names.
- The home and about pages and the winner scene use stills painted by the same code (`Public/img/arena-*.webp`), with live chariot art on top. The winner scene stays flat for a player on a flat arena.
- Each player can switch to Sunlit sand or Evening arena in Settings (openshark/circvs#13). New track layouts are a separate item (Release plan, Later).

## Team logos

Every player has a round logo beside their name: an uploaded picture, their Google picture, a Gravatar, or a generated emblem (the default). A stable can have its own, used in its races and standings. The server copies pictures, so other players' browsers never contact Google or Gravatar, and a Gravatar email is not stored.

**Team themes** (design: [team-themes.md](team-themes.md); built: bots, and players choosing a preset; backlog: the theme builder). `Public/data/themes.json` holds the presets; `Themes` loads it at start-up, and a missing or incomplete file stops the server. `Themes.pick` draws a theme no other team in the race has, then a type leaning its way, then a name for that type. For a type the host chose, it draws the theme by fit instead. `Emblem` draws each theme's charge and field, served at `/api/logos/theme:<id>`; a themed player with no picture gets it in place of a generated emblem. The theme file can't name a charge that isn't drawn. Sheet: `docs/arena/theme-emblems.png`. The bot's name is stored with its asterisk, and `Theme.requireUnmarked` refuses one at the start of a player's, stable's or chariot's name. `Member.theme` carries the theme's ID and title, and `players.theme` keeps a season bot's. Bot themes are always on. A player's race defaults, guests included, are `players.theme` (`PUT /api/me/theme`) and `players.chariot_name` (`PUT /api/me/chariot-name`), set under Race defaults in the player menu or from the setup screen. The name goes to the first unnamed chariot of a new race or stable, and the theme names the rest. For the theme, a new race's member starts with it and can change it until the race starts (`POST /api/rooms/:code/theme`). `stables.theme` overrides it for a stable: null follows the default, `none` is no theme. Season races always use the stable's. `race_results.theme` records it. `Public/js/themes.js` has the shared picker and the 🎲 pool. `Public/js/botcard.js` draws the theme names and the bot card, which reads the motto from the theme file.

**Bot icon standard.** Every bot icon, including any added later:

1. **Frame says bot.** An iron cog rim with 12 teeth around a dark slate disc, the same on every bot. Player emblems have a smooth bronze ring and pictures are cropped round, so nothing a player can pick has teeth.
2. **Symbol says strategy.** One symbol per bot kind for what it does on the track, never reused for another kind or as a player's emblem charge.
3. **Colour says role.** Each preset has its own symbol colour. Stand-ins with no strategy of their own are grey. Colour is never the only difference.
4. **Reads at 20 px.** One bold shape inside a circle of radius 17 in the 64-unit box, strokes of 3.5 or more, no letters.
5. **Same everywhere.** A preset keeps one icon in every race, with its name and strategy as the tooltip. When a bot takes over a player's chariots, the player's logo stays and the bot's icon sits on its corner. A themed bot shows its theme's emblem with its own icon on the corner in the same way.

| Bot | Symbol | Strategy |
|---|---|---|
| Steady | Shield | Stays 2 under safe speeds, extra careful in the wet, no attacks before its last two moves |
| Brawler | Crossed swords | Attacks anyone it draws level with |
| Veteran | Three stripes | Pushes corners, picks its attacks |
| Daredevil | Bolt | Flat out, biggest corner risks, ignores the weather |
| Holding speed | Two level bars | Repeats its last speed |
| Coasting | Shrinking bars | Slows each turn |
| By the book | Open book | Misses every countdown |

Drawn in `Sources/App/Players/Emblem.swift` (`BotIcon`); a new `BotKind` doesn't compile without one. Sheet: `docs/arena/bot-icons.png`.

## Players and accounts

Decision (2026-12-09, ttt): guest-first accounts that can be claimed later. Getting into a race fast matters now; persistent player data matters later (campaigns, stats, leagues, rewards).

- A visitor's first action (creating or joining a race, renaming, opening the demo, signing in) creates an anonymous `Player` and keeps its secret token in a long-lived cookie. Pick a display name, join from a link, no signup.
- Looking creates nothing: a `GET` without a cookie is answered as "Guest", whose all-zero ID is never saved. So crawlers and link previews leave no players behind.
- The guest is a real Postgres row (Fly Postgres, as in guts2). Race results are recorded against the player ID from day one.
- A guest attaches Google, Apple or a passkey (email later) to the same `Player`, losing nothing; signing in on another device merges into it.
- Identity is separate from the player: a `Player` has many `Identities` (guest token, Google, Apple). Campaign, faction and stats data belong to `Player` only, so adding a login method never touches game data.
- Accepted risk: a guest who clears cookies loses their history until they claim an account.
- Passkeys (issues 39 and 40): the player menu adds a passkey to the current player, or signs in with one. Credentials live in `passkeys`; the relying party is the host in `PUBLIC_ORIGIN` (the page's own host in development), so a passkey made on localhost doesn't work on circvs.openshark.com. Signing in on a device whose guest has no login moves that guest's finished races to the account and removes the guest; a guest in a live race must finish or leave it first, because live race state names players by ID. Sign-out needs a login.
- Profile (issue 41): finished races write one `race_results` row per chariot; the home page shows races, wins, average best finish and most-raced theme (ttt, 2026-12-31; it was the faction, but colours are dealt at random). A race counts once per theme, and results without one are left out.
- Results (championship prerequisite): each `race_results` row names its entrant (the player's ID, or `bot:<preset>` so a preset adds up across races; bots have no player ID), how the chariot's race ended (finished, retired, driver killed, flipped, wrecked, running), half laps begun, and the chariot as it ended plus attacks made and received (`state`, JSON). `races.entrants` parallels `races.players`; `races.winner_entrant` names the winner. Profile stats count only the player's own rows. For a chariot running at the end, `mf_to_finish` is the fewest MFs it still needed, and `final_order` its position after the finishers (a finisher's equals `place`); both are empty for a chariot that went out and for races before 2026-12-22.
- Records by build (ttt, 2026-12-17: record-keeping first): rows also keep the build code and preparation, track, ruleset, by-the-book, season, bot preset, end time and the player's money from the race (docs/build-codes.md). `/leaderboard` (`GET /api/leaderboard?build=`) is one table of signed-in players and bot presets: races, wins, losses, win % and money, filtered by build; a guest sees their own row. Tabs, ranking thresholds and per-build profile stats wait until there is data to look at.
- Race history (ttt, 2026-12-20): `/history` (`GET /api/me/history`) is the player's own record, opened from the home page's History card and the player menu. The server sends every finished race of the player (their chariots with place, fate, theme and build, the field size, winner, turns, season and race number, season net, and their tote and side bets) plus the seasons they entered with their standing. The page works out the tiles (races, won–lost, win rate, top three, average finish, streaks, chariots home, money and betting) and the breakdowns by track, rules, casual or season, theme and build in the browser, so its filters apply to all of them. The theme table replaced one by faction (ttt, 2026-12-31), puts races without a theme under "No theme", and stays away until a theme has been raced. Log rows link to Results, the replay, the season and the leaderboard filtered by build (`/leaderboard?build=`). Guests see their own history; it moves with them when they sign in. Public profiles for other players come later.
- Google (ttt, 2026-12-10: before Apple): Google Identity Services button; the server verifies the ID token for `GOOGLE_CLIENT_ID` and stores an `Identity` of kind `google`. A known Google account signs in to its player, a new one attaches to the current player. Hidden when `GOOGLE_CLIENT_ID` is unset. Any Google account can sign in: the OAuth app's Audience in Google Cloud is External and In production, and the server sets no limit of its own.
- Apple (issue 39): same rules as Google, and hidden unless all four `APPLE_` settings are there (Deploy, below).
  - The button goes to `/api/apple/start`, which sends the browser to Apple. Apple posts back to `/api/apple/callback`, then `/api/apple/finish` does the sign-in and returns to the page the player was on.
  - The callback is a cross-site POST, so the `SameSite=Lax` guest cookie isn't on it. It only parks Apple's code under the one-use `state`; `finish` is a same-site GET with the cookie and must come from the guest who started.
  - The server signs an ES256 client secret, trades the code for an ID token, and checks its signature, issuer, audience, expiry and nonce. The `Identity` of kind `apple` is keyed by Apple's `sub`.
  - `identities.email` (often a private relay address) and `identities.name` are kept for Apple logins. Apple sends the name only with the first approval. Neither is shown to anyone.
  - Sign-ins under way live in memory for 15 minutes, so a deploy in the middle means trying again.
- Deleting (`AccountDeletion`, `DELETE /api/me`, player menu): removes the logins, passkeys, guest tokens, logo and stables, and leaves the `players` row nameless, because other players' results, standings and loans point at its ID. The name also comes out of ended races' saved snapshots, where members, bettors and pauses repeat it. Refused while a race of theirs is live. They leave unfinished seasons; the purse in a running one stays, so loans can still be collected from it. `/privacy` describes this: change the two together. `/tos` holds the terms of service: update it, and its date, when what admins can do, betting or the beta status changes.
- **Admins** (ttt, 2026-12-19): players are `regular` or `admin` (`players.role`), and the role alone decides, for a player with a login: a guest is never an admin. `Admins.isAdmin` is the one rule. Admins can end any race, hand over its chariots and open `/admin`, linked from their player menu; everyone else gets a 403 from `/api/admin`.
  - Anyone at openshark.com starts as an admin: adding a Google or Apple login whose email the provider marks verified at exactly `ADMIN_EMAIL_DOMAIN` (default `openshark.com`; empty turns this off) gives the role. For Google, the account must also belong to that domain's Google Workspace (the token's `hd`): a personal Google account can keep an address there after its owner has lost the mailbox. Only a new login does, and only the player's first at that domain, so a later demotion sticks. `SeedDomainAdmins` gave the role once to the players the domain already made admins.
  - Only the domain is kept, in `identities.verified_domain`, replaced at every sign-in. A passkey proves no domain, but a player with only a passkey can be given the role.
  - The Users tab lists players with a login, guests or both, 50 to a page, with a name search. Manage opens one player: logins, devices signed in, live races, open seasons and stables. Nothing records when a player was last seen, only when a device signed in and a passkey was last used.
  - From there an admin can give and take the role, rename (the usual name rules), remove a login, sign the player out on every device, and delete them (`AccountDeletion`, as from their own menu; the admin types the name). The server refuses: changing your own role or deleting yourself; demoting or deleting the last admin, from the player menu too; removing anyone's last login; signing out a guest, who could never come back; deleting a player in a live race.
  - Recovery links (ttt, 2026-12-19; circvs has no passwords to reset): for a player who lost their login, Manage makes a one-time link, shown once. The admin checks who is asking and sends it; circvs sends nothing. `recovery_links` keeps only the token's SHA-256. A link lasts 24 hours, a new one cancels the last, and an admin can cancel an open one. Not for guests or for yourself.
    - The link is `/recover#<token>`: what follows the # never reaches the server, its log or a link preview. The page names the player and asks before it spends the link (`POST /api/recover`), signs the browser in like a passkey does, then offers a passkey, Google or Apple. Both calls count as sign-ins for the rate limit.
    - "Remove their old passkeys" waits until the player has another login: at once with Google or Apple, otherwise when they add one. Removing them sooner could leave a player with no login. It signs no device out; that is its own button.
  - Signing out deletes the player's guest tokens and closes their live sockets; the pages reconnect as a visitor.
  - Admin action log (ttt, 2026-12-20, for beta): every admin action is a row in `admin_actions` (`AdminAction`): when, the admin's ID, the kind, the player's ID, the race and a short detail. That covers role changes, renames, sign out everywhere, recovery links made, cancelled and used, logins removed, deletions, races ended, paused and resumed from `/admin` or the race page, chariots an admin hands over in a race they don't host, each setting changed (old and new values), and test alerts. The **Log** tab of `/admin` lists it newest first, 50 at a time, filtered by Players, Races or Settings, or by one player from their Manage card. Players are named as they are now when the log is read, so a deleted one shows as "Deleted player"; deleting a player also clears the old and new names from their rename rows. Rows are kept with no expiry. The server log still gets a line per action, by name except for a deletion. Recording never fails the action: if the insert fails, the server log says so.
  - The first admin signs in with an email at the domain. Without one, set `role` to `admin` on their `players` row, and give them a login.
- **Site settings** (ttt, 2026-12-19): the Settings tab holds every adjustable delay. `Setting.all` (`SiteSettings.swift`) is the one table: key, label, help, unit, default, range and scope. Changed values are rows in `site_settings`; a reset deletes the row. The server reads them on every decision, so a change counts at once, in races under way too; a race keeps the turn timer and end-of-turn pause it was made with. Browsers read `GET /api/settings` as the page loads (`site.js`). Rules pages quote the values in force through `sitevalues.js` (`<span data-site="abandonAfter" data-unit="minute">`), so give a new quoted time one of those rather than a plain number. Not here: dice and zoom animation, abuse limits, sign-in expiry and memory pruning.
- Email sign-in: later; it waits on a sending service.

## Deploy (Fly.io)

Modeled on guts2's working setup (`openshark/guts2`: `fly.toml`, `Dockerfile`, `scripts/deploy-demo.sh`, `docs/DEMO_DEPLOY.md`).

- **Image**: Vapor's two-stage Dockerfile. Build on `swift:6.3-noble`, release build with `--static-swift-stdlib` and jemalloc, run on `ubuntu:noble` as a non-root user, port 8080, `Public/` copied read-only. The build step copies in only `Package.*`, `Sources/` and `Tests/`, so a change to the pages or `VERSION` doesn't recompile, and its `.build` is a BuildKit cache mount, so an app change rebuilds in about a minute when the builder keeps its cache (a cold build is about 7 minutes).
- **fly.toml**: one always-on machine (`auto_stop_machines = 'off'`, `min_machines_running = 1`), because live races and WebSockets are held in one process. `/health` check. At least 512 MB: guts2 was OOM-killed at 256 MB.
- **Deploy**: `scripts/deploy.sh` wrapping `fly deploy --remote-only` with the same sanity checks. Builds run on Fly's builders, so no local Docker images fill the main drive.
- **Check**: `scripts/smoke.sh` runs after each deploy, and by hand at any time (`SITE=` for another address). It waits for the new build on `/health`, then checks the main pages, the database through `/api/health`, the security headers and the move from circvs.fly.dev. `/health` leaves the database out on purpose: Fly takes a machine that fails it out of service, and there is only one.
- **Errors**: the Errors tab of `/admin` lists what was logged as an error since the last start: failed requests, failed saves and errors from players' browsers (`RecentErrors`). It is in memory, so a deploy clears it; `fly logs` has the full text. An outside check on `/health` tells when the site can't be reached at all.
- **Alerts** (ttt, 2026-12-20): with the Fly secret `ALERT_URL` set, the server sends its owner a message for each server error (`Alerts`), at most one every 10 minutes: the first goes at once, and the ones after it go together at the end of the 10 minutes, as a count and the latest. Errors from players' browsers are left out: they stay on the Errors tab. It also sends one each time it starts. `server_runs` records each start and each clean stop, so a start after a run that never stopped cleanly (a crash, out of memory, a failed machine) is sent as a problem, and a start after a deploy as a quiet note. `ALERT_URL` is an ntfy topic (`https://ntfy.sh/<long random name>`: anyone who knows the name can read it, so make it long), or a Discord or Slack webhook; the address picks the format. `ALERT_EMAIL` has ntfy copy each alert to that address. The Errors tab says where alerts go and has *Send a test alert*. A failed send is logged as a warning, never an error, so it can't set off another alert. Fly also emails the org's address when the machine runs out of memory, and the UptimeRobot monitor covers the site not answering at all.
- **State**: races run in memory and are written behind to the `saved_races` table after every change (room or demo snapshot: race, dice and lobby state). Startup restores them, so a deploy or restart resumes races in progress. On a stop, `CleanStop` first closes the live connections, which pages reopen by themselves, and writes the last saves; `kill_timeout` in `fly.toml` leaves room for that.
- **CI**: the GitHub tests run on every pull request into `main` and on every commit that lands there (`test.yml`); a new push to a PR cancels its running tests. A PR can't merge until its `test` check passes: the "Protect main" ruleset requires it (ttt, 2026-12-20). Admins can bypass it, for emergencies. Pull requests are still tested locally with `swift test` before they open, and say so. `scripts/deploy.sh` also runs the GitHub tests (`scripts/ci.sh`) on the exact commit and deploys only if they pass; a commit that already passed isn't run again. `--skip-ci` skips them, for emergencies. The GitHub run caches the compiled dependencies (`.build`, keyed on `Package.resolved` and `Package.swift`) and builds the race engine with `-O` (`FAST_ENGINE=1`, as `make test` does), which takes the tests from about 4 minutes to under 30 seconds.
- **Account**: flyctl is installed on this Mac but not logged in. The Fly account needs a card on file, or trial mode stops machines after 5 minutes (guts2 hit this).
- App `circvs` in region `sjc`. First deploy happens at milestone 7 (online play).
- **Database**: Fly Postgres (ttt, 2026-12-09), attached as the `DATABASE_URL` secret. Without it the app refuses to start in production, and elsewhere uses SQLite at `SQLITE_PATH`, or `circvs.sqlite` in the working directory locally. Tests use in-memory SQLite. `SpendLockTests` needs Postgres: CI starts one, and locally they are skipped unless `TEST_DATABASE_URL` names one.
- **Backups**: Fly snapshots the database volume daily and keeps five days. [Restoring the database](restore.md) has the steps.
- **Spending**: whatever checks a purse and then spends it runs inside `Ledger.locking`, which holds the players' rows, so two requests at once can't overdraw a purse or buy the same thing twice.

### Releases

`VERSION` holds the release as plain `X.Y.Z` (ttt, 2026-12-17): 0.1.x is the alpha, 0.2.x the beta, 1.x the release. Add one to the last number for each release. `scripts/deploy.sh` adds the commit it builds, `-dirty` with uncommitted changes. Both show in `/health`, `/api/version`, the home page footer and the News page. A plain `fly deploy` reports the commit as `dev`.

To cut a release:

1. Before building anything, ask ttt to check the known issues list in `Public/feedback.html` (`/feedback`), and wait for the answer. ttt keeps it by hand (ttt, 2026-12-23): show what it says now, and point out anything the release fixes or adds.
2. Set the new number in `VERSION`.
3. Add an entry at the top of the list in `Public/news.html`, with the same number, the release date and a one-sentence `teaser`, which the home page's What's new strip shows. A test fails if the newest entry and `VERSION` differ.
4. Check that `Public/rulings.html` lists every ruling and house option added since the last release (compare `docs/rulings.md`), and mention new ones in the News entry.
5. Suggest which of the release's features merit a screenshot, usually none to two, and ask ttt yes or no for each. Take the ones ttt wants and link them from their News lines ([Screenshots](#screenshots)).
6. Merge to `main`, then deploy with `scripts/deploy.sh`, which waits for the GitHub tests first and checks the live site after.
7. Tag the deployed commit: `git tag "v$(cat VERSION)" && git push origin "v$(cat VERSION)"`.

The What's new strip is a general slot (`Public/js/slot.js`): its height is fixed for each layout, so it can carry something else, such as a featured race, without moving the cards below.

Make every deploy that changes the site a release. If one has to go out without a new number, the commit tells the two apart. The first release is 0.1.0; its tag, `v0.1.0-alpha`, is from before versions lost their suffix.

### Screenshots

Decision (ttt, 2026-12-24): `/screenshots` (`Public/screenshots.html`) holds promotional pictures for racing and wargaming sites, free to use with credit to circvs. The files are in `Public/img/screenshots/`. News links to the page, and a feature's News line links to its own picture (`/screenshots#<file name without .jpg>`).

- A feature merits a picture when it looks like something: a new track, scene, board art or page. Rule tweaks, bot changes and fixes don't.
- 1920 × 1080 JPEG. A smaller 16:9 window at a higher pixel ratio (1440 × 810 at 4/3) keeps the text readable. Nothing drawn on top or retouched. `link-preview.jpg` is 1200 × 630, cropped from the best gameplay one.
- Shoot a local server running the build that will be live when the picture is published, never one with features still to come.
- On the board, zoom in to a half or a quarter of the track where something is happening; the whole oval is too much (ttt, 2026-12-24).
- Plot a sensible line: no heavy voluntary strain, especially in corners (ttt, 2026-12-24).
- Stage the race with bots and made-up names: no real players, emails or test accounts. Captions don't name the original game or its publisher.
- ttt sees the pictures before they are merged.
- Keep a published file's name, because other sites link to it. Replace a picture under the same name when the look of the game changes.

### Keeping the docs in step

Standing rule (ttt, 2026-12-15): a change to a feature or a rule updates, in the same pull request, everything that describes it: the rules page, the walkthrough, the host setup text, these docs, and anything else that explains it.

A new ruling, or a new or changed house option, also goes in two places (ttt, 2026-12-17):

- `docs/rulings.md`, the full record for developers, with its rule number and who decided it.
- `Public/rulings.html` (`/rules/rulings`), the players' version: plain words, rule numbers only, never the rulebook's text. Put it in the matching section, and move the page's "Updated" date. Something built that was listed under "Not built yet" comes off that list.

Rule numbers (ttt, 2026-12-18) appear only on the rulings page. Everywhere else players look, including the rules page, results cards, charts, Race info, host setup, News and server error messages, describe the rule in words. Code comments, tests and these docs keep their rule numbers.

The rules are split into pages (ttt, 2026-12-18): `/rules` (the race), `/rules/controls`, `/rules/combat`, `/rules/advanced`, `/rules/figure8` and `/rules/seasons`, served from `Public/rules*.html`. Each page carries the same contents list and a previous/next pager, so a new page goes in every page's list. A section that moves to another page also goes in `Public/js/rules-anchors.js`, which sends old `/rules#id` links on. Link straight to the page that has the section.

### Problem reports

`/feedback` (`Public/feedback.html`) holds the known issues and every way to give feedback. The home page footer, player menu, Race info, News, About and the colophon link to it.

"Report a problem" (`problem.js`: lobby footer, player menu, Race info, News, Feedback) opens the GitHub form in `.github/ISSUE_TEMPLATE/bug_report.yml`. It fills the form's `race`, `turn`, `version` and `browser` fields by their ids, so keep the two in step. Reports are public: send a short browser name, never the full user agent, and nothing about the player.

### Abuse limits

Issue found in the 2026-12-16 security pass. `Sources/App/Limits.swift` keeps token buckets in memory per client address (`Fly-Client-IP`; an IPv6 /64 counts as one). A refused request gets a 429 with a reason the page shows and `Retry-After`. Set an environment variable to change a limit; 0 turns it off.

| Variable | Default | What it limits |
|---|---|---|
| `LIMIT_API_PER_SECOND`, `LIMIT_API_BURST` | 20, 60 | Every `/api` request per address, except logos |
| `LIMIT_LOGOS_PER_SECOND`, `LIMIT_LOGOS_BURST` | 50, 300 | Logo pictures; a lobby page asks for dozens at once |
| `LIMIT_CREATES_PER_MINUTE` | 10 | New races per address |
| `LIMIT_SIGNINS_PER_MINUTE` | 10 | Passkey, Google and Apple sign-ins started, and recovery links opened, per address |
| `LIMIT_GUESTS_PER_HOUR` | 30 | New guest players per address |
| `LIMIT_SOCKETS_PER_ADDRESS` | 40 | Open live connections, race and lobby together |
| `MAX_HOSTED_RACES` | 3 | Unfinished races one player hosts |
| `MAX_HOSTED_SEASONS` | 3 | Seasons one player hosts that haven't started |
| `MAX_ACTIVE_RACES` | 300 | Unfinished races on the site, not counting those untouched for a day |

Raise the per-address ones before an event where many players share one network, such as a convention.

### Web address

Decision (ttt, 2026-12-16): the permanent address is `circvs.openshark.com`, so the host can change without players noticing. It serves the site since that day; pages asked for at `circvs.fly.dev` redirect to it (301). `/health` and API calls still answer there.

1. DNS is at WorldwideDNS (GoDaddy is only the registrar): `circvs` is a CNAME to `q8d9gle.circvs.fly.dev`. Fly holds the certificate (`fly certs check circvs.openshark.com -a circvs`).
2. Add `https://circvs.openshark.com` to the Google client's authorized JavaScript origins. No redirect URI: the Google button returns its token to the page.

`PUBLIC_ORIGIN` in `fly.toml` holds the address: the passkey relying party, Apple's return address, the redirect and the origin check all use it, never the request's `Host`. In production the server won't start without it. Elsewhere it is optional, and the request's own host counts.

Passkeys and guest cookies belong to the address they were made on, so neither carries over from `circvs.fly.dev`. Google and Apple logins do.

### Browser protections

`Sources/App/Site.swift` adds these to every response.

- **Content-Security-Policy**: scripts, styles, pictures and connections come from this site, plus Google's sign-in button and Google profile pictures. Inline scripts are refused, so page scripts live in `Public/js/`. Anything new from another host needs adding to the policy.
- `X-Frame-Options: DENY` (and `frame-ancestors 'none'`), `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`. `Strict-Transport-Security` for a year, in production only and for this host only.
- **Origin check**: a `POST`, `PUT`, `PATCH` or `DELETE` under `/api` from a page at another address gets a 403. Other `openshark.com` sites share the guest cookie's "site", so `SameSite=Lax` doesn't stop them. Apple's callback is exempt: it is a cross-site post by design, without a cookie.

### Sign in with Apple settings

Decision (ttt, 2026-12-16): permanent IDs from the start, no temporary ones. In the Apple Developer account (paid membership needed), under the team that will own the game long term, because Apple's user IDs are per team:

1. App ID `com.openshark.circvs`, with Sign in with Apple on. A future iOS app uses the same one.
2. Services ID `com.openshark.circvs.web`, linked to that App ID. A separate test site would get its own, `com.openshark.circvs.web.dev`.
3. On the Services ID's web settings, domain `circvs.openshark.com` and return URL `https://circvs.openshark.com/api/apple/callback`.
4. A Sign in with Apple key for the App ID. Both Services IDs can share it. The `.p8` file downloads only once.

Apple accepts neither `http` nor `localhost`, so the real flow can't run on a local server.

| Fly secret | What it is |
|---|---|
| `APPLE_TEAM_ID` | The account's 10-character team ID |
| `APPLE_SERVICES_ID` | `com.openshark.circvs.web` |
| `APPLE_KEY_ID` | The key's 10-character ID |
| `APPLE_PRIVATE_KEY` | Everything in the downloaded `.p8` file |

Setting secrets restarts the app:

```bash
fly secrets set -a circvs APPLE_TEAM_ID=… APPLE_SERVICES_ID=com.openshark.circvs.web APPLE_KEY_ID=… APPLE_PRIVATE_KEY="$(cat AuthKey_….p8)"
```

With any of them missing, or a key that can't be read (logged at startup), the button stays hidden and the rest of the site runs as usual.

## Saved races across deploys

Issue 52: a race in progress keeps loading after a deploy, or ends cleanly if it can't.

- **Snapshot changes are additive or come with an upgrade step.** A new field anywhere in a room snapshot (`Room.Snapshot` and every engine type inside it) is optional or decoded with `decodeIfPresent` and a default. Anything else (a rename, a removed case, a new required field) bumps `SnapshotFormat.current` and adds an upgrade step from the old schema, which rewrites the saved JSON before it is decoded.
- **Every shipped schema keeps a fixture.** `Tests/AppTests/Fixtures/room-snapshot-v<N>.json` is a race in progress at schema N; `everyShippedSchemaStillLoads` decodes them all. Bumping the schema means adding the next fixture (`WRITE_SNAPSHOT_FIXTURE=1 make test`).
- **A race that still won't load ends cleanly.** Startup logs the race code and the decoding error, marks the race ended by a server update (`races.end_reason`; a running race becomes stopped, a finished one keeps its result), frees its players and keeps the saved row for inspection. Its link then says it was ended by a server update. A snapshot from a newer schema (a rollback) is skipped and left for the newer server.
- **Database schema changes go through Fluent migrations**, never by editing an existing one.
- Demo races are not covered: one that no longer loads is dropped and the guest starts a new one.

## Online play (milestone 7)

- **Rooms**: `RoomRegistry` holds live races in memory, keyed by a six-letter code. `/r/<code>` loads the client; the first visit in the lobby joins. The host picks 2 to 8 seats and starts once two have joined; `FactionDraw` then shares out the eight factions (3.3, 3.4).
- **Authority**: the engine decides rules; `Room` only checks that the caller owns the faction being moved, defended or prepared.
- **Hidden information**: preparations stay secret until all are in (3.6) and Turn Speeds until the turn starts. The WebSocket at `/api/rooms/<code>/live` sends only a version number; each client refetches its own view, so nothing hidden goes over the socket.
- **Reconnect**: the guest cookie identifies the player, so reopening the link resumes the race.
- **Kind of race in the lists** (ttt, 2026-12-23): Your races, Open races, Running now and Recent results each show race type, track and "by the book" through `raceKind` in `hostsetup.js`, in host setup's words. Live races send their `rules`; ended ones read `ruleset`, `optionals` and `by_the_book` from their `races` row. Finished races from before those columns take the ruleset and by the book from `race_results`, so one with optional rules shows as Advanced; older stopped races show only the track.
- **Home page Seasons card**: lists the unfinished seasons you're in (Continue, plus a Race button and the same need badge as Your races when a season race is on), seasons others are forming that you haven't joined, and Start a season (`/seasons#start`). Guests see the open seasons and a sign-in prompt, since seasons need an account. `GET /api/seasons` carries `joined`, `hosting`, `racesRun` and `live` for the asking player, and always includes their unfinished seasons beyond the newest 20.
- **Bot rivals** (issue 131, part one): `seasons.bots` holds how many the host asked for (0 to 7; `POST /api/seasons` without `bots` asks for 7, which fills the lanes). `SeasonBots.join` adds them when the first race opens, each as a `players` row with its preset in `bot` and its theme in `theme`, so the stable, ledger, results and standings work by player ID as for anyone. In a race, `Member.isBot` tells a bot from a player one is standing in for. `SeasonBots.manage` trains and buys before each race.
- **Bot betting** (issue 131, part two): `BotKind.bettor` gives each preset a `BotBettor` (`StyleBettor` is one set of dials), which makes every money choice from a `BetTable` of what any player could see, so another kind of bettor only implements that protocol. `WinChance.estimate` gives each chariot's chance from its speed, driver, endurance, car, wheels, lane and place on the track; its weights are fitted to 8,000 all-bot oval races (`SimRun odds`, then `qa/odds.py`), because playing the race ahead costs half a second of processor time a time. `Book.hunches` holds each bot's own slant on the field, and its choices draw on the room's seeded dice. `make seasons PEOPLE=1 BOTS=7` audits whole seasons of them.
- **Selling** (rulings.md, Selling): `Stables.sell` posts a `sale` ledger row and marks the entry `sold` rather than deleting it, so ledger rows can still name it; `Stables.find` leaves sold entries out. Bought drivers and horses carry `bought`, what was paid, for `Chariot.saleValue`.
- **Season host who goes quiet**: the season page names the host and says from when others can start the next race; the race lobby does the same. `othersStartIn` (seconds, in the season and room views) drives both, from the `hostGrace` and `firstRaceGrace` site settings. `POST /api/seasons/:id/host` with `{to}` hands the season over. The rule is in `docs/rulings.md`.

## Disk

SwiftPM writes `.build/` inside the package (external drive), but its global cache defaults to `~/Library/Caches` on the full main drive. Build with `--cache-path "/Volumes/mini ext/dev/.swiftpm-cache"` via a Makefile.

## Milestones (Release 1)

1. **Skeleton.** Package, Vapor app serving the client, track data and validator, track rendered in SVG, `swift test` passing.
2. **Setup.** Factions and draw (3.2–3.4), preparation points and rolls (3.6), lap markers (3.7).
3. **Movement.** Turn Speed orders, draw order, forward, lane changes (straight and corner), braking, sideslip, voluntary strain, first-turn standing start. Plot-and-commit move input (see Move input).
4. **Corners and endurance.** Corner strain and the chart, jostle and CDM recovery, wheel-damage flip checks, zero endurance. Race-log panel and inline strain risk (see Tables and charts).
5. **Combat.** Attack geometry, defender reactions, lash team and driver, ram horses and car, involuntary rams, dead horses and cutting free. Attack buttons sit in the move panel: an attack commits the plotted path first. The defender then gets a panel of its own with Hold, Brake and Evade.
6. **Race end.** Egg and dolphin markers, last stretch, finish and both tiebreaks. Progress shows in the header (half laps led, last stretch, final turn); a results panel and places in the chariot table end the race.
7. **Online play.** Guest players in Postgres (see Players and accounts). Create and join a race by link, one seat per player (a player may hold several factions per 3.4), reconnect to a running race, per-player hidden information. Deployed to Fly.io (see Deploy).
8. **Play-test pass** with networked players; fix rulings.
