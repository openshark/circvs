# Simulation QA: Basic Game, by the book

Seeds 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20; eight bots (two of each preset) per race. Reproduce a race with `SIM_QA=1 SIM_QA_SEED=<seed> swift test --filter SimQA`, then `python3 -I qa/audit.py`.

## Coverage

| Rule | Title | Checkable | Checks passed | Violations | Never exercised |
|---|---|---|---|---|---|
| 3.1 | Two to eight players | yes: player count of the field | 20 | 0 |  |
| 3.2 | Chariot placement | yes: car on a lane's rearmost gray box, team ahead, one chariot per lane | 160 | 0 |  |
| 3.3 | Faction selection | yes: with 2, 4 or 8 players each player draws until all eight are taken | 20 | 0 |  |
| 3.4 | Extra factions by roll-off | yes: only with 3, 5, 6 or 7 players; the 8-bot field never uses it | 0 | 0 | **yes** |
| 3.5 | Filling out the race log | no: record-keeping; the log is the engine's state, reconciled under the rules that change it |  |  |  |
| 3.6 | Four Preparation Points | yes: one column per category, costs sum to 4 | 320 | 0 |  |
| 3.6.1 | Driver hits chart | yes: die + driver modifier, at most 10 | 160 | 0 |  |
| 3.6.2 | Ten boxes per wheel | yes: a wheel with 10 damage is destroyed | 0 | 0 | **yes** |
| 3.6.3 | Team speed chart | yes: row by points, column by die | 160 | 0 |  |
| 3.6.4 | Team endurance chart | yes: row by points, column by die | 160 | 0 |  |
| 3.7 | Three eggs and three dolphins | yes: markers at the start | 20 | 0 |  |
| 3.8 | Start lanes: no attacks from gray squares | yes: attacks from start boxes; finish at end of back straight (see 10) | 632 | 0 |  |
| 3.9 | Racing steward draws order | yes: covered by 5.2 | 334 | 0 |  |
| 4 | Turn Speed up to team speed + CDM | yes: same check as 6.1.2 | 2616 | 0 |  |
| 5.1 | Turn Speeds written secretly | no: secrecy is a server/UI property; bots never see others' orders |  |  |  |
| 5.2 | Movement order drawn from the cup | yes: each turn's order is a permutation of the chariots on track | 334 | 0 |  |
| 5.3 | Only the drawn chariot moves | yes: only the mover moves, except defences and forced results | 48571 | 0 |  |
| 5.5 | All factions move once per turn | yes: every chariot still racing gets its phase | 2459 | 0 |  |
| 6.1.2 | Turn Speed cap, no moving backwards | yes: written speed <= team speed + CDM; only brakes move back | 3432 | 0 |  |
| 6.2.1 | MFs only on listed actions | yes: every MF is a step, a brake, a sideslip or an attack | 45955 | 0 |  |
| 6.2.2 | All MFs must be used | yes: MFs spent == MFs available when the phase ends normally | 49203 | 0 |  |
| 6.2.3 | One counter per square | yes: occupancy after every move | 45559 | 0 |  |
| 6.3 | Forward move costs 1 MF | yes: team to next square in lane, car to team's old square | 44894 | 0 |  |
| 6.3.1 | Corner safe speed | yes: see 7.2 | 376 | 0 |  |
| 6.3.2 | Safe speed applies while team or car is in the corner | yes: trigger on team or car square | 18 | 0 |  |
| 6.4 | Lane change cost (inside 2, outside 1) | yes: cost per step | 35 | 0 |  |
| 6.4.1 | Straight lane change: forward then sideways | yes: landing square geometry | 3 | 0 |  |
| 6.4.2 | Corner lane change geometry | yes: landing square per docs/rulings.md 6.4.2 | 32 | 0 |  |
| 6.4.3 | Inside lane change into a lower safe speed | yes: strain check on entering | 0 | 0 | **yes** |
| 6.4.4 | Lane change into the spina or outer wall flips | yes: never attempted by bots | 35 | 0 |  |
| 6.4.5 | Lane change needs two empty squares | yes: both landing squares unoccupied | 245 | 0 |  |
| 6.5.1.1 | Corner strain endurance | yes: one endurance per MF over the lowest safe speed entered | 401 | 28 |  |
| 6.5.2 | Voluntary straining needs the whip | yes: whip in hand | 718 | 0 |  |
| 6.5.2.1 | Straining prohibited | yes: no endurance, negative CDM, J/SS ban, or cutting a horse free | 718 | 0 |  |
| 6.5.2.2 | Straining announced before moving | yes: strain roll before the first step | 718 | 0 |  |
| 6.5.2.3 | Strain die added to Turn Speed | yes: die face matches MFs added | 718 | 0 |  |
| 6.5.2.4 | Strain costs endurance | yes: endurance drops by MFs added | 718 | 0 |  |
| 6.5.2.5 | Strain capped by endurance | yes: added = min(die, endurance) | 718 | 0 |  |
| 6.6 | Braking needs endurance | yes: no brake with no endurance; brake n <= endurance | 816 | 0 |  |
| 6.6.1 | Brake: 1 endurance per MF | yes: endurance drops by MFs braked | 816 | 0 |  |
| 6.6.2 | Defensive brake: 2 endurance, back one square | yes: square behind must be free | 412 | 0 |  |
| 6.7 | Sideslip only when blocked | yes: ruling: blocked only; the 'forced later' case is not built | 210 | 0 |  |
| 6.7.1 | Blocked: chariot directly ahead | yes: no forward or lane change while blocked | 44929 | 0 |  |
| 6.7.3 | Sideslip costs 3, sideways | yes: cost and landing square | 210 | 0 |  |
| 6.7.4 | Stuck: brake, else lose endurance and take a ram | yes: stuck only when no sideslip or brake is possible | 4 | 0 |  |
| 6.8 | Attack costs 1 MF, one per square | yes: see 9.1.1 and 9.1.4 | 632 | 0 |  |
| 6.9 | Standing start die on turn 1 | yes: one die off the Turn Speed on turn 1 only | 320 | 0 |  |
| 7.2 | Strain check when over the safe speed | yes: check due on entering a corner square at excess speed | 376 | 0 |  |
| 7.2.1 | One check per corner lane per phase | yes: no repeat check at the same or higher safe speed | 13992 | 0 |  |
| 7.2.2 | New check on moving to a lower safe speed | yes: inside lane change re-checks | 0 | 0 | **yes** |
| 7.2.3 | Check again next phase | yes: each phase's first excess entry checks | 376 | 0 |  |
| 7.3.1 | Strain points = total speed - safe speed | yes: points on the event; includes whip and lash MFs | 401 | 0 |  |
| 7.3.2 | Corner Strain Chart lookup | yes: 3 dice minus CDM against points | 333 | 96 |  |
| 7.3.3 | Corner strain results | yes: S, SS, J, LH, RH, FP applied; J/SS strain bans enforced | 2476 | 0 |  |
| 7.3.3 FP | Strain result FP: flip | yes: chariot out of the race | 0 | 0 | **yes** |
| 7.3.3 J | Strain result J: jostle, CDM -3, no straining while negative | yes: CDM and strain ban | 0 | 0 | **yes** |
| 7.3.3 LH/RH | Strain result LH/RH: outside horse injured | yes: Horse Injury Table on horse 1 or 4 (ruling) | 0 | 0 | **yes** |
| 7.3.3 S | Strain result S: sideslip outside, no inside move this turn | yes: landing square and inside ban | 4 | 0 |  |
| 7.3.3 SS | Strain result SS: two lanes out, no straining this turn and next | yes: landing squares and bans | 1 | 0 |  |
| 7.3.4 | Blocked forced sideslip rams; wall flips | yes: involuntary ram or flip | 1 | 0 |  |
| 7.3.5.3 | Jostle: MFs over the new maximum are lost | yes: spent <= capped MFs | 0 | 0 | **yes** |
| 7.3.5.4 | CDM recovers by 1 each turn | yes: CDM at turn start | 2247 | 0 |  |
| 7.3.5.6 | Jostles are cumulative | yes: CDM drops by 3 from its current value | 0 | 0 | **yes** |
| 7.4 | Wheel flip check after 2+ points of ram damage | yes: check follows the damage | 11 | 0 |  |
| 7.4.1 | Damaged wheel check at 14+ MFs or corner strain | yes: check at phase start and with strain checks | 2618 | 0 |  |
| 7.4.3 | Wheel check procedure | yes: 2 dice vs damage: > none, = +1, < flip | 78 | 0 |  |
| 7.4.4 | Each damaged wheel checked separately | yes: one check per damaged wheel | 0 | 0 | **yes** |
| 8.2 | Endurance losses | yes: every endurance change has a listed cause (state reconciliation) | 2371 | 0 |  |
| 8.3 | Endurance is never regained | yes: endurance never rises | 2247 | 0 |  |
| 8.4.1 | Zero endurance: no straining, corner over safe speed flips | yes: flip on excess corner entry | 0 | 0 | **yes** |
| 8.4.2 | Zero endurance: no braking | yes: no brake of any kind | 991 | 0 |  |
| 8.4.3 | Zero endurance: team speed -1 each later turn | yes: fatigue at turn start | 2247 | 0 |  |
| 8.4.4 | Zero endurance: permanent modifier -1 | yes: modifier drops once, at once | 2279 | 0 |  |
| 8.5 | Below zero: lashes give no gain or loss | yes: lash team on an exhausted team | 0 | 0 | **yes** |
| 9.1 | Only the mover attacks, not from gray squares | yes: attacker is the mover; not from start boxes | 1264 | 0 |  |
| 9.1.1 | Attack costs 1 MF | yes: counted in MFs spent | 632 | 0 |  |
| 9.1.2 | Multiple attacks allowed | yes: one MF each | 632 | 0 |  |
| 9.1.4 | One attack per square per phase | yes: car square not reused | 632 | 0 |  |
| 9.2 | Attacker's car beside the target, not partly behind | yes: span geometry per docs/rulings.md | 1264 | 0 |  |
| 9.2.1 | Beside team: horses; beside car: driver or car | yes: target matches what is beside | 632 | 0 |  |
| 9.3 | Defence: hold, brake or evade | yes: one of the three | 642 | 0 |  |
| 9.3.1 | Evasion is a normal lane change away | yes: landing square, away from attacker | 552 | 0 |  |
| 9.3.1.1 | Evasion MFs come off the next phase | yes: speed loss next phase | 276 | 0 |  |
| 9.3.1.2 | Inside evasion into a corner can strain | yes: check at last phase's speed (ruling) | 92 | 0 |  |
| 9.3.1.3 | No evasion if the lane change is blocked | yes: landing squares free | 276 | 0 |  |
| 9.3.2 | Defence contest: 2 dice + CDM, defender wins ties | yes: totals and outcome | 628 | 0 |  |
| 9.4.1 | Lash team | yes: 1 die + CDM each (ruling); endurance and MF gain | 0 | 0 | **yes** |
| 9.4.2 | Lash driver factor and chart | yes: factor clamped -4..+5, chart lookup | 186 | 0 |  |
| 9.4.3 | Lash results B, S, M, W, G | yes: each result applied | 5068 | 0 |  |
| 9.4.3 B | Lash B: forced brake, else W | yes: back one square, 2 endurance | 11 | 0 |  |
| 9.4.3 G | Lash G: attacker loses the whip | yes: whip lost or kept by a whipless defender | 17 | 0 |  |
| 9.4.3 M | Lash M: die off next phase's speed | yes: speed loss | 19 | 0 |  |
| 9.4.3 S | Lash S: swerve away; wall flips; blocked rams | yes: landing square, strain on an inside swerve | 20 | 0 |  |
| 9.4.3 W | Lash W: hit, modifier steps, collapse, plus M | yes: hits and modifier | 11 | 0 |  |
| 9.5 | Horse Injury Table, car type +/-3 | yes: 2 dice + attacker car modifier | 273 | 0 |  |
| 9.5.1 | Injury to the horse nearest the attacker | yes: horse, excess ignored, speed drops | 2384 | 0 |  |
| 9.5.2 | Dead horse: stops, endurance 1/4, 1/3, 1/2 | yes: endurance loss and stop | 906 | 0 |  |
| 9.5.3 | Cutting a dead horse free | yes: one die per live horse minus CDM off the Turn Speed | 10 | 0 |  |
| 9.5.4 | Damage to Cars Table | yes: 3 dice + CDM(att) - CDM(def) | 32 | 0 |  |
| 9.5.5 | Wheel Damage Effect Chart | yes: 2 dice + opponent car modifier, wheel nearest | 2277 | 0 |  |
| 9.5.6 | Wheel check after damage, destroyed wheel flips | yes: see 7.4 | 0 | 0 | **yes** |
| 9.6 | Involuntary ram attacks | yes: forced by charts; defender may defend | 2 | 0 |  |
| 9.6.1 | Team forced into a car: ram on the horses | yes: attacker is the other car | 1 | 0 |  |
| 9.6.2 | Car forced into a chariot: ram at CDM -3 | yes: penalty on the forced driver | 2 | 0 |  |
| 9.6.3 | Forced chariot: -1 speed next phase, stays put | yes: speed loss, no lane change | 2 | 0 |  |
| 10.1 | First chariot into each corner takes a marker | yes: marker per half lap, first only | 2447 | 0 |  |
| 10.2 | First to finish makes it the final turn | yes: final turn and race end | 454 | 0 |  |
| 10.3 | Finishers leave the race, MFs left noted | yes: finish at end of back straight after 5 corners | 64 | 0 |  |
| 10.4 | First tiebreak: most MFs left | yes: standings | 20 | 0 |  |
| 10.5 | Second tiebreak: draw order | yes: standings | 20 | 0 |  |
| 11 | Reaction time (by the book countdowns) | no: a timing rule for people; bots answer instantly |  |  |  |

