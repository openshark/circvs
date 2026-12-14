"""Figure 8 track (28) for the auditor.

Written from the rules text and docs/rulings.md, never from the engine's code.
"""
from rules import CAR_MOD, car_damage, wheel_damage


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
        lane = self.t.sq[dfn.team]["lane"]
        wall = (away == "inside" and lane == 1) or (away == "outside" and lane == self.t.lanes)
        return (not wall and tgt is not None and ncar is not None and not self.blocked(dfn)
                and not self.occupied(tgt, dfn.f) and not self.occupied(ncar, dfn.f))

    def approach_away(self, dfn):
        """Rulings 28: evasion from a crossing attack tries the outside first, then the inside."""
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
        for _ in range(b["points"]):
            self.expect_wound(dfn)
        return True
