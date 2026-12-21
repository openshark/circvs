# QA before 0.2.2: Advanced, 13 x 100 races

- Merged main 348a884 (PRs 303, 304, 305, 306, 307, 308). Seeds 31201–32500, all with `--tempers`, four batches at a time.
- Totals: 1,300 races, 21,945,830 checks, 0 crashes, 0 unfinished races, 0 rejected choices. **0 violations after one checker fix; no engine bugs.**
- All 174 checkable rules were exercised at least once.

## Matrix

| Batch | Seeds | Track | Optionals | Field | Other |
|---|---|---|---|---|---|
| 1 | 31201–31300 | oval | all | random, 8 | |
| 2 | 31301–31400 | oval | none | random, 8 | |
| 3 | 31401–31500 | oval | weather | random, 8 | |
| 4 | 31501–31600 | oval | specialWeapons, detailedSpec, criticalHorseHits, horseCarcasses | random | `--players 4-8` |
| 5 | 31601–31700 | oval | all | random | `--players 2-7 --share equal --start scrambled` |
| 6 | 31701–31800 | figure8 | all | random, 8 | |
| 7 | 31801–31900 | figure8 | none | random, 8 | |
| 8 | 31901–32000 | figure8 | weather, voluntaryStraining, firstTurnAcceleration | random, 8 | `--dice loaded` |
| 9 | 32001–32100 | figure8 | all | chaos:4 and one of each bot | |
| 10 | 32101–32200 | oval | all | random, 8 | `--timeouts 10 --walkaways 5 --stable 50` |
| 11 | 32201–32300 | oval | all | chaos:6, veteran, daredevil | |
| 12 | 32301–32400 | figure8 | all | chaos:6, veteran, daredevil | |
| 13 | 32401–32500 | figure8 | all | random, 8 | `--timeouts 10 --walkaways 5 --stable 50` |

Batch 12 was first started with `--timeouts`, which SimRun refuses for chaos seats; it ran no races until restarted without.

Driver choices are on in every batch. Seen: 1,533 `cutLoose`, 28 `heldOn`, 697 `onFoot`, 827 `ranForCover`, 1,024 `climbedWall`, 144 `ranDown` events. Only chaos seats hang on.

## Triage

**Checker bug, fixed in `qa/timeouts.py`: 11.3, batch 10, 1 violation** (verbatim):

- seed 32185, event 121: `blue went {'side': 'inside', 'type': 'sideslip'} in a forfeited phase with the outside open`

Blue timed out on turn 1 in its start boxes (lane 4, team 402) with red's car directly ahead on 403. The square beside it outside is 518, lane 5's rearmost start box, with no square behind it for the car. The engine rightly refuses that sideslip (`noSquare`) and goes inside. The checker skipped the missing car square and called the outside open. It now counts a missing square as closed. All 13 batches re-audited: 0 violations.

## Race stats

Batches 1–10 and 13 (`stats-all.md`); a fair share is about 12.5% of seats:

| Bot | Seats | Win % | Finished % | Wrecked % | Oval win / wrecked | Figure 8 win / wrecked |
|---|---|---|---|---|---|---|
| steady | 2,054 | 14 | 17 | 16 | 11 / 16 | 18 / 16 |
| veteran | 2,046 | 14 | 19 | 15 | 12 / 14 | 15 / 17 |
| daredevil | 2,071 | 13 | 18 | 27 | 12 / 23 | 14 / 33 |
| brawler | 2,083 | 12 | 15 | 40 | 14 / 35 | 9 / 46 |

- Tempers, win %: bold 14, even 13, cautious 12.
- Average turns: oval 17.4, figure 8 23.9.
- No winner: 26 races, 19 of them batch 5's small scrambled fields.
- Batches 11–12 (`stats-chaos.md`): veteran won 60% of its seats, daredevil 38%, chaos 1 race; 5 had no winner.

Same picture as `qa/adv3`: brawler weak and steady strong on the figure 8.

## Thinnest coverage (checks)

27.2 thrownOut 5, 11 walk-away 16, 27.2 horseKilled 20, 27.2 majorHorseWound 20, 27.2 horseWound 22, 27.2 blowback 25, 16.4 27, 8.5 31.

Race files were deleted. Reproduce a batch with `SimRun audit --races 100 --seed <first> --ruleset advanced --tempers --out <dir>` and its flags, then `python3 -I qa/audit.py <dir> <report>`.