## Violations

### 6.5.1.1 Corner strain endurance (28)

- seed 1, event 762: blue strain points 2 and endurance 2, want 4 and 4: 10 MFs plus 2 evasion MFs carried, over safe 8
- seed 1, event 1531: blue strain points 2 and endurance 2, want 3 and 3: 14 MFs plus 1 evasion MFs carried, over safe 12
- seed 5, event 1037: purple strain points 1 and endurance 1, want 3 and 3: 18 MFs plus 2 evasion MFs carried, over safe 17
- seed 5, event 1830: black strain points 2 and endurance 2, want 4 and 4: 14 MFs plus 2 evasion MFs carried, over safe 12
- seed 6, event 606: brown strain points 2 and endurance 2, want 4 and 4: 17 MFs plus 2 evasion MFs carried, over safe 15
- seed 7, event 487: yellow strain points 2 and endurance 2, want 4 and 4: 14 MFs plus 2 evasion MFs carried, over safe 12
- seed 7, event 1860: blue strain points 1 and endurance 1, want 3 and 3: 16 MFs plus 2 evasion MFs carried, over safe 15
- seed 8, event 400: blue strain points 1 and endurance 1, want 3 and 3: 16 MFs plus 2 evasion MFs carried, over safe 15
- seed 9, event 848: black strain points 2 and endurance 2, want 4 and 4: 19 MFs plus 2 evasion MFs carried, over safe 17
- seed 9, event 1016: white strain points 3 and endurance 3, want 5 and 5: 12 MFs plus 2 evasion MFs carried, over safe 9
- seed 9, event 1456: white strain points 3 and endurance 3, want 5 and 5: 12 MFs plus 2 evasion MFs carried, over safe 9
- seed 10, event 503: purple strain points 2 and endurance 2, want 4 and 4: 14 MFs plus 2 evasion MFs carried, over safe 12
- and 16 more

