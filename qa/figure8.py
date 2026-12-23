"""Figure 8 track (28) for the auditor.

Written from the rules text and docs/rulings.md, never from the engine's code.
"""
from rules import CAR_MOD, car_damage, corner_strain, wheel_damage


class FigureEightMixin:
    def approach_attack(self, att, dfn, a):
        """28.1, 28.3: attacks across the crossing, from behind the car or ahead of the team."""
        twin = self.t.sq[att.car].get("coincident")
        if a["approach"] == "rear":
            self.ok("28.1", twin is not None and twin == self.t.sq[dfn.car].get("previous") and a["target"] == "car" and a["kind"] == "ram",
                    "%s rear %s from car %s on %s's car %s" % (att.f, a["kind"], att.car, dfn.f, dfn.car))
        else:
            self.ok("28.3", twin is not None and twin == self.t.sq[dfn.team]["next"] and a["target"] == "team",
                    "%s front %s from car %s on %s's team %s" % (att.f, a["kind"], att.car, dfn.f, dfn.team))
            self.ok("28.5", a.get("fromAhead") is True, "front attack not from ahead: %s" % a)
        if a["kind"] == "lash":
            self.ok("9.4.3", att.whip, "%s lashed without a whip" % att.f)

    def evade_free(self, dfn, away):
        tgt = self.t.lane_change_target(dfn.team, away)
        ncar = self.t.car_behind(tgt, dfn.car) if tgt is not None else None
        return (not self.lane_change_wall(dfn.team, away) and tgt is not None and ncar is not None and not self.blocked(dfn)
                and not self.occupied(tgt, dfn.f) and not self.occupied(ncar, dfn.f))

    def approach_away(self, dfn):
        """Rulings 28: evasion from a crossing attack tries the outside first, then the inside, unless the defender picks."""
        return "outside" if self.evade_free(dfn, "outside") else "inside"

    def lash_front(self, att, dfn, e, acdm, dcdm):
        """28.3: one die each plus CDM; a hit makes the horses rear, no strain."""
        fa, fd = self.faces(0), self.faces(1)
        at, dt = sum(fa) + acdm, sum(fd) + dcdm
        self.ok("28.3", len(fa) == 1 and len(fd) == 1 and e["attackerTotal"] == at and e["defenderTotal"] == dt
                and e["enduranceLost"] == 0 and e["boost"] == 0 and not e["forced"], "front lash %s dice %s/%s" % (e, fa, fd))
        if at <= dt:
            return

        def rear(r, c=dfn):
            f5 = self.faces(0)
            total = sum(f5) + c.cdm
            # Ruling: the MFs for this turn are the speed used if it has moved, else the written speed.
            speed = c.last_speed if c.f in self.moved_this_turn else self.written_all.get((self.turn, c.f), c.last_speed)
            self.ok("28.3", len(f5) == 5 and r["total"] == total and r["speed"] == speed and r["flipped"] == (total <= speed),
                    "%s reared %s dice %s cdm %d, want total %d speed %d" % (c.f, r, f5, c.cdm, total, speed))
            if r["flipped"]:
                self.expect("flipped", c.f, "28.3", lambda x: x["_1"] == "reared")
        self.expect("reared", dfn.f, "28.3", rear)

    def on_showdown(self, kind, b):
        """House rule (rulings 28.5): a head-on ram is a game of chicken, settled by both drivers' picks."""
        a, self.attack = self.attack, None
        ok = a is not None and a.get("approach") == "front" and a["kind"] == "ram" and (b["_0"], b["defender"]) == (a["attacker"], a["defender"])
        self.ok("28.5", ok, "showdown %s after %s" % (b, a))
        if not ok:
            return
        att, dfn = self.c[a["attacker"]], self.c[a["defender"]]
        picks = {att.f: b["pick"], dfn.f: b["answer"]}
        for c in (att, dfn):
            self.ok("9.5.2", picks[c.f] == "stay" or not c.dead_horse(), "%s swerved with a dead horse" % c.f)
        # Face to face, so one's left is the other's right.
        crash = (b["pick"], b["answer"]) in (("stay", "stay"), ("left", "right"), ("right", "left"))
        self.ok("28.5", b["crash"] == crash, "showdown %s, want crash %s" % (b, crash))
        if crash:
            for v, o in ((dfn, att), (att, dfn)):
                self.expect("horseInjured", v.f, "28.5", lambda e, v=v, o=o: self.horse_ram(v, e, e["horse"], CAR_MOD[o.car_type] + 2, "9.5"))
                self.expect("wheelDamaged", v.f, "28.5", lambda e, v=v, o=o: self.wheel_damage(v, o, e, e["left"], 2))
        elif "stay" in picks.values():
            c = dfn if b["pick"] == "stay" else att
            self.swerve_strain(c, picks[c.f])

    def swerve_strain(self, c, way):
        """Rulings 28.5: a lone swerve strains the team for 4 points, and it slips the way it swerved."""
        for w in ("left", "right"):
            if c.wheels[w] > 0:
                self.expect("wheelCheck", c.f, "7.4.1", lambda b, w=w: b["left"] == (w == "left"))
        slip = "inside" if self.t.is_left("inside", c.team) == (way == "left") else "outside"
        lost = min(4, max(c.endurance, 0))

        def check(b):
            roll = sum(self.faces(0))
            net = roll - c.cdm + self.strain_weather(c) + (2 if self.lopsided(c) else 0)
            want = corner_strain(net, 4)
            self.ok("28.5", len(self.faces(0)) == 3 and b["roll"] == roll and b["points"] == 4 and b["enduranceLost"] == lost and b["result"] == want,
                    "%s swerve strain %s, want %s" % (c.f, b, want))
            self.strain_result(c, b["result"], slip, "swerve")
        self.expect("cornerStrain", c.f, "28.5", check)
        self.lose_endurance(c, lost)

    def ram_rear(self, att, dfn, e, acdm, dcdm):
        """28.2: the car ram from behind; the defender puts its damage on either wheel or the driver."""
        fa = self.faces(0)
        total = sum(fa) + acdm - dcdm
        want = car_damage(total)
        self.ok("28.2", len(fa) == 3 and e["total"] == total and e["result"] == want,
                "rear ram %s dice %s cdm %d/%d want %d %s" % (e, fa, acdm, dcdm, total, want))
        if e["result"] in ("attacker", "both"):
            side = self.rear_side(att)
            left = self.t.is_left(side, att.car)
            self.expect("wheelDamaged", att.f, "28.2", lambda b, wl=left: self.wheel_damage(att, dfn, b, wl))
        if e["result"] in ("defender", "both"):
            self.ok("28.2", True)
            self.expect("wheelDamaged", dfn.f, "28.2", lambda b: self.wheel_damage(dfn, att, b, b["left"]), required=False)
            self.expect("driverHit", dfn.f, "28.2", lambda b: self.rear_driver_hit(att, dfn, b), required=False)

    def rear_side(self, att):
        """The attacker's side the defender's leg runs toward, read across the attacker's own lanes."""
        sq = self.t.sq
        here = sq[att.car]["lane"]
        twin = sq[att.car]["coincident"]
        on = sq[sq[twin]["next"]].get("coincident")
        if on is not None:
            return "inside" if sq[on]["lane"] < here else "outside"
        back = sq[sq[twin]["previous"]].get("coincident")
        return "outside" if sq[back]["lane"] < here else "inside"

    def rear_driver_hit(self, att, dfn, b):
        self.pending = [p for p in self.pending if not (p["kind"] == "wheelDamaged" and p["f"] == dfn.f and p["rule"] == "28.2")]
        fa = self.faces(0)
        total = sum(fa) + CAR_MOD[att.car_type]
        self.ok("28.2", len(fa) == 2 and b["roll"] == total and b["points"] == wheel_damage(total),
                "%s rear driver hit %s dice %s" % (dfn.f, b, fa))
        for _ in range(min(b["points"], dfn.hits - dfn.hits_taken)):
            # Ruling: only a lash wound rolls for lost movement.
            self.expect("wounded", dfn.f, "28.2", lambda e: self.take_hit(dfn, e, "28.2"))
        if b["points"] >= dfn.hits - dfn.hits_taken:
            self.expect("flipped", dfn.f, "28.2", lambda e: e["_1"] == "driverDown")
        return True

    # 28.4 Bolting

    def runaway_ahead(self, c, at=None):
        sq = self.t.sq[c.team if at is None else at]
        return sq["next"] if getattr(c, "heading", 1) > 0 else sq.get("previous")

    def shut_in(self, c, legs, squares):
        """15.2.1: no square to run on to, swerving included, with those squares taken for good."""
        back = getattr(c, "heading", 1) < 0
        if self.t.sq[c.team].get("coincident") is not None and getattr(c, "own_end", None) != c.team:
            # 28.4: it may yet bolt down the other leg.
            return False
        if self.t.cell(self.runaway_ahead(c)) not in squares:
            return False
        if legs < 3:
            return True
        for side in ("inside", "outside"):
            to = next((o["id"] for o in self.t.beside(c.team, side)), None) if back else self.t.sideslip_target(c.team, side)
            # 6.7.3 cost 3, into a free square with room behind for the driver.
            if to is None or self.t.cell(to) in squares or to in self.wrecks:
                continue
            behind = self.t.sq[to]["next"] if back else self.t.sq[to].get("previous")
            if not (self.trailing(c) and behind is not None and self.t.cell(behind) in squares):
                return False
        return True

    def centre(self, i):
        shape = self.t.sq[i]["shape"]
        if "rect" in shape:
            r = shape["rect"]
            return r["origin"]["x"] + r["width"] / 2, r["origin"]["y"] + r["height"] / 2
        pts = shape["polygon"]["points"]
        return sum(p["x"] for p in pts) / len(pts), sum(p["y"] for p in pts) / len(pts)

    def trailing(self, c):
        """A dragged driver or the empty car (16.7) stays in the car square behind the team."""
        return c.dragged or getattr(c, "empty_car", False)

    def bolt_check(self, c, old):
        """Rulings 28.4: a die each time the team enters the crossing's shared squares."""
        if self.t.sq[c.team].get("coincident") is None or self.t.sq[old].get("coincident") is not None:
            return
        if not self.phase.get("runaway"):
            # Ruling 28.4: reached while finishing the flipped chariot's move; rolled as its own next move starts.
            c.bolt_due = True
            return
        self.expect_bolt(c)

    def bolt_at_start(self, c):
        # Also a runaway put on the crossing by anything but its own move, such as an evasion.
        last = getattr(c, "own_end", None)
        moved_on = c.team != last and (last is None or self.t.sq[last].get("coincident") is None)
        if (getattr(c, "bolt_due", False) or moved_on) and self.t.sq[c.team].get("coincident") is not None:
            self.expect_bolt(c)
        c.bolt_due = False

    def expect_bolt(self, c):
        heading = getattr(c, "heading", 1)

        def bolt(b, c=c, heading=heading, at=c.team):
            fa = self.faces(0)
            turned = len(fa) == 1 and fa[0] in (1, 6)
            self.ok("28.4", len(fa) == 1 and b["roll"] == fa[0], "%s bolt die %s %s" % (c.f, b, fa))
            if not turned:
                self.ok("28.4", (b["team"], b["car"]) == (at, c.car if self.trailing(c) else at) and "left" not in b, "%s bolted on a %d: %s" % (c.f, fa[0], b))
                return True
            twin = self.t.sq[at]["coincident"]
            self.ok("28.4", b["team"] == twin and (b["car"] == twin or self.trailing(c)), "%s bolted to %s, want %s" % (c.f, b["team"], twin))
            # Screen coordinates (y down): the driver's left of heading (x, y) is (y, -x).
            x0, y0 = self.centre(at)
            x1, y1 = self.centre(self.runaway_ahead(c, at))
            hx, hy = (x1 - x0, y1 - y0)
            turn = (hy, -hx) if b.get("left") else (-hy, hx)
            fx, fy = self.centre(self.t.sq[twin]["next"])
            tx, ty = self.centre(twin)
            c.heading = 1 if (fx - tx) * turn[0] + (fy - ty) * turn[1] > 0 else -1
            c.team = twin
            if not self.trailing(c):
                c.car = twin
            else:
                c.car = b["car"]
            self.ok("28.4", True)
            return True
        self.expect("bolted", c.f, "28.4", bolt)

    def on_bolted(self, kind, b):
        c = self.c[b["_0"]]
        p = self.phase
        if c.status == "runaway" and (not p or p["f"] != c.f):
            # A bolt owed from the flipped chariot's move comes as the runaway's own move starts.
            self.start_runaway_phase(c)
        match = self.take_pending("bolted", c.f)
        self.ok("28.4", match is not None, "unexpected bolted %s" % b)
        if match:
            match["check"](b)
