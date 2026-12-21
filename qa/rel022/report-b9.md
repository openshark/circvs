# Simulation QA: Advanced Game with optional rules, by the book

Seeds 32001 to 32100; eight bots per race, seats overall: brawler 100, chaos 400, daredevil 100, steady 100, veteran 100. Reproduce a race with `make simrun`, then `.build/release/SimRun audit --races 1 --seed <seed>` (add `--bots random` for a random field), then `python3 -I qa/audit.py`.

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
| 3.6.2 | Ten boxes per wheel | yes: a wheel with 10 damage is destroyed | 26 | 0 |  |
| 3.6.3 | Team speed chart | yes: row by points, column by die | 0 | 0 | **yes** |
| 3.6.4 | Team endurance chart | yes: row by points, column by die | 0 | 0 | **yes** |
| 3.7 | Three eggs and three dolphins | yes: markers at the start | 100 | 0 |  |
| 3.8 | Start lanes: no attacks from gray squares | yes: attacks from start boxes; finish at end of back straight (see 10) | 2674 | 0 |  |
| 3.9 | Racing steward draws order | yes: covered by 5.2 | 2430 | 0 |  |
| 4 | Turn Speed up to team speed + CDM | yes: same check as 6.1.2 | 15643 | 0 |  |
| 5.1 | Turn Speeds written secretly | no: secrecy is a server/UI property; bots never see others' orders |  |  |  |
| 5.2 | Movement order drawn from the cup | yes: each turn's order is a permutation of the chariots on track | 2430 | 0 |  |
| 5.3 | Only the drawn chariot moves | yes: only the mover moves, except defences and forced results | 185514 | 0 |  |
| 5.5 | All factions move once per turn | yes: every chariot still racing gets its phase | 18312 | 0 |  |
| 6.1.2 | Turn Speed cap, no moving backwards | yes: written speed <= team speed + CDM; only brakes move back | 19392 | 0 |  |
| 6.2.1 | MFs only on listed actions | yes: every MF is a step, a brake, a sideslip or an attack | 169871 | 0 |  |
| 6.2.2 | All MFs must be used | yes: MFs spent == MFs available when the phase ends normally | 188160 | 0 |  |
| 6.2.3 | One counter per square | yes: occupancy after every move | 224386 | 0 |  |
| 6.3 | Forward move costs 1 MF | yes: team to next square in lane, car to team's old square | 153285 | 0 |  |
| 6.3.1 | Corner safe speed | yes: see 7.2 | 1598 | 0 |  |
| 6.3.2 | Safe speed applies while team or car is in the corner | yes: trigger on team or car square | 64 | 0 |  |
| 6.4 | Lane change cost (inside 2, outside 1) | yes: cost per step | 11614 | 0 |  |
| 6.4.1 | Straight lane change: forward then sideways | yes: landing square geometry | 9948 | 0 |  |
| 6.4.2 | Corner lane change geometry | yes: landing square per docs/rulings.md 6.4.2 | 1666 | 0 |  |
| 6.4.3 | Inside lane change into a lower safe speed | yes: strain check on entering | 106 | 0 |  |
| 6.4.4 | Lane change into the spina or outer wall flips | yes: never attempted by bots | 11614 | 0 |  |
| 6.4.5 | Lane change needs two empty squares | yes: both landing squares unoccupied | 12837 | 0 |  |
| 6.5.1.1 | Corner strain endurance | yes: one endurance per MF over the lowest safe speed entered | 1595 | 0 |  |
| 6.5.2 | Voluntary straining needs the whip | yes: whip in hand | 641 | 0 |  |
| 6.5.2.1 | Straining prohibited | yes: no endurance, negative CDM, J/SS ban, or cutting a horse free | 641 | 0 |  |
| 6.5.2.2 | Straining announced before moving | yes: strain roll before the first step | 641 | 0 |  |
| 6.5.2.3 | Strain die added to Turn Speed | yes: die face matches MFs added | 641 | 0 |  |
| 6.5.2.4 | Strain costs endurance | yes: endurance drops by MFs added | 641 | 0 |  |
| 6.5.2.5 | Strain capped by endurance | yes: added = min(die, endurance) | 641 | 0 |  |
| 6.6 | Braking needs endurance | yes: no brake with no endurance; brake n <= endurance | 3749 | 0 |  |
| 6.6.1 | Brake: 1 endurance per MF | yes: endurance drops by MFs braked | 3749 | 0 |  |
| 6.6.2 | Defensive brake: 2 endurance, back one square | yes: square behind must be free | 484 | 0 |  |
| 6.7 | Sideslip only when blocked or boxed in | yes: ruling: blocked, or no forward and lane-change route spends every MF (braking doesn't count) | 1223 | 0 |  |
| 6.7.1 | Blocked: chariot directly ahead | yes: no forward or lane change while blocked | 164899 | 0 |  |
| 6.7.3 | Sideslip costs 3, sideways | yes: cost and landing square | 1223 | 0 |  |
| 6.7.4 | Stuck: brake, else lose endurance and take a ram | yes: stuck only when no sideslip or brake is possible | 216 | 0 |  |
| 6.8 | Attack costs 1 MF, one per square | yes: see 9.1.1 and 9.1.4 | 1614 | 0 |  |
| 6.9 | Standing start die on turn 1 | yes: one die off the Turn Speed on turn 1 only | 0 | 0 | **yes** |
| 7.2 | Strain check when over the safe speed | yes: check due on entering a corner square at excess speed | 1540 | 0 |  |
| 7.2.1 | One check per corner lane per phase | yes: no repeat check at the same or higher safe speed | 64472 | 0 |  |
| 7.2.2 | New check on moving to a lower safe speed | yes: inside lane change re-checks | 18 | 0 |  |
| 7.2.3 | Check again next phase | yes: each phase's first excess entry checks | 1580 | 0 |  |
| 7.3.1 | Strain points = total speed - safe speed | yes: points on the event; includes whip and lash MFs | 1534 | 0 |  |
| 7.3.2 | Corner Strain Chart lookup | yes: 3 dice minus CDM against points | 1595 | 0 |  |
| 7.3.3 | Corner strain results | yes: S, SS, J, LH, RH, FP applied; J/SS strain bans enforced | 19796 | 0 |  |
| 7.3.3 FP | Strain result FP: flip | yes: chariot out of the race | 39 | 0 |  |
| 7.3.3 J | Strain result J: jostle, CDM -3, no straining while negative | yes: CDM and strain ban | 116 | 0 |  |
| 7.3.3 LH/RH | Strain result LH/RH: outside horse injured | yes: Horse Injury Table on horse 1 or 4 (ruling) | 104 | 0 |  |
| 7.3.3 S | Strain result S: sideslip outside, no inside move this turn | yes: landing square and inside ban | 147 | 0 |  |
| 7.3.3 SS | Strain result SS: two lanes out, no straining this turn and next | yes: landing squares and bans | 124 | 0 |  |
| 7.3.4 | Blocked forced sideslip rams; wall flips | yes: involuntary ram or flip | 43 | 0 |  |
| 7.3.5.3 | Jostle: MFs over the new maximum are lost | yes: spent <= capped MFs | 160 | 0 |  |
| 7.3.5.4 | CDM recovers by 1 each turn | yes: CDM at turn start | 13278 | 0 |  |
| 7.3.5.6 | Jostles are cumulative | yes: CDM drops by 3 from its current value | 116 | 0 |  |
| 7.4 | Wheel flip check after 2+ points of ram damage | yes: check follows the damage | 126 | 0 |  |
| 7.4.1 | Damaged wheel check at 14+ MFs or corner strain | yes: check at phase start and with strain checks | 15799 | 0 |  |
| 7.4.3 | Wheel check procedure | yes: 2 dice vs damage: > none, = +1, < flip | 961 | 0 |  |
| 7.4.4 | Each damaged wheel checked separately | yes: one check per damaged wheel | 50 | 0 |  |
| 8.2 | Endurance losses | yes: every endurance change has a listed cause (state reconciliation) | 13423 | 0 |  |
| 8.3 | Endurance is never regained | yes: endurance never rises | 13278 | 0 |  |
| 8.4.1 | Zero endurance: no straining, corner over safe speed flips | yes: flip on excess corner entry | 33 | 0 |  |
| 8.4.2 | Zero endurance: no braking | yes: no brake of any kind | 3960 | 0 |  |
| 8.4.3 | Zero endurance: team speed -1 each later turn | yes: fatigue at turn start | 13278 | 0 |  |
| 8.4.4 | Zero endurance: permanent modifier -1 | yes: modifier drops once, at once | 13596 | 0 |  |
| 8.5 | Below zero: lashes give no gain or loss | yes: lash team on an exhausted team | 6 | 0 |  |
| 9.1 | Only the mover attacks, not from gray squares | yes: attacker is the mover; not from start boxes | 3229 | 0 |  |
| 9.1.1 | Attack costs 1 MF | yes: counted in MFs spent | 1614 | 0 |  |
| 9.1.2 | Multiple attacks allowed | yes: one MF each | 1614 | 0 |  |
| 9.1.4 | One attack per square per phase | yes: car square not reused | 1614 | 0 |  |
| 9.2 | Attacker's car beside the target, not partly behind | yes: span geometry per docs/rulings.md | 3042 | 0 |  |
| 9.2.1 | Beside team: horses; beside car: driver or car | yes: target matches what is beside | 1521 | 0 |  |
| 9.3 | Defence: hold, brake or evade | yes: one of the three | 2126 | 0 |  |
| 9.3.1 | Evasion is a normal lane change away | yes: landing square, away from attacker | 1126 | 0 |  |
| 9.3.1.1 | Evasion MFs come off the next phase | yes: speed loss next phase | 512 | 0 |  |
| 9.3.1.2 | Inside evasion into a corner can strain | yes: check at last phase's speed (ruling) | 94 | 0 |  |
| 9.3.1.3 | No evasion if the lane change is blocked | yes: landing squares free | 563 | 0 |  |
| 9.3.2 | Defence contest: 2 dice + CDM, defender wins ties | yes: totals and outcome | 1240 | 0 |  |
| 9.4.1 | Lash team | yes: 1 die + CDM each (ruling); endurance and MF gain | 15904 | 0 |  |
| 9.4.2 | Lash driver factor and chart | yes: factor clamped -4..+5, chart lookup | 252 | 0 |  |
| 9.4.3 | Lash results B, S, M, W, G | yes: each result applied | 27367 | 0 |  |
| 9.4.3 B | Lash B: forced brake, else W | yes: back one square, 2 endurance | 25 | 0 |  |
| 9.4.3 G | Lash G: attacker loses the whip | yes: whip lost or kept by a whipless defender | 20 | 0 |  |
| 9.4.3 M | Lash M: die off next phase's speed | yes: speed loss | 11 | 0 |  |
| 9.4.3 S | Lash S: swerve away; wall flips; blocked rams | yes: landing square, strain on an inside swerve | 32 | 0 |  |
| 9.4.3 W | Lash W: hit, modifier steps, collapse, plus M | yes: hits and modifier | 21 | 0 |  |
| 9.5 | Horse Injury Table, car type +/-3 | yes: 2 dice + attacker car modifier | 1069 | 0 |  |
| 9.5.1 | Injury to the horse nearest the attacker | yes: horse, excess ignored, speed drops | 14169 | 0 |  |
| 9.5.2 | Dead horse: stops, endurance 1/4, 1/3, 1/2, then all | yes: endurance loss and stop | 3296 | 0 |  |
| 9.5.3 | Cutting a dead horse free | yes: one die per live horse minus CDM off the Turn Speed | 198 | 0 |  |
| 9.5.4 | Damage to Cars Table | yes: 3 dice + CDM(att) - CDM(def) | 350 | 0 |  |
| 9.5.5 | Wheel Damage Effect Chart | yes: 2 dice + opponent car modifier, wheel nearest | 13607 | 0 |  |
| 9.5.6 | Wheel check after damage, destroyed wheel flips | yes: see 7.4 | 31 | 0 |  |
| 9.6 | Involuntary ram attacks | yes: forced by charts; defender may defend | 26 | 0 |  |
| 9.6.1 | Team forced into a car: ram on the horses | yes: attacker is the other car | 103 | 0 |  |
| 9.6.2 | Car forced into a chariot: ram at CDM -3 | yes: penalty on the forced driver | 18 | 0 |  |
| 9.6.3 | Forced chariot: -1 speed next phase, stays put | yes: speed loss, no lane change | 26 | 0 |  |
| 10.1 | First chariot into each corner takes a marker | yes: marker per half lap, first only | 14278 | 0 |  |
| 10.2 | First to finish makes it the final turn | yes: final turn and race end | 5452 | 0 |  |
| 10.3 | Finishers leave the race, MFs left noted | yes: finish at end of back straight after 5 corners | 226 | 0 |  |
| 10.4 | First tiebreak: most MFs left | yes: standings | 100 | 0 |  |
| 10.5 | Second tiebreak: draw order | yes: standings | 100 | 0 |  |
| 11 | Reaction time (by the book countdowns) | no: a timing rule for people; bots answer instantly |  |  |  |
| 11 walk-away | A player who leaves (ruling: the race's walk-away choice; retire withdraws the chariot) | yes:  | 0 | 0 | **yes** |
| 11.3 | Time allotment for moving (a missed move goes straight ahead) | yes:  | 0 | 0 | **yes** |
| 11.7 | Announcing game turns (a missed Turn Speed repeats the last) | yes:  | 0 | 0 | **yes** |
| 11.7 corner | Ruling: outside By the book, a barred chariot in a corner times out to its safe speed | yes:  | 0 | 0 | **yes** |
| 12.1 | Flipped car stays as a wreck | yes: Advanced: each flip drops one wreck, landing after the mover's phase | 2649 | 0 |  |
| 12.2 | Wreck Location Chart | yes: 2 dice, lanes and squares from the flip square | 219 | 0 |  |
| 12.3 | Wreck landing outside the track | yes: clamped to the edge lane, then forward | 60 | 0 |  |
| 12.4 | Wreck ram attack | yes: a wreck landing on a chariot rams it | 4 | 0 |  |
| 13.1 | Critical Hits Table | yes: 2 dice after each W from a driver lash | 71 | 0 |  |
| 14.1 | Running over a wreck | yes: a jump only where a wreck lies | 188 | 0 |  |
| 14.2 | Running over a wreck: endurance die | yes: one die of endurance, paid as far as the team can | 192 | 0 |  |
| 14.3 | Running Over Wrecks Chart | yes: 3 dice minus CDM plus unpaid endurance | 524 | 0 |  |
| 15.1 | Runaway team completes its move | yes: the team runs on after its car flips | 422 | 0 |  |
| 15.2 | Runaway teams move when drawn | yes: runaways stay in the draw and move in their turn | 3460 | 0 |  |
| 15.2.1 | Runaway lane changes only to avoid | yes: sideways only with a chariot, team or wreck ahead | 57069 | 0 |  |
| 15.2.2 | Runaway runs at full team speed | yes: MFs used = team speed unless stopped behind a chariot | 3428 | 0 |  |
| 15.2.3 | Runaway teams never attack or brake | yes: no attack or brake by a runaway | 58684 | 0 |  |
| 15.2.4 | Runaway ignores safe speeds | yes: no strain checks for a runaway, except its empty car (16.7) | 3460 | 0 |  |
| 15.2.5 | Attacking a runaway team | yes: team only, defends at modifier 0, never brakes | 232 | 0 |  |
| 16.1 | Flipped driver is dragged | yes: only a dragged driver cuts loose | 80 | 0 |  |
| 16.2 | Cutting free | yes: 2 dice minus driver modifier against unchecked hits; dragged that many squares | 124 | 0 |  |
| 16.3 | Dragging damage | yes: one die, half rounded up, after each phase dragged | 1538 | 0 |  |
| 16.4 | Dragged driver can still finish | yes: a runaway dragging its driver can win | 2 | 0 |  |
| 16.5 | Attacking a dragged driver | yes: team ram, chart points doubled | 1251 | 0 |  |
| 16.6 | Dragged over a wreck | yes: the driver is killed | 16 | 0 |  |
| 16.7 | Empty car after a pull-out | yes: the car runs on behind the team and checks corners at CDM 0; a flip wrecks it | 0 | 0 | **yes** |
| 17.1 | Driver on foot moves from the next turn | yes: runs for cover at turn ends after the one he came free in | 48 | 0 |  |
| 17.2 | Driver on foot movement | yes: one square per two unmarked hits, no diagonals | 48 | 0 |  |
| 17.3 | Jumping the wall | yes: even die on a wall square, one roll per square along the wall | 113 | 0 |  |
| 17.4 | Running down a driver on foot | yes: the driver dies; a chariot loses a die of MFs | 8 | 0 |  |
| 20.1 | Stable chariots enter in place of a preparation | yes: each seat enters one or the other | 100 | 0 |  |
| 22.2 | Injuries carry over | yes: driver hits, wounds and horse damage as the stable sheet has them | 0 | 0 | **yes** |
| 22.2 fresh | Ruling: spent endurance, fatigue, weather, dazes and a lost whip don't carry over | yes:  | 0 | 0 | **yes** |
| 22.2 modifier | Ruling: the stable's own modifier, less the 13 hit thresholds already passed | yes:  | 0 | 0 | **yes** |
| 22.3 | Car repaired | yes: the stable's car | 0 | 0 | **yes** |
| 22.4 | No dead horse races | yes:  | 0 | 0 | **yes** |
| 27.1 | A more detailed specification | yes: 32 points off the Specification Chart, built as bought, nothing rolled | 2400 | 0 |  |
| 27.1 a | Horse order | yes: horse four no faster than one, two no faster than four, three no faster than two | 800 | 0 |  |
| 27.1 b | Long whip | yes: lash at the driver moved two columns right | 99 | 0 |  |
| 27.1 c | Scythe blades | yes: +2/+4 to side-ram damage from the facing wheel; lopsided: strain +2, wheel rolls -1 | 97 | 0 |  |
| 27.2 | Special weapons | yes: only bought when the host allows them | 8029 | 0 |  |
| 27.2 blinded | Weapon result: blinded | yes: seen at least once | 3 | 0 |  |
| 27.2 blowback | Weapon result: blowback | yes: seen at least once | 2 | 0 |  |
| 27.2 eyeWound | Weapon result: eyeWound | yes: seen at least once | 17 | 0 |  |
| 27.2 horseKilled | Weapon result: horseKilled | yes: seen at least once | 1 | 0 |  |
| 27.2 horseWound | Weapon result: horseWound | yes: seen at least once | 3 | 0 |  |
| 27.2 killed | Weapon result: killed | yes: seen at least once | 34 | 0 |  |
| 27.2 majorHorseWound | Weapon result: majorHorseWound | yes: seen at least once | 2 | 0 |  |
| 27.2 majorWound | Weapon result: majorWound | yes: seen at least once | 99 | 0 |  |
| 27.2 minorWound | Weapon result: minorWound | yes: seen at least once | 110 | 0 |  |
| 27.2 sideslip | Weapon result: sideslip | yes: seen at least once | 8 | 0 |  |
| 27.2 swerveInto | Weapon result: swerveInto | yes: seen at least once | 4 | 0 |  |
| 27.2 thrownOut | Weapon result: thrownOut | yes: seen at least once | 1 | 0 |  |
| 27.3 | Horse carcasses | yes: left where a dead horse is cut free; jumped as a wreck at -1 | 28 | 0 |  |
| 27.4 | Critical horse hits | yes: two dice after a ram on the team: 9-11 more hits, 12 kills | 1372 | 0 |  |
| 27.5 | First turn acceleration | yes: two dice less the driver modifier off turn 1's Turn Speed | 1600 | 0 |  |
| 27.6 | Voluntary straining | yes: only with an S written with the Turn Speed; ruling: it then strains | 16284 | 0 |  |
| 27.7 | Weather | yes: initial roll, rain rechecks on even turns, lap rechecks after an initial 2 | 2981 | 0 |  |
| 27.8 | Rain | yes: team speed -1, wet strain modifiers, skids on lane changes | 1320 | 0 |  |
| 27.9 | Mud | yes: after three corners of rain: speed -2, safe speed -3, a third of the drag hits | 2 | 0 |  |
| 28 | Figure 8 track | yes: crossing squares are one patch of ground; bends are strain-checked | 19812 | 0 |  |
| 28.1 | Rear attack across the crossing | yes: car directly behind the defender's car; ram only | 19 | 0 |  |
| 28.2 | Rear ram | yes: no brake, evade at -2; the defender puts the damage on a wheel or the driver | 84 | 0 |  |
| 28.3 | Front attack across the crossing | yes: car directly ahead of the defender's team; a front lash rears the horses | 85 | 0 |  |
| 28.4 | Bolting runaways | yes: a die on entering the crossing; 1 or 6 turns onto the other leg | 3008 | 0 |  |
| 28.5 | Front ram | yes: from ahead: the defender picks the horse; evade outside first | 74 | 0 |  |

## Violations

None.
## Corner Strain Chart reading

Of 1595 corner strain rolls, the engine's result matches the rulebook reading (rows: 3 dice minus CDM; columns: strain points) 1595 times and the transposed reading (rows: strain points; columns: 3 dice minus CDM, 1 to 9+) 1115 times; 0 match neither.

