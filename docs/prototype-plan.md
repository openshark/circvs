# Prototype plan

Goal: an original browser game built on the mechanics in [rules-summary.md](rules-summary.md): secret speed orders, random move order, corner strain, endurance and side-by-side combat. Original name, track, art and tuned tables; nothing copied from the published game's look or text.

## Stack options

| Option | Fits | Trade-off |
|---|---|---|
| **TypeScript + Vite, rules engine as pure TS, board in SVG or Canvas (PixiJS if it grows)** — recommended | Turn-based grid game; one language for engine, UI, tests and later a server | You build UI yourself |
| Phaser 3 (TypeScript) | Animation, sprites, camera built in | Game-engine scaffolding is heavier than a turn-based board needs |
| Godot 4 exported to web | Strong editor for visuals | Large web build, two languages if a server is added, harder to unit-test rules |

Architecture for the recommended option:

- `engine/`: pure, deterministic state machine. `applyAction(state, action) → state`, seeded dice, no DOM. All rules live here and are unit tested (Vitest).
- `ui/`: renders state and turns clicks into actions. SVG to start: the track is a few hundred squares.
- Track defined as data (lanes × squares, corner safe speeds, adjacency), so new tracks need no code.
- Hot-seat multiplayer first. Because the engine is deterministic and action-based, online play later is just relaying actions (e.g. a small WebSocket server or a hosted service), with no rewrite.

## Milestones

1. **Track and movement.** Data-driven oval, one chariot, secret speed, forward and lane-change moves, MF accounting, laps and finish.
2. **Race loop.** 2–8 chariots, random draw order, blocking, braking, sideslip, corner strain with endurance and a strain table, flip. Hot-seat play.
3. **Combat.** Lash and ram, defender reactions, horse, wheel and driver damage.
4. **Bots.** Simple AI so one person can race a full field (the rules' solitaire idea).
5. **Advanced layer.** Wrecks, runaway teams, dragged drivers.
6. **Later.** Campaign season, betting, weather, online multiplayer.

Milestones 1–2 are the playable prototype answering "is this fun on a screen?".

## Open questions

- Hot-seat only for the prototype, or online multiplayer early?
- Exact tables from the rulebook, or our own tuned values (recommended for an original game)?
