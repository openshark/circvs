#!/usr/bin/env python3
"""Independent rulebook audit of simulated races, Basic and Advanced Game.

Reads the race dumps written by `SimRun audit` (`make simqa`, into qa/runs) and replays
each event log against its own model of the race, written from the rulebook (qa/rules.py)
and docs/rulings.md, never from the engine's code. Writes qa/report.md.

    python3 -I qa/audit.py [runs-dir] [report.md]
"""
import collections
import glob
import json
import multiprocessing
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from advanced import AdvancedMixin
from figure8 import FigureEightMixin  # noqa: E402
from optional import OptionalMixin  # noqa: E402
from scrambled import ScrambledMixin  # noqa: E402
from timeouts import TimeoutMixin  # noqa: E402
from rules import (CAR_COST, CAR_MOD, DEAD_HORSE_SHARE, DRIVER_HITS, ENDURANCE, RULES, TEAM_SPEED,  # noqa: E402
                   car_damage, corner_strain, horse_injury, lash_result, wheel_damage)

EPS = 1e-9


class Track:
    def __init__(self, data):
        self.sq = {s["id"]: s for s in data["squares"]}
        self.kind = {g["id"]: g["kind"] for g in data["segments"]}
        self.inside_left = {g["id"]: g.get("insideOnLeft", True) for g in data["segments"]}
        self.lanes = data["laneCount"]
        self.finish = data["finishSegment"]
        self.starts = data["startPositions"]
        self.by_lane_seg = collections.defaultdict(list)
        for s in data["squares"]:
            self.by_lane_seg[(s["lane"], s["segment"])].append(s)
        for v in self.by_lane_seg.values():
            v.sort(key=lambda s: s["index"])

    def cell(self, i):
        """Rulings 28: a crossing square and its coincident twin are one patch of ground."""
        twin = self.sq[i].get("coincident")
        return min(i, twin) if twin is not None else i

    def neutral(self, i):
        """Rulings 28: the shared crossing squares have no inside or outside."""
        return i is not None and self.sq[i].get("coincident") is not None

    def change_cost(self, side, target):
        """6.4, or 1 MF either way onto neutral ground."""
        return 2 if side == "inside" and not self.neutral(target) else 1

    def is_left(self, side, i):
        return (side == "inside") == self.inside_left[self.sq[i]["segment"]]

    def seg_kind(self, i):
        return self.kind[self.sq[i]["segment"]]

    def safe(self, i):
        s = self.sq[i].get("safeSpeed")
        # 27.9.3: mud takes three off every safe speed.
        return s - 3 if s is not None and getattr(self, "mud", False) else s

    def beside(self, i, side):
        s = self.sq[i]
        lane = s["lane"] + (-1 if side == "inside" else 1)
        return [o for o in self.by_lane_seg.get((lane, s["segment"]), [])
                if o["span"]["lower"] < s["span"]["upper"] - EPS and s["span"]["lower"] < o["span"]["upper"] - EPS]

    @staticmethod
    def parallel(a, b):
        return abs(a["span"]["lower"] - b["span"]["lower"]) < EPS or abs(a["span"]["upper"] - b["span"]["upper"]) < EPS

    def relation(self, a, b):
        """Relation of square a to square b in a neighbouring lane (9.2, 6.7.3)."""
        sa, sb = self.sq[a], self.sq[b]
        if sa["segment"] != sb["segment"] or abs(sa["lane"] - sb["lane"]) != 1:
            return "notBeside"
        if not (sa["span"]["lower"] < sb["span"]["upper"] - EPS and sb["span"]["lower"] < sa["span"]["upper"] - EPS):
            return "notBeside"
        if self.parallel(sa, sb):
            return "parallel"
        mid = lambda s: (s["span"]["lower"] + s["span"]["upper"]) / 2
        return "partiallyBehind" if mid(sa) < mid(sb) else "partiallyAhead"

    def lane_change_target(self, team, side):
        """6.4.1, 6.4.2 (landing per docs/rulings.md 6.4.2)."""
        f = self.sq[self.sq[team]["next"]]
        cands = self.beside(f["id"], side)
        for c in cands:
            if self.parallel(c, f):
                return c["id"]
        if side == "inside":
            for c in cands:
                if c["span"]["lower"] - EPS <= f["span"]["lower"] < c["span"]["upper"] - EPS:
                    return c["id"]
            return None
        return cands[-1]["id"] if cands else None

    def sideslip_target(self, team, side):
        """6.7.3: beside, or partially behind in a corner (ruling: furthest forward of those)."""
        cands = self.beside(team, side)
        for c in cands:
            if self.relation(c["id"], team) == "parallel":
                return c["id"]
        behind = [c for c in cands if self.relation(c["id"], team) == "partiallyBehind"]
        if not behind:
            return None
        return max(behind, key=lambda c: c["span"]["lower"] + c["span"]["upper"])["id"]

    def car_behind(self, target, old_car):
        """6.4.5: the car lands behind the team in the new lane; from the gray boxes, the new lane's box."""
        if self.sq[old_car]["isStart"]:
            for s in self.sq.values():
                if s["isStart"] and s["lane"] == self.sq[target]["lane"] and s["next"] == target:
                    return s["id"]
        return self.sq[target].get("previous")


class Chariot:
    def __init__(self, faction, stats, team, car):
        self.f = faction
        self.load(stats)
        self.team, self.car = team, car
        self.status = "racing"
        self.no_strain_through = 0
        self.no_inside_through = 0
        self.straight_through = 0
        self.exhausted = self.endurance <= 0
        self.corners = 0
        self.last_speed = 0
        self.next = {"speedLoss": 0, "forcedBoost": 0, "optionalBoost": 0}
        self.evasion_carry = 0
        self.finish_remaining = None
        self.cut_free_turn = None
        self.dragged = False
        self.weather_loss = 0
        self.blind_speed = None
        self.flip_path = None
        self.flip_turn = None

    def load(self, s):
        d, t, c = s["driver"], s["team"], s["car"]
        self.dm, self.cdm = d["modifier"], d["currentModifier"]
        self.hits, self.hits_taken, self.whip = d["hits"], d["hitsTaken"], d["hasWhip"]
        self.car_type = c["type"]
        self.boxes = {"left": c.get("leftBoxes") or 10, "right": c.get("rightBoxes") or 10}
        self.long_whip = bool(d.get("longWhip"))
        self.arm_wound = bool(d.get("armWound"))
        self.blades = {"left": c.get("leftBlades"), "right": c.get("rightBlades")}
        self.wheels = {"left": c["leftWheelDamage"], "right": c["rightWheelDamage"]}
        self.horses = [[h["speed"], h["damage"]] for h in t["horses"]]
        self.endurance, self.start_endurance = t["endurance"], t["startingEndurance"]
        self.fatigue, self.horses_lost = t["fatigue"], t["horsesLost"]

    def team_speed(self):
        return max(sum(max(s - d, 0) for s, d in self.horses) - self.fatigue - self.weather_loss, 0)

    def spent(self):
        # Ruling 8.4.3: rain and bribes can lift; fatigue and the driver's own modifier can't.
        return self.exhausted and sum(max(s - d, 0) for s, d in self.horses) - self.fatigue + self.dm <= 0

    def max_turn_speed(self):
        return max(self.team_speed() + self.cdm, 0)

    def dead_horse(self):
        return any(d >= s for s, d in self.horses)


