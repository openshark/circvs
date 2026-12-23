"""Rulebook data for the auditor, transcribed from the rules text (Basic Game 3-10, Advanced Game 12-17, optional rules 27).

Interpretations the text leaves open come from docs/rulings.md and docs/player-notes.md and
are marked "ruling" where used.
"""

# Coverage catalogue: rule -> (title, checkable, why not / how).
RULES = {
    "3.1": ("Two to eight players", True, "player count of the field"),
    "3.2": ("Chariot placement", True, "car on a lane's rearmost gray box, team ahead, one chariot per lane"),
    "3.3": ("Faction selection", True, "with 2, 4 or 8 players each player draws until all eight are taken"),
    "3.4": ("Extra factions by roll-off", True, "only with 3, 5, 6 or 7 players sharing out all eight colours (--players)"),
    "3.5": ("Filling out the race log", False, "record-keeping; the log is the engine's state, reconciled under the rules that change it"),
    "3.6": ("Four Preparation Points", True, "one column per category, costs sum to 4"),
    "3.6.1": ("Driver hits chart", True, "die + driver modifier, at most 10"),
    "3.6.2": ("Ten boxes per wheel", True, "a wheel with 10 damage is destroyed"),
    "3.6.3": ("Team speed chart", True, "row by points, column by die"),
    "3.6.4": ("Team endurance chart", True, "row by points, column by die"),
    "3.7": ("Three eggs and three dolphins", True, "markers at the start"),
    "3.8": ("Start lanes: no attacks from gray squares", True, "attacks from start boxes; finish at end of back straight (see 10)"),
    "3.9": ("Racing steward draws order", True, "covered by 5.2"),
    "4": ("Turn Speed up to team speed + CDM", True, "same check as 6.1.2"),
    "5.1": ("Turn Speeds written secretly", False, "secrecy is a server/UI property; bots never see others' orders"),
    "5.2": ("Movement order drawn from the cup", True, "each turn's order is a permutation of the chariots on track"),
    "5.3": ("Only the drawn chariot moves", True, "only the mover moves, except defences and forced results"),
    "5.5": ("All factions move once per turn", True, "every chariot still racing gets its phase"),
    "6.1.2": ("Turn Speed cap, no moving backwards", True, "written speed <= team speed + CDM; only brakes move back"),
    "6.2.1": ("MFs only on listed actions", True, "every MF is a step, a brake, a sideslip or an attack"),
    "6.2.2": ("All MFs must be used", True, "MFs spent == MFs available when the phase ends normally"),
    "6.2.3": ("One counter per square", True, "occupancy after every move"),
    "6.3": ("Forward move costs 1 MF", True, "team to next square in lane, car to team's old square"),
    "6.3.1": ("Corner safe speed", True, "see 7.2"),
    "6.3.2": ("Safe speed applies while team or car is in the corner", True, "trigger on team or car square"),
    "6.4": ("Lane change cost (inside 2, outside 1)", True, "cost per step; 1 either way onto neutral ground in the Figure 8 crossing"),
    "6.4.1": ("Straight lane change: forward then sideways", True, "landing square geometry"),
    "6.4.2": ("Corner lane change geometry", True, "landing square per docs/rulings.md 6.4.2"),
    "6.4.3": ("Inside lane change into a lower safe speed", True, "strain check on entering"),
    "6.4.4": ("Lane change into the spina or outer wall flips", True, "never attempted by bots"),
    "6.4.5": ("Lane change needs two empty squares", True, "both landing squares unoccupied"),
    "6.5.1.1": ("Corner strain endurance", True, "one endurance per MF over the lowest safe speed entered"),
    "6.5.2": ("Voluntary straining needs the whip", True, "whip in hand"),
    "6.5.2.1": ("Straining prohibited", True, "no endurance, negative CDM, J/SS ban, or cutting a horse free"),
    "6.5.2.2": ("Straining announced before moving", True, "strain roll before the first step"),
    "6.5.2.3": ("Strain die added to Turn Speed", True, "die face matches MFs added"),
    "6.5.2.4": ("Strain costs endurance", True, "endurance drops by MFs added"),
    "6.5.2.5": ("Strain capped by endurance", True, "added = min(die, endurance)"),
    "6.6": ("Braking needs endurance", True, "no brake with no endurance; brake n <= endurance"),
    "6.6.1": ("Brake: 1 endurance per MF", True, "endurance drops by MFs braked"),
    "6.6.2": ("Defensive brake: 2 endurance, back one square", True, "square behind must be free"),
    "6.7": ("Sideslip only when blocked or boxed in", True, "ruling: blocked, or no forward and lane-change route spends every MF (braking doesn't count)"),
    "6.7.1": ("Blocked: chariot directly ahead", True, "no forward or lane change while blocked"),
    "6.7.3": ("Sideslip costs 3, sideways", True, "cost and landing square"),
    "6.7.4": ("Stuck: brake, else lose endurance and take a ram", True, "stuck only when no sideslip or brake is possible"),
    "6.8": ("Attack costs 1 MF, one per square", True, "see 9.1.1 and 9.1.4"),
    "6.9": ("Standing start die on turn 1", True, "one die off the Turn Speed on turn 1 only"),
    "7.2": ("Strain check when over the safe speed", True, "check due on entering a corner square at excess speed"),
    "7.2.1": ("One check per corner lane per phase", True, "no repeat check at the same or higher safe speed"),
    "7.2.2": ("New check on moving to a lower safe speed", True, "inside lane change re-checks"),
    "7.2.3": ("Check again next phase", True, "each phase's first excess entry checks"),
    "7.3.1": ("Strain points = total speed - safe speed", True, "points on the event; includes whip and lash MFs"),
    "7.3.2": ("Corner Strain Chart lookup", True, "3 dice minus CDM against points"),
    "7.3.3": ("Corner strain results", True, "S, SS, J, LH, RH, FP applied; J/SS strain bans enforced"),
    "7.3.3 S": ("Strain result S: sideslip outside, no inside move this turn", True, "landing square and inside ban"),
    "7.3.3 SS": ("Strain result SS: two lanes out, no straining this turn and next", True, "landing squares and bans"),
    "7.3.3 J": ("Strain result J: jostle, CDM -3, no straining while negative", True, "CDM and strain ban"),
    "7.3.3 LH/RH": ("Strain result LH/RH: outside horse injured", True, "Horse Injury Table on horse 1 or 4 (ruling)"),
    "7.3.3 FP": ("Strain result FP: flip", True, "chariot out of the race"),
    "7.3.4": ("Blocked forced sideslip rams; wall flips", True, "involuntary ram or flip"),
    "7.3.5.3": ("Jostle: MFs over the new maximum are lost", True, "spent <= capped MFs"),
    "7.3.5.4": ("CDM recovers by 1 each turn", True, "CDM at turn start"),
    "7.3.5.6": ("Jostles are cumulative", True, "CDM drops by 3 from its current value"),
    "7.4": ("Wheel flip check after 2+ points of ram damage", True, "check follows the damage"),
    "7.4.1": ("Damaged wheel check at 14+ MFs or corner strain", True, "check at phase start and with strain checks"),
    "7.4.3": ("Wheel check procedure", True, "2 dice vs damage: > none, = +1, < flip"),
    "7.4.4": ("Each damaged wheel checked separately", True, "one check per damaged wheel"),
    "8.2": ("Endurance losses", True, "every endurance change has a listed cause (state reconciliation)"),
    "8.3": ("Endurance is never regained", True, "endurance never rises"),
    "8.4.1": ("Zero endurance: no straining, corner over safe speed flips", True, "flip on excess corner entry"),
    "8.4.2": ("Zero endurance: no braking", True, "no brake of any kind"),
    "8.4.3": ("Zero endurance: team speed -1 each later turn", True, "fatigue at turn start"),
    "8.4.4": ("Zero endurance: permanent modifier -1", True, "modifier drops once, at once"),
    "8.5": ("Below zero: lashes give no gain or loss", True, "lash team on an exhausted team"),
    "9.1": ("Only the mover attacks, not from gray squares", True, "attacker is the mover; not from start boxes"),
    "9.1.1": ("Attack costs 1 MF", True, "counted in MFs spent"),
    "9.1.2": ("Multiple attacks allowed", True, "one MF each"),
    "9.1.4": ("One attack per square per phase", True, "car square not reused"),
    "9.2": ("Attacker's car beside the target, not partly behind", True, "span geometry per docs/rulings.md"),
    "9.2.1": ("Beside team: horses; beside car: driver or car", True, "target matches what is beside"),
    "9.3": ("Defence: hold, brake or evade", True, "one of the three"),
    "9.3.1": ("Evasion is a normal lane change away", True, "landing square, away from attacker"),
    "9.3.1.1": ("Evasion MFs come off the next phase", True, "speed loss next phase"),
    "9.3.1.2": ("Inside evasion into a corner can strain", True, "check at last phase's speed (ruling)"),
    "9.3.1.3": ("No evasion if the lane change is blocked", True, "landing squares free"),
    "9.3.2": ("Defence contest: 2 dice + CDM, defender wins ties", True, "totals and outcome"),
    "9.4.1": ("Lash team", True, "1 die + CDM each (ruling); endurance and MF gain"),
    "9.4.2": ("Lash driver factor and chart", True, "factor clamped -4..+5, chart lookup"),
    "9.4.3": ("Lash results B, S, M, W, G", True, "each result applied"),
    "9.4.3 B": ("Lash B: forced brake, else W", True, "back one square, 2 endurance"),
    "9.4.3 S": ("Lash S: swerve away; wall flips; blocked rams", True, "landing square, strain on an inside swerve"),
    "9.4.3 M": ("Lash M: die off next phase's speed", True, "speed loss"),
    "9.4.3 W": ("Lash W: hit, modifier steps, collapse, plus M", True, "hits and modifier"),
    "9.4.3 G": ("Lash G: attacker loses the whip", True, "whip lost or kept by a whipless defender"),
    "9.5": ("Horse Injury Table, car type +/-3", True, "2 dice + attacker car modifier"),
    "9.5.1": ("Injury to the horse nearest the attacker", True, "horse, excess ignored, speed drops"),
    "9.5.2": ("Dead horse: stops, endurance 1/4, 1/3, 1/2, then all", True, "endurance loss and stop"),
    "9.5.3": ("Cutting a dead horse free", True, "one die per live horse minus CDM off the Turn Speed"),
    "9.5.4": ("Damage to Cars Table", True, "3 dice + CDM(att) - CDM(def)"),
    "9.5.5": ("Wheel Damage Effect Chart", True, "2 dice + opponent car modifier, wheel nearest"),
    "9.5.6": ("Wheel check after damage, destroyed wheel flips", True, "see 7.4"),
    "9.6": ("Involuntary ram attacks", True, "forced by charts; defender may defend"),
    "9.6.1": ("Team forced into a car: ram on the horses", True, "attacker is the other car"),
    "9.6.2": ("Car forced into a chariot: ram at CDM -3", True, "penalty on the forced driver"),
    "9.6.3": ("Forced chariot: -1 speed next phase, stays put", True, "speed loss, no lane change"),
    "10.1": ("First chariot into each corner takes a marker", True, "marker per half lap, first only"),
    "10.2": ("First to finish makes it the final turn", True, "final turn and race end"),
    "10.3": ("Finishers leave the race, MFs left noted", True, "finish at end of back straight after 5 corners"),
    "10.4": ("First tiebreak: most MFs left", True, "standings"),
    "10.5": ("Second tiebreak: draw order", True, "standings"),
    "11": ("Reaction time (by the book countdowns)", False, "a timing rule for people; bots answer instantly"),
    "11 walk-away": ("A player who leaves (ruling: the race's walk-away choice; retire withdraws the chariot)", True, ""),
    "11.3": ("Time allotment for moving (a missed move goes straight ahead)", True, ""),
    "11.7": ("Announcing game turns (a missed Turn Speed repeats the last)", True, ""),
    "20.1": ("Stable chariots enter in place of a preparation", True, "each seat enters one or the other"),
    "22.2": ("Injuries carry over", True, "driver hits, wounds and horse damage as the stable sheet has them"),
    "22.2 fresh": ("Ruling: spent endurance, fatigue, weather, dazes and a lost whip don't carry over", True, ""),
    "22.2 modifier": ("Ruling: the stable's own modifier, less the 13 hit thresholds already passed", True, ""),
    "22.3": ("Car repaired", True, "the stable's car"),
    "22.4": ("No dead horse races", True, ""),
    "11.7 corner": ("Ruling: outside By the book, a barred chariot in a corner times out to its safe speed", True, ""),
    "12.1": ("Flipped car stays as a wreck", True, "Advanced: each flip drops one wreck, landing after the mover's phase"),
    "12.2": ("Wreck Location Chart", True, "2 dice, lanes and squares from the flip square"),
    "12.3": ("Wreck landing outside the track", True, "clamped to the edge lane, then forward"),
    "12.4": ("Wreck ram attack", True, "a wreck landing on a chariot rams it"),
    "13.1": ("Critical Hits Table", True, "2 dice after each W from a driver lash"),
    "14.1": ("Running over a wreck", True, "a jump only where a wreck lies"),
    "14.2": ("Running over a wreck: endurance die", True, "one die of endurance, paid as far as the team can"),
    "14.3": ("Running Over Wrecks Chart", True, "3 dice minus CDM plus unpaid endurance"),
    "15.1": ("Runaway team completes its move", True, "the team runs on after its car flips"),
    "15.2": ("Runaway teams move when drawn", True, "runaways stay in the draw and move in their turn"),
    "15.2.1": ("Runaway lane changes only to avoid", True, "sideways only with a chariot, team or wreck ahead"),
    "15.2.2": ("Runaway runs at full team speed", True, "MFs used = team speed unless stopped behind a chariot"),
    "15.2.3": ("Runaway teams never attack or brake", True, "no attack or brake by a runaway"),
    "15.2.4": ("Runaway ignores safe speeds", True, "no strain checks for a runaway, except its empty car (16.7)"),
    "15.2.5": ("Attacking a runaway team", True, "team only, defends at modifier 0, never brakes"),
    "16.1": ("Flipped driver is dragged", True, "only a dragged driver cuts loose"),
    "16.2": ("Cutting free", True, "2 dice minus driver modifier against unchecked hits; dragged that many squares"),
    "16.3": ("Dragging damage", True, "one die, half rounded up, after each phase dragged"),
    "16.4": ("Dragged driver can still finish", True, "a runaway dragging its driver can win"),
    "16.5": ("Attacking a dragged driver", True, "team ram, chart points doubled"),
    "16.6": ("Dragged over a wreck", True, "the driver is killed"),
    "16.7": ("Empty car after a pull-out", True, "the car runs on behind the team and checks corners at CDM 0; a flip wrecks it"),
    "17.1": ("Driver on foot moves from the next turn", True, "runs for cover at turn ends after the one he came free in"),
    "17.2": ("Driver on foot movement", True, "one square per two unmarked hits, no diagonals"),
    "17.3": ("Jumping the wall", True, "even die on a wall square, one roll per square along the wall"),
    "17.4": ("Running down a driver on foot", True, "the driver dies; a chariot loses a die of MFs"),
    "27.1": ("A more detailed specification", True, "32 points off the Specification Chart, built as bought, nothing rolled"),
    "27.1 a": ("Horse order", True, "horse four no faster than one, two no faster than four, three no faster than two"),
    "27.1 b": ("Long whip", True, "lash at the driver moved two columns right"),
    "27.1 c": ("Scythe blades", True, "+2/+4 to side-ram damage from the facing wheel; lopsided: strain +2, wheel rolls -1"),
    "27.2": ("Special weapons", True, "only bought when the host allows them"),
    "27.2 thrownOut": ("Weapon result: thrownOut", True, "seen at least once"),
    "27.2 swerveInto": ("Weapon result: swerveInto", True, "seen at least once"),
    "27.2 eyeWound": ("Weapon result: eyeWound", True, "seen at least once"),
    "27.2 sideslip": ("Weapon result: sideslip", True, "seen at least once"),
    "27.2 blinded": ("Weapon result: blinded", True, "seen at least once"),
    "27.2 blowback": ("Weapon result: blowback", True, "seen at least once"),
    "27.2 killed": ("Weapon result: killed", True, "seen at least once"),
    "27.2 majorWound": ("Weapon result: majorWound", True, "seen at least once"),
    "27.2 minorWound": ("Weapon result: minorWound", True, "seen at least once"),
    "27.2 horseWound": ("Weapon result: horseWound", True, "seen at least once"),
    "27.2 majorHorseWound": ("Weapon result: majorHorseWound", True, "seen at least once"),
    "27.2 horseKilled": ("Weapon result: horseKilled", True, "seen at least once"),
    "27.3": ("Horse carcasses", True, "left where a dead horse is cut free; jumped as a wreck at -1"),
    "27.4": ("Critical horse hits", True, "two dice after a ram on the team: 9-11 more hits, 12 kills"),
    "27.5": ("First turn acceleration", True, "two dice less the driver modifier off turn 1's Turn Speed"),
    "27.6": ("Voluntary straining", True, "only with an S written with the Turn Speed; ruling: it then strains"),
    "27.7": ("Weather", True, "initial roll, rain rechecks on even turns, lap rechecks after an initial 2"),
    "27.8": ("Rain", True, "team speed -1, wet strain modifiers, skids on lane changes"),
    "27.9": ("Mud", True, "after three corners of rain: speed -2, safe speed -3, a third of the drag hits"),
    "28": ("Figure 8 track", True, "crossing squares are one patch of ground; bends are strain-checked"),
    "28.1": ("Rear attack across the crossing", True, "car directly behind the defender's car; ram only"),
    "28.2": ("Rear ram", True, "no brake, evade at -2; the defender puts the damage on a wheel or the driver"),
    "28.3": ("Front attack across the crossing", True, "car directly ahead of the defender's team; a front lash rears the horses"),
    "28.4": ("Bolting runaways", True, "a die on entering the crossing; 1 or 6 turns onto the other leg"),
    "28.5": ("Front ram", True, "from ahead: the defender picks the horse; evade outside first"),
}

