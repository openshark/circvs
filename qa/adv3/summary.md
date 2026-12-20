# Advanced QA sim run: 10 x 100 races, plus 2 batches on driver choices

- Batches 1–10: branch `qa-adv3` from main e3b4194 (includes PR 305 weather display and PR 301 tempers), with the harness change below.
- Batches 11–12: branch `qa-adv3-dc` = e3b4194 merged with `driver-choices` 04540b6 (draft PR 306) at 0ef7728, plus the same harness and checker changes.
- Seeds 30001–31200, Advanced ruleset throughout. About 60 s a batch on the oval, 40 s on the figure 8, four at a time; the whole run took under 5 minutes.
- Totals: 1,200 races, 19,817,158 checks, **0 violations after two checker fixes**, 0 crashes, 0 unfinished races, 2 SIM REJECTED (harness, see triage).
- Every checkable rule in `qa/rules.py` was exercised at least once across the run.

## Harness change

- `SimRun audit --tempers`: each bot seat takes `BotTemper.allCases[(seed % 3 + seat) % 3]`, used for its preparation and race driver (`kind.driver(temper)`), as `probe` does. Chaos seats take none. The record gets an optional `tempers` field (faction to `cautious|even|bold`); `bots` is unchanged and `qa/audit.py` ignores the new field.
- `qa/racestats.py`: wins, finishes and wrecks by bot, by track and by bot and temper; average turns, flip causes and no-winner seeds. The temper split went here rather than into `audit.py`, whose report has no stats section.

## Matrix

| Batch | Seeds | Track | Optionals | Field | Other |
|---|---|---|---|---|---|
| 1 | 30001–30100 | oval | all | random, 8 | |
| 2 | 30101–30200 | oval | none | random, 8 | |
| 3 | 30201–30300 | oval | weather | random, 8 | |
| 4 | 30301–30400 | oval | specialWeapons, detailedSpec, criticalHorseHits, horseCarcasses | random, 4–8 | |
| 5 | 30401–30500 | oval | all | random, 2–7 | `--share equal --start scrambled` |
| 6 | 30501–30600 | figure8 | all | random, 8 | |
| 7 | 30601–30700 | figure8 | none | random, 8 | |
| 8 | 30701–30800 | figure8 | weather, voluntaryStraining, firstTurnAcceleration | random, 8 | `--dice loaded` |
| 9 | 30801–30900 | figure8 | all | `chaos:4,steady:1,brawler:1,veteran:1,daredevil:1` | |
| 10 | 30901–31000 | oval | all | random, 8 | `--timeouts 10 --walkaways 5 --stable 50` |
| 11 | 31001–31100 | oval | all | `chaos:6,veteran:1,daredevil:1` | driver-choices branch |
| 12 | 31101–31200 | figure8 | all | `chaos:6,veteran:1,daredevil:1` | driver-choices branch |

All batches ran with `--tempers`. Substitutions: `--bots chaos` alone (b11, b12) isn't valid syntax, and `chaos:4` alone (b9) would be a 4-seat field. I filled both up to 8 seats with named presets.

## Per batch

