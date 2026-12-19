# Team build codes

A build code names the choices a chariot was built from, before any dice are rolled. Results, the leaderboard and later
betting and optimisation tools key on it, so a code never changes meaning: a new layout gets a new prefix or version digit,
and old codes keep decoding as before. Code: `Sources/RaceEngine/Setup/BuildCode.swift` (`Preparation.buildCode`,
`Preparation(buildCode:)`, `Spec.buildCode`, `buildClass`); tests in `Tests/RaceEngineTests/SetupTests.swift`.

All codes are lower case ASCII. Parsing accepts only the canonical form: a code that decodes but would be written
differently, or names a build the rules don't allow, is rejected.

## Basic builds (rule 3.6): `b` + four digits

`b` then the Preparation Points spent on each category, in this order:

| Position | Field | Values |
|---|---|---|
| 1 | Driver | 0–2 |
| 2 | Car, as its cost | 0 light, 1 normal, 2 heavy |
| 3 | Team speed | 0–2 |
| 4 | Endurance | 0–2 |

The digits add up to 4, so there are exactly 19 basic builds (`Preparation.allValid`). Example: `b2110` is Driver 2,
normal car, Speed 1, Endurance 0. The stable default build is `b1111`. A basic build's class is its code.

## Detailed builds (optional rule 27.1, 27.2): `s1` + thirteen characters

`s`, the layout version `1`, then one base-36 character (`0`–`9`, `a`–`z`) per field:

| Position | Field | Stored as | Values |
|---|---|---|---|
| 1–4 | Horse speeds, horse one to four (inside to outside) | speed | 1–8 |
| 5 | Driver modifier | modifier | 0–3 |
| 6 | Driver hit boxes | hits ÷ 2 | 1–6 (2–12 hits) |
| 7 | Whip | 0 none, 1 regular, 2 long | 0–2 |
| 8 | Left wheel boxes | boxes ÷ 2 | 1–5 (2–10) |
| 9 | Right wheel boxes | boxes ÷ 2 | 1–5 (2–10) |
| 10 | Team endurance | (endurance − 20) ÷ 5 | 0–c (20–80) |
| 11 | Left wheel blades | 0 none, 1 regular, 2 long | 0–2 |
| 12 | Right wheel blades | 0 none, 1 regular, 2 long | 0–2 |
| 13 | Weapons (27.2) | bits: 1 dust, 2 knife, 4 spear | 0–7 |

The spec must be valid under 27.1 (horse order, 32 points). Example: `s16556140440000` is horses 6-5-5-6, driver 1,
8 hits, no whip, 8 boxes on each wheel, endurance 20, no blades, no weapons.

Detailed builds are too many to compare one by one, so each also has a coarse class: `s-h<band>-d<driver>`, plus `-armed`
with any 27.2 weapon, where the band is the horse speed total rounded down to a multiple of four. Example: `s-h20-d1`.

## Where codes are recorded

Each `race_results` row keeps the chariot's preparation (JSON), its `build_code` and `build_class`, alongside the rolled
chariot as it ended (`state`). A stable chariot carries the build it was first made with (`stable_entries.preparation`),
through replacements and training. Rows also keep `track_id`, `ruleset`, `by_the_book`, `season_id` (null for casual
races), `theme` (the preset theme it raced under, players and bots; null for none), `bot` (the preset of a bot racing for itself, season bots included), `ended_at`, and `money`: the player's net from
the race's bets, side bets and plots, season races only, on one of the player's rows per race so a sum counts it once.
Rows from before these columns have no build; `ended_at`, `season_id` and `bot` were filled in from the race records.
