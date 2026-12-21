"""Rule 11: decisions a player misses (11.3, 11.7), and the walk-away stand-ins (rulings.md, Timeouts)."""
import collections


class TimeoutMixin:
    def to_reset(self, rec):
        self.book = rec.get("book", False)
        self.picks = rec.get("timeoutPicks", {})
        self.forfeits_at = collections.defaultdict(list)
        for x in rec.get("forfeits", []):
            self.forfeits_at[x["event"]].append(x)
        self.walked = {}
        self.walked_from = {}
        self.last_written = {}
        self.want_written = {}
        self.forfeiting = None

    def by_book(self, f):
        """The stand-in that misses the countdown: By the book, a book walk-away, or a player whose pick is the book."""
        return self.book or self.walked.get(f) == "book" or self.picks.get(f) == "book"

    def take_forfeits(self):
        for x in self.forfeits_at.pop(self.i, []):
            f, d = x["faction"], x["decision"]
            if d == "walkAway":
                self.walked[f] = x["by"]
                self.walked_from[f] = x["turn"] if x.get("beforeOrders") else x["turn"] + 1
                if x["by"] == "book" and self.phase and self.phase["f"] == f:
                    self.forfeiting = (f, False)
                # A chariot already out of the race has nothing to withdraw.
                if x["by"] == "retire" and self.c[f].status in ("racing", "runaway"):
                    self.expect("withdrew", f, "11 walk-away")
                continue
            if d == "orders":
                self.orders_timeout(f)
            elif d in ("start", "move") and self.by_book(f):
                # 27.6: the S was written with the orders, so it isn't a decision missed at the start.
                self.forfeiting = (f, d == "start" and not self.has("voluntaryStraining"))

    def orders_timeout(self, f):
        c = self.c[f]
        prev = self.last_written.get(f)
        # An exhausted team's next point of fatigue may come before or after the orders.
        want = {"rule": "11.7", "prev": prev, "cap": None, "then": c.max_turn_speed() - (1 if c.exhausted else 0)}
        if not self.book:
            safe = [s for s in (self.t.safe(c.team), self.t.safe(c.car)) if s is not None]
            # 7.3.5.4: the CDM has recovered by the time the orders are written.
            cdm = min(c.cdm + 1, c.dm)
            if safe and (cdm < 0 or c.no_strain_through >= self.turn + 1):
                want["cap"] = min(safe)
        if not self.book and self.picks.get(f) != "book" and self.walked.get(f) != "book":
            want["prev"] = None
        # Ruling (ttt, 2026-12-17): a walk-away stand-in never parks at 0.
        if f in self.walked and prev == 0:
            want["prev"], want["unparked"] = None, True
        self.want_written[f] = want

    def phase_started(self, f, w, turn, strain_order):
        """Called with each Turn Speed as its phase starts."""
        want = self.want_written.pop(f, None)
        if self.walked.get(f) == "book":
            # 27.6: an S written before the player left is already announced.
            self.forfeiting = (f, turn >= self.walked_from[f] or not self.has("voluntaryStraining"))
        self.last_written[f] = w
        if want is None:
            return
        # The most possible: orders come before the turn's weather check and driver recovery, so it lies between these.
        lo = min(want["then"], self.orders_lo.get(f, w))
        top = max(want["then"], self.orders_max.get(f, w))
        if self.has("voluntaryStraining") and (self.book or self.picks.get(f) == "book" or self.walked.get(f) == "book"):
            self.ok("11.3", not strain_order, "%s wrote S on a missed Turn Speed" % f)
        if want["prev"] is not None:
            # 11.7: the last Turn Speed written, or the most now possible.
            hi = want["prev"] if want["cap"] is None else min(want["prev"], want["cap"])
            ok = w == hi if hi <= lo else min(lo, hi) <= w <= min(hi, top)
            self.ok("11.7", ok, "%s missed its Turn Speed: wrote %d, last %d, max %d-%d, cap %s" % (f, w, want["prev"], lo, top, want["cap"]))
        if want.get("unparked"):
            self.ok("11 walk-away", w > 0 or top == 0, "%s walked away and stayed at 0" % f)
        if want["cap"] is not None:
            self.ok("11.7 corner", w <= want["cap"], "%s barred from straining in a corner timed out to %d, cap %d" % (f, w, want["cap"]))

    def watch_forfeit(self, kind, b):
        """11.3: a forfeited phase goes straight ahead at the written speed, with no attacks, braking or voluntary strain."""
        if not self.forfeiting:
            return
        f, from_start = self.forfeiting
        if kind == "phaseEnded" and b["_0"] == f:
            self.forfeiting = None
            return
        if kind == "attacked":
            a = b["_0"]
            self.ok("11.3", a["attacker"] != f or a["involuntary"], "%s attacked in a forfeited phase: %s" % (f, a))
        elif kind == "weaponThrown":
            self.ok("11.3", b["_0"] != f, "%s threw a weapon in a forfeited phase" % f)
        elif kind == "strained" and from_start:
            self.ok("11.3", b["_0"] != f, "%s whipped in a forfeited phase" % f)
        elif kind == "moved" and b["_0"] == f and self.c[f].status == "racing":
            self.forfeit_step(self.c[f], b["_1"], b["team"])

    def forfeit_step(self, c, a, to):
        t = a["type"]
        if t == "forward":
            self.ok("11.3", True)
            return
        if t == "brake":
            # 6.7.1: with no step open the chariot has to brake.
            self.ok("11.3", self.no_moves(c, 1), "%s braked in a forfeited phase" % c.f)
            return
        self.ok("11.3", not self.step_open(c, [self.t.sq[c.team]["next"], c.team]),
                "%s went %s in a forfeited phase with the way ahead open" % (c.f, a))
        # Ruling (ttt, 2026-12-18): outside if it can, else inside, never back onto a square this phase.
        been = {self.t.cell(x) for x in self.phase.get("path", []) + [c.team]} if self.phase else set()
        if t == "sideslip":
            # Too tired to brake, a slide back may be all that is left.
            self.ok("11.3", self.t.cell(to) not in been or c.endurance <= 0, "%s went %s back onto %s in a forfeited phase" % (c.f, a, to))
        if a.get("side") == "inside":
            out = self.t.lane_change_target(c.team, "outside") if t == "laneChange" else self.t.sideslip_target(c.team, "outside")
            self.ok("11.3", out is None or not self.step_open(c, [out, self.t.car_behind(out, c.car)])
                    or t == "sideslip" and self.t.cell(out) in been,
                    "%s went %s in a forfeited phase with the outside open" % (c.f, a))

    def step_open(self, c, m):
        p = self.phase
        # From the start boxes there may be no square for the car.
        if any(x is None or self.occupied(x, c.f) for x in m):
            return False
        speed = (p["cap"] if p["cap"] is not None else self.avail()) + p["evasion"]
        return not (self.strain_banned(c) and self.strain_trigger(c, m, speed, p["checked"]))

    def on_withdrew(self, kind, b):
        f = b["_0"]
        match = self.take_pending("withdrew", f)
        self.ok("11 walk-away", match is not None, "%s withdrew without walking away" % f)
        self.c[f].status = "flipped"
        self.c[f].withdrawn = True
