"""Optional rules (27) for the auditor, on top of the Advanced Game.

Written from the rules text and docs/rulings.md, never from the engine's code.
"""
import math

# 27.1 Specification Chart costs.
WHIP_COST = {"none": 0, "regular": 2, "long": 4}
BLADE_COST = {"regular": 4, "long": 6}
BOTH_BLADES_COST = {"regular": 7, "long": 11}
WEAPON_COST = {"dust": 1, "knife": 2, "spear": 4}

# 27.8.3, 27.9.2: added to corner strain rolls, by car type; mud adds one more.
RAIN_STRAIN = {"light": 3, "normal": 2, "heavy": 1}
# 27.8.4: lane-change die faces that skid, by car type.
SKID_FACES = {"light": (5, 6), "normal": (5,), "heavy": ()}


def weapon_result(weapon, total):
    """27.2.1-27.2.3 attack tables."""
    if weapon == "dust":
        return ("thrownOut" if total <= 2 else "swerveInto" if total <= 5 else "eyeWound" if total <= 8
                else "sideslip" if total <= 10 else "blinded" if total == 11 else "blowback")
    if weapon == "spear":
        return "majorWound" if total <= 6 else "minorWound" if total <= 9 else "killed"
    return ("killed" if total <= 2 else "majorWound" if total <= 6 else "minorWound" if total <= 9
            else "horseWound" if total == 10 else "majorHorseWound" if total == 11 else "horseKilled")


def critical_horse(roll):
    """27.4 Critical Horse Hits Table: (more hits, killed)."""
    return {9: (1, False), 10: (2, False), 11: (3, False), 12: (0, True)}.get(roll, (0, False))