# 3.6.1: index die + modifier, 1..8.
DRIVER_HITS = [5, 6, 6, 7, 7, 8, 9, 10]
# 3.6.3: [points][die-1].
TEAM_SPEED = [
    ["5434", "4444", "5325", "5424", "5324", "4334"],
    ["6445", "6435", "5445", "6335", "5435", "5335"],
    ["7447", "7536", "7545", "7436", "6446", "7435"],
]
# 3.6.4
ENDURANCE = [
    [36, 33, 30, 27, 24, 21],
    [55, 52, 49, 46, 43, 40],
    [74, 71, 68, 65, 62, 59],
]
# Performance chart (docs/rulings.md 3.6): car cost.
CAR_COST = {"light": 0, "normal": 1, "heavy": 2}
# 9.5 / 9.5.5 footnotes: modifier the car gives its opponent's damage rolls.
CAR_MOD = {"light": -3, "normal": 0, "heavy": 3}

_STRAIN_SEQ = ["sideslip", "doubleSideslip", "jostle", "leftHorse", "rightHorse"]


def corner_strain(roll_minus_cdm, points):
    """7.3.2 chart. Rows: 3 dice minus CDM (4 or less .. 18 or more); columns: points 1..9+."""
    if points <= 0:
        return "none"
    v = max(4, min(18, roll_minus_cdm))
    c = min(points, 9)
    idx = c - 14 + v
    if idx < 0:
        return "none"
    return _STRAIN_SEQ[idx] if idx < len(_STRAIN_SEQ) else "flip"


