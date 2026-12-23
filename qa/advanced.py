"""Advanced Game (rules 12-17) for the auditor: wrecks, runaway teams, dragged drivers, drivers on foot.

Written from the rules text and docs/rulings.md, never from the engine's code.
"""
import math

from rules import WRECK_LOCATION, critical_hit, wheel_damage, wreck_jump

EPS = 1e-9


class CellDict(dict):
    """Wrecks by patch of ground: a crossing square and its twin hold the same wreck (rulings 28)."""
    def __init__(self, track):
        super().__init__()
        self.cell = track.cell

    def __getitem__(self, k):
        return super().__getitem__(self.cell(k))

    def __setitem__(self, k, v):
        super().__setitem__(self.cell(k), v)

    def __contains__(self, k):
        return k is not None and super().__contains__(self.cell(k))

    def __delitem__(self, k):
        super().__delitem__(self.cell(k))

    def get(self, k, default=None):
        return super().get(self.cell(k), default) if k is not None else default

    def pop(self, k, *default):
        return super().pop(self.cell(k), *default)


class AdvancedMixin:
    def adv_reset(self):
        self.wrecks = CellDict(self.t)
        self.landing_on = {}
        self.fell_on = {}
        self.falling = {}
        self.foot = {}
        self.last_lash = None

    # Track geometry

    def shifts(self, sq, lanes):
        """Every square a lane shift can reach where a corner's lanes don't line up square for square."""
        right_is_outside = self.t.inside_left[self.t.sq[sq]["segment"]]
        side = "outside" if (lanes > 0) == right_is_outside else "inside"
        out = {sq}
        for _ in range(abs(lanes)):
            nxt = {o["id"] for x in out for o in self.t.beside(x, side)}
            if not nxt:
                self.ok("12.3", True)
            out = nxt or out
        return out

    def forward(self, sq, n):
        for _ in range(n):
            sq = self.t.sq[sq]["next"]
        return sq

    def adjacent(self, a, b):
        sa, sb = self.t.sq[a], self.t.sq[b]
        if sa["next"] == b or sb["next"] == a:
            return True
        return any(o["id"] == b for side in ("inside", "outside") for o in self.t.beside(a, side))

    def wreck_ahead(self, c):
        return self.t.sq[c.team]["next"] in self.wrecks

    # State changes

    def adv_flipped(self, c, cause):
        """12.1, 15.1, 16.1: the car wrecks, the team runs on dragging the driver."""
        if cause == "noHorses":
            # Ruling 9.5.3: no team to run on, and the car stays as a wreck where it stands.
            c.status = "flipped"
            self.wrecks[c.car] = max(self.wrecks.get(c.car, 0), 0)
            return
        # Ruling 27.2: a driver thrown out or slain leaves the car with the team, so no wreck falls.
        # 16.7: nor does one pulled out, if the team can run on with the empty car.
        c.empty_car = cause == "pulledOut" and not c.dead_horse()
        if cause not in ("thrownOut", "slain") and not c.empty_car:
            self.falling[c.f] = c.car
        driver_alive = c.hits_taken < c.hits
        if c.dead_horse():
            # Ruling: a team held by a dead horse leaves the race where it flipped.
            c.status = "flipped"
            return
        c.status = "runaway"
        # Ruling: a slain driver is cut loose at once; one thrown out is dragged.
        c.dragged = driver_alive and cause != "slain"
        c.flip_path = [c.car]
        c.flip_turn = self.turn
        if self.phase and self.phase["f"] == c.f:
            self.ok("15.1", True)

    def on_ranAway(self, kind, b):
        """15.1: the team runs on the moment its car flips; a team held by a dead horse doesn't."""
        c = self.c[b["_0"]]
        self.ok("15.1", c.status == "runaway" and c.dragged == b["dragging"] and c.empty_car == b["emptyCar"],
                "%s ran away %s, rulebook status %s dragged %s empty car %s" % (c.f, b, c.status, c.dragged, c.empty_car))

    def on_wreckLanded(self, kind, b):
        f = b["_0"]
        start = self.falling.pop(f, None)
        self.ok("12.1", start is not None, "%s wreck landed without a flip" % f)
        if start is None:
            return
        fa = self.faces(0)
        roll = sum(fa)
        lanes, fwd = WRECK_LOCATION[roll]
        # Ruling: squares forward first, then the lane shift.
        want = self.shifts(self.forward(start, fwd), lanes)
        self.ok("12.2", len(fa) == 2 and b["roll"] == roll and b["square"] in want,
                "%s wreck roll %s dice %s landed %s, want %s from %s" % (f, b["roll"], fa, b["square"], want, start))
        self.wrecks[b["square"]] = max(self.wrecks.get(b["square"], 0), 0)
        if b.get("on"):
            self.landing_on[f] = b["on"]
            self.fell_on[b["on"]] = b["square"]

    def on_wreckJump(self, kind, b):
        """14.2, 14.3."""
        c = self.c[b["_0"]]
        if len(self.faces()) == 1 and "exhausted" in self.ev[self.i - 1]:
            e_roll, roll = self.dice[self.i - 1][0], self.faces(0)
        else:
            e_roll, roll = self.faces(0), self.faces(1)
        paid = min(sum(e_roll), max(c.endurance, 0))
        jumped = self.jumped_wreck(c)
        mod = self.wrecks.get(jumped, 0)
        total = sum(roll) - c.cdm + (sum(e_roll) - paid) + mod
        self.ok("14.2", len(e_roll) == 1 and b["enduranceRoll"] == sum(e_roll) and b["enduranceLost"] == paid,
                "%s wreck jump endurance %s/%s want %d of %s" % (c.f, b["enduranceLost"], b["enduranceRoll"], paid, e_roll))
        self.ok("14.3", len(roll) == 3 and b["roll"] == sum(roll) and b["total"] == total and b["result"] == wreck_jump(total),
                "%s wreck jump %s dice %s cdm %d +%d, want total %d %s" % (c.f, b, roll, c.cdm, mod, total, wreck_jump(total)))
        self.ok("14.1", jumped is not None, "%s jumped no wreck" % c.f)
        self.lose_endurance(c, b["enduranceLost"])
        r = b["result"]
        if r == "jostle":
            self.strain_result(c, "jostle")
        elif r == "flip":
            self.expect("flipped", c.f, "14.3", lambda e: e["_1"] == "wreck")
        elif r == "carDamaged":
            self.expect_jump_damage(c)

    def expect_jump_damage(self, c):
        def wd(e, c=c):
            fa = self.faces(0)
            pts = max(sum(fa) - 3, 0)
            self.ok("14.3", len(fa) == 1 and e["points"] == pts, "%s jump wheel damage %s die %s" % (c.f, e, fa))
            w = "left" if e["left"] else "right"
            c.wheels[w] += e["points"]
            if c.wheels[w] >= c.boxes[w]:
                self.expect("flipped", c.f, "9.5.6", lambda x: x["_1"] == "wheel")
        for _ in range(2):
            self.expect("wheelDamaged", c.f, "14.3", wd, required=False)

    def jumped_wreck(self, c):
        """14.2: rolled on appearing beyond the wreck; 12.4: or at the move's start on a wreck that fell on it."""
        p = self.phase
        path = p.get("path", []) if p and p["f"] == c.f else []
        jumped = p.setdefault("jumped", set()) if p and p["f"] == c.f else set()
        # The last wreck the team left this phase, even sideways, not yet jumped.
        # Ruling 27.3: the cutting chariot doesn't jump its carcass as it first drives off; back on it and off again, it does.
        cell = self.t.cell
        excused = {s for s, (f, t) in self.carcass_of.items()
                   if f == c.f and t == self.turn and sum(cell(x) == cell(s) for x in path) < 2}
        hit = next((s for s in reversed(path) if s in self.wrecks and s not in jumped and s not in excused), None)
        if hit is None:
            # 12.4: a carcass just cut loose there is not what fell on it.
            own = {self.t.cell(s) for s, (f, t) in self.carcass_of.items() if f == c.f and t == self.turn}
            fell = self.fell_on.pop(c.f, None)
            under = [s for s in (c.team, c.car) if s in self.wrecks and not (self.t.cell(s) in own and self.wrecks[s] < 0)]
            # 12.4: the wreck that fell on it, if it is still there; else, as on a made-up start, a car wreck before a carcass.
            hit = next((s for s in under if fell is not None and self.t.cell(s) == self.t.cell(fell)), None) \
                or next((s for s in under if self.wrecks[s] >= 0), None) or next(iter(under), None)
        jumped.add(hit)
        return hit

    def on_cutLoose(self, kind, b):
        """16.2."""
        c = self.c[b["_0"]]
        fa = self.faces(0)
        # Ruling: the current modifier, not the driver modifier the rule text names.
        total = sum(fa) - c.cdm
        left = c.hits - c.hits_taken
        self.ok("16.2", len(fa) == 2 and b["roll"] == sum(fa) and b["total"] == total and b["freed"] == (total <= left),
                "%s cut loose %s dice %s cdm %d hits left %d" % (c.f, b, fa, c.cdm, left))
        self.ok("16.1", c.dragged, "%s cut loose with no driver dragged" % c.f)
        c.cut_loose_turn = self.turn
        if b["freed"]:
            c.dragged = False
            # Dragged along the car's track from the flip, at most as far as the team ran after it.
            path = c.flip_path or [c.car]
            want = path[min(max(total, 0), len(path) - 1)]
            self.expect("onFoot", c.f, "16.2", lambda e, want=want: self.set_foot(e) and self.ok(
                "16.2", e["square"] == want, "%s freed at %s, want %s along %s" % (c.f, e["square"], want, path)))

    def on_heldOn(self, kind, b):
        """16.2: the owner chose not to try cutting free (ttt, 2026-12-20): no dice, and he stays dragged."""
        c = self.c[b["_0"]]
        self.ok("16.2", c.dragged and not self.faces(), "%s held on, dragging %s, dice %s" % (c.f, c.dragged, self.faces()))
        c.cut_loose_turn = self.turn

    def set_foot(self, e):
        self.foot[e["_0"]] = {"sq": e["square"], "turn": self.turn}
        return True

    def take_pending(self, kind, f):
        match = next((p for p in self.pending if p["kind"] == kind and p["f"] == f), None)
        if match:
            self.pending.remove(match)
        return match

    def on_onFoot(self, kind, b):
        match = self.take_pending("onFoot", b["_0"])
        if match:
            match["check"](b)
            return
        # Ruling: a runaway with a dead horse frees the driver still tied to it, on foot in his square.
        c = self.c[b["_0"]]
        self.ok("15.2.5", c.status == "flipped" and b["square"] in (c.car, c.team), "%s on foot at %s without coming free" % (c.f, b["square"]))
        self.set_foot(b)

    def on_dragged(self, kind, b):
        """16.3."""
        c = self.c[b["_0"]]
        fa = self.faces(0)
        # 27.9.5: a third in mud.
        self.ok("16.3", c.dragged and len(fa) == 1 and b["roll"] == fa[0] and b["hits"] == self.mud_hits(fa[0]),
                "%s dragged %s die %s, dragging %s" % (c.f, b, fa, c.dragged))
        p = self.phase
        if p and p["f"] == c.f:
            p["drag_done"] = True
        left = c.hits - c.hits_taken
        for n in range(min(b["hits"], left)):
            self.expect("wounded", c.f, "16.3", lambda e, c=c: self.take_hit(c, e, "16.3"))
        if b["hits"] >= left:
            self.expect("driverKilled", c.f, "16.3", lambda e: not e["overWreck"])

    def dragged_ram(self, c, e):
        """16.5: Wheel Damage Effect Chart, no car modifier; each point is two hits."""
        fa = self.faces(0)
        pts = wheel_damage(sum(fa))
        self.ok("16.5", len(fa) == 2 and e["roll"] == sum(fa) and e["points"] == pts, "dragged ram %s dice %s want %d" % (e, fa, pts))
        left = c.hits - c.hits_taken
        for _ in range(min(2 * e["points"], left)):
            self.expect("wounded", c.f, "16.5", lambda x, c=c: self.take_hit(c, x, "16.5"))
        if 2 * e["points"] >= left:
            self.expect("driverKilled", c.f, "16.5", lambda x: not x["overWreck"])
        return True

    def take_hit(self, c, b, rule):
        c.hits_taken += 1
        left = c.hits - c.hits_taken
        drop = self.wound_drop(c, left)
        c.dm -= drop
        c.cdm -= drop
        return self.ok(rule, b["hitsLeft"] == left and b["modifier"] == c.dm, "%s hit %s want hits %d mod %d" % (c.f, b, left, c.dm))

    def on_driverKilled(self, kind, b):
        c = self.c[b["_0"]]
        match = self.take_pending("driverKilled", c.f)
        self.ok(match["rule"] if match else "16.3", match is not None and match["check"](b) is not False,
                "%s driver killed unexpectedly %s" % (c.f, b))
        if b["overWreck"]:
            self.ok("16.6", c.dragged and c.car in self.wrecks, "%s killed over a wreck %s" % (c.f, b))
        c.dragged = False
        c.hits_taken = c.hits
        if c.status == "finished":
            # 16.4: a dragged finisher places only if alive at the end of the turn he finishes in.
            self.ok("16.4", True)
            c.status = "flipped"
            self.finishers = [x for x in self.finishers if x[-1] != c.f]

    def on_teamDown(self, kind, b):
        """15.2.5 ruling: a runaway with a dead horse stays as a wreck, jumped at +3; its empty car (16.7) is a plain wreck."""
        c = self.c[b["_0"]]
        self.ok("15.2.5", c.status == "runaway" and c.dead_horse(), "%s team down %s" % (c.f, c.horses))
        self.wrecks[c.team] = max(self.wrecks.get(c.team, 3), 3)
        if getattr(c, "empty_car", False):
            self.wrecks[c.car] = max(self.wrecks.get(c.car, 0), 0)
            c.empty_car = False
        c.status = "flipped"
        c.dragged = False

    def empty_car_check(self, c, b):
        """16.7: the empty car's corner check, 3 dice at CDM 0; ruling: only a flip counts."""
        fa = self.faces(0)
        self.ok("16.7", c.status == "runaway" and len(fa) == 3 and b["roll"] == sum(fa) and b["enduranceLost"] == 0
                and b["result"] in ("flip", "none"), "%s empty car check %s dice %s, %s" % (c.f, b, fa, c.status))

    def on_carWrecked(self, kind, b):
        """16.7: the empty car falls as a wreck; a driver still dragged stays behind the team."""
        c = self.c[b["_0"]]
        self.ok("16.7", getattr(c, "empty_car", False), "%s car wrecked with no empty car" % c.f)
        c.empty_car = False
        self.falling[c.f] = c.car
        if not c.dragged:
            c.car = c.team

    def on_teamLeft(self, kind, b):
        c = self.c[b["_0"]]
        self.take_pending("teamLeft", c.f)
        c.status = "flipped"
        c.dragged = False

    def wall_hands(self, i):
        s = self.t.sq[i]
        return {self.t.is_left(side, i) for side, lane in (("inside", 1), ("outside", self.t.lanes)) if s["lane"] == lane}

    def along_wall(self, a, b):
        """17.3: a step to the next or previous square along the same wall, kept on the same hand (rulings 28)."""
        s = self.t.sq[a]
        return b in (s["next"], s.get("previous")) and bool(self.wall_hands(a) & self.wall_hands(b))

    def on_ranForCover(self, kind, b):
        """17.2."""
        f = b["_0"]
        c, d = self.c[f], self.foot.get(f)
        self.ok("17.1", d is not None and d["turn"] < self.turn, "%s ran before the turn after coming free" % f)
        if d is None:
            return
        self.ok("17.3", not d.get("climbs"), "%s skipped climb rolls at %s" % (f, d.get("climbs")))
        path = b["path"]
        reach = self.foot_reach(c.hits - c.hits_taken)
        steps = [d["sq"]] + path
        self.ok("17.2", len(path) <= reach and all(self.adjacent(x, y) for x, y in zip(steps, steps[1:])),
                "%s ran %s from %s with reach %d" % (f, path, d["sq"], reach))
        # One climb roll per step along a wall, where he lands; an escape ends the run there.
        d["climbs"] = [(y, i == len(path) - 1) for i, (x, y) in enumerate(zip(steps, steps[1:])) if self.along_wall(x, y)]
        d["sq"] = path[-1] if path else d["sq"]
        # The wall-climb dice come with the run, one per climbedWall that follows.
        d["dice"] = [x[0] for x in self.faces()]

    def on_climbedWall(self, kind, b):
        """17.3."""
        f = b["_0"]
        d = self.foot.get(f)
        die = d["dice"].pop(0) if d and d.get("dice") else None
        at, last = d["climbs"].pop(0) if d and d.get("climbs") else (None, False)
        self.ok("17.3", at is not None and self.t.sq[at]["lane"] in (1, self.t.lanes)
                and b["roll"] == die and b["escaped"] == (die % 2 == 0) and (last or not b["escaped"]),
                "%s climbed %s die %s at %s, run ends there %s" % (f, b, die, at, last))
        if d is not None and b["escaped"]:
            del self.foot[f]

    def on_ranDown(self, kind, b):
        """17.4."""
        c, f = self.c[b["_0"]], b["driver"]
        d = self.foot.pop(f, None)
        self.ok("17.4", d is not None, "%s ran down %s, who is not on foot" % (c.f, f))
        self.c[f].hits_taken = self.c[f].hits
        c.run_down = c.status == "racing"
        c.ran_into = d["sq"] if d else None
        if c.status == "runaway" or (d and d["sq"] == c.team):
            # A runaway runs him down on entering, as does a chariot whose square he ran into;
            # otherwise a chariot runs him down on the step it is about to take.
            self.check_ran_into(c)

    def on_runDownLoss(self, kind, b):
        c = self.c[b["_0"]]
        self.ok("17.4", getattr(c, "run_down", False), "%s lost MFs without running a driver down" % c.f)
        c.run_down = False
        self.run_down_loss(c, b)

    def check_ran_into(self, c):
        """17.4: the driver dies as the team enters his square."""
        sq = getattr(c, "ran_into", None)
        if sq is not None:
            p = self.phase
            prev = p["path"][-1] if p and p.get("path") else None
            # 6.4.1: a lane change passes through the square ahead before going sideways.
            passed = {c.team} | ({self.t.sq[prev]["next"]} if prev is not None else set())
            self.ok("17.4", self.t.cell(sq) in {self.t.cell(x) for x in passed}, "%s ran down a driver at %s but entered %s" % (c.f, sq, c.team))
            c.ran_into = None

    def run_down_loss(self, c, e):
        fa = self.faces(0)
        self.ok("17.4", len(fa) == 1 and e["roll"] == fa[0], "%s run-down die %s" % (c.f, fa))
        p = self.phase
        if p and p["f"] == c.f:
            limit = p["cap"] if p["cap"] is not None else self.avail()
            p["cap"] = max(p["used"], limit - e["roll"])
            # Ruling: what this phase can't absorb comes off the next.
            c.next["speedLoss"] += max(e["roll"] - (limit - p["used"]), 0)
        else:
            c.next["speedLoss"] += e["roll"]
        return True

    def expect_critical(self, c):
        def crit(e, c=c, lash=self.last_lash):
            fa = self.faces(0)
            want = critical_hit(sum(fa))
            self.ok("13.1", len(fa) == 2 and e["roll"] == sum(fa) and e["result"] == want,
                    "%s critical %s dice %s want %s" % (c.f, e, fa, want))
            r = e["result"]
            att = lash[0] if lash else None
            if r == "armWound":
                c.arm_wound = True
            elif r == "severeWound":
                c.dm -= 1
                c.cdm -= 1
            elif r == "deepWound":
                def deep(x, c=c):
                    self.take_hit(c, x, "13.1")
                    if c.hits_taken >= c.hits:
                        self.expect("flipped", c.f, "13.1", lambda e: e["_1"] == "driverDown")
                    return True
                self.expect("wounded", c.f, "13.1", deep)
            elif r == "pulledOut":
                if att:
                    att.whip = False
                self.expect("flipped", c.f, "13.1", lambda x: x["_1"] == "pulledOut")
            elif r == "entangled" and att:
                self.expect("whipTangle", att.f, "13.1", lambda x: self.whip_tangle(att, c, x))
            elif r == "surprise" and lash:
                att_, dfn, a, acdm, dcdm, factor = lash
                self.expect("lashedDriver", c.f, "13.1", lambda x: self.lash_driver(att_, dfn, x, acdm, dcdm, a, surprise=factor))
            return True
        self.expect("criticalHit", c.f, "13.1", crit)

    def whip_tangle(self, att, dfn, e):
        fa, fd = self.faces(0), self.faces(1)
        at = sum(fa) + (att.hits - att.hits_taken)
        dt = sum(fd) + (dfn.hits - dfn.hits_taken)
        want = att.f if dt > at else dfn.f if at > dt else None
        self.ok("13.1", e["attackerTotal"] == at and e["defenderTotal"] == dt and e.get("pulledOut") == want,
                "whip tangle %s dice %s/%s want %s" % (e, fa, fd, want))
        att.whip = False
        if want:
            self.expect("flipped", want, "13.1", lambda x: x["_1"] == "pulledOut")
        return True

    # Runaway phases

    def start_runaway_phase(self, c):
        expected = [x for x in self.order if x not in self.moved_this_turn and self.on_track(self.c[x])]
        self.ok("15.2", expected and expected[0] == c.f, "runaway %s moves, %s due" % (c.f, expected[:1]))
        self.moved_this_turn.append(c.f)
        self.phase = {"f": c.f, "runaway": True, "base": c.team_speed(), "strain": 0, "forced": 0, "optional": 0,
                      "used": 0, "checked": 99, "strain_loss": 0, "squares": set(), "moved": False, "stopped": False,
                      "cap": None, "stuck": False, "start_wheels": {}, "evasion": 0, "prelude": False, "cutting": False,
                      "path": [], "drag_done": False}
        # 15.2.2: full team speed, so speed losses owed (M results, evasions) lapse.
        c.next = {"speedLoss": 0, "forcedBoost": 0, "optionalBoost": 0}
        self.bolt_at_start(c)

    def runaway_move(self, c, b):
        p = self.phase
        t = b["_1"]["type"]
        if t != "forward":
            ahead = self.runaway_ahead(c)
            self.ok("15.2.1", self.occupied(ahead, c.f) is not None or ahead in self.wrecks,
                    "runaway %s went %s with nothing ahead" % (c.f, b["_1"]))
        self.ok("15.2.3", t != "brake", "runaway %s braked" % c.f)
        cost = {"forward": 1, "sideslip": 3}.get(t) or self.t.change_cost(b["_1"].get("side"), b["team"])
        p["used"] += cost
        p["moved"] = True
        old = c.team
        c.team, c.car = b["team"], b["car"]
        p["path"].append(c.team)
        if c.flip_path is not None and c.flip_turn == self.turn:
            c.flip_path.append(c.car)
        self.check_ran_into(c)
        msg = self.occupancy_ok()
        self.ok("6.2.3", msg is None, msg or "")
        if t == "forward":
            self.ok("15.2.1", c.team == self.runaway_ahead(c, old), "runaway %s ran to %s from %s" % (c.f, c.team, old))
        self.bolt_check(c, old)
        # Ruling 16.4: killed on the step itself, he is gone before the team's marker or finish counts.
        killed = c.dragged and c.car in self.wrecks
        if killed:
            self.expect("driverKilled", c.f, "16.6", lambda e: e["overWreck"])
        driven = c.dragged and not killed
        if getattr(c, "heading", 1) < 0:
            return
        # Ruling: a runaway with no driver behind it takes no lap marker.
        self.lap_progress(c, old, c.team, marker=driven)
        if driven:
            if self.finishing(c, old, c.team):
                self.ok("16.4", True)
                # Ruling 7.3.5.3: a jostle earlier in the phase still cuts the runaway's MFs.
                self.finish(c, (p["cap"] if p["cap"] is not None else self.avail()) - p["used"])

    def end_runaway_phase(self, c):
        p = self.phase
        c.own_end = c.team
        self.ok("15.2.4", True)
        if not p["stopped"] and c.status == "runaway":
            full = self.avail()
            stopped = self.occupied(self.runaway_ahead(c), c.f) is not None
            self.ok("15.2.2", p["used"] == full or (p["used"] < full and stopped),
                    "runaway %s used %d of team speed %d" % (c.f, p["used"], full))
        if c.dragged and p["moved"]:
            self.ok("16.3", p["drag_done"], "runaway %s dragged its driver with no damage roll" % c.f)

    def on_track(self, c):
        return c.status == "racing" or (self.adv and c.status == "runaway")