| Batch | Checks | Violations | Never exercised (count, rules) |
|---|---|---|---|
| 1 | 1,593,028 | 0 | 24: 3.4, 3.6, 3.6.1, 3.6.3, 3.6.4, 6.9, 8.5, 11 walk-away, 11.3, 11.7, 11.7 corner, 22.2–22.4, 27.1 c, 27.2 thrownOut, 28–28.5 |
| 2 | 1,791,449 | 0 | 43: as b1 less the 3.6 group and 6.9, plus 7.2.2, 16.4 and every 27.x (no optionals) |
| 3 | 1,808,940 | 0 | 40: as b2 less 7.2.2, 16.4, 27.7–27.9, plus 12.4, 16.6 |
| 4 | 1,607,117 | 0 | 27: 3.6 group, 7.2.2, 8.5, 11.x, 22.x, 27.1 c, 27.2 thrownOut, 27.5–27.7, 27.9, 28–28.5 |
| 5 | 331,945 | 0 | 42: also 6.4.3, 7.3.3 FP, 7.3.3 LH/RH, 7.3.4, 9.3.1.2, 9.6–9.6.3, 16.7 (short, scrambled mid-race starts) |
| 6 | 2,089,464 | 0 | 19: 3.4, 3.6 group, 6.9, 8.5, 11.x, 16.4, 22.x, 27.1 c, 27.2 thrownOut |
| 7 | 2,310,417 | 0 | 37: 3.4, 3.6.2, 8.5, 9.5.6, 11.x, 22.x, every 27.x |
| 8 | 2,228,112 | 0 | 32: 3.4, 6.9, 8.5, 11.x, 16.4, 22.x, 27.1–27.4 |
| 9 | 1,699,285 | 0 | 18: 3.4, 3.6 group, 6.9, 11.x, 16.4, 16.7, 22.x, 27.2 thrownOut |
| 10 | 1,665,013 | 0 | 19: 3.4, 3.6 group, 6.9, 7.2.2, 8.5, 16.4, 16.7, 27.1 c, 27.2 blinded, 27.2 thrownOut, 28–28.5 |
| 11 | 1,187,609 | 0 (after fix) | 22: 3.4, 3.6 group, 6.9, 11.x, 22.x, 27.2 blinded, 28–28.5 |
| 12 | 1,504,779 | 0 (was 4) | 16: 3.4, 3.6 group, 6.9, 11.x, 16.4, 22.x |

Full per-batch reports are in `report-b<N>.md`, with stats in `stats-b<N>.md` and simulator logs in `sim-b<N>.log`.

Driver-choice traffic in b11/b12: 418 cut-free rolls, 15 hang-ons (`heldOn`), 58 drivers on foot, 99 foot runs, 92 climb rolls (46 escapes), 8 run-downs.

## Triage

1. **Checker bug, fixed: every `ranAway` event (all batches).** On the first smoke run every runaway flagged as `6.2.1 event ranAway is not part of the Basic Game`. PR 298 added the event; `qa/advanced.py` had no handler. The new `on_ranAway` checks 15.1: the chariot is a runaway in the checker's model, and `dragging` and `emptyCar` match. Fixed before batch 1, so the reports never show it.
2. **Checker bug, fixed: 17.3, b12, 4 violations** (verbatim):
   - seed 31109, event 532: `red climbed {'_0': 'red', 'escaped': False, 'roll': 1} die 1 from 299`
   - seed 31109, event 533: `red climbed {'_0': 'red', 'escaped': False, 'roll': 1} die 1 from 299`
   - seed 31142, event 2123: `purple climbed {'_0': 'purple', 'escaped': False, 'roll': 3} die 3 from 347`
   - seed 31158, event 1549: `brown climbed {'_0': 'brown', 'escaped': False, 'roll': 3} die 3 from 307`

   The checker tested the wall lane at the run's last square, not where each climb happened. Owner-plotted paths (PR 306) can go along the wall and then step off it, e.g. 31109 `[19, 20, 161, 160, 300, 299]`, which climbs at 19 and 20 (lane 1) and ends in lane 3. The automatic run always ends on the wall, so main never hit this. Fixed in `qa/advanced.py` on both branches. Each step along the same wall (next or previous square, with a wall on the same hand) now expects one climb roll where it lands. An escape must be the run's last step, and a later run flags climb rolls that never came. Re-audited all 12 batches: 0 violations.
3. **Harness noise on PR 306, not an engine bug: 2 SIM REJECTED, b12** (verbatim):
   - `SIM REJECTED seed 31158, event 2444, turn 27: brown on foot [449, 590, 449, 590, 591]: noSquare`
   - `SIM REJECTED seed 31196, event 834, turn 8: white on foot [1034, 896, 759, 621, 758]: noSquare`

   Both paths have 5 steps, one more than allowed. Brown has 10 hits left in mud: (10+2)/3 = 4. White has 8 hits left with no mud: (8+1)/2 = 4. PR 306's `ChaosSeat` adds the extra step on purpose ("sometimes one step too many"), and `sendOnFoot` rightly refuses it, after which the automatic run takes over (31158 event 2446 `[168, 27, 28]`, an escape). `attempt` logs any refusal as a rejection, so these show as SIM failures. Suggested fix on PR 306: when a path is deliberately illegal, check `isLegalFootPath` first and only log a rejection when the path is legal.