# 9.4.2 Lash Factor Chart: rows dice 2..12, columns factor -4..+5.
_LASH_ROWS = {
    2: "M M B G W M S - M G",
    3: "G M G B B W B S G S",
    4: "B - W M B B W G M B",
    5: "G B M W M M G B S S",
    6: "- G B B W G M M B W",
    7: "G - G G G S S S S S",
    8: "- G - - S W W W W W",
    9: "M M M S - - - B W B",
    10: "M W S - - B B W - M",
    11: "W S - M B - B - B -",
    12: "S M - W M B - M B B",
}
_LASH_NAMES = {"-": "none", "B": "brake", "S": "swerve", "M": "movementLoss", "W": "wound", "G": "whipGrabbed"}


def lash_result(roll, factor):
    return _LASH_NAMES[_LASH_ROWS[roll].split()[factor + 4]]


def horse_injury(total):
    """9.5 Horse Injury Table."""
    for hi, pts in [(5, 0), (8, 1), (10, 2), (11, 3), (12, 4), (13, 5), (14, 6)]:
        if total <= hi:
            return pts
    return 8


def car_damage(total):
    """9.5.4 Damage to Cars Table."""
    if total <= 6:
        return "attacker"
    if total <= 9:
        return "both"
    if total <= 12:
        return "none"
    return "defender"