class OptionalMixin:
    def opt_reset(self, rec):
        race = rec["race"]
        self.opts = set(race.get("optionals") or []) if self.adv else set()
        self.wx = {"raining": False, "mud": False, "unsettled": False, "lap": 1, "from": None, "seen": False}
        self.carcass_of = {}
        self.arms = {}
        self.orders_max_pre = {}
        self.t.mud = False

    def has(self, rule):
        return rule in self.opts

    # 27.1

    def detailed_setup(self, setup):
        by_f = {e["faction"]: e for e in setup["entrants"]}
        preps = dict(zip(setup["preparations"][::2], setup["preparations"][1::2]))
        for f, e in by_f.items():
            if f not in preps:
                # 20.1: a stable chariot is built as in the Basic Game; 27.2.2: it still carries a small knife.
                self.arms[f] = {w: False for w in WEAPON_COST} | {"smallKnife": True, "spearTurn": None}
                continue
            d, ch = preps[f].get("detail"), e["chariot"]
            self.ok("27.1", d is not None, "%s has no detailed spec" % f)
            if d is None:
                continue
            h = d["horses"]
            blades = (d.get("leftBlades"), d.get("rightBlades"))
            if blades[0] and blades[0] == blades[1]:
                blade_cost = BOTH_BLADES_COST[blades[0]]
            else:
                # Ruling: mixed blades cost one wheel's price plus the other's.
                blade_cost = sum(BLADE_COST[b] for b in blades if b)
            cost = (sum(x - 1 for x in h) + 5 * d["driver"] + d["hits"] // 2 - 1 + WHIP_COST[d["whip"]]
                    + d["leftWheel"] // 2 - 1 + d["rightWheel"] // 2 - 1 + (d["endurance"] - 20) // 5
                    + blade_cost + sum(WEAPON_COST[w] for w in WEAPON_COST if d.get(w)))
            ranges = (len(h) == 4 and all(1 <= x <= 8 for x in h) and 0 <= d["driver"] <= 3 and d["hits"] in range(2, 13, 2)
                      and d["leftWheel"] in range(2, 11, 2) and d["rightWheel"] in range(2, 11, 2)
                      and d["endurance"] in range(20, 81, 5))
            self.ok("27.1", ranges and cost <= 32, "%s spec %s costs %d" % (f, d, cost))
            self.ok("27.1 a", len(h) == 4 and h[3] <= h[0] and h[1] <= h[3] and h[2] <= h[1], "%s horses %s" % (f, h))
            self.ok("27.2", self.has("specialWeapons") or not any(d.get(w) for w in WEAPON_COST), "%s bought weapons" % f)
            # 27.2.2: everyone also carries a small knife.
            self.arms[f] = {w: bool(d.get(w)) for w in WEAPON_COST} | {"smallKnife": True, "spearTurn": None}
            dr, car, team = ch["driver"], ch["car"], ch["team"]
            built = ([x["speed"] for x in team["horses"]], dr["modifier"], dr["hits"], dr["hasWhip"], bool(dr.get("longWhip")),
                     car.get("leftBoxes"), car.get("rightBoxes"), team["endurance"], car["type"])
            want = (h, d["driver"], d["hits"], d["whip"] != "none", d["whip"] == "long",
                    d["leftWheel"], d["rightWheel"], d["endurance"], "normal")
            self.ok("27.1", built == want, "%s built %s from %s" % (f, built, want))

    # 27.7 Weather

    def leader_lap(self):
        # Ruling: only a chariot still in the race leads a lap.
        return max([c.corners for c in self.c.values() if c.status in ("racing", "finished")] or [0]) // 2 + 1

    def weather_due(self, turn):
        w = self.wx
        if not w["seen"]:
            return "initial"
        if w["unsettled"] and self.leader_lap() > w["lap"]:
            return "initial"
        if w["raining"] and turn % 2 == 0:
            return "subsequent"
        return None

    def on_weather(self, kind, b):
        w = self.wx
        due = self.weather_due(self.turn + 1)
        self.ok("27.7", self.has("weather") and due is not None, "weather rolled when not due: %s" % b)
        fa = [x[0] for x in self.faces()]
        self.ok("27.7", fa and fa[0] == b["roll"], "weather die %s vs %s" % (fa, b["roll"]))
        if due == "initial":
            w["seen"] = True
            w["lap"] = self.leader_lap()
            if b["roll"] == 1:
                w["raining"], w["unsettled"] = True, False
                w["from"] = {f: c.corners for f, c in self.c.items()}
                self.ok("27.7", len(fa) == 2, "rain without the immediate reroll: %s" % fa)
                if len(fa) == 2 and fa[1] == 1:
                    w["mud"] = True
            else:
                w["unsettled"] = b["roll"] == 2
        elif due == "subsequent" and b["roll"] == 1:
            w["raining"], w["from"] = False, None
        w["checked_for"] = self.turn + 1
        self.ok("27.7", (b["raining"], b["mud"]) == (w["raining"], w["mud"]),
                "weather %s, want raining %s mud %s" % (b, w["raining"], w["mud"]))
        self.mud_check()
        self.apply_weather()

    def mud_check(self):
        """27.7: mud once the first chariot completes its third corner under rain, i.e. is back on a straight."""
        w = self.wx
        if not w["raining"] or w["mud"] or w["from"] is None or w.get("flagged"):
            return
        done = [c.f for c in self.c.values() if self.on_track(c) and c.corners - w["from"].get(c.f, 0) >= 3
                and self.t.sq[c.team].get("safeSpeed") is None]
        if done:
            w["mud"] = True
            w["mud_by"] = done
            self.ok("27.9", True)

    def weather_reconcile(self, c, theirs):
        """The engine's weather, read off its team stats; one flag per race, then follow it."""
        mine = c.weather_loss
        if not self.has("weather") or mine == theirs:
            return
        w = self.wx
        if not w.get("flagged"):
            w["flagged"] = True
            self.ok("27.9" if 2 in (mine, theirs) else "27.8", False,
                    "track %s by the rulebook (%s), %s in the engine" % (
                        ["dry", "rain", "mud"][mine], "corner 3 done by %s" % w.get("mud_by") if mine == 2 else "", ["dry", "rain", "mud"][theirs]))
        w["mud"], w["raining"] = theirs == 2, theirs >= 1 if theirs != 2 else w["raining"]
        self.apply_weather()

    def apply_weather(self):
        w = self.wx
        loss = 2 if w["mud"] else 1 if w["raining"] else 0
        if not getattr(self, "orders_max_pre", None):
            self.orders_max_pre = {f: c.weather_loss for f, c in self.c.items()}
        for c in self.c.values():
            c.weather_loss = loss
        self.t.mud = w["mud"]

    def weather_at_draw(self, turn):
        """Before each turn's draw: was the check due made, and has rain turned to mud."""
        if not self.has("weather"):
            return
        due = self.weather_due(turn)
        made = self.wx.get("checked_for") == turn
        self.ok("27.7", made or due is None, "weather check due for turn %d not made" % turn)
        if not made:
            self.mud_check()
            self.apply_weather()

    def wet(self):
        return self.wx["raining"] or self.wx["mud"]

    def strain_weather(self, c):
        if not self.wet():
            return 0
        return RAIN_STRAIN[c.car_type] + (1 if self.wx["mud"] else 0)

    def expect_skid(self, c, side):
        """27.8.4: a lane change in the wet may slide one more lane the same way, free."""
        if not self.wet() or not SKID_FACES[c.car_type]:
            return

        p = self.phase
        before = (p["checked"], p["strain_loss"])

        def sk(b, c=c, side=side):
            fa = self.faces(0)
            skidded = fa[0] in SKID_FACES[c.car_type]
            self.ok("27.8", len(fa) == 1 and b["roll"] == fa[0] and b["skidded"] == skidded,
                    "%s skid %s die %s on a %s car" % (c.f, b, fa, c.car_type))
            if skidded and side == "inside":
                # Ruling: a skidding lane change is strain-checked once, after the skid, at the slowest square.
                drop = {("cornerStrain", "7.2"), ("wheelCheck", "7.4.1"), ("flipped", "8.4.1")}
                self.pending = [x for x in self.pending if not (x["f"] == c.f and (x["kind"], x["rule"]) in drop)]
                # 6.5.1.1: the endurance paid for the lane change's square comes back; the skid's check charges its own.
                c.endurance += p["strain_loss"] - before[1]
                p["checked"], p["strain_loss"] = before
            if skidded:
                self.expect_forced_sideways(c, 1, "27.8", swerve_side=side)
        self.expect("skid", c.f, "27.8", sk)

    def mud_hits(self, roll):
        return math.ceil(roll / 3) if self.wx["mud"] else math.ceil(roll / 2)

    def foot_reach(self, left):
        return math.ceil(left / 3) if self.wx["mud"] else math.ceil(left / 2)

    # 27.3, 27.4

    def on_carcass(self, kind, b):
        c = self.c[b["_0"]]
        self.ok("27.3", self.has("horseCarcasses") and c.cut_free_turn == self.turn and b["square"] == c.team,
                "%s carcass at %s, team at %s" % (c.f, b["square"], c.team))
        # Ruling: wrecks sharing a square are jumped at the worst modifier.
        self.wrecks[b["square"]] = max(self.wrecks.get(b["square"], -1), -1)
        self.carcass_of[b["square"]] = (c.f, self.turn)

    def horse_ram(self, dfn, e, horse, mod, rule):
        """Ruling: a critical roll follows every ram on the team, a 0-point one too, while the horse lives."""
        self.injure(dfn, e, horse, mod, rule)
        h = dfn.horses[e["horse"] - 1]
        if self.has("criticalHorseHits") and h[1] < h[0]:
            self.expect("criticalHorseHit", dfn.f, "27.4", lambda x, c=dfn, n=e["horse"]: self.critical_horse(c, x, n))

    def critical_horse(self, c, e, horse):
        fa = self.faces(0)
        extra, killed = critical_horse(sum(fa))
        h = c.horses[horse - 1]
        left = h[0] - h[1]
        extra = left if killed else extra
        self.ok("27.4", len(fa) == 2 and e["roll"] == sum(fa) and e["horse"] == horse and e["extra"] == extra and e["killed"] == killed,
                "%s critical horse hit %s dice %s, want %d more" % (c.f, e, fa, extra))
        if extra:
            self.expect("horseInjured", c.f, "27.4", lambda x, c=c, horse=horse, n=min(extra, left): self.injure(c, x, horse, 0, "27.4", points=n))
        return True

    # 27.5, 27.6

    def expect_acceleration(self, c, p):
        def acc(b, c=c, p=p):
            fa = self.faces(0)
            lost = max(sum(fa) - c.dm, 0)
            self.ok("27.5", len(fa) == 2 and b["roll"] == sum(fa) and b["lost"] == lost,
                    "%s acceleration %s dice %s dm %d" % (c.f, b, fa, c.dm))
            p["base"] = max(p["base"] - b["lost"], 0)
        self.expect("acceleration", c.f, "27.5", acc)

    def strain_order(self, c, d):
        """27.6: only an S written with the Turn Speed strains, and then it does if it still can (ruling)."""
        s = bool(d.get("strainOrder"))
        self.ok("27.6", d.get("strainOrder") is not None, "%s Turn Speed logged without its S" % c.f)
        self.phase["strain_order"] = s
        if s and c.whip and c.endurance > 0 and not self.strain_banned(c) and not c.dead_horse() and c.blind_speed is None:
            self.expect("strained", c.f, "27.6")

    # 27.2 Special weapons

    def knife_range(self, a, b, limit):
        """Ruling: squares counted forward, back or sideways, the target's but not the thrower's."""
        goal, seen, frontier = self.t.cell(b), {self.t.cell(a)}, [a]
        for step in range(1, limit + 1):
            nxt = []
            for x in frontier:
                sq = self.t.sq[x]
                around = [y for y in (sq["next"], sq.get("previous")) if y is not None and y >= 0]
                around += [o["id"] for side in ("inside", "outside") for o in self.t.beside(x, side)]
                for y in around:
                    if self.t.cell(y) in seen:
                        continue
                    if self.t.cell(y) == goal:
                        return step
                    seen.add(self.t.cell(y))
                    nxt.append(y)
            frontier = nxt
        return None

    def on_weaponThrown(self, kind, b):
        att, dfn, w = self.c[b["_0"]], self.c[b["at"]], b["weapon"]
        p = self.phase
        self.settle("weapon")
        self.end_prelude()
        arms = self.arms.get(att.f, {})
        self.ok("27.2", self.has("specialWeapons") and p is not None and p["f"] == att.f and att.status == "racing",
                "%s threw %s outside its phase" % (att.f, w))
        self.ok("27.2", arms.get(w) and (w != "spear" or arms["spearTurn"] != self.turn),
                "%s threw a %s it doesn't have (%s)" % (att.f, w, arms))
        self.ok("3.8", not self.t.sq[att.car]["isStart"], "%s threw from a gray square" % att.f)
        fa = [x for d in self.faces() for x in d]
        if w in ("dust", "spear"):
            rel = self.t.relation(att.car, dfn.car)
            if w == "spear" and rel not in ("parallel", "partiallyAhead"):
                rel = self.t.relation(att.car, dfn.team)
            self.ok("27.2", rel in ("parallel", "partiallyAhead"), "%s %s at %s, not beside (%s)" % (att.f, w, dfn.f, rel))
            if w == "dust":
                self.ok("27.8", not self.wx["raining"], "%s threw dust in the rain" % att.f)
            total = sum(fa) + att.cdm
            ok = len(fa) == 2 and total >= 10
        else:
            # The event doesn't say whether the driver or the team was the target, so either range will do.
            ranges = [self.knife_range(att.car, at, 3 + max(att.cdm, 0)) for at in (dfn.car, dfn.team)]
            rng = len(fa) if len(fa) in ranges else ranges[0]
            total = sum(fa) - att.cdm + (rng or 0 if w == "smallKnife" else 0)
            self.ok("27.2", rng is not None and len(fa) == rng, "%s knife at %s: %d dice for range %s" % (att.f, dfn.f, len(fa), rng))
            ok = total <= 3
        self.ok("27.2", b["roll"] == sum(fa) and b["total"] == total and b["hit"] == ok,
                "%s %s %s dice %s cdm %d, want total %d" % (att.f, w, b, fa, att.cdm, total))
        if w == "spear":
            arms["spearTurn"] = self.turn
        elif arms:
            arms[w] = False
        if p:
            p["used"] += 2 if w == "spear" else 1
            limit = p["cap"] if p["cap"] is not None else self.avail()
            self.ok("6.2.2", p["used"] <= limit, "%s weapon over its MFs" % att.f)
        if b["hit"]:
            away = "outside" if self.t.sq[att.car]["lane"] < self.t.sq[dfn.car]["lane"] else "inside"
            self.expect("weaponHit", dfn.f, "27.2", lambda e, att=att, dfn=dfn, w=w, away=away: self.weapon_hit(att, dfn, w, e, away))

    def on_noKnife(self, kind, b):
        c = self.c[b["_0"]]
        arms = self.arms.get(c.f)
        self.ok("27.2", arms is not None and not arms["knife"] and not arms["smallKnife"], "%s has a knife: %s" % (c.f, arms))
        if self.phase and self.phase["f"] == c.f:
            # Ruling 9.5.2: the dead horse holds it, so none of its written MFs are used.
            self.phase["base"] = 0

    def out_for_good(self, c):
        """Rulings 10.2: a chariot that can never move again. Its modifier recovers, and rain may stop; mud stays."""
        arms = self.arms.get(c.f)
        if c.spent():
            return True
        live = [s - d for s, d in c.horses if s > d]
        mud = 2 if self.wx["mud"] else 0
        top = max(max(sum(live) - c.fatigue - mud, 0) + c.dm, 0)
        if c.dead_horse():
            armed = arms is None or arms["knife"] or arms["smallKnife"]
            # 9.5.3: one pip per live horse, less the modifier, is the least cutting free can cost.
            return not armed or top - (len(live) - c.dm) < 0
        strains = c.whip and c.endurance > 0 and c.dm >= 0
        return top == 0 and not strains and not c.next["forcedBoost"] and not c.next["optionalBoost"]

    def can_finish(self):
        """Ruling 10.2: those who may still finish, a driver dragged behind a team that can run on included."""
        on = [c for c in self.c.values() if self.on_track(c)]
        mud = 2 if self.wx["mud"] else 0
        legs = lambda c: sum(max(s - d, 0) for s, d in c.horses) - c.fatigue - mud
        stopped = {c.f for c in on if (self.out_for_good(c) if c.status == "racing" else legs(c) <= 0)}
        # Runaways shut in only by each other and by the stopped never get free: the largest such set.
        boxed = {c.f for c in on if c.status == "runaway" and c.f not in stopped}
        while True:
            squares = {self.t.cell(x) for c in on if c.f in stopped | boxed for x in self.counters(c)}
            shut = {c.f for c in on if c.f in boxed and self.shut_in(c, legs(c), squares)}
            if shut == boxed:
                break
            boxed = shut
        stopped |= boxed
        return [c.f for c in on if c.f not in stopped and (c.status == "racing" or c.dragged)]

    def weapon_hit(self, att, dfn, w, e, away):
        fa = self.faces(0)
        total = sum(fa) if w == "spear" else min(max(sum(fa) + dfn.cdm, 2), 12)
        r = weapon_result(w, total)
        self.ok("27.2", len(fa) == 2 and e["weapon"] == w and e["roll"] == total and e["result"] == r,
                "%s hit by %s %s dice %s cdm %d, want %d %s" % (dfn.f, w, e, fa, dfn.cdm, total, r))
        self.ok("27.2 " + r, True)
        if r in ("thrownOut", "killed"):
            if r == "killed":
                dfn.hits_taken = dfn.hits
            self.expect("flipped", dfn.f, "27.2", lambda x, r=r: x["_1"] == ("thrownOut" if r == "thrownOut" else "slain"))
        elif r == "swerveInto":
            for v in (dfn, att):
                self.expect("wheelDamaged", v.f, "27.2", lambda x, v=v: self.swerve_damage(v, x), required=False)
        elif r == "sideslip" and not dfn.dead_horse():
            self.expect_forced_sideways(dfn, 2, "27.2", swerve_side=away)
        elif r in ("eyeWound", "blowback"):
            # 27.2.1 6-8 and 12: straight ahead through the next two turns.
            (dfn if r == "eyeWound" else att).straight_through = self.turn + 2
        elif r == "blinded":
            # 27.2.1 11: half the team speed, fixed, until a 5 or 6.
            dfn.blind_speed = dfn.team_speed() // 2
            dfn.blind_turn = self.turn
            self.weapon_wounds(dfn, 2)
        elif r == "majorWound":
            self.weapon_wounds(dfn, None)
        elif r == "minorWound":
            self.weapon_wounds(dfn, 1)
        elif r in ("horseWound", "majorHorseWound", "horseKilled"):
            def hurt(x, c=dfn, r=r):
                h = c.horses[x["horse"] - 1]
                pts = {"horseWound": 1, "horseKilled": h[0] - h[1]}.get(r)
                if r == "majorHorseWound":
                    pts = sum(self.faces(0)) if self.faces() else x["points"]
                self.ok("27.2", x["horse"] in (1, len(c.horses)), "%s nearest horse %s" % (c.f, x["horse"]))
                return self.injure(c, x, x["horse"], 0, "27.2", points=pts)
            self.expect("horseInjured", dfn.f, "27.2", hurt)
        return True

    def swerve_damage(self, v, x):
        """27.2.1 3-5: as if both cars were damaged in a ram."""
        w = "left" if x["left"] else "right"
        v.wheels[w] += x["points"]
        if v.wheels[w] >= v.boxes[w]:
            self.expect("flipped", v.f, "9.5.6", lambda e: e["_1"] == "wheel")
        elif x["points"] >= 2:
            self.expect("wheelCheck", v.f, "7.4", lambda e, w=w: e["left"] == (w == "left"))
        return True

    def weapon_wounds(self, c, n):
        """`n` hits, or (None) one die of them, the die coming with the first."""
        state = {"left": n}

        def w(x, c=c, state=state):
            if state["left"] is None:
                fa = self.faces(0)
                self.ok("27.2", len(fa) == 1, "%s major wound die %s" % (c.f, fa))
                state["left"] = fa[0] if fa else 1
            state["left"] -= 1
            self.take_hit(c, x, "27.2")
            if c.hits_taken >= c.hits:
                self.expect("flipped", c.f, "27.2", lambda e: e["_1"] in ("driverDown", "slain"))
            elif state["left"] > 0:
                self.expect("wounded", c.f, "27.2", w)
            return True
        self.expect("wounded", c.f, "27.2", w)

    def on_spearSlip(self, kind, b):
        """27.2.3: a spear carrier straining, ramming or rammed may hurt himself."""
        c = self.c[b["_0"]]
        fa = self.faces(0)
        hurt = sum(fa) - c.cdm >= 10
        self.ok("27.2", self.arms.get(c.f, {}).get("spear") and len(fa) == 2 and b["roll"] == sum(fa) and b["hurt"] == hurt,
                "%s spear slip %s dice %s cdm %d" % (c.f, b, fa, c.cdm))
        if b["hurt"]:
            self.expect("weaponHit", c.f, "27.2", lambda e, c=c: self.weapon_hit(c, c, "spear", e, "outside"))

    def on_blindRecovery(self, kind, b):
        c = self.c[b["_0"]]
        fa = self.faces(0)
        self.ok("27.2", getattr(c, "blind_speed", None) is not None and c.blind_turn < self.turn and len(fa) == 1
                and b["roll"] == fa[0] and b["recovered"] == (fa[0] >= 5), "%s blind recovery %s" % (c.f, b))
        if b["recovered"]:
            c.blind_speed = None