No engine bugs and no open ruling questions came out of this run.

## Race stats (batches 1–10, bot seats with tempers)

A fair share of wins is 1 seat in 8, about 12.5%.

| Bot | Seats | Wins | Win % | Finished % | Wrecked % |
|---|---|---|---|---|---|
| steady | 1,866 | 272 | 15% | 18% | 15% |
| daredevil | 1,899 | 257 | 14% | 19% | 27% |
| veteran | 1,829 | 239 | 13% | 18% | 14% |
| brawler | 1,878 | 210 | 11% | 15% | 38% |
| chaos (b9) | 400 | 0 | 0% | 0% | 36% |

By track, win % / wrecked %:
- Oval: steady 10/16, brawler 14/33, daredevil 13/24, veteran 12/15.
- Figure 8: steady 22/13, brawler 6/46, daredevil 14/32, veteran 15/13.

Brawler is weak on the figure 8 and steady strong there; on the oval steady is lowest.

By temper, win % / finished % / wrecked %:
- Bold: 14 / 19 / 24 (2,485 seats)
- Cautious: 13 / 17 / 23 (2,496)
- Even: 13 / 17 / 24 (2,491)

Temper barely moves the totals. The largest within-type gaps:
- Brawler: bold 13%, cautious 10%.
- Steady: bold 16%, cautious 13%.

Wreck rates are flat across tempers within each type. Full grid in `stats-all.md`.

- Average turns: oval 17.1 (b5's mid-race scrambled starts average 19.0), figure 8 23.9.
- Flip causes: wheel 420, driverDown 384, cornerStrain 358, exhaustedInCorner 234, slain 199, wall 143, wreck 123, pulledOut 31, noHorses 24, reared 1. Drivers killed: 780.
- No winner (22): 30344, 30358, 30400 (b4); 30414, 30415, 30422, 30424, 30457, 30463, 30464, 30467, 30471, 30473, 30478, 30485, 30487, 30492, 30495, 30497 (b5, with small scrambled fields); 30802, 30860, 30884 (b9, chaos).

Batches 11–12 (6 chaos seats, veteran and daredevil):
- Veteran won 56% of races, daredevil 40%, chaos 3 races.
- Average turns: oval 17.7, figure 8 25.6.
- Flip causes: exhaustedInCorner 90, wheel 66, wall 66, cornerStrain 65, driverDown 47, wreck 42, slain 30, pulledOut 6, thrownOut 4.
- No winner: 31022, 31141, 31161.

## Rules never exercised across the whole run

None. The thinnest coverage, with total checks:
- 27.2 thrownOut: 4 (b11, b12 only)
- 11 walk-away: 6 (b10)
- 27.2 blinded: 9
- 27.2 blowback: 15
- 16.4: 22
- 8.5: 23 (b9, b11, b12)
- 27.2 horseKilled: 23
- 11.7 corner: 23 (b10)

Gaps by design of the matrix:
- 3.6.x needs the setup-roll fields that b2, b3, b7 and b8 happened to draw.
- 11.x and 22.x need b10's timeouts and stable chariots.
- 28.x needs the figure 8.

## Files

- Race files were deleted for every batch except four b12 seeds behind the triage items (31109, 31142, 31158, 31196), kept in `circvs-qa-adv3-dc/qa/adv3/runs-b12`.
- Reproduce a batch: `swift build -c release --product SimRun`, then `.build/release/SimRun audit --races 100 --seed <first> --ruleset advanced --tempers --out qa/adv3/runs-bN <matrix flags>` and `python3 -I qa/audit.py qa/adv3/runs-bN qa/adv3/report-bN.md`.