def wheel_damage(total):
    """9.5.5 Wheel Damage Effect Chart."""
    for hi, pts in [(4, 1), (7, 2), (9, 3), (11, 4), (12, 5), (13, 6), (14, 7)]:
        if total <= hi:
            return pts
    return 8


# 9.5.2: share of remaining endurance lost on the first, second and third dead horse; ruling: the fourth takes it all.
DEAD_HORSE_SHARE = {1: 4, 2: 3, 3: 2, 4: 1}


# 12.2 Wreck Location Chart: dice -> (lanes to the driver's right, squares forward).
WRECK_LOCATION = {2: (-1, 3), 3: (2, 5), 4: (0, 0), 5: (0, 2), 6: (0, 1), 7: (1, 3), 8: (-1, 1),
                  9: (1, 4), 10: (3, 2), 11: (4, 6), 12: (-3, 4)}


def critical_hit(roll):
    """13.1 Critical Hits Table."""
    return {2: "pulledOut", 3: "severeWound", 4: "armWound", 5: "eyeWound", 6: "surprise",
            7: "deepWound", 12: "entangled"}.get(roll, "none")


def wreck_jump(total):
    """14.3 Running Over Wrecks Chart; ruling: 12-16 read as car damaged."""
    if total <= 8:
        return "none"
    if total <= 10:
        return "jostle"
    if total <= 16:
        return "carDamaged"
    return "flip"
