# Prototype plan

Goal: an original browser game that implements the rulebook's mechanics ([rules-summary.md](rules-summary.md)) exactly. Own name, track design, art and UI text; nothing copied from the published game's board, look or prose.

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

1. **Track.** The rules depend on the mapboard (lane count, square layout, which corner squares are parallel, safe corner speeds, start lanes, finish line), which is not in the PDF. We design an original 8-lane track that satisfies every rule that refers to the board. The figures are ours, so they're tuned, not copied.
2. **Preparation Point Performance Chart** (rule 3.6). This chart was printed on the race log, not in the PDF. The text fixes part of it: 4 points in total, team speed and endurance categories 0–2, and driver modifier up to +2 (the driver hits chart runs to roll 8). The point cost of light and heavy cars is not given. If you have the race log sheet, its chart makes this exact. Otherwise we record our reading in `docs/rulings.md`.

## Extensibility

- **Tracks as data**: a graph of squares with forward, inside and outside neighbours, corner flags, safe speed per lane, parallel-square markers, start and finish. Not a fixed lanes × length grid, so the figure-8 crossing and other layouts fit. A validator checks a track satisfies the rules' assumptions.
- **Rule set as configuration**: `RuleSet { advanced, optional: Set<OptionalRule>, campaign }`. Advanced and optional behaviour plugs into named hook points that Release 1 already has: chariot flip, end of turn, move start, attack resolution.
- **State shaped for later layers**: drivers, teams and cars are separate entities from day one (they split apart in the Advanced Game), and a race result is a value the Campaign can consume.

## Disk

SwiftPM writes `.build/` inside the package (external drive), but its global cache defaults to `~/Library/Caches` on the full main drive. Build with `--cache-path "/Volumes/mini ext/dev/.swiftpm-cache"` via a Makefile.

## Milestones (Release 1)

1. **Skeleton.** Package, Vapor app serving the client, track data and validator, track rendered in SVG, `swift test` passing.
2. **Setup.** Factions and draw (3.2–3.4), preparation points and rolls (3.6), lap markers (3.7).
3. **Movement.** Turn Speed orders, draw order, forward, lane changes (straight and corner), braking, sideslip, voluntary strain, first-turn standing start.
4. **Corners and endurance.** Corner strain and the chart, jostle and CDM recovery, wheel-damage flip checks, zero endurance.
5. **Combat.** Attack geometry, defender reactions, lash team and driver, ram horses and car, involuntary rams, dead horses and cutting free.
6. **Race end.** Egg and dolphin markers, last stretch, finish and both tiebreaks.
7. **Online play.** Create and join a race by link, one seat per player (a player may hold several factions per 3.4), reconnect to a running race, per-player hidden information. Deployment target for outside players still to be chosen.
8. **Play-test pass** with networked players; fix rulings.

## Open questions

- Do you have the race log sheet with the Preparation Point Performance Chart?
