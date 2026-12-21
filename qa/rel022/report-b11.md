# Simulation QA: Advanced Game with optional rules, by the book

Seeds 32201 to 32300; eight bots per race, seats overall: chaos 600, daredevil 100, veteran 100. Reproduce a race with `make simrun`, then `.build/release/SimRun audit --races 1 --seed <seed>` (add `--bots random` for a random field), then `python3 -I qa/audit.py`.

## Coverage

| Rule | Title | Checkable | Checks passed | Violations | Never exercised |
|---|---|---|---|---|---|
| 3.1 | Two to eight players | yes: player count of the field | 100 | 0 |  |
| 3.2 | Chariot placement | yes: car on a lane's rearmost gray box, team ahead, one chariot per lane | 800 | 0 |  |
| 3.3 | Faction selection | yes: with 2, 4 or 8 players each player draws until all eight are taken | 200 | 0 |  |
| 3.4 | Extra factions by roll-off | yes: only with 3, 5, 6 or 7 players sharing out all eight colours (--players) | 0 | 0 | **yes** |
| 3.5 | Filling out the race log | no: record-keeping; the log is the engine's state, reconciled under the rules that change it |  |  |  |
| 3.6 | Four Preparation Points | yes: one column per category, costs sum to 4 | 0 | 0 | **yes** |
| 3.6.1 | Driver hits chart | yes: die + driver modifier, at most 10 | 0 | 0 | **yes** |
| 3.6.2 | Ten boxes per wheel | yes: a wheel with 10 damage is destroyed | 18 | 0 |  |
| 3.6.3 | Team speed chart | yes: row by points, column by die | 0 | 0 | **yes** |
| 3.6.4 | Team endurance chart | yes: row by points, column by die | 0 | 0 | **yes** |
| 3.7 | Three eggs and three dolphins | yes: markers at the start | 100 | 0 |  |
| 3.8 | Start lanes: no attacks from gray squares | yes: attacks from start boxes; finish at end of back straight (see 10) | 2355 | 0 |  |
| 3.9 | Racing steward draws order | yes: covered by 5.2 | 1801 | 0 |  |
| 4 | Turn Speed up to team speed + CDM | yes: same check as 6.1.2 | 12590 | 0 |  |
| 5.1 | Turn Speeds written secretly | no: secrecy is a server/UI property; bots never see others' orders |  |  |  |
| 5.2 | Movement order drawn from the cup | yes: each turn's order is a permutation of the chariots on track | 1801 | 0 |  |
| 5.3 | Only the drawn chariot moves | yes: only the mover moves, except defences and forced results | 133671 | 0 |  |
| 5.5 | All factions move once per turn | yes: every chariot still racing gets its phase | 13460 | 0 |  |
| 6.1.2 | Turn Speed cap, no moving backwards | yes: written speed <= team speed + CDM; only brakes move back | 17139 | 0 |  |
| 6.2.1 | MFs only on listed actions | yes: every MF is a step, a brake, a sideslip or an attack | 121081 | 0 |  |
| 6.2.2 | All MFs must be used | yes: MFs spent == MFs available when the phase ends normally | 135992 | 0 |  |
| 6.2.3 | One counter per square | yes: occupancy after every move | 141667 | 0 |  |
| 6.3 | Forward move costs 1 MF | yes: team to next square in lane, car to team's old square | 103916 | 0 |  |
| 6.3.1 | Corner safe speed | yes: see 7.2 | 634 | 0 |  |
| 6.3.2 | Safe speed applies while team or car is in the corner | yes: trigger on team or car square | 28 | 0 |  |
| 6.4 | Lane change cost (inside 2, outside 1) | yes: cost per step | 11866 | 0 |  |
| 6.4.1 | Straight lane change: forward then sideways | yes: landing square geometry | 9043 | 0 |  |
| 6.4.2 | Corner lane change geometry | yes: landing square per docs/rulings.md 6.4.2 | 2823 | 0 |  |
| 6.4.3 | Inside lane change into a lower safe speed | yes: strain check on entering | 126 | 0 |  |
| 6.4.4 | Lane change into the spina or outer wall flips | yes: never attempted by bots | 11866 | 0 |  |
| 6.4.5 | Lane change needs two empty squares | yes: both landing squares unoccupied | 12616 | 0 |  |
| 6.5.1.1 | Corner strain endurance | yes: one endurance per MF over the lowest safe speed entered | 626 | 0 |  |
| 6.5.2 | Voluntary straining needs the whip | yes: whip in hand | 1559 | 0 |  |
| 6.5.2.1 | Straining prohibited | yes: no endurance, negative CDM, J/SS ban, or cutting a horse free | 1559 | 0 |  |
| 6.5.2.2 | Straining announced before moving | yes: strain roll before the first step | 1559 | 0 |  |
| 6.5.2.3 | Strain die added to Turn Speed | yes: die face matches MFs added | 1559 | 0 |  |
| 6.5.2.4 | Strain costs endurance | yes: endurance drops by MFs added | 1559 | 0 |  |
| 6.5.2.5 | Strain capped by endurance | yes: added = min(die, endurance) | 1559 | 0 |  |
| 6.6 | Braking needs endurance | yes: no brake with no endurance; brake n <= endurance | 4549 | 0 |  |
| 6.6.1 | Brake: 1 endurance per MF | yes: endurance drops by MFs braked | 4549 | 0 |  |
| 6.6.2 | Defensive brake: 2 endurance, back one square | yes: square behind must be free | 351 | 0 |  |
| 6.7 | Sideslip only when blocked or boxed in | yes: ruling: blocked, or no forward and lane-change route spends every MF (braking doesn't count) | 750 | 0 |  |
| 6.7.1 | Blocked: chariot directly ahead | yes: no forward or lane change while blocked | 115782 | 0 |  |
| 6.7.3 | Sideslip costs 3, sideways | yes: cost and landing square | 750 | 0 |  |
| 6.7.4 | Stuck: brake, else lose endurance and take a ram | yes: stuck only when no sideslip or brake is possible | 240 | 0 |  |
| 6.8 | Attack costs 1 MF, one per square | yes: see 9.1.1 and 9.1.4 | 1250 | 0 |  |
| 6.9 | Standing start die on turn 1 | yes: one die off the Turn Speed on turn 1 only | 0 | 0 | **yes** |
| 7.2 | Strain check when over the safe speed | yes: check due on entering a corner square at excess speed | 595 | 0 |  |
| 7.2.1 | One check per corner lane per phase | yes: no repeat check at the same or higher safe speed | 33694 | 0 |  |
| 7.2.2 | New check on moving to a lower safe speed | yes: inside lane change re-checks | 25 | 0 |  |
| 7.2.3 | Check again next phase | yes: each phase's first excess entry checks | 609 | 0 |  |
| 7.3.1 | Strain points = total speed - safe speed | yes: points on the event; includes whip and lash MFs | 611 | 0 |  |
| 7.3.2 | Corner Strain Chart lookup | yes: 3 dice minus CDM against points | 626 | 0 |  |
| 7.3.3 | Corner strain results | yes: S, SS, J, LH, RH, FP applied; J/SS strain bans enforced | 19109 | 0 |  |
| 7.3.3 FP | Strain result FP: flip | yes: chariot out of the race | 23 | 0 |  |
| 7.3.3 J | Strain result J: jostle, CDM -3, no straining while negative | yes: CDM and strain ban | 59 | 0 |  |
| 7.3.3 LH/RH | Strain result LH/RH: outside horse injured | yes: Horse Injury Table on horse 1 or 4 (ruling) | 53 | 0 |  |
| 7.3.3 S | Strain result S: sideslip outside, no inside move this turn | yes: landing square and inside ban | 61 | 0 |  |
| 7.3.3 SS | Strain result SS: two lanes out, no straining this turn and next | yes: landing squares and bans | 50 | 0 |  |
| 7.3.4 | Blocked forced sideslip rams; wall flips | yes: involuntary ram or flip | 22 | 0 |  |
| 7.3.5.3 | Jostle: MFs over the new maximum are lost | yes: spent <= capped MFs | 112 | 0 |  |
| 7.3.5.4 | CDM recovers by 1 each turn | yes: CDM at turn start | 12267 | 0 |  |
| 7.3.5.6 | Jostles are cumulative | yes: CDM drops by 3 from its current value | 59 | 0 |  |
| 7.4 | Wheel flip check after 2+ points of ram damage | yes: check follows the damage | 64 | 0 |  |
| 7.4.1 | Damaged wheel check at 14+ MFs or corner strain | yes: check at phase start and with strain checks | 12601 | 0 |  |
| 7.4.3 | Wheel check procedure | yes: 2 dice vs damage: > none, = +1, < flip | 271 | 0 |  |
| 7.4.4 | Each damaged wheel checked separately | yes: one check per damaged wheel | 25 | 0 |  |
| 8.2 | Endurance losses | yes: every endurance change has a listed cause (state reconciliation) | 12374 | 0 |  |
| 8.3 | Endurance is never regained | yes: endurance never rises | 12267 | 0 |  |
| 8.4.1 | Zero endurance: no straining, corner over safe speed flips | yes: flip on excess corner entry | 38 | 0 |  |
| 8.4.2 | Zero endurance: no braking | yes: no brake of any kind | 4703 | 0 |  |
| 8.4.3 | Zero endurance: team speed -1 each later turn | yes: fatigue at turn start | 12267 | 0 |  |
| 8.4.4 | Zero endurance: permanent modifier -1 | yes: modifier drops once, at once | 12693 | 0 |  |
| 8.5 | Below zero: lashes give no gain or loss | yes: lash team on an exhausted team | 13 | 0 |  |
| 9.1 | Only the mover attacks, not from gray squares | yes: attacker is the mover; not from start boxes | 2500 | 0 |  |
| 9.1.1 | Attack costs 1 MF | yes: counted in MFs spent | 1250 | 0 |  |
| 9.1.2 | Multiple attacks allowed | yes: one MF each | 1250 | 0 |  |
| 9.1.4 | One attack per square per phase | yes: car square not reused | 1250 | 0 |  |
| 9.2 | Attacker's car beside the target, not partly behind | yes: span geometry per docs/rulings.md | 2500 | 0 |  |
| 9.2.1 | Beside team: horses; beside car: driver or car | yes: target matches what is beside | 1250 | 0 |  |
| 9.3 | Defence: hold, brake or evade | yes: one of the three | 1732 | 0 |  |
| 9.3.1 | Evasion is a normal lane change away | yes: landing square, away from attacker | 804 | 0 |  |
| 9.3.1.1 | Evasion MFs come off the next phase | yes: speed loss next phase | 358 | 0 |  |
| 9.3.1.2 | Inside evasion into a corner can strain | yes: check at last phase's speed (ruling) | 46 | 0 |  |
| 9.3.1.3 | No evasion if the lane change is blocked | yes: landing squares free | 402 | 0 |  |
| 9.3.2 | Defence contest: 2 dice + CDM, defender wins ties | yes: totals and outcome | 894 | 0 |  |
| 9.4.1 | Lash team | yes: 1 die + CDM each (ruling); endurance and MF gain | 12730 | 0 |  |
| 9.4.2 | Lash driver factor and chart | yes: factor clamped -4..+5, chart lookup | 274 | 0 |  |
| 9.4.3 | Lash results B, S, M, W, G | yes: each result applied | 25298 | 0 |  |
| 9.4.3 B | Lash B: forced brake, else W | yes: back one square, 2 endurance | 28 | 0 |  |
| 9.4.3 G | Lash G: attacker loses the whip | yes: whip lost or kept by a whipless defender | 15 | 0 |  |
| 9.4.3 M | Lash M: die off next phase's speed | yes: speed loss | 24 | 0 |  |
| 9.4.3 S | Lash S: swerve away; wall flips; blocked rams | yes: landing square, strain on an inside swerve | 25 | 0 |  |
| 9.4.3 W | Lash W: hit, modifier steps, collapse, plus M | yes: hits and modifier | 32 | 0 |  |
| 9.5 | Horse Injury Table, car type +/-3 | yes: 2 dice + attacker car modifier | 1052 | 0 |  |
| 9.5.1 | Injury to the horse nearest the attacker | yes: horse, excess ignored, speed drops | 13078 | 0 |  |
| 9.5.2 | Dead horse: stops, endurance 1/4, 1/3, 1/2, then all | yes: endurance loss and stop | 2750 | 0 |  |
| 9.5.3 | Cutting a dead horse free | yes: one die per live horse minus CDM off the Turn Speed | 262 | 0 |  |
| 9.5.4 | Damage to Cars Table | yes: 3 dice + CDM(att) - CDM(def) | 160 | 0 |  |
| 9.5.5 | Wheel Damage Effect Chart | yes: 2 dice + opponent car modifier, wheel nearest | 12429 | 0 |  |
| 9.5.6 | Wheel check after damage, destroyed wheel flips | yes: see 7.4 | 25 | 0 |  |
| 9.6 | Involuntary ram attacks | yes: forced by charts; defender may defend | 6 | 0 |  |
| 9.6.1 | Team forced into a car: ram on the horses | yes: attacker is the other car | 56 | 0 |  |
| 9.6.2 | Car forced into a chariot: ram at CDM -3 | yes: penalty on the forced driver | 4 | 0 |  |
| 9.6.3 | Forced chariot: -1 speed next phase, stays put | yes: speed loss, no lane change | 6 | 0 |  |
| 10.1 | First chariot into each corner takes a marker | yes: marker per half lap, first only | 13265 | 0 |  |
| 10.2 | First to finish makes it the final turn | yes: final turn and race end | 4194 | 0 |  |
| 10.3 | Finishers leave the race, MFs left noted | yes: finish at end of back straight after 5 corners | 236 | 0 |  |
| 10.4 | First tiebreak: most MFs left | yes: standings | 100 | 0 |  |
| 10.5 | Second tiebreak: draw order | yes: standings | 100 | 0 |  |
| 11 | Reaction time (by the book countdowns) | no: a timing rule for people; bots answer instantly |  |  |  |
| 11 walk-away | A player who leaves (ruling: the race's walk-away choice; retire withdraws the chariot) | yes:  | 0 | 0 | **yes** |
| 11.3 | Time allotment for moving (a missed move goes straight ahead) | yes:  | 0 | 0 | **yes** |
| 11.7 | Announcing game turns (a missed Turn Speed repeats the last) | yes:  | 0 | 0 | **yes** |
| 11.7 corner | Ruling: outside By the book, a barred chariot in a corner times out to its safe speed | yes:  | 0 | 0 | **yes** |
| 12.1 | Flipped car stays as a wreck | yes: Advanced: each flip drops one wreck, landing after the mover's phase | 1946 | 0 |  |
| 12.2 | Wreck Location Chart | yes: 2 dice, lanes and squares from the flip square | 145 | 0 |  |
| 12.3 | Wreck landing outside the track | yes: clamped to the edge lane, then forward | 47 | 0 |  |
| 12.4 | Wreck ram attack | yes: a wreck landing on a chariot rams it | 4 | 0 |  |
| 13.1 | Critical Hits Table | yes: 2 dice after each W from a driver lash | 102 | 0 |  |
| 14.1 | Running over a wreck | yes: a jump only where a wreck lies | 114 | 0 |  |
| 14.2 | Running over a wreck: endurance die | yes: one die of endurance, paid as far as the team can | 118 | 0 |  |
| 14.3 | Running Over Wrecks Chart | yes: 3 dice minus CDM plus unpaid endurance | 343 | 0 |  |
| 15.1 | Runaway team completes its move | yes: the team runs on after its car flips | 274 | 0 |  |
| 15.2 | Runaway teams move when drawn | yes: runaways stay in the draw and move in their turn | 1666 | 0 |  |
| 15.2.1 | Runaway lane changes only to avoid | yes: sideways only with a chariot, team or wreck ahead | 24332 | 0 |  |
| 15.2.2 | Runaway runs at full team speed | yes: MFs used = team speed unless stopped behind a chariot | 1635 | 0 |  |
| 15.2.3 | Runaway teams never attack or brake | yes: no attack or brake by a runaway | 25582 | 0 |  |
| 15.2.4 | Runaway ignores safe speeds | yes: no strain checks for a runaway, except its empty car (16.7) | 1666 | 0 |  |
| 15.2.5 | Attacking a runaway team | yes: team only, defends at modifier 0, never brakes | 165 | 0 |  |
| 16.1 | Flipped driver is dragged | yes: only a dragged driver cuts loose | 53 | 0 |  |
| 16.2 | Cutting free | yes: 2 dice minus driver modifier against unchecked hits; dragged that many squares | 87 | 0 |  |
| 16.3 | Dragging damage | yes: one die, half rounded up, after each phase dragged | 1257 | 0 |  |
| 16.4 | Dragged driver can still finish | yes: a runaway dragging its driver can win | 0 | 0 | **yes** |
| 16.5 | Attacking a dragged driver | yes: team ram, chart points doubled | 894 | 0 |  |
| 16.6 | Dragged over a wreck | yes: the driver is killed | 24 | 0 |  |
| 16.7 | Empty car after a pull-out | yes: the car runs on behind the team and checks corners at CDM 0; a flip wrecks it | 0 | 0 | **yes** |
| 17.1 | Driver on foot moves from the next turn | yes: runs for cover at turn ends after the one he came free in | 66 | 0 |  |
| 17.2 | Driver on foot movement | yes: one square per two unmarked hits, no diagonals | 66 | 0 |  |
| 17.3 | Jumping the wall | yes: even die on a wall square, one roll per square along the wall | 114 | 0 |  |
| 17.4 | Running down a driver on foot | yes: the driver dies; a chariot loses a die of MFs | 14 | 0 |  |
| 20.1 | Stable chariots enter in place of a preparation | yes: each seat enters one or the other | 100 | 0 |  |
| 22.2 | Injuries carry over | yes: driver hits, wounds and horse damage as the stable sheet has them | 0 | 0 | **yes** |
| 22.2 fresh | Ruling: spent endurance, fatigue, weather, dazes and a lost whip don't carry over | yes:  | 0 | 0 | **yes** |
| 22.2 modifier | Ruling: the stable's own modifier, less the 13 hit thresholds already passed | yes:  | 0 | 0 | **yes** |
| 22.3 | Car repaired | yes: the stable's car | 0 | 0 | **yes** |
| 22.4 | No dead horse races | yes:  | 0 | 0 | **yes** |
| 27.1 | A more detailed specification | yes: 32 points off the Specification Chart, built as bought, nothing rolled | 2400 | 0 |  |
| 27.1 a | Horse order | yes: horse four no faster than one, two no faster than four, three no faster than two | 800 | 0 |  |
| 27.1 b | Long whip | yes: lash at the driver moved two columns right | 101 | 0 |  |
| 27.1 c | Scythe blades | yes: +2/+4 to side-ram damage from the facing wheel; lopsided: strain +2, wheel rolls -1 | 147 | 0 |  |
| 27.2 | Special weapons | yes: only bought when the host allows them | 6755 | 0 |  |
| 27.2 blinded | Weapon result: blinded | yes: seen at least once | 5 | 0 |  |
| 27.2 blowback | Weapon result: blowback | yes: seen at least once | 1 | 0 |  |
| 27.2 eyeWound | Weapon result: eyeWound | yes: seen at least once | 19 | 0 |  |
| 27.2 horseKilled | Weapon result: horseKilled | yes: seen at least once | 2 | 0 |  |
| 27.2 horseWound | Weapon result: horseWound | yes: seen at least once | 0 | 0 | **yes** |
| 27.2 killed | Weapon result: killed | yes: seen at least once | 15 | 0 |  |
| 27.2 majorHorseWound | Weapon result: majorHorseWound | yes: seen at least once | 2 | 0 |  |
| 27.2 majorWound | Weapon result: majorWound | yes: seen at least once | 41 | 0 |  |
| 27.2 minorWound | Weapon result: minorWound | yes: seen at least once | 62 | 0 |  |
| 27.2 sideslip | Weapon result: sideslip | yes: seen at least once | 11 | 0 |  |
| 27.2 swerveInto | Weapon result: swerveInto | yes: seen at least once | 9 | 0 |  |
| 27.2 thrownOut | Weapon result: thrownOut | yes: seen at least once | 4 | 0 |  |
| 27.3 | Horse carcasses | yes: left where a dead horse is cut free; jumped as a wreck at -1 | 32 | 0 |  |
| 27.4 | Critical horse hits | yes: two dice after a ram on the team: 9-11 more hits, 12 kills | 1276 | 0 |  |
| 27.5 | First turn acceleration | yes: two dice less the driver modifier off turn 1's Turn Speed | 1600 | 0 |  |
| 27.6 | Voluntary straining | yes: only with an S written with the Turn Speed; ruling: it then strains | 14149 | 0 |  |
| 27.7 | Weather | yes: initial roll, rain rechecks on even turns, lap rechecks after an initial 2 | 2346 | 0 |  |
| 27.8 | Rain | yes: team speed -1, wet strain modifiers, skids on lane changes | 1885 | 0 |  |
| 27.9 | Mud | yes: after three corners of rain: speed -2, safe speed -3, a third of the drag hits | 5 | 0 |  |
| 28 | Figure 8 track | yes: crossing squares are one patch of ground; bends are strain-checked | 0 | 0 | **yes** |
| 28.1 | Rear attack across the crossing | yes: car directly behind the defender's car; ram only | 0 | 0 | **yes** |
| 28.2 | Rear ram | yes: no brake, evade at -2; the defender puts the damage on a wheel or the driver | 0 | 0 | **yes** |
| 28.3 | Front attack across the crossing | yes: car directly ahead of the defender's team; a front lash rears the horses | 0 | 0 | **yes** |
| 28.4 | Bolting runaways | yes: a die on entering the crossing; 1 or 6 turns onto the other leg | 0 | 0 | **yes** |
| 28.5 | Front ram | yes: from ahead: the defender picks the horse; evade outside first | 0 | 0 | **yes** |

## Violations

None.
## Corner Strain Chart reading

Of 626 corner strain rolls, the engine's result matches the rulebook reading (rows: 3 dice minus CDM; columns: strain points) 626 times and the transposed reading (rows: strain points; columns: 3 dice minus CDM, 1 to 9+) 408 times; 0 match neither.