### 7.3.2 Corner Strain Chart lookup (96)

- seed 1, event 1106: blue strain roll 14 cdm 2 points 2 gave none, want sideslip
- seed 3, event 405: white strain roll 13 cdm 1 points 3 gave none, want doubleSideslip
- seed 3, event 576: white strain roll 12 cdm 1 points 3 gave none, want sideslip
- seed 3, event 1023: red strain roll 17 cdm 0 points 2 gave none, want flip
- seed 3, event 1377: white strain roll 12 cdm 1 points 3 gave none, want sideslip
- seed 3, event 1843: white strain roll 17 cdm 1 points 3 gave none, want flip
- seed 4, event 904: red strain roll 13 cdm 2 points 3 gave none, want sideslip
- seed 4, event 1729: white strain roll 13 cdm 1 points 3 gave none, want doubleSideslip
- seed 4, event 2136: white strain roll 12 cdm 1 points 3 gave none, want sideslip
- seed 5, event 512: white strain roll 15 cdm 2 points 2 gave none, want doubleSideslip
- seed 5, event 521: black strain roll 14 cdm 1 points 3 gave none, want jostle
- seed 5, event 924: white strain roll 18 cdm 2 points 2 gave none, want rightHorse
- and 84 more

## Corner Strain Chart reading

Of 429 corner strain rolls, the engine's result matches the rulebook reading (rows: 3 dice minus CDM; columns: strain points) 333 times and the transposed reading (rows: strain points; columns: 3 dice minus CDM, 1 to 9+) 429 times; 0 match neither.