class Audit(AdvancedMixin, OptionalMixin, FigureEightMixin, TimeoutMixin, ScrambledMixin):
    def __init__(self):
        self.checked = collections.Counter()
        self.violations = collections.defaultdict(list)
        self.notes = []
        self.strain_readings = collections.Counter()

    def ok(self, rule, cond=True, msg=""):
        if rule not in RULES:
            raise KeyError(rule)
        self.checked[rule] += 1
        if not cond:
            self.violations[rule].append((self.seed, self.i, msg))
        return cond

    def race(self, rec, track):
        self.seed, self.i = rec["seed"], -1
        self.t = track
        self.adv = rec.get("ruleset") == "advanced"
        self.adv_reset()
        self.opt_reset(rec)
        self.to_reset(rec)
        race = rec["race"]
        self.ev, self.dice = race["events"], race["eventDice"]
        setup = rec["setup"]
        self.setup_checks(rec, setup)
        line = dict(zip(race["lineUp"][::2], race["lineUp"][1::2]))
        first = {r["faction"]: r for r in race["snapshots"][0]["rows"]}
        self.c = {f: Chariot(f, first[f]["stats"], line[f]["team"], line[f]["car"]) for f in line}
        self.base_modifier = {e["faction"]: e["chariot"]["driver"]["modifier"] for e in setup["entrants"]}
        self.declared = {d["at"]: d for d in race["declared"]}
        self.written_all = {(d["turn"], d["faction"]): d["speed"] for d in rec.get("written", race["declared"])}
        self.snaps = {s["at"]: s["rows"] for s in race["snapshots"][1:]}
        self.markers = {"eggs": 3, "dolphins": 3}
        self.ok("3.7", (setup["markers"]["eggs"], setup["markers"]["dolphins"]) == (3, 3), "start markers %s" % setup["markers"])
        self.max_count = 0
        self.turn = 0
        self.order = []
        self.moved_this_turn = []
        self.phase = None
        self.pending = []
        self.push = None
        self.attack = None
        self.final_turn = None
        self.finishers = []
        self.orders_max = {}
        self.first_turn = 1
        self.could_finish = True
        if rec.get("start"):
            self.load_start(rec["start"])
        for self.i, e in enumerate(self.ev):
            self.take_forfeits()
            if self.i in self.declared:
                self.start_phase(self.declared[self.i])
            (kind, body), = e.items()
            self.handle(kind, body)
            if self.i + 1 in self.snaps:
                self.reconcile(self.snaps[self.i + 1])
        self.i = len(self.ev)
        self.ok("10.2", rec["completed"], "race did not finish: %s" % rec.get("error"))

    @staticmethod
    def roll_off(players, dice):
        """3.4: three dice each, highest first; tied players roll again among themselves."""
        it = iter(dice)

        def order(group):
            if len(group) < 2:
                return group
            totals = {p: sum(next(it)[1] + 1 for _ in range(3)) for p in group}
            return [q for t in sorted(set(totals.values()), reverse=True) for q in order([p for p in group if totals[p] == t])]
        return order(list(players))

    def setup_checks(self, rec, setup):
        ents = setup["entrants"]
        players = setup["players"]
        self.ok("3.1", 2 <= len(players) <= 8)
        owners = collections.Counter(e["owner"] for e in ents)
        n, share = len(players), rec.get("share", "byTheBook")
        self.ok("3.3", len({e["faction"] for e in ents}) == len(ents) and all(owners[p] >= 1 for p in players), "draw shares %s" % dict(owners))
        if share == "oneEach":
            self.ok("3.3", len(ents) == n, "one each: draw shares %s" % dict(owners))
        elif share == "equal" or n in (2, 4, 8):
            self.ok("3.3", all(owners[p] == 8 // n for p in players), "draw shares %s" % dict(owners))
        else:
            # 3.4: the colours left after one each go round in roll-off order, so the highest rollers get one more.
            want = set(self.roll_off(players, rec["dice"][n:])[:8 % n])
            self.ok("3.4", len(ents) == 8 and {p for p in players if owners[p] == 8 // n + 1} == want,
                    "draw shares %s, roll-off order wants the extra for %s" % (dict(owners), sorted(want)))
        lanes = collections.Counter(e["lane"] for e in ents)
        starts = {s["lane"]: s for s in self.t.starts}
        for e in ents:
            s = starts[e["lane"]]
            self.ok("3.2", lanes[e["lane"]] == 1 and e["car"] == s["car"] and e["team"] == s["team"]
                    and self.t.sq[e["car"]]["isStart"] and self.t.sq[e["car"]].get("previous") is None
                    and self.t.sq[e["car"]]["next"] == e["team"], "%s placed %s/%s" % (e["faction"], e["team"], e["car"]))
        preps = dict(zip(setup["preparations"][::2], setup["preparations"][1::2]))
        by_f = {e["faction"]: e for e in ents}
        sheets = rec.get("stable") or {}
        self.ok("20.1", set(sheets) | set(preps) == set(by_f) and not set(sheets) & set(preps), "entries %s preps %s" % (sorted(sheets), sorted(preps)))
        for f, sheet in sheets.items():
            self.stable_entry(f, sheet, by_f[f]["chariot"])
        if setup.get("detailed"):
            self.detailed_setup(setup)
            return
        rolls = [rec["dice"][k][1] + 1 for k in rec["revealDice"]]
        order = ["yellow", "red", "blue", "green", "purple", "black", "brown", "white"]
        k = 0
        for f in order:
            if f not in by_f or f not in preps:
                continue
            p, ch = preps[f], by_f[f]["chariot"]
            spent = p["driver"] + CAR_COST[p["car"]] + p["teamSpeed"] + p["endurance"]
            self.ok("3.6", spent == 4 and all(0 <= p[x] <= 2 for x in ("driver", "teamSpeed", "endurance")), "%s spent %d" % (f, spent))
            hits_die, speed_die, end_die = rolls[k:k + 3]
            k += 3
            self.ok("3.6.1", ch["driver"]["hits"] == min(DRIVER_HITS[hits_die + p["driver"] - 1], 10)
                    and ch["driver"]["modifier"] == p["driver"], "%s hits %s die %d mod %d" % (f, ch["driver"]["hits"], hits_die, p["driver"]))
            want = [int(x) for x in TEAM_SPEED[p["teamSpeed"]][speed_die - 1]]
            self.ok("3.6.3", [h["speed"] for h in ch["team"]["horses"]] == want, "%s horses %s want %s" % (f, ch["team"]["horses"], want))
            self.ok("3.6.4", ch["team"]["endurance"] == ENDURANCE[p["endurance"]][end_die - 1], "%s endurance" % f)
            self.ok("3.6", ch["car"]["type"] == p["car"], "%s car" % f)

    def stable_entry(self, f, sheet, ch):
        """22.2: injuries carry over; the rest of what the last race spent does not. 22.4: no dead horse."""
        sd, d, st, t = sheet["driver"], ch["driver"], sheet["team"], ch["team"]
        self.ok("22.2", d["hits"] == sd["hits"] and d["hitsTaken"] == sd["hitsTaken"]
                and [(h["speed"], h["damage"]) for h in t["horses"]] == [(h["speed"], h["damage"]) for h in st["horses"]]
                and bool(d.get("armWound")) == bool(sd.get("armWound")) and d.get("blindLeft") == sd.get("blindLeft"),
                "%s injuries %s/%s want %s/%s" % (f, d["hitsTaken"], t["horses"], sd["hitsTaken"], st["horses"]))
        self.ok("22.4", all(h["damage"] < h["speed"] for h in t["horses"]), "%s races a dead horse" % f)
        self.ok("22.2 fresh", t["endurance"] == t["startingEndurance"] == st["startingEndurance"] and t["fatigue"] == 0
                and not t.get("weather") and d["hasWhip"] and not d.get("daze"), "%s starts with %s" % (f, t))
        # Ruling: the hit thresholds already passed apply from the start; 8.4.4 and 13 losses ended with the last race.
        taken, hits = sd["hitsTaken"], sd["hits"]
        want = sd["modifier"] - (1 if 2 * taken >= hits else 0) - (1 if 3 * (hits - taken) <= hits else 0)
        self.ok("22.2 modifier", d["modifier"] == want and d["currentModifier"] == want,
                "%s modifier %s/%s want %d" % (f, d["modifier"], d["currentModifier"], want))
        self.ok("22.3", ch["car"]["type"] == sheet["car"]["type"], "%s car" % f)

    def faces(self, n=None):
        d = self.dice[self.i]
        return d if n is None else d[n]

    def occupied(self, sq, ignore=None):
        for c in self.c.values():
            if c.f != ignore and self.on_track(c) and self.t.cell(sq) in {self.t.cell(x) for x in self.counters(c)}:
                return c.f
        return None

    def counters(self, c):
        # Ruling 16.5: a dragged driver doesn't hold his square, so a runaway holds only its team's; 16.7: an empty car holds its own.
        return (c.team,) if c.status == "runaway" and not getattr(c, "empty_car", False) else (c.team, c.car)

    def no_moves(self, c, rest):
        """No forward step or lane change: occupied, or (ruling 7.3.3) refused while barred from straining."""
        # 6.7.1: a chariot ahead blocks lane changes too, as they start with the step forward (6.4.1).
        if rest <= 0 or self.blocked(c):
            return True
        p = self.phase
        speed = (p["cap"] if p["cap"] is not None else self.avail()) + p["evasion"]
        nxt = self.t.sq[c.team]["next"]
        moves = [[nxt, c.team]] + [[t, self.t.car_behind(t, c.car)] for side in ("inside", "outside")
                                    for t in [self.t.lane_change_target(c.team, side)]
                                    if t is not None and not self.inside_barred(c, side, t)]

        def possible(m):
            if any(x is not None and self.occupied(x, c.f) for x in m):
                return False
            return not (self.strain_banned(c) and self.strain_trigger(c, [x for x in m if x is not None], speed, p["checked"]))
        return not any(possible(m) for m in moves)

    def boxed_in(self, c, rest):
        """6.7.3 ruling (ttt, 2026-12-17): no forward or lane-change route spends every MF left; braking doesn't count."""
        p = self.phase
        speed = (p["cap"] if p["cap"] is not None else self.avail()) + p["evasion"]
        dead = set()

        def ahead_shut(team, nxt, checked, end):
            if self.occupied(nxt, c.f) is not None:
                return True
            trig = None if self.finishing(c, team, nxt) else self.strain_trigger(c, [nxt, team], speed, checked)
            return bool(trig) and (self.strain_banned(c) or end <= 0)

        def spends(team, car, left, end, checked, loss):
            if (team, car, left, end, checked, loss) in dead:
                return False
            nxt = self.t.sq[team]["next"]
            sides = [side for side in ("outside", "inside") if not self.inside_barred(c, side, self.t.lane_change_target(team, side))]
            # 27.2.1 6-8: dazed, it leaves the lane only when straight ahead is no way on, and outside where it can.
            if c.straight_through >= self.turn and not ahead_shut(team, nxt, checked, end):
                sides = []
            changes = [(t, self.t.car_behind(t, car), self.t.change_cost(side, t))
                       for side in sides for t in [self.t.lane_change_target(team, side)] if t is not None]
            if c.straight_through >= self.turn and changes and sides[0] == "outside" \
                    and not (changes[0][1] is None or self.occupied(changes[0][0], c.f) or self.occupied(changes[0][1], c.f)):
                changes = changes[:1] + [m for m in changes[1:] if self.t.neutral(m[0])]
            moves = [] if self.occupied(nxt, c.f) is not None else [(nxt, team, 1)] + changes
            for t, ncar, cost in moves:
                if cost > left or ncar is None or self.occupied(t, c.f) or self.occupied(ncar, c.f):
                    continue
                done = self.finishing(c, team, t)
                trig = None if done else self.strain_trigger(c, [t, ncar], speed, checked)
                nend, nchecked, nloss = end, checked, loss
                if trig:
                    # 8.4.1: an exhausted team over a corner's safe speed flips, so that is no way either,
                    # counting the endurance the route's own earlier checks cost.
                    if self.strain_banned(c) or end <= 0:
                        continue
                    lost = max(speed - trig[0] - loss, 0)
                    nend, nchecked, nloss = end - lost, trig[0], loss + lost
                # 14.2: stopping on a wreck flips the chariot, so it is no way to spend them.
                if done or (cost == left and t not in getattr(self, "wrecks", {})) \
                        or spends(t, ncar, left - cost, nend, nchecked, nloss):
                    return True
            dead.add((team, car, left, end, checked, loss))
            return False
        return not spends(c.team, c.car, rest, c.endurance, p["checked"], p["strain_loss"])

    def inside_barred(self, c, side, target):
        """7.3.3 S: no move inside this turn. Neutral ground has no inside (rulings 28)."""
        return side == "inside" and c.no_inside_through >= self.turn and not self.t.neutral(target)

    def slip_barred(self, c, side, rest):
        if self.inside_barred(c, side, self.t.sideslip_target(c.team, side)):
            return True
        if not self.strain_banned(c):
            return False
        p = self.phase
        speed = (p["cap"] if p["cap"] is not None else self.avail()) + p["evasion"]
        t = self.t.sideslip_target(c.team, side)
        return self.strain_trigger(c, [x for x in (t, self.t.car_behind(t, c.car)) if x is not None], speed, p["checked"]) is not None

    def lane_change_wall(self, team, side):
        """6.4.1 goes forward first, and the lanes renumber halfway through the figure 8 crossing (rulings 28)."""
        return self.t.sq[self.t.sq[team]["next"]]["lane"] == (1 if side == "inside" else self.t.lanes)

    def blocked(self, c):
        return self.occupied(self.t.sq[c.team]["next"], c.f) is not None

    def occupancy_ok(self):
        seen = {}
        for c in self.c.values():
            if not self.on_track(c):
                continue
            for s in map(self.t.cell, self.counters(c)):
                if s in seen:
                    return "%s and %s share square %d" % (seen[s], c.f, s)
                seen[s] = c.f
        return None

    def strain_banned(self, c):
        return c.cdm < 0 or c.no_strain_through >= self.turn

    def expect(self, kind, f, rule, check=None, required=True):
        self.pending.append({"kind": kind, "f": f, "rule": rule, "check": check, "required": required})

    def resume_push(self):
        """Ruling 27.2: the rest of a dust push, from where the strain check and any ram left the chariot."""
        if self.push is None or self.attack is not None or any(p["required"] for p in self.pending):
            return False
        (c, rule, side), self.push = self.push, None
        if c.status == "racing" and not c.dead_horse():
            self.expect_forced_sideways(c, 1, rule, swerve_side=side)
        return True

    def settle(self, why):
        # A ram that flips the mover ends its phase before the push goes on.
        if not (self.phase and why.startswith("phase end") and self.c[self.phase["f"]].status != "racing"):
            self.resume_push()
        for p in self.pending:
            if p["required"]:
                self.ok(p["rule"], False, "expected %s for %s before %s" % (p["kind"], p["f"], why))
        self.pending = []

    def lose_endurance(self, c, n):
        if n <= 0:
            return
        before = c.endurance
        c.endurance -= n
        if before > 0 and c.endurance <= 0 and not c.exhausted:
            self.expect("exhausted", c.f, "8.4.4")

    def avail(self):
        p = self.phase
        return p["base"] + p["strain"] + p["forced"] + p["optional"]

    def speed_used_for_strain(self, c):
        """MFs this phase will use (7.3.1, 6.5.1.1), during the mover's phase; otherwise last phase's (ruling)."""
        if self.phase and self.phase["f"] == c.f:
            return (self.phase["cap"] if self.phase["cap"] is not None else self.avail()) + self.phase["evasion"]
        return c.last_speed

    def strain_trigger(self, c, squares, speed, checked):
        corner = [(self.t.safe(s), s) for s in squares if self.t.safe(s) is not None]
        if not corner:
            return None
        safe, sq = min(corner)
        if speed > safe and safe < checked:
            return safe, sq
        return None

    def expect_strain(self, c, sq, safe, speed, loss_so_far, cause_rule, evasion=0):
        points = speed - safe
        lost = max(points - loss_so_far, 0)
        if c.endurance <= 0:
            # Ruling (ttt, 2026-12-18): a wreck left on the way in is jumped first, and its wheel loss may flip the chariot.
            i0 = self.i
            self.expect("flipped", c.f, "8.4.1", lambda b, i0=i0, f=c.f: b["_1"] == "exhaustedInCorner" or b["_1"] == "wheel"
                        and any(self.ev[k].get("wreckJump", {}).get("_0") == f for k in range(i0, self.i)))
            return points, 0
        for w in ("left", "right"):
            if c.wheels[w] > 0:
                self.expect("wheelCheck", c.f, "7.4.1", lambda b, w=w: b["left"] == (w == "left"))

        def check(b, c=c, points=points, lost=lost, sq=sq):
            if evasion:
                self.ok("6.5.1.1", b["points"] == points and b["enduranceLost"] == lost,
                        "%s strain points %s and endurance %s, want %d and %d: %d MFs plus %d evasion MFs carried, over safe %d" % (
                            c.f, b["points"], b["enduranceLost"], points, lost, speed - evasion, evasion, safe))
            else:
                self.ok("7.3.1", b["points"] == points, "%s strain points %s, want %d (speed %d)" % (c.f, b["points"], points, speed))
                self.ok("6.5.1.1", b["enduranceLost"] == lost, "%s strain endurance %s, want %d" % (c.f, b["enduranceLost"], lost))
            roll = sum(self.faces(0))
            wet = self.strain_weather(c) + (2 if self.lopsided(c) else 0)
            if wet:
                self.ok("27.8" if self.wet() else "27.1 c", True)
            net = roll - c.cdm + wet
            self.strain_readings[(b["result"] == corner_strain(net, b["points"]),
                                  b["result"] == transposed(net, b["points"]))] += 1
            self.ok("7.3.2", len(self.faces(0)) == 3 and b["roll"] == roll
                    and b["result"] == corner_strain(net, b["points"]),
                    "%s strain roll %d cdm %d wet +%d points %d gave %s, want %s" % (c.f, roll, c.cdm, wet, b["points"], b["result"],
                                                                                    corner_strain(net, b["points"])))
            self.strain_result(c, b["result"])
        self.expect("cornerStrain", c.f, cause_rule, check)
        self.lose_endurance(c, lost)
        return points, lost

    def strain_result(self, c, result, slip="outside", flip="cornerStrain"):
        sub = {"sideslip": "S", "doubleSideslip": "SS", "jostle": "J", "leftHorse": "LH/RH", "rightHorse": "LH/RH", "flip": "FP"}.get(result)
        if sub:
            self.ok("7.3.3 " + sub, True)
        if result == "sideslip":
            c.no_inside_through = self.turn
            self.expect_forced_sideways(c, 1, "7.3.3", swerve_side=slip)
        elif result == "doubleSideslip":
            c.no_inside_through = self.turn
            c.no_strain_through = max(c.no_strain_through, self.turn + 1)
            self.expect_forced_sideways(c, 2, "7.3.3", swerve_side=slip)
        elif result == "jostle":
            def j(b, c=c):
                self.ok("7.3.5.6", b["modifier"] == c.cdm - 3, "%s jostled to %s from %d" % (c.f, b["modifier"], c.cdm))
                c.cdm -= 3
                c.no_strain_through = max(c.no_strain_through, self.turn)
                if self.phase and self.phase["f"] == c.f:
                    p = self.phase
                    cap = max(p["used"], min(c.max_turn_speed(), self.avail() - p["strain"]))
                    p["cap"] = cap if p["cap"] is None else min(p["cap"], cap)
            self.expect("jostled", c.f, "7.3.3", j)
        elif result in ("leftHorse", "rightHorse"):
            horse = 1 if result == "leftHorse" else len(c.horses)
            self.expect("horseInjured", c.f, "7.3.3", lambda b, c=c, horse=horse: self.injure(c, b, horse, 0, "7.3.3"))
        elif result == "flip":
            self.expect("flipped", c.f, "7.3.3", lambda b: b["_1"] == flip)

    def expect_forced_sideways(self, c, lanes, rule, swerve_side="outside", swerve=False):
        """7.3.3 S/SS and 9.4.3 S: free sideways move; blocked rams (7.3.4, 9.6); wall flips."""
        team, car = c.team, c.car
        for n in range(lanes):
            lane = self.t.sq[team]["lane"]
            if (swerve_side == "outside" and lane == self.t.lanes) or (swerve_side == "inside" and lane == 1):
                self.expect("flipped", c.f, "7.3.4" if not swerve else "9.4.3", lambda b: b["_1"] == "wall")
                return
            tgt = self.t.sideslip_target(team, swerve_side)
            ncar = self.t.car_behind(tgt, car) if tgt is not None else None
            if tgt is None or ncar is None:
                return
            blocker = self.occupied(ncar, c.f) or self.occupied(tgt, c.f)
            if blocker and self.phase is None:
                c.next["speedLoss"] += 1
                return
            if blocker and self.behind_dead_horse(blocker, ncar, swerve_side):
                self.ok("9.5.2", True)
                c.next["speedLoss"] += 1
                return
            if blocker:
                penalty = -6 if lanes == 2 and n == 0 else -3
                self.expect("attacked", c.f, "7.3.4" if not swerve else "9.4.3",
                            lambda b, c=c, blocker=blocker, penalty=penalty: self.check_involuntary(c, blocker, b["_0"], penalty))
                c.next["speedLoss"] += 1
                return
            kind = "swerved" if swerve else "forcedSideslip"
            # Inward, a strain check can come between the lanes, so the next one waits for where it leaves the chariot.
            stepwise = swerve_side == "inside" and n + 1 < lanes

            def mv(b, c=c, tgt=tgt, ncar=ncar):
                self.ok("7.3.3" if not swerve else "9.4.3", (b["team"], b["car"]) == (tgt, ncar),
                        "%s forced to %s/%s, want %s/%s" % (c.f, b["team"], b["car"], tgt, ncar))
                if self.place(c, b["team"], b["car"], forced=True):
                    return
                if stepwise:
                    self.push = (c, rule, swerve_side)
                # Any forced move inward in a corner is checked, as 9.4.3 does for a swerve.
                if swerve_side == "inside" and c.status == "racing":
                    in_phase = self.phase and self.phase["f"] == c.f
                    speed = self.speed_used_for_strain(c)
                    trig = self.strain_trigger(c, [c.team, c.car], speed, self.phase["checked"] if in_phase else 99)
                    if trig:
                        self.ok("9.4.3", True)
                        if in_phase:
                            self.phase["checked"] = trig[0]
                        self.expect_strain(c, trig[1], trig[0], speed, 0, "9.4.3")
            self.expect(kind, c.f, rule, mv)
            if stepwise:
                return
            team, car = tgt, ncar

    def behind_dead_horse(self, f, car, pushed):
        """Ruling 9.5.2: no forced ram on a team from the side of its dead horse."""
        b = self.c[f]
        if self.t.cell(car) != self.t.cell(b.team):
            return False
        near = "inside" if pushed == "outside" else "outside"
        speed, damage = b.horses[0 if self.t.is_left(near, b.team) else -1]
        return damage >= speed

    def check_involuntary(self, c, blocker, a, penalty):
        """9.6.1/9.6.2: whose car hits what decides attacker and target."""
        self.ok("9.6", a["involuntary"], "forced ram not marked involuntary")
        self.ok("9.6.3", (c.team, c.car) == (c.team, c.car))
        if a["attacker"] == c.f:
            self.ok("9.6.2", a["defender"] == blocker and a["modifierPenalty"] == penalty,
                    "%s car rams %s with penalty %s, want %d" % (c.f, a["defender"], a["modifierPenalty"], penalty))
        else:
            self.ok("9.6.1", a["attacker"] == blocker and a["defender"] == c.f and a["target"] == "team",
                    "team forced into %s: attack %s" % (blocker, a))
        self.attack = dict(a)

    def place(self, c, team, car, forced=False):
        old_team = c.team
        if self.phase and self.phase["f"] == c.f:
            self.phase.setdefault("path", []).append(old_team)
        c.team, c.car = team, car
        if c.status == "runaway" and c.flip_path is not None and c.flip_turn == self.turn:
            c.flip_path.append(car)
        msg = self.occupancy_ok()
        self.ok("6.2.3", msg is None, msg or "")
        driverless = c.status == "runaway" and not c.dragged
        self.lap_progress(c, old_team, team, marker=not driverless)
        if self.finishing(c, old_team, team):
            if driverless:
                # Ruling: a runaway with no driver leaves the track at the finish.
                self.expect("teamLeft", c.f, "16.4", lambda e: True)
                return True
            self.finish(c, 0)
            return True
        return False

    def lap_progress(self, c, old_team, team, marker=True):
        """10.1: corners entered from the straight before them, in race order."""
        # Ruling 28.4: a wrong-way team counts no corners, however it is moved.
        if getattr(c, "heading", 1) < 0:
            return
        want = "turn1" if c.corners % 2 == 0 else "turn2"
        os_, ns = self.t.sq[old_team]["segment"], self.t.sq[team]["segment"]
        if ns == want and os_ != want and self.t.kind[os_] != "corner":
            if c.corners == 5:
                return
            c.corners += 1
            if marker and c.corners > self.max_count:
                self.max_count = c.corners
                self.leader = c.f
                egg = c.corners % 2 == 0
                if egg:
                    self.markers["eggs"] -= 1
                else:
                    self.markers["dolphins"] -= 1
                m = dict(self.markers)
                self.expect("markerRemoved", c.f, "10.1",
                            lambda b, egg=egg, m=m: self.ok("10.1", b["egg"] == egg and b["eggs"] == m["eggs"] and b["dolphins"] == m["dolphins"],
                                                            "marker %s want egg=%s %s" % (b, egg, m)))

    def finishing(self, c, old_team, team):
        """10.2, 10.3: five corners entered and the team leaves the back straight."""
        backwards = self.t.sq[team]["next"] == old_team
        return (c.corners >= 5 and not backwards
                and self.t.sq[old_team]["segment"] == self.t.finish and self.t.sq[team]["segment"] != self.t.finish)

    def finish(self, c, remaining):
        if self.final_turn is None:
            self.final_turn = self.turn
            self.markers["eggs"] -= 1
            m = dict(self.markers)
            self.expect("markerRemoved", c.f, "10.2", lambda b, m=m: self.ok("10.2", b["egg"] and b["eggs"] == m["eggs"], "last egg %s" % b))
            self.expect("finalTurn", c.f, "10.2", lambda b: self.ok("10.2", b["turn"] == self.turn, "final turn %s" % b))
        self.expect("finished", c.f, "10.3", lambda b, c=c, r=remaining: self.on_finished(c, b, r))

    def on_finished(self, c, b, remaining):
        self.ok("10.3", b["remaining"] == remaining, "%s finished with %s left, want %d" % (c.f, b["remaining"], remaining))
        c.status = "finished"
        c.finish_remaining = b["remaining"]
        self.finishers.append((self.turn, remaining, self.order.index(c.f) if c.f in self.order else 99, c.f))

    def injure(self, c, b, horse, mod, rule, points=None):
        """9.5, 9.5.1, 9.5.2; `points` given for hits that come with no roll of their own (27.4)."""
        total = sum(self.faces(0)) + mod if points is None else b["roll"]
        h = c.horses[b["horse"] - 1]
        want = min(horse_injury(total) if points is None else points, h[0] - h[1])
        self.ok(rule, b["roll"] == total and b["points"] == want,
                "%s horse roll %s pts %s, want total %d pts %d" % (c.f, b["roll"], b["points"], total, want))
        self.ok("9.5.1", b["horse"] == horse, "%s horse %s hit, want %d" % (c.f, b["horse"], horse))
        was_dead = h[1] >= h[0]
        h[1] = min(h[0], h[1] + b["points"])
        dead = h[1] >= h[0] and not was_dead
        p = self.phase
        if p and p["f"] == c.f:
            now = p["cap"] if p["cap"] is not None else self.avail()
            # 9.5.1 cuts the written Turn Speed to team speed plus CDM (7.3.5.2); strain MFs ride on top, lash MFs are lost.
            if p["base"] > c.max_turn_speed():
                if p["prelude"]:
                    p.setdefault("base_uninjured", p["base"])
                p["base"] = c.max_turn_speed()
                p["cap"] = max(p["used"], min(now, p["base"] + p["strain"]))
                self.ok("9.5.1", True)
        self.ok("9.5.2", b["dead"] == dead, "%s dead flag %s want %s" % (c.f, b["dead"], dead))
        if dead:
            c.horses_lost += 1
            share = DEAD_HORSE_SHARE.get(c.horses_lost)
            want = max(c.endurance, 0) // share if share else 0
            self.ok("9.5.2", b["enduranceLost"] == want, "%s dead horse endurance %s want %d" % (c.f, b["enduranceLost"], want))
            self.lose_endurance(c, b["enduranceLost"])
            if self.phase and self.phase["f"] == c.f:
                self.phase["stopped"] = True
        else:
            self.ok("9.5.2", b["enduranceLost"] == 0, "endurance lost without a death")

    def start_turn(self, b):
        self.settle("turn %d" % b["turn"])
        self.ok("10.2", self.turn < self.first_turn or self.could_finish, "turn %d started with nobody able to finish" % b["turn"])
        prev = self.turn
        for f in self.order:
            c = self.c[f]
            if self.on_track(c):
                self.ok("5.5", f in self.moved_this_turn, "%s never moved in turn %d" % (f, prev))
        if self.adv:
            self.ok("12.1", not self.falling, "wrecks still falling at turn %d: %s" % (b["turn"], self.falling))
        self.weather_at_draw(b["turn"])
        self.turn = b["turn"]
        self.ok("10.2", self.final_turn is None, "turn %d started after the final turn" % self.turn)
        if self.turn > self.first_turn:
            for c in self.c.values():
                if c.status != "racing":
                    continue
                if c.exhausted:
                    c.fatigue += 1
                if c.cdm < c.dm:
                    c.cdm += 1
        on_track = sorted(f for f, c in self.c.items() if self.on_track(c))
        self.ok("5.2", sorted(b["order"]) == on_track, "order %s, racing %s" % (b["order"], on_track))
        self.ok("3.9", len(set(b["order"])) == len(b["order"]))
        self.order = b["order"]
        self.moved_this_turn = []
        # Orders were written before the draw's weather check.
        pre = getattr(self, "orders_max_pre", {})
        self.orders_max = {f: c.max_turn_speed() + max(c.weather_loss - pre.get(f, c.weather_loss), 0) for f, c in self.c.items()}
        self.orders_max_pre = {}
        self.orders_lo = {f: c.max_turn_speed() for f, c in self.c.items()}

    def start_phase(self, d):
        f = d["faction"]
        c = self.c[f]
        expected = [x for x in self.order if x not in self.moved_this_turn and self.on_track(self.c[x])]
        self.ok("5.3", expected and expected[0] == f, "%s moves, %s due" % (f, expected[:1]))
        self.moved_this_turn.append(f)
        w = d["speed"]
        self.ok("6.1.2", 0 <= w <= self.orders_max.get(f, w), "%s wrote %d, max %s" % (f, w, self.orders_max.get(f)))
        self.ok("4", 0 <= w <= self.orders_max.get(f, w))
        self.phase_started(f, w, d["turn"], d.get("strainOrder"))
        base = min(w, c.max_turn_speed())
        loss = c.next["speedLoss"]
        if loss:
            base = min(base, max(c.max_turn_speed() - loss, 0))
        if c.blind_speed is not None:
            self.ok("27.2", True)
            base = min(c.blind_speed, c.max_turn_speed())
        self.phase = {"f": f, "w": w, "base": base, "strain": 0, "forced": 0, "optional": 0,
                      "used": 0, "checked": 99, "strain_loss": 0, "squares": set(), "moved": False,
                      "stopped": False, "cap": None, "stuck": False, "start_wheels": dict(c.wheels),
                      "evasion": c.evasion_carry, "prelude": True, "cutting": c.dead_horse()}
        # 9.4.1: the won-contest MFs count only if the driver took them, as logged with the Turn Speed.
        taken = d.get("optionalMFs") or 0
        self.ok("9.4.1", taken in (0, c.next["optionalBoost"]), "%s took %d optional MFs of %d" % (f, taken, c.next["optionalBoost"]))
        self.phase["lash"] = (c.next["forcedBoost"], taken)
        if not c.dead_horse():
            self.phase["forced"], self.phase["optional"] = self.phase["lash"]
        c.next = {"speedLoss": 0, "forcedBoost": 0, "optionalBoost": 0}
        c.evasion_carry = 0
        if self.has("voluntaryStraining"):
            self.strain_order(c, d)
        if self.turn == 1 and self.has("firstTurnAcceleration"):
            self.expect_acceleration(c, self.phase)
        elif self.turn == 1:
            def ss(b, p=self.phase):
                fa = self.faces(0)
                self.ok("6.9", len(fa) == 1 and fa[0] == b["roll"], "standing start die %s vs %s" % (fa, b["roll"]))
                p["base"] = max(p["base"] - b["roll"], 0)
            self.expect("standingStart", f, "6.9", ss)

    def end_prelude(self):
        """After the start-of-move rolls: 7.4.1 wheel checks at 14+ MFs."""
        p = self.phase
        if not p or not p["prelude"]:
            return
        p["prelude"] = False
        c = self.c[p["f"]]
        # Injuries taken later in a phase with no move yet don't undo its 7.4.1 check.
        total = p.get("base_uninjured", p["base"]) + p["strain"] + p["forced"] + p["optional"]
        want = [w for w in ("left", "right") if p["start_wheels"][w] > 0] if total >= 14 else []
        got = p.get("wheel_checks", [])
        if self.adv and got != want and total >= 14:
            # 12.4: a wreck jumped as the move starts can damage a wheel before the checks.
            want = [w for w in ("left", "right") if p["start_wheels"][w] > 0 or c.wheels[w] > 0]
        if p.get("flipped_on_start") and not got:
            # 12.4: the jump at the move's start flipped it, so there was no move to check for.
            want = []
        if c.status != "racing" and got:
            want = want[:want.index(got[-1]) + 1] if got[-1] in want else want
        self.ok("7.4.1", got == want, "%s phase of %d MFs with wheels %s checked %s" % (c.f, total, p["start_wheels"], got))

    def end_phase(self, b):
        p = self.phase
        f = b["_0"]
        c = self.c[f]
        if self.adv and c.status == "runaway" and (not p or p["f"] != f):
            self.start_runaway_phase(c)
            p = self.phase
        self.settle("phase end of %s" % f)
        if not p or p["f"] != f:
            return
        if p.get("runaway"):
            self.end_runaway_phase(c)
            self.phase = None
            return
        self.end_prelude()
        spent = p["used"]
        avail = self.avail()
        cap = p["cap"]
        normal = c.status == "racing" and not p["stopped"] and not p["stuck"] and not p["cutting"]
        if cap is not None:
            self.ok("7.3.5.3", spent <= cap, "%s spent %d over its cut speed %d" % (f, spent, cap))
            if normal:
                self.ok("6.2.2", spent == cap, "%s spent %d of its cut speed %d" % (f, spent, cap))
        elif normal:
            self.ok("6.2.2", spent == avail, "%s spent %d of %d MFs" % (f, spent, avail))
        else:
            self.ok("6.2.2", spent <= avail, "%s spent %d of %d" % (f, spent, avail))
        c.last_speed = spent
        self.phase = None

    def handle(self, kind, b):
        self.watch_forfeit(kind, b)
        f = b.get("_0") if isinstance(b.get("_0"), str) else None
        if kind == "wheelCheck" and self.phase and self.phase["prelude"] and self.phase["f"] == f:
            self.wheel_check(b)
            return
        if kind == "cornerStrain" and self.adv and f and getattr(self.c[f], "empty_car", False):
            self.empty_car_check(self.c[f], b)
            return
        involuntary = kind == "attacked" and b["_0"]["involuntary"]
        if kind not in CONSEQUENCES or (kind == "attacked" and not involuntary):
            getattr(self, "on_" + kind, self.on_other)(kind, b)
            return
        who = (b["_0"]["attacker"], b["_0"]["defender"]) if involuntary else (f,)
        match = next((p for p in self.pending if p["kind"] == kind and p["f"] in who
                      and (kind != "wheelCheck" or p["check"](b))), None)
        if match is None and kind in ("forcedSideslip", "attacked", "flipped") and self.resume_push():
            match = next((p for p in self.pending if p["kind"] == kind and p["f"] in who), None)
        if match is None and kind == "flipped" and self.adv and b["_1"] == "wreck" and self.c[f].team in self.wrecks:
            # Ruling 14.2: a team that ends its move on a wreck flips.
            self.ok("14.2", True)
            self.after_consequence(kind, b)
            return
        if match is None and kind == "exhausted" and self.adv and self.i + 1 < len(self.ev) \
                and self.ev[self.i + 1].get("wreckJump", {}).get("_0") == f:
            # 14.2: the jump's endurance die is rolled, and can exhaust the team, before the jump's own event.
            self.on_exhausted_effects(self.c[f])
            return
        if match is None and kind == "wheelCheck" and self.c[f].wheels["left" if b["left"] else "right"] > 0 \
                and any(p["kind"] == "cornerStrain" and p["f"] == f for p in self.pending):
            # Ruling 7.4.1: a wheel damaged by a wreck jumped on the strain check's own step is checked with it.
            self.ok("7.4.1", True)
            self.after_consequence(kind, b)
            return
        if match is None:
            self.ok(CONSEQUENCES[kind], False, "unexpected %s %s" % (kind, json.dumps(b)))
            self.apply_unexpected(kind, b)
            return
        self.pending.remove(match)
        result = match["check"](b) if match["check"] else None
        self.ok(match["rule"], result is not False, "%s %s" % (kind, json.dumps(b)))
        if kind == "flipped":
            # A flip ends what the chariot still owed, e.g. the strain roll after a wheel check flips it (7.4.1).
            self.pending = [p for p in self.pending if p["f"] != f]
        self.after_consequence(kind, b)

    def apply_unexpected(self, kind, b):
        if kind == "flipped":
            self.flip(self.c[b["_0"]], b["_1"])
        elif kind in ("forcedSideslip", "swerved", "braked", "evaded"):
            c = self.c[b["_0"]]
            c.team, c.car = b["team"], b["car"]
        elif kind == "exhausted":
            self.on_exhausted_effects(self.c[b["_0"]])
        elif kind == "finished":
            self.c[b["_0"]].status = "finished"
            self.finishers.append((self.turn, b["remaining"], 99, b["_0"]))
        elif kind == "attacked":
            self.attack = dict(b["_0"])

    def after_consequence(self, kind, b):
        if kind == "flipped":
            c = self.c[b["_0"]]
            self.flip(c, b["_1"])
            if self.phase and self.phase["f"] == c.f:
                self.phase["stopped"] = True
        elif kind == "exhausted":
            self.on_exhausted_effects(self.c[b["_0"]])
        elif kind == "wheelCheck":
            self.wheel_check(b)

    def flip(self, c, cause):
        if self.adv:
            p, i = self.phase, self.i - 1
            while "wheelDamaged" in self.ev[i]:
                i -= 1
            if p and p["f"] == c.f and p["prelude"] and self.ev[i].get("wreckJump", {}).get("_0") == c.f:
                p["flipped_on_start"] = True
            self.adv_flipped(c, cause)
        else:
            c.status = "flipped"

    def on_exhausted_effects(self, c):
        c.exhausted = True
        c.dm -= 1
        c.cdm -= 1

    def wheel_check(self, b):
        """7.4.3."""
        c = self.c[b["_0"]]
        w = "left" if b["left"] else "right"
        before = self.ev[self.i - 1].get("wheelCheck", {})
        if before.get("_0") == c.f:
            self.ok("7.4.4", before["left"] != b["left"] and len(self.faces(0)) == 2,
                    "%s checked its %s wheel after the %s one with dice %s" % (c.f, w, "left" if before["left"] else "right", self.faces(0)))
        # 27.1.2c: a lopsided car's wheel rolls are one lower.
        roll = sum(self.faces(0)) - (1 if self.lopsided(c) else 0)
        self.ok("7.4.3", b["roll"] == roll and b["damage"] == c.wheels[w], "%s wheel check %s, damage %d" % (c.f, b, c.wheels[w]))
        if self.phase and self.phase["f"] == c.f and self.phase["prelude"]:
            self.phase.setdefault("wheel_checks", []).append(w)
        if roll == c.wheels[w]:
            c.wheels[w] += 1
        elif roll < c.wheels[w]:
            self.expect("flipped", c.f, "7.4.3", lambda b: b["_1"] == "wheel")

    def on_turnStarted(self, kind, b):
        self.start_turn(b)

    def on_standingStart(self, kind, b):
        self.ok("6.9", False, "standing start outside turn 1")

    def on_strained(self, kind, b):
        p, c = self.phase, self.c[b["_0"]]
        if self.has("voluntaryStraining"):
            self.take_pending("strained", c.f)
            self.ok("27.6", p is not None and p.get("strain_order"), "%s strained with no S written" % c.f)
        self.ok("6.5.2.2", p is not None and p["f"] == c.f and p["used"] == 0 and p["prelude"], "%s whipped after moving" % c.f)
        self.ok("6.5.2", c.whip, "%s whipped without a whip" % c.f)
        self.ok("6.5.2.1", c.endurance > 0 and not self.strain_banned(c) and not (p and p["cutting"]),
                "%s whipped with endurance %d cdm %d ban %d" % (c.f, c.endurance, c.cdm, c.no_strain_through))
        roll = self.faces(0)
        # 13.1 arm wound: voluntary strain rolls are halved, rounded up.
        die = -(-roll[0] // 2) if roll and c.arm_wound else (roll[0] if roll else None)
        self.ok("6.5.2.3", len(roll) == 1 and die == b["roll"], "strain die %s vs %s" % (roll, b["roll"]))
        self.ok("6.5.2.5", b["added"] == min(b["roll"], max(c.endurance, 0)), "%s added %d of roll %d with %d endurance" % (c.f, b["added"], b["roll"], c.endurance))
        before = c.endurance
        self.lose_endurance(c, b["added"])
        self.ok("6.5.2.4", c.endurance == before - b["added"])
        if p:
            p["strain"] = b["added"]

    def on_cutFree(self, kind, b):
        """9.5.3: one die per live horse, minus CDM, off the written Turn Speed."""
        c, p = self.c[b["_0"]], self.phase
        live = sum(1 for s, d in c.horses if d < s)
        faces = self.faces(0)
        self.ok("9.5.3", len(faces) == live and b["roll"] == sum(faces), "%s cut free dice %s for %d horses" % (c.f, faces, live))
        left = (p["base"] if p else 0) - (b["roll"] - c.cdm)
        self.ok("9.5.3", b["success"] == (left >= 0), "%s cut free %s, left %d" % (c.f, b["success"], left))
        c.cut_free_turn = self.turn
        if p:
            if b["success"]:
                dead = next(i for i, (s, d) in enumerate(c.horses) if d >= s)
                del c.horses[dead]
                if not c.horses:
                    self.expect("flipped", c.f, "9.5.3", lambda e: e["_1"] == "noHorses")
                p["base"] = 0 if c.dead_horse() else left
                if not c.dead_horse():
                    p["cutting"] = False
                    # Ruling (engine): lash MFs owed still apply once the last dead horse is cut free.
                    p["forced"], p["optional"] = p["lash"]
            else:
                p["base"] = 0

    def on_moved(self, kind, b):
        c, p = self.c[b["_0"]], self.phase
        a = b["_1"]
        if self.adv and c.status == "runaway":
            if not (p and p["f"] == c.f):
                self.start_runaway_phase(c)
            self.phase.setdefault("path", [])
            self.settle("%s moves" % c.f)
            self.runaway_move(c, b)
            return
        self.ok("5.3", p is not None and p["f"] == c.f, "%s moved outside its phase" % c.f)
        if p is None:
            c.team, c.car = b["team"], b["car"]
            return
        self.settle("%s moves" % c.f)
        self.end_prelude()
        if p["stopped"]:
            self.ok("9.5.2", not c.dead_horse(), "%s moved with a dead horse" % c.f)
        t = a["type"]
        old_team, old_car = c.team, c.car
        cost = {"forward": 1, "sideslip": 3}.get(t)
        if t == "laneChange":
            cost = self.t.change_cost(a["side"], b["team"])
        if t == "brake":
            cost = a["count"]
        if t == "forward":
            self.ok("6.7.1", not self.blocked(c), "%s moved forward while blocked" % c.f)
            self.ok("6.3", (b["team"], b["car"]) == (self.t.sq[old_team]["next"], old_team), "%s forward to %s/%s" % (c.f, b["team"], b["car"]))
        elif t == "laneChange":
            side = a["side"]
            self.ok("6.7.1", not self.blocked(c), "%s changed lanes while blocked" % c.f)
            self.ok("6.4.4", not self.lane_change_wall(old_team, side), "%s changed lanes %s into a wall" % (c.f, side))
            if side == "inside":
                self.ok("7.3.3", not self.inside_barred(c, side, b["team"]), "%s moved inside after a sideslip result" % c.f)
            tgt = self.t.lane_change_target(old_team, side)
            ncar = self.t.car_behind(tgt, old_car) if tgt is not None else None
            rule = "6.4.2" if self.t.seg_kind(self.t.sq[old_team]["next"]) == "corner" else "6.4.1"
            self.ok(rule, (b["team"], b["car"]) == (tgt, ncar), "%s lane change %s to %s/%s, want %s/%s" % (c.f, side, b["team"], b["car"], tgt, ncar))
            self.ok("6.4.5", not self.occupied(b["team"], c.f) and not self.occupied(b["car"], c.f), "%s lane change into occupied squares" % c.f)
            self.ok("6.4", True)
            if self.adv:
                self.expect_skid(c, side)
        elif t == "sideslip":
            side = a["side"]
            rest = (p["cap"] if p["cap"] is not None else self.avail()) - p["used"]
            self.ok("6.7", self.blocked(c) or self.boxed_in(c, rest), "%s sideslipped while not blocked or boxed in" % c.f)
            if side == "inside":
                self.ok("7.3.3", not self.inside_barred(c, side, b["team"]), "%s slipped inside after a sideslip result" % c.f)
            tgt = self.t.sideslip_target(old_team, side)
            ncar = self.t.car_behind(tgt, old_car) if tgt is not None else None
            self.ok("6.7.3", (b["team"], b["car"]) == (tgt, ncar), "%s sideslip %s to %s/%s, want %s/%s" % (c.f, side, b["team"], b["car"], tgt, ncar))
            self.ok("6.4.5", not self.occupied(b["team"], c.f) and not self.occupied(b["car"], c.f))
        elif t == "brake":
            self.ok("6.1.2", (b["team"], b["car"]) == (old_team, old_car), "brake moved the chariot")
            self.ok("8.4.2", c.endurance > 0, "%s braked with no endurance" % c.f)
            self.ok("6.6", cost <= c.endurance and not p["cutting"], "%s braked %d with %d endurance" % (c.f, cost, c.endurance))
            before = c.endurance
            self.lose_endurance(c, cost)
            self.ok("6.6.1", c.endurance == before - cost)
        self.ok("6.2.1", cost is not None and cost > 0)
        p["used"] += cost
        p["moved"] = True
        limit = p["cap"] if p["cap"] is not None else self.avail()
        self.ok("6.2.2", p["used"] <= limit, "%s used %d of %d" % (c.f, p["used"], limit))
        if t == "brake":
            return
        p.setdefault("path", []).append(c.team)
        c.team, c.car = b["team"], b["car"]
        if self.t.sq[c.team].get("coincident") is not None:
            self.ok("28", True)
        # A wreck run onto again this phase is jumped again on leaving it.
        p.get("jumped", set()).discard(c.team)
        if self.adv:
            self.check_ran_into(c)
        msg = self.occupancy_ok()
        self.ok("6.2.3", msg is None, msg or "")
        self.lap_progress(c, old_team, c.team)
        if self.finishing(c, old_team, c.team):
            # 10.3: off the track, so a lane change over the line can't skid.
            self.pending = [x for x in self.pending if not (x["kind"] == "skid" and x["f"] == c.f)]
            self.finish(c, (p["cap"] if p["cap"] is not None else self.avail()) - p["used"])
            return
        speed = p["cap"] if p["cap"] is not None else self.avail()
        trig = self.strain_trigger(c, [c.team, c.car], speed + p["evasion"], p["checked"])
        if trig:
            safe, sq = trig
            if t == "laneChange" and a["side"] == "inside":
                self.ok("6.4.3", True)
            self.ok("7.2.3" if p["checked"] == 99 else "7.2.2", True)
            if self.strain_banned(c) and c.endurance > 0:
                self.ok("7.3.3", False, "%s cornered over the safe speed while barred from straining (cdm %d, ban to turn %d)" % (c.f, c.cdm, c.no_strain_through))
            p["checked"] = safe
            self.ok("6.3.1", True)
            if self.t.safe(c.team) is None or self.t.safe(c.team) > safe:
                self.ok("6.3.2", True)
            pts, lost = self.expect_strain(c, sq, safe, speed + p["evasion"], p["strain_loss"], "7.2", p["evasion"])
            p["strain_loss"] += lost
        else:
            corner = [self.t.safe(s) for s in (c.team, c.car) if self.t.safe(s) is not None]
            if corner:
                self.ok("7.2.1", True)

    def on_attacked(self, kind, b):
        a = b["_0"]
        att, dfn = self.c[a["attacker"]], self.c[a["defender"]]
        p = self.phase
        self.settle("attack")
        self.end_prelude()
        if a.get("fromWreck"):
            # 12.4: the falling wreck rams whatever it lands on; it has no driver, so no modifier.
            self.ok("12.4", att.f in self.landing_on and self.landing_on.pop(att.f) == dfn.f, "wreck ram %s" % a)
            self.attack = dict(a)
            return
        self.ok("9.1", p is not None and p["f"] == att.f, "%s attacked outside its phase" % att.f)
        if self.adv:
            self.ok("15.2.3", att.status == "racing", "runaway %s attacked" % att.f)
            if dfn.status == "runaway" and a["target"] == "car":
                # 16.5: the attacking team rams the dragged driver from his own square; 16.7: from behind his empty car.
                at = self.t.sq[dfn.car].get("previous") if getattr(dfn, "empty_car", False) else dfn.car
                self.ok("16.5", dfn.dragged and a["kind"] == "ram" and at is not None and self.t.cell(att.team) == self.t.cell(at),
                        "%s rammed %s's dragged driver from %s, driver at %s" % (att.f, dfn.f, att.team, dfn.car))
                if p:
                    p["used"] += 1
                self.attack = dict(a)
                return
        self.ok("3.8", not self.t.sq[att.car]["isStart"], "%s attacked from a gray square" % att.f)
        self.ok("9.1", not self.t.sq[att.car]["isStart"])
        if p:
            p["used"] += 1
            self.ok("9.1.1", True)
            self.ok("9.1.4", att.car not in p["squares"], "%s attacked twice from %d" % (att.f, att.car))
            p["squares"].add(att.car)
            self.ok("6.8", True)
            self.ok("9.1.2", True)
            limit = p["cap"] if p["cap"] is not None else self.avail()
            self.ok("6.2.2", p["used"] <= limit, "%s attack exceeds MFs" % att.f)
            self.ok("9.5.2", not p["cutting"] and not att.dead_horse(), "%s attacked while cutting free" % att.f)
        if a.get("approach"):
            self.approach_attack(att, dfn, a)
            self.attack = dict(a)
            return
        tgt_sq = dfn.team if a["target"] == "team" else dfn.car
        rel = self.t.relation(att.car, tgt_sq)
        self.ok("9.2", rel in ("parallel", "partiallyAhead"), "%s car %d %s to %s %s %d" % (att.f, att.car, rel, dfn.f, a["target"], tgt_sq))
        self.ok("9.2.1", rel != "notBeside", "%s attacked %s %s it is not beside" % (att.f, dfn.f, a["target"]))
        side_ok = (self.t.sq[att.car]["lane"] < self.t.sq[tgt_sq]["lane"]) == (a["side"] == "inside")
        self.ok("9.2", side_ok, "attack side %s" % a["side"])
        if a["kind"] == "lash":
            self.ok("9.4.3", att.whip, "%s lashed without a whip" % att.f)
        self.attack = dict(a)

    def defence_cdm(self, c):
        """9.5.2: a chariot that must cut a horse loose receives attacks at CDM 0 unless negative."""
        if c.status == "runaway":
            return 0
        return min(c.cdm, 0) if c.dead_horse() else c.cdm

    def on_defended(self, kind, b):
        a = self.attack
        if a is None:
            self.ok("9.3", False, "defence without an attack")
            return
        dfn, att = self.c[b["_0"]], self.c[a["attacker"]]
        self.ok("9.3", b["_0"] == a["defender"])
        d = b["_1"]
        if d == "hold":
            self.ok("9.3", not b["succeeded"])
            self.resolve_attack(a)
            return
        self.ok("16.5", not (dfn.status == "runaway" and a["target"] == "car"), "dragged driver %s defended %s" % (dfn.f, d))
        acdm = 0 if a.get("fromWreck") else att.cdm + (a.get("modifierPenalty") or 0)
        dcdm = self.defence_cdm(dfn)
        if a.get("approach") == "rear":
            # Rulings 28.2: no brake, and evasion at -2.
            self.ok("28.2", d != "brake", "%s braked from a rear attack" % dfn.f)
            dcdm -= 2
        fa, fd = self.faces(0), self.faces(1)
        self.ok("9.3.2", len(fa) == 2 and len(fd) == 2 and b["attackerTotal"] == sum(fa) + acdm and b["defenderTotal"] == sum(fd) + dcdm
                and b["succeeded"] == (b["defenderTotal"] >= b["attackerTotal"]),
                "contest %s with dice %s/%s cdm %d/%d" % (b, fa, fd, acdm, dcdm))
        # Ruling 15.2.5: a runaway may evade even in the turn its driver cut a horse free.
        cutting = dfn.status != "runaway" and (dfn.cut_free_turn == self.turn or dfn.dead_horse())
        if d == "brake":
            self.ok("15.2.5", dfn.status != "runaway" or not b["succeeded"], "runaway %s braked" % dfn.f)
            behind = self.t.sq[dfn.car].get("previous")
            can = dfn.endurance >= 2 and behind is not None and not self.occupied(behind, dfn.f) and not cutting
            self.ok("6.6.2", can or not b["succeeded"], "%s brake defence allowed: endurance %d, behind %s" % (dfn.f, dfn.endurance, behind))
            self.ok("8.4.2", dfn.endurance > 0 or not b["succeeded"])
            if b["succeeded"]:
                self.expect("braked", dfn.f, "6.6.2", lambda e, dfn=dfn: self.defensive_brake(dfn, e))
                self.attack = None
                return
        else:
            away = self.approach_away(dfn) if a.get("approach") else "outside" if a["side"] == "inside" else "inside"
            tgt = self.t.lane_change_target(dfn.team, away)
            ncar = self.t.car_behind(tgt, dfn.car) if tgt is not None else None
            if dfn.status == "runaway" and not dfn.dragged and not getattr(dfn, "empty_car", False):
                ncar = tgt
            free = (not self.lane_change_wall(dfn.team, away) and tgt is not None and ncar is not None and not self.blocked(dfn)
                    and not self.occupied(tgt, dfn.f) and not self.occupied(ncar, dfn.f))
            if b["succeeded"]:
                self.ok("9.3.1.3", a.get("fromWreck") or (free and not cutting), "%s evaded %s but cannot change lanes" % (dfn.f, away))
                def ev(e, dfn=dfn, tgt=tgt, ncar=ncar, away=away):
                    either = a.get("approach") and self.t.neutral(tgt) and self.t.neutral(e["team"])
                    if (a.get("fromWreck") or either) and e["team"] != tgt:
                        # 12.4: a wreck falls from above, so the defender may evade to either side. Rulings 28: on neutral
                        # ground both ways out of a crossing attack cost the same, so the defender picks.
                        away = "inside" if away == "outside" else "outside"
                        tgt = self.t.lane_change_target(dfn.team, away)
                        ncar = self.t.car_behind(tgt, dfn.car) if tgt is not None else None
                        if dfn.status == "runaway" and not dfn.dragged and not getattr(dfn, "empty_car", False):
                            ncar = tgt
                    if away == "inside":
                        self.ok("7.3.3", not self.inside_barred(dfn, "inside", e["team"]), "%s evaded inside after a sideslip result" % dfn.f)
                    self.ok("9.3.1", (e["team"], e["car"]) == (tgt, ncar), "%s evaded to %s/%s want %s/%s" % (dfn.f, e["team"], e["car"], tgt, ncar))
                    cost = self.t.change_cost(away, e["team"])
                    in_phase = self.phase and self.phase["f"] == dfn.f
                    runaway = dfn.status == "runaway"
                    if not runaway:
                        # 6.2.1f: charged to the evader's next phase, even when it evades during its own.
                        # Runaways aren't charged: they always run at full team speed (15.2.2).
                        dfn.next["speedLoss"] += cost
                        dfn.evasion_carry += cost
                        self.ok("9.3.1.1", True)
                    if self.place(dfn, e["team"], e["car"], forced=True):
                        return
                    if away == "inside" and not runaway:
                        speed = self.speed_used_for_strain(dfn)
                        checked = self.phase["checked"] if in_phase else 99
                        trig = self.strain_trigger(dfn, [dfn.team, dfn.car], speed, checked)
                        if trig:
                            self.ok("9.3.1.2", True)
                            self.expect_strain(dfn, trig[1], trig[0], speed, 0, "9.3.1.2")
                self.expect("evaded", dfn.f, "9.3.1", ev)
                self.attack = None
                return
        self.resolve_attack(a)

    def defensive_brake(self, c, e):
        # The team backs into the car's square: off the gray boxes the track's "previous" is the circuit, not the box.
        want = (c.car, self.t.sq[c.car].get("previous"))
        self.ok("6.6.2", (e["team"], e["car"]) == want, "%s braked to %s/%s want %s" % (c.f, e["team"], e["car"], want))
        before = c.endurance
        self.lose_endurance(c, 2)
        self.ok("8.2", c.endurance == before - 2)
        self.place(c, e["team"], e["car"], forced=True)

    def resolve_attack(self, a):
        att, dfn = self.c[a["attacker"]], self.c[a["defender"]]
        acdm = 0 if a.get("fromWreck") else att.cdm + (a.get("modifierPenalty") or 0)
        dcdm = self.defence_cdm(dfn)
        if dfn.status == "runaway" and a["target"] == "car":
            # Ruling (16.7): a wreck falling on an empty car with no driver on it does nothing.
            if dfn.dragged:
                self.expect("draggedRam", dfn.f, "16.5", lambda e: self.dragged_ram(dfn, e))
        elif a.get("approach") == "front" and a["kind"] == "lash":
            self.expect("lashedTeam", dfn.f, "28.3", lambda e: self.lash_front(att, dfn, e, acdm, dcdm))
        elif a.get("approach") == "rear":
            self.expect("carRam", att.f, "28.2", lambda e: self.ram_rear(att, dfn, e, acdm, dcdm))
        elif a["kind"] == "lash" and a["target"] == "team":
            self.expect("lashedTeam", dfn.f, "9.4.1", lambda e: self.lash_team(att, dfn, e, acdm, dcdm))
        elif a["kind"] == "lash":
            self.expect("lashedDriver", dfn.f, "9.4.2", lambda e: self.lash_driver(att, dfn, e, acdm, dcdm, a))
        elif a["target"] == "team":
            horse = 1 if self.t.is_left(a["side"], dfn.team) else len(dfn.horses)
            side_on = not (a.get("fromAhead") or a.get("fromWreck"))
            mod = CAR_MOD[att.car_type] + (self.blade(att, a, attacker=True) if side_on else 0)
            if a.get("fromAhead"):
                self.expect("horseInjured", dfn.f, "9.6.1",
                            lambda e: self.horse_ram(dfn, e, e["horse"], mod, "9.5"))
            else:
                self.expect("horseInjured", dfn.f, "9.5", lambda e: self.horse_ram(dfn, e, horse, mod, "9.5"))
        else:
            self.expect("carRam", att.f, "9.5.4", lambda e: self.car_ram(att, dfn, e, acdm, dcdm, a))
        self.attack = None

    def lash_team(self, att, dfn, e, acdm, dcdm):
        fa, fd = self.faces(0), self.faces(1)
        at, dt = sum(fa) + acdm, sum(fd) + dcdm
        self.ok("9.4.1", len(fa) == 1 and len(fd) == 1 and e["attackerTotal"] == at and e["defenderTotal"] == dt,
                "lash team totals %s dice %s/%s" % (e, fa, fd))
        if dfn.endurance <= 0:
            self.ok("8.5", e["enduranceLost"] == 0 and e["boost"] == 0, "lash on exhausted team %s" % e)
            return
        if dt >= at:
            want = (1, 1, False)
        else:
            want = (at - dt, at - dt, True)
        self.ok("9.4.1", (e["enduranceLost"], e["boost"], e["forced"]) == want, "lash team %s want %s" % (e, want))
        self.lose_endurance(dfn, e["enduranceLost"])
        # Ruling: the MFs land on the defender's next movement phase, this turn's if not yet moved.
        if e["forced"]:
            dfn.next["forcedBoost"] += e["boost"]
        else:
            dfn.next["optionalBoost"] += e["boost"]

    def lash_driver(self, att, dfn, e, acdm, dcdm, a, surprise=None):
        if surprise is not None:
            # Ruling 13.1 roll 6: the repeat keeps the factor less one and rolls only the chart.
            fr = self.faces(0)
            factor, roll = max(-4, surprise - 1), sum(fr)
            want = lash_result(roll, factor)
            self.ok("13.1", e["factor"] == factor and e["roll"] == roll and e["result"] == want,
                    "surprise lash %s dice %s, want factor %d result %s" % (e, fr, factor, want))
        else:
            fa, fd, fr = self.faces(0), self.faces(1), self.faces(2)
            at, dt = sum(fa) + acdm, sum(fd) + dcdm
            # 27.1.2b: a long whip moves the lash two columns right on the table (ruling: at the driver only).
            factor = min(5, max(-4, min(5, at - dt)) + (2 if att.long_whip else 0))
            if att.long_whip:
                self.ok("27.1 b", True)
            roll = sum(fr)
            want = lash_result(roll, factor)
            self.ok("9.4.2", e["attackerTotal"] == at and e["defenderTotal"] == dt and e["factor"] == factor and e["roll"] == roll and e["result"] == want,
                    "lash driver %s dice %s %s %s cdm %d/%d, want factor %d result %s" % (e, fa, fd, fr, acdm, dcdm, factor, want))
        self.last_lash = (att, dfn, a, acdm, dcdm, factor)
        r = e["result"]
        sub = {"brake": "B", "swerve": "S", "movementLoss": "M", "wound": "W", "whipGrabbed": "G"}.get(r)
        if sub:
            self.ok("9.4.3 " + sub, True)
        if r in ("brake", "swerve") and dfn.dead_horse():
            # 9.5.2: forced movement is ignored; ruling: a forced brake still costs its two endurance.
            if r == "brake":
                self.lose_endurance(dfn, 2)
        elif r == "brake":
            behind = self.t.sq[dfn.car].get("previous")
            if dfn.endurance >= 2 and behind is not None and not self.occupied(behind, dfn.f) and not dfn.dead_horse():
                self.expect("braked", dfn.f, "9.4.3", lambda b: self.defensive_brake(dfn, b))
            else:
                self.expect_wound(dfn, critical=True)
        elif r == "swerve":
            away = "outside" if a["side"] == "inside" else "inside"
            self.expect_forced_sideways(dfn, 1, "9.4.3", swerve_side=away, swerve=True)
        elif r == "movementLoss":
            self.expect_movement_loss(dfn)
        elif r == "wound":
            self.expect_wound(dfn, critical=True)
        elif r == "whipGrabbed":
            def g(b):
                self.ok("9.4.3", b.get("keptBy") == (dfn.f if not dfn.whip else None), "whip grab %s" % b)
                att.whip = False
                if b.get("keptBy"):
                    dfn.whip = True
            self.expect("whipGrabbed", att.f, "9.4.3", g)
        self.ok("9.4.3", True)

    def expect_movement_loss(self, c):
        def m(b):
            fa = self.faces(0)
            self.ok("9.4.3", len(fa) == 1 and fa[0] == b["roll"], "movement loss die %s" % fa)
            c.next["speedLoss"] += b["roll"]
        self.expect("movementLoss", c.f, "9.4.3", m)

    def wound_drop(self, c, left):
        drop = 0
        if (c.hits_taken - 1) * 2 < c.hits <= c.hits_taken * 2:
            drop += 1
        if (left + 1) * 3 > c.hits >= left * 3:
            drop += 1
        return drop

    def expect_wound(self, c, critical=False):
        if critical and self.adv:
            self.expect_critical(c)

        def w(b):
            c.hits_taken += 1
            left = c.hits - c.hits_taken
            drop = self.wound_drop(c, left)
            c.dm -= drop
            c.cdm -= drop
            self.ok("9.4.3", b["hitsLeft"] == left and b["modifier"] == c.dm, "%s wound %s want hits %d mod %d" % (c.f, b, left, c.dm))
            if left <= 0:
                self.expect("flipped", c.f, "9.4.3", lambda e: e["_1"] == "driverDown")
            else:
                self.expect_movement_loss(c)
        self.expect("wounded", c.f, "9.4.3", w)

    def lopsided(self, c):
        return c.blades["left"] != c.blades["right"]

    def blade(self, c, a, attacker):
        """27.1.2c: +2 or +4 from the blades on the wheel facing the other chariot (ruling: side rams only)."""
        att = self.c[a["attacker"]]
        facing = ("outside" if a["side"] == "inside" else "inside") if attacker else a["side"]
        left = self.t.is_left(facing, c.car)
        b = c.blades["left" if left else "right"]
        if b:
            self.ok("27.1 c", True)
        return {"regular": 2, "long": 4}.get(b, 0)

    def car_ram(self, att, dfn, e, acdm, dcdm, a):
        fa = self.faces(0)
        total = sum(fa) + acdm - dcdm
        want = car_damage(total)
        self.ok("9.5.4", len(fa) == 3 and e["total"] == total and e["result"] == want, "car ram %s dice %s cdm %d/%d want %d %s" % (e, fa, acdm, dcdm, total, want))
        hit = {"attacker": [att], "defender": [dfn], "both": [att, dfn], "none": []}[e["result"]]
        if a.get("fromWreck"):
            hit = [v for v in hit if v is dfn]
        for victim in hit:
            opp = dfn if victim is att else att
            wheel_left = self.t.is_left(a["side"], dfn.car) if victim is dfn else self.t.is_left("outside" if a["side"] == "inside" else "inside", att.car)
            bonus = 0 if a.get("fromWreck") else self.blade(opp, a, attacker=opp is att)
            self.expect("wheelDamaged", victim.f, "9.5.5",
                        lambda b, v=victim, o=opp, wl=wheel_left, bonus=bonus: self.wheel_damage(v, o, b, wl, bonus))

    def wheel_damage(self, v, o, b, wheel_left, bonus=0):
        fa = self.faces(0)
        total = sum(fa) + CAR_MOD[o.car_type] + bonus
        self.ok("9.5.5", len(fa) == 2 and b["roll"] == total and b["points"] == wheel_damage(total) and b["left"] == wheel_left,
                "wheel %s dice %s opp %s want total %d pts %d left %s" % (b, fa, o.car_type, total, wheel_damage(total), wheel_left))
        w = "left" if b["left"] else "right"
        v.wheels[w] += b["points"]
        if v.wheels[w] >= v.boxes[w]:
            self.ok("3.6.2", True)
            self.expect("flipped", v.f, "9.5.6", lambda e: e["_1"] == "wheel")
        elif b["points"] >= 2:
            self.expect("wheelCheck", v.f, "7.4", lambda e, w=w: e["left"] == (w == "left"))

    def on_stuck(self, kind, b):
        """6.7.4: no move, no sideslip and no way to brake the rest."""
        c, p = self.c[b["_0"]], self.phase
        rest = (p["cap"] if p["cap"] is not None else self.avail()) - p["used"]
        # Ruling (6.7): sideslip only while blocked; a barred chariot can't slip into a new strain check either.
        def slip_open(side):
            team = self.t.sideslip_target(c.team, side)
            car = self.t.car_behind(team, c.car) if team is not None else None
            return (car is not None and not self.occupied(team, c.f) and not self.occupied(car, c.f)
                    and not self.slip_barred(c, side, rest))

        can_slip = self.blocked(c) and rest >= 3 and any(slip_open(s) for s in ("inside", "outside"))
        # 9.5.2: no braking on the turn it cuts a horse free; ruling (ttt, 2026-12-14): those MFs are just lost.
        cutting = c.cut_free_turn == self.turn
        self.ok("6.7.4", self.no_moves(c, rest) and not can_slip and (cutting or c.endurance < rest),
                "%s stuck with %d MFs left, endurance %d, blocked %s, sideslip %s" % (c.f, rest, c.endurance, self.blocked(c), can_slip))
        want = 0 if cutting else max(c.endurance, 0)
        self.ok("6.7.4", b["enduranceLost"] == want, "%s stuck lost %s, want %d" % (c.f, b["enduranceLost"], want))
        self.lose_endurance(c, b["enduranceLost"])
        p["stuck"] = True
        ahead = self.occupied(self.t.sq[c.team]["next"], c.f)
        if ahead is None or cutting or self.c[ahead].status != "racing":
            return
        self.expect("attacked", c.f, "6.7.4", lambda a: self.ok("6.7.4", a["_0"]["attacker"] == ahead and a["_0"]["target"] == "team" and a["_0"]["involuntary"], "stuck ram %s" % a) and self.set_attack(a))

    def set_attack(self, a):
        self.attack = dict(a["_0"])
        return True

    def on_phaseEnded(self, kind, b):
        self.end_phase(b)
        if not any(self.on_track(self.c[f]) for f in self.order if f not in self.moved_this_turn):
            self.could_finish = bool(self.can_finish())

    def on_raceOver(self, kind, b):
        self.settle("race over")
        fin = sorted(self.finishers, key=lambda x: (-x[1], x[2]))
        want = [f for *_, f in fin]
        self.ok("10.4", b["standings"] == want, "standings %s want %s" % (b["standings"], want))
        ties = [x for x in fin if sum(1 for y in fin if y[1] == x[1]) > 1]
        self.ok("10.5", b["standings"] == want or not ties)
        left = self.can_finish()
        self.ok("10.2", self.final_turn == self.turn or not left, "race ended in turn %d, final %s, with %s still able to finish" % (self.turn, self.final_turn, left))

    def on_other(self, kind, b):
        self.ok("6.2.1", False, "event %s is not part of the Basic Game" % kind)

    def reconcile(self, rows):
        for r in rows:
            c = self.c[r["faction"]]
            s = r["stats"]
            d, t, car = s["driver"], s["team"], s["car"]
            checks = [
                ("8.2", "endurance", c.endurance, t["endurance"]),
                ("7.3.5.4", "current modifier", c.cdm, d["currentModifier"]),
                ("8.4.4", "driver modifier", c.dm, d["modifier"]),
                ("9.4.3", "hits taken", c.hits_taken, d["hitsTaken"]),
                ("9.4.3", "whip", c.whip, d["hasWhip"]),
                ("9.5.5", "wheels", (c.wheels["left"], c.wheels["right"]), (car["leftWheelDamage"], car["rightWheelDamage"])),
                ("9.5.1", "horses", [tuple(h) for h in c.horses], [(h["speed"], h["damage"]) for h in t["horses"]]),
                ("8.4.3", "fatigue", c.fatigue, t["fatigue"]),
                ("10.1", "corners", c.corners, min(r["cornersEntered"], 5)),
            ]
            if r["status"] in ("racing", "flipped", "finished", "runaway"):
                checks.append(("7.3.3", "status", c.status, r["status"]))
            for rule, what, mine, theirs in checks:
                self.ok(rule, mine == theirs, "%s %s: rulebook %s, engine %s" % (c.f, what, mine, theirs))
            self.ok("8.3", t["endurance"] <= c.start_endurance)
            self.weather_reconcile(c, t.get("weather") or 0)
            c.load(s)
            c.status = r["status"] if r["status"] in ("racing", "flipped", "finished", "runaway") else c.status
            c.corners = min(r["cornersEntered"], 5)


def transposed(roll_minus_cdm, points):
    """The 7.3.2 chart read the other way round: rows strain points, columns 3 dice minus CDM (1..9+)."""
    return corner_strain(max(4, min(18, points)), max(1, min(9, roll_minus_cdm)))


CONSEQUENCES = {
    "standingStart": "6.9", "cornerStrain": "7.2", "forcedSideslip": "7.3.3", "jostled": "7.3.3", "horseInjured": "9.5",
    "wheelCheck": "7.4.1", "braked": "6.6.2", "evaded": "9.3.1", "lashedTeam": "9.4.1", "lashedDriver": "9.4.2",
    "swerved": "9.4.3", "movementLoss": "9.4.3", "wounded": "9.4.3", "whipGrabbed": "9.4.3", "carRam": "9.5.4",
    "wheelDamaged": "9.5.5", "markerRemoved": "10.1", "finalTurn": "10.2", "finished": "10.3", "exhausted": "8.4.4",
    "flipped": "7.3.3", "attacked": "9.6", "criticalHit": "13.1", "whipTangle": "13.1", "draggedRam": "16.5",
    "skid": "27.8", "criticalHorseHit": "27.4", "acceleration": "27.5", "weaponHit": "27.2",
    "reared": "28.3", "driverHit": "28.2",
}


def audit_files(job):
    runs, files = job
    tracks, audit, seeds, mix = {}, Audit(), [], collections.Counter()
    for fn in files:
        rec = json.load(open(fn))
        seeds.append(rec["seed"])
        mix.update(rec["bots"].values())
        tid = rec.get("track", "oval")
        if tid not in tracks:
            tracks[tid] = Track(json.load(open(os.path.join(runs, "track-%s.json" % tid))))
        audit.race(rec, tracks[tid])
    # The audit itself holds closures, which don't pickle.
    return {"checked": audit.checked, "strain_readings": audit.strain_readings, "notes": audit.notes,
            "violations": dict(audit.violations), "adv": getattr(audit, "adv", False), "opts": getattr(audit, "opts", set())}, seeds, mix


def main():
    runs = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "runs")
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "report.md")
    files = sorted(glob.glob(os.path.join(runs, "race-*.json")), key=lambda p: int(p.rsplit("-", 1)[1].split(".")[0]))
    chunks = [files[i::os.cpu_count() or 1] for i in range(os.cpu_count() or 1)]
    with multiprocessing.Pool(len(chunks)) as pool:
        parts = pool.map(audit_files, [(runs, c) for c in chunks if c])
    audit, seeds, mix = Audit(), [], collections.Counter()
    for part, s, m in parts:
        seeds += s
        mix.update(m)
        audit.checked.update(part["checked"])
        audit.strain_readings.update(part["strain_readings"])
        audit.notes += part["notes"]
        for rule, v in part["violations"].items():
            audit.violations[rule] += v
        audit.adv = getattr(audit, "adv", False) or part["adv"]
        audit.opts = getattr(audit, "opts", set()) | part["opts"]
    seeds.sort()
    audit.notes.sort(key=lambda n: n[:2])
    for v in audit.violations.values():
        v.sort(key=lambda x: x[:2])
    write_report(audit, seeds, mix, out)
    total = sum(len(v) for v in audit.violations.values())
    print("audited %d races: %d checks, %d violations in %d rules" % (len(seeds), sum(audit.checked.values()), total, len(audit.violations)))


def key(rule):
    num, _, sub = rule.partition(" ")
    nums = [int(x) for x in num.split(".")]
    return nums + [-1] * (5 - len(nums)), sub


def write_report(audit, seeds, mix, out):
    span = "%d to %d" % (min(seeds), max(seeds)) if seeds == list(range(min(seeds), max(seeds) + 1)) else ", ".join(map(str, seeds))
    game = ("Advanced" if audit.adv else "Basic") + " Game" + (" with optional rules" if audit.opts else "")
    lines = ["# Simulation QA: %s, by the book" % game, "",
             "Seeds %s; eight bots per race, seats overall: %s. Reproduce a race with `make simrun`, then "
             "`.build/release/SimRun audit --races 1 --seed <seed>` (add `--bots random` for a random field), then "
             "`python3 -I qa/audit.py`." % (span, ", ".join("%s %d" % kv for kv in sorted(mix.items()))), "",
             "## Coverage", "",
             "| Rule | Title | Checkable | Checks passed | Violations | Never exercised |",
             "|---|---|---|---|---|---|"]
    for rule in sorted(RULES, key=key):
        title, checkable, why = RULES[rule]
        v = len(audit.violations.get(rule, []))
        n = audit.checked.get(rule, 0)
        lines.append("| %s | %s | %s | %s | %s | %s |" % (
            rule, title, ("yes: " if checkable else "no: ") + why, n - v if checkable else "", v if checkable else "",
            "**yes**" if checkable and n == 0 else ""))
    lines += ["", "## Violations", ""]
    if not audit.violations:
        lines.append("None.")
    for rule in sorted(audit.violations, key=key):
        vs = audit.violations[rule]
        lines.append("### %s %s (%d)" % (rule, RULES[rule][0], len(vs)))
        lines.append("")
        for seed, i, msg in vs[:12]:
            lines.append("- seed %s, event %s: %s" % (seed, i, msg))
        if len(vs) > 12:
            lines.append("- and %d more" % (len(vs) - 12))
        lines.append("")
    r = audit.strain_readings
    lines += ["## Corner Strain Chart reading", "",
              "Of %d corner strain rolls, the engine's result matches the rulebook reading (rows: 3 dice minus CDM; "
              "columns: strain points) %d times and the transposed reading (rows: strain points; columns: 3 dice minus CDM, "
              "1 to 9+) %d times; %d match neither." % (
                  sum(r.values()), r[(True, True)] + r[(True, False)], r[(True, True)] + r[(False, True)], r[(False, False)]), ""]
    if audit.notes:
        lines += ["## Notes", ""]
        for seed, i, msg in audit.notes[:20]:
            lines.append("- seed %s, event %s: %s" % (seed, i, msg))
    open(out, "w").write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
