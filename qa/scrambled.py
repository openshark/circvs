"""Races that start mid-way (SimRun --start scrambled): loads the recorded position and checks it is one play could reach.

Written from the rules text and docs/rulings.md, never from the engine's code.
"""


class ScrambledMixin:
    def load_start(self, s):
        self.first_turn = s["turn"]
        self.turn = s["turn"] - 1
        m = s["markers"]
        self.markers = {"eggs": m["eggs"], "dolphins": m["dolphins"]}
        self.max_count = 6 - m["eggs"] - m["dolphins"]
        for r in s["chariots"]:
            self.load_chariot(self.c[r["faction"]], r)
        for w in s["wrecks"]:
            mod = w.get("jumpModifier") or 0
            # Ruling: wrecks sharing a square are jumped at the worst modifier.
            self.wrecks[w["square"]] = max(self.wrecks.get(w["square"], mod), mod)
        for d in s["footDrivers"]:
            # 17.1: he first moves at the end of the turn after the one he came free in.
            self.foot[d["faction"]] = {"sq": d["square"], "turn": d["movesFrom"] - 1}
        if s.get("weather"):
            self.load_weather(s["weather"])
        self.check_start(s)

    def load_chariot(self, c, r):
        c.status = r["status"]
        c.team, c.car = r["team"], r["car"]
        c.corners = r["cornersEntered"]
        c.dragged = bool(r.get("dragging"))
        c.exhausted = r["exhausted"]
        c.last_speed = r["lastSpeed"]
        c.no_strain_through = r.get("noStrainThroughTurn") or 0
        c.no_inside_through = r.get("noInsideThroughTurn") or 0
        n = r["next"]
        c.next = {k: n[k] for k in ("speedLoss", "forcedBoost", "optionalBoost")}
        c.evasion_carry = n.get("evaded") or 0
        c.heading = -1 if r.get("wrongWay") else 1
        # 28.4: a runaway standing in the crossing has rolled for this stay.
        c.own_end = c.team if r.get("boltRolled") else None
        d = r["stats"]["driver"]
        daze = d.get("daze") or {}
        c.blind_speed, c.blind_turn = daze.get("blindSpeed"), daze.get("blindTurn")
        if d.get("arms") and c.f in self.arms:
            self.arms[c.f] = {w: d["arms"][w] for w in ("dust", "knife", "spear", "smallKnife")} | {"spearTurn": d["arms"].get("spearTurn")}

    def load_weather(self, w):
        corners = w.get("rainCorners") or []
        self.wx.update(raining=w["raining"], mud=w["mud"], unsettled=w["unsettled"], lap=w["lapChecked"], seen=True)
        self.wx["from"] = dict(zip(corners[::2], corners[1::2])) if corners else None
        self.t.mud = w["mud"]
        for c in self.c.values():
            c.weather_loss = 2 if w["mud"] else 1 if w["raining"] else 0

    def check_start(self, s):
        """A fault here is the generator's, not the engine's."""
        def ok(rule, cond, msg):
            self.ok(rule, cond, "start state: " + msg)

        shared = self.occupancy_ok()
        ok("6.2.3", shared is None, str(shared))
        corners = [c.corners for c in self.c.values() if c.status != "runaway" or c.dragged]
        ok("10.1", self.max_count == max(corners), "%d markers removed, leader at %d" % (self.max_count, max(corners)))
        ok("10.1", self.markers == {"eggs": 3 - self.max_count // 2, "dolphins": 3 - (self.max_count + 1) // 2}, "markers %s" % self.markers)
        standing = [c for c in self.c.values() if c.status == "racing" and not self.out_for_good(c)]
        ok("10.2", standing and not any(c.status == "finished" for c in self.c.values()), "no race left to run")
        for c in self.c.values():
            behind = self.t.sq[c.team]["next"] if c.heading < 0 else self.t.sq[c.team].get("previous")
            alone = c.status == "runaway" and not c.dragged
            box = self.t.sq[c.car]["isStart"] and self.t.sq[c.car]["next"] == c.team
            ok("6.4.5", c.car == (c.team if alone else behind) or box, "%s car %s, team %s" % (c.f, c.car, c.team))
            zone = self.t.sq[c.team]["segment"]
            ok("10.1", c.corners <= 5 and c.corners % 2 == self.half(zone), "%s at %d half laps in %s" % (c.f, c.corners, zone))
            ok("7.3.5.4", c.cdm <= c.dm, "%s modifier %d over %d" % (c.f, c.cdm, c.dm))
            ok("8.4.4", c.exhausted == (c.endurance <= 0), "%s exhausted %s at %d" % (c.f, c.exhausted, c.endurance))
            ok("8.3", c.endurance <= c.start_endurance, "%s endurance %d" % (c.f, c.endurance))
            left = c.hits - c.hits_taken
            penalty = (2 * c.hits_taken >= c.hits) + (3 * left <= c.hits) + c.exhausted
            base = self.base_modifier.get(c.f)
            ok("9.4.3", base is None or base - penalty - 1 <= c.dm <= base - penalty, "%s modifier %d from %s" % (c.f, c.dm, base))
            if c.status == "racing":
                ok("9.4.3", left > 0, "%s races with a dead driver" % c.f)
                ok("9.5.6", all(c.wheels[w] < c.boxes[w] for w in c.wheels), "%s wheels %s of %s" % (c.f, c.wheels, c.boxes))
                ok("12.4", c.team not in self.wrecks or c.f in s["landedOn"], "%s stands on a wreck" % c.f)
            if c.status == "runaway":
                ok("15.2.5", not c.dead_horse(), "%s runs with a dead horse" % c.f)
            if c.dragged:
                ok("16.6", left > 0 and c.car not in self.wrecks, "%s dragged dead or over a wreck" % c.f)

    def half(self, zone):
        """10.1: odd from the first corner to the end of the back straight."""
        order = list(self.t.kind)
        return 1 if order.index("turn1") <= order.index(zone) < order.index("turn2") else 0
