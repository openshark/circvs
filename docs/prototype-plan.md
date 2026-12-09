# Prototype plan

Goal: an original browser game built on the mechanics in [rules-summary.md](rules-summary.md): secret speed orders, random move order, corner strain, endurance and side-by-side combat. Original name, track, art and tuned tables; nothing copied from the published game's look or text.

## Stack

- **Swift 6.3**, Swift Package Manager, macOS host.
- **Vapor 4** (4.122.x) as the server. Vapor 5 is in beta; Vapor 4 is the stable target.
- **Browser client**: static HTML, an SVG board and plain JavaScript modules, served by Vapor from `Public/`. No front-end build step.
- **Tests**: Swift Testing.

## Architecture

One Swift package, three targets:

- `RaceEngine` (library): the whole rule set as pure Swift value types. `apply(_ action:, to state:) -> (State, [Event])`, seeded RNG, no Vapor import. Unit tested, so rules are checked without a browser.
- `App` (Vapor executable): holds race state per game, validates and applies player actions, pushes updates to browsers over **WebSockets**. JSON via `Codable` types shared with the engine.
- `Public/`: the client. Renders state, sends actions, never decides rule outcomes.

Server-authoritative, so hidden information (secret speed orders, later bets and sabotage) stays on the server, and online multiplayer is the same code path as shared-screen play.

Track defined as data (lanes × squares, corner safe speeds, adjacency) in a JSON resource, so new tracks need no code.

## Disk

SwiftPM writes `.build/` inside the package (external drive), but its global cache defaults to `~/Library/Caches` on the full main drive. Build with `--cache-path "/Volumes/mini ext/dev/.swiftpm-cache"` (wrapped in a Makefile/script) to keep it off the main drive.

## Milestones

1. **Skeleton.** Package, Vapor app serving the client, empty track rendered in SVG, `swift test` passing locally.
2. **Track and movement.** One chariot, secret speed, forward and lane-change moves, MF accounting, laps and finish.
3. **Race loop.** 2–8 chariots, random draw order, blocking, braking, sideslip, corner strain with endurance, flip. Multiple browsers (or one shared screen) via WebSocket.
4. **Combat.** Lash and ram, defender reactions, horse, wheel and driver damage.
5. **Bots.** Server-side AI so one person can race a full field.
6. **Advanced layer.** Wrecks, runaway teams, dragged drivers.
7. **Later.** Campaign season, betting, weather.

Milestones 1–3 are the playable prototype.

## Open questions

- Shared-screen only, or online play between machines from the start? (The architecture supports both; this decides what milestone 3 tests.)
- Exact tables from the rulebook, or our own tuned values (recommended for an original game)?
