"""Stable series audit (rules 20-23 and the Stables rulings), race to race.

Reads series-*.json from Tests/AppTests/StableSeriesSim.swift. Each race in a series is
checked on its own by audit.py; this checks what the stables do around it.
"""
import collections
import copy
import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rules import DRIVER_HITS, ENDURANCE  # noqa: E402

# 23.1 Experience Point Chart: place -> (points, 6+ bonus, 11+ bonus).
EXPERIENCE = {1: (14, 3, 5), 2: (8, 2, 3), 3: (4, 1, 2), 4: (1, 1, 1)}
# 21.4.1 New Horse Speed Chart, by two dice; ruling: the column headed 4,500 is 3,500.
NEW_HORSE = {
    2: [3, 4, 5, 6, 7, 8, 8, 8], 3: [2, 3, 4, 5, 6, 7, 7, 8], 4: [2, 2, 3, 4, 5, 6, 7, 7],
    5: [2, 2, 2, 3, 4, 5, 6, 7], 6: [2, 2, 2, 2, 3, 4, 5, 6], 7: [2, 2, 2, 2, 2, 3, 4, 5],
    8: [2, 2, 2, 2, 3, 4, 5, 6], 9: [2, 3, 3, 4, 4, 5, 6, 7], 10: [2, 3, 4, 5, 6, 6, 7, 8],
    11: [3, 4, 5, 6, 7, 7, 7, 8], 12: [4, 5, 6, 7, 8, 8, 8, 8],
}
SPENDS = [500, 1000, 1500, 2000, 2500, 3000, 3500, 4000]
DRIVER_PRICE = {0: 1500, 1: 2500, 2: 4000}
CAR_PRICE = 500
START_COINS = 10000

RULES = {
    "20.1": "Starting stable: 10,000 sesterces, five chariots",
    "22.4": "The least injured chariot that can race",
    "21.5 pick": "No chariot races without a driver, car or full team",
    "22.2 entry": "Injuries carry into the race; the rest is fresh",
    "22.2": "One point heals per race, for every chariot in a stable that raced",
    "22.3": "A running car is repaired; a flipped or wrecked one is lost",
    "21.5": "A killed driver leaves the chariot out until replaced",
    "13 modifier": "Ruling: modifier losses last the race",
    "24.4.3": "Drugs and bribes end with the race",
    "23.1": "Experience by place and margin, driver and team alike",
    "23.4": "25 driver points for +1",
    "23.5": "10 team points for +1 horse, capped at 8 until all are 6, and at 10",
    "23.6": "10 team points for two dice of endurance",
    "21.3": "Never overdrawn",
    "21.4": "Replacement horses and teams",
    "21.4.3": "A new horse costs a die of endurance",
    "21.5 buy": "Drivers only to replace a killed or injured one, at the listed price",
    "21.6": "Cars only to replace a wrecked one, same class, 500",
    "untouched": "Nothing else changes",
}


def injury(c):
    return c["driver"]["hitsTaken"] + sum(h["damage"] for h in c["team"]["horses"])


def dead_horse(c):
    return any(h["damage"] >= h["speed"] for h in c["team"]["horses"])


def out_of_action(e):
    # Rulings: a horse lost in a race, dead or cut free, keeps the chariot out until replaced.
    return e["driverKilled"] or e["carLost"] or dead_horse(e["chariot"]) or len(e["chariot"]["team"]["horses"]) < 4


def penalty(hits, taken):
    return (1 if 2 * taken >= hits else 0) + (1 if 3 * (hits - taken) <= hits else 0)


def heal(c):
    """22.2: a point back to the driver and each living horse; ruling: wounds go with the last hit."""
    c = copy.deepcopy(c)
    d = c["driver"]
    d["hitsTaken"] = max(d["hitsTaken"] - 1, 0)
    if d["hitsTaken"] == 0:
        d["armWound"] = False
        d.pop("blindLeft", None)
    for h in c["team"]["horses"]:
        if h["damage"] < h["speed"]:
            h["damage"] = max(h["damage"] - 1, 0)
    return c


def norm(c):
    """Compared fields: what a stable sheet holds between races."""
    d, t, car = c["driver"], c["team"], c["car"]
    return {
        "driver": (d["modifier"], d["hits"], d["hitsTaken"], bool(d.get("armWound")), d.get("blindLeft")),
        "horses": [(h["speed"], h["damage"]) for h in t["horses"]],
        "startingEndurance": t["startingEndurance"],
        "car": (car["type"], car["leftWheelDamage"], car["rightWheelDamage"]),
    }


class Series:
    def __init__(self):
        self.checked = collections.Counter()
        self.violations = collections.defaultdict(list)

    def ok(self, rule, cond, msg=""):
        assert rule in RULES, rule
        self.checked[rule] += 1
        if not cond:
            self.violations[rule].append((self.seed, self.leg, msg))
        return cond

    def run(self, s):
        self.seed = s["seed"]
        self.leg = -1
        first = s["legs"][0]["before"]
        for p in first:
            self.ok("20.1", p["balance"] == START_COINS and len(p["entries"]) == 5 and not any(e["races"] for e in p["entries"]),
                    "%s starts with %d and %d entries" % (p["player"][:8], p["balance"], len(p["entries"])))
        prev = None
        for self.leg, leg in enumerate(s["legs"]):
            if prev is not None:
                self.same(prev, leg["before"], "between legs")
            self.picks(leg)
            if leg["completed"]:
                self.write_back(leg)
            else:
                self.same(leg["before"], leg["after"], "unfinished race wrote back")
            cur = leg["after"]
            for a in leg["actions"]:
                mine = [p for p in cur if p["player"] == a["player"]]
                self.same(mine, a["before"], "before %s %s" % (a["kind"], a["detail"]))
                self.action(a)
                cur = [a["after"][0] if p["player"] == a["player"] else p for p in cur]
            prev = cur

    def same(self, a, b, what):
        ea = {e["id"]: e for p in a for e in p["entries"]}
        eb = {e["id"]: e for p in b for e in p["entries"]}
        bal = {p["player"]: p["balance"] for p in a} == {p["player"]: p["balance"] for p in b}
        self.ok("untouched", bal and ea.keys() == eb.keys() and all(self.sheet(ea[k]) == self.sheet(eb[k]) for k in ea), what)

    @staticmethod
    def sheet(e):
        return (norm(e["chariot"]), e["races"], e["driverKilled"], e["carLost"], e["driverExperience"], e["teamExperience"])

    def picks(self, leg):
        by_player = {p["player"]: p for p in leg["before"]}
        starts = {r["faction"]: r["stats"] for r in leg["race"]["snapshots"][0]["rows"]}
        entry_faction = {v: k for k, v in leg["factions"].items()}
        for player, p in by_player.items():
            ready = [e for e in p["entries"] if not out_of_action(e)]
            pick = leg["picks"].get(player)
            if pick is None:
                self.ok("21.5 pick", not ready, "%s raced no stable chariot with %d ready" % (player[:8], len(ready)))
                continue
            e = next(x for x in p["entries"] if x["id"] == pick)
            self.ok("21.5 pick", not out_of_action(e), "%s raced out of action" % e["name"])
            self.ok("22.4", injury(e["chariot"]) == min(injury(x["chariot"]) for x in ready),
                    "%s raced with injury %d, least %d" % (e["name"], injury(e["chariot"]), min(injury(x["chariot"]) for x in ready)))
            f = entry_faction.get(pick)
            if f is None:
                self.ok("22.2 entry", False, "%s picked but not entered" % e["name"])
                continue
            self.entry(e["chariot"], starts[f], e["name"])

    def entry(self, sheet, start, name):
        sd, d, st, t = sheet["driver"], start["driver"], sheet["team"], start["team"]
        want = sd["modifier"] - penalty(sd["hits"], sd["hitsTaken"])
        self.ok("22.2 entry", d["hits"] == sd["hits"] and d["hitsTaken"] == sd["hitsTaken"]
                and [(h["speed"], h["damage"]) for h in t["horses"]] == [(h["speed"], h["damage"]) for h in st["horses"]]
                and t["endurance"] == t["startingEndurance"] == st["startingEndurance"] and t["fatigue"] == 0
                and d["hasWhip"] and d["modifier"] == want and d["currentModifier"] == want,
                "%s entered as %s from %s" % (name, norm(start), norm(sheet)))

    def finish(self, race):
        """23.1 places and margins, from the finished chariots' leftover MFs (10.4, 10.5)."""
        cs = race["chariots"]
        order = race["order"]
        fin = sorted([c for c in cs if c["status"] == "finished"],
                     key=lambda c: (-(c.get("finishRemaining") or 0), order.index(c["faction"]) if c["faction"] in order else 99))
        running = any(c["status"] in ("racing", "runaway") for c in cs)
        out = {}
        for i, c in enumerate(fin):
            left = c.get("finishRemaining") or 0
            if i + 1 < len(fin):
                margin = left - (fin[i + 1].get("finishRemaining") or 0)
            else:
                # Ruling: a chariot short of the line is one square behind the last finisher.
                margin = left + 1 if running else None
            out[c["faction"]] = (i + 1, margin)
        return out

    def points(self, place, margin):
        if place not in EXPERIENCE:
            return 0
        base, six, eleven = EXPERIENCE[place]
        gap = 10 ** 6 if margin is None else margin
        return base + (six if gap >= 6 else 0) + (eleven if gap >= 11 else 0)

    def write_back(self, leg):
        race = leg["race"]
        ev = race["events"]
        names = lambda k: {list(e.values())[0]["_0"] for e in ev if k in e}  # noqa: E731
        killed, withdrew, gone = names("driverKilled"), names("withdrew"), names("teamLeft") | names("teamDown")
        places = self.finish(race)
        end = {c["faction"]: c for c in race["chariots"]}
        raced = {v: k for k, v in leg["factions"].items()}
        after = {e["id"]: e for p in leg["after"] for e in p["entries"]}
        stables_raced = {p["player"] for p in leg["before"] if any(e["id"] in raced for e in p["entries"])}
        for p in leg["before"]:
            for e in p["entries"]:
                a = after[e["id"]]
                if e["id"] not in raced:
                    want = heal(e["chariot"]) if p["player"] in stables_raced else e["chariot"]
                    self.ok("22.2", norm(a["chariot"]) == norm(want) and self.sheet(a)[1:] == self.sheet(e)[1:],
                            "%s benched: %s want %s" % (e["name"], norm(a["chariot"]), norm(want)))
                    continue
                f = raced[e["id"]]
                c = end[f]
                status = c["status"]
                lost = status != "finished" and f not in withdrew and (status in ("flipped", "runaway") or f in gone)
                dead = f in killed and status != "finished"
                ch = copy.deepcopy(c["stats"])
                for h in ch["team"]["horses"]:
                    h["damage"] -= h.pop("drugged", None) or 0
                ch["team"].pop("bribed", None)
                if not lost:
                    ch["car"]["leftWheelDamage"] = ch["car"]["rightWheelDamage"] = 0
                ch["driver"]["modifier"] = e["chariot"]["driver"]["modifier"]
                want = heal(ch)
                self.ok("24.4.3", not a["chariot"]["team"].get("bribed") and not any(h.get("drugged") for h in a["chariot"]["team"]["horses"]),
                        "%s kept a drug or bribe" % e["name"])
                self.ok("13 modifier", a["chariot"]["driver"]["modifier"] == e["chariot"]["driver"]["modifier"]
                        and a["chariot"]["driver"]["currentModifier"] == a["chariot"]["driver"]["modifier"],
                        "%s modifier %s/%s, stable had %d" % (e["name"], a["chariot"]["driver"]["modifier"],
                                                              a["chariot"]["driver"]["currentModifier"], e["chariot"]["driver"]["modifier"]))
                self.ok("22.3", a["carLost"] == (e["carLost"] or lost) and norm(a["chariot"])["car"] == norm(want)["car"],
                        "%s %s: carLost %s, car %s want %s" % (e["name"], status, a["carLost"], norm(a["chariot"])["car"], norm(want)["car"]))
                self.ok("21.5", a["driverKilled"] == (e["driverKilled"] or dead), "%s driverKilled %s" % (e["name"], a["driverKilled"]))
                self.ok("22.2", norm(a["chariot"])["driver"][1:] == norm(want)["driver"][1:] and norm(a["chariot"])["horses"] == norm(want)["horses"]
                        and a["chariot"]["team"]["startingEndurance"] == e["chariot"]["team"]["startingEndurance"] and a["races"] == e["races"] + 1,
                        "%s after: %s want %s" % (e["name"], norm(a["chariot"]), norm(want)))
                place, margin = places.get(f, (None, None))
                pts = self.points(place, margin)
                self.ok("23.1", a["driverExperience"] == e["driverExperience"] + pts and a["teamExperience"] == e["teamExperience"] + pts,
                        "%s place %s margin %s: +%d/+%d want +%d" % (e["name"], place, margin, a["driverExperience"] - e["driverExperience"],
                                                                    a["teamExperience"] - e["teamExperience"], pts))
        self.ok("untouched", {p["player"]: p["balance"] for p in leg["before"]} == {p["player"]: p["balance"] for p in leg["after"]},
                "balances changed by the race")

    def action(self, a):
        b, z = a["before"][0], a["after"][0]
        eb = next(e for e in b["entries"] if e["id"] == a["entry"])
        ez = next(e for e in z["entries"] if e["id"] == a["entry"])
        others = all(self.sheet(x) == self.sheet(y) for x, y in zip(b["entries"], z["entries"]) if x["id"] != a["entry"])
        cb, cz = eb["chariot"], ez["chariot"]
        nb, nz = norm(cb), norm(cz)
        kind, *detail = a["detail"].split()
        refused = a.get("refused")
        spent = b["balance"] - z["balance"]
        if a["kind"] == "train":
            self.ok("untouched", spent == 0 and others, "training moved money or another chariot")
            if kind == "driver":
                can = eb["driverExperience"] >= 25 and not eb["driverKilled"]
                if self.ok("23.4", can != bool(refused), "driver training refused=%s with %d points" % (refused, eb["driverExperience"])) and can:
                    self.ok("23.4", ez["driverExperience"] == eb["driverExperience"] - 25 and nz["driver"][0] == nb["driver"][0] + 1
                            and nz["driver"][1:] == nb["driver"][1:] and nz["horses"] == nb["horses"], "%s -> %s" % (nb, nz))
            elif kind == "horse":
                i = int(detail[0])
                speeds = [h["speed"] for h in cb["team"]["horses"]]
                if i >= len(speeds):
                    self.ok("23.5", bool(refused), "trained horse %d of %d" % (i, len(speeds)))
                    return
                alive = cb["team"]["horses"][i]["damage"] < speeds[i]
                new = speeds[i] + 1
                can = eb["teamExperience"] >= 10 and alive and new <= 10 and (new <= 8 or all(s >= 6 for j, s in enumerate(speeds) if j != i))
                if self.ok("23.5", can != bool(refused), "horse %d of %s refused=%s, %d points" % (i, speeds, refused, eb["teamExperience"])) and can:
                    want = [(s + (1 if j == i else 0), h["damage"]) for j, (s, h) in enumerate(zip(speeds, cb["team"]["horses"]))]
                    self.ok("23.5", ez["teamExperience"] == eb["teamExperience"] - 10 and nz["horses"] == want and nz["driver"] == nb["driver"],
                            "%s -> %s" % (nb["horses"], nz["horses"]))
            else:
                can = eb["teamExperience"] >= 10
                if self.ok("23.6", can != bool(refused), "endurance refused=%s" % refused) and can:
                    gain = nz["startingEndurance"] - nb["startingEndurance"]
                    self.ok("23.6", ez["teamExperience"] == eb["teamExperience"] - 10 and 2 <= gain <= 12 and nz["horses"] == nb["horses"],
                            "gain %d" % gain)
            return
        self.ok("untouched", others, "a purchase changed another chariot")
        if refused:
            self.ok("untouched", spent == 0 and self.sheet(eb) == self.sheet(ez), "refused %s changed things" % a["detail"])
        if kind == "car":
            if self.ok("21.6", eb["carLost"] != bool(refused) or (refused and b["balance"] < CAR_PRICE),
                       "car refused=%s, lost %s" % (refused, eb["carLost"])) and not refused:
                self.ok("21.6", spent == CAR_PRICE and not ez["carLost"] and nz["car"] == (nb["car"][0], 0, 0), "spent %d car %s" % (spent, nz["car"]))
                self.ok("21.3", z["balance"] >= 0)
        elif kind == "driver":
            m = int(detail[0])
            allowed = eb["driverKilled"] or cb["driver"]["hitsTaken"] > 0
            affordable = b["balance"] >= DRIVER_PRICE[m]
            if self.ok("21.5 buy", (allowed and affordable) != bool(refused), "driver refused=%s killed %s hits %d balance %d" % (
                    refused, eb["driverKilled"], cb["driver"]["hitsTaken"], b["balance"])) and not refused:
                d = cz["driver"]
                hits = {min(DRIVER_HITS[die + m - 1], 10) for die in range(1, 7)}
                drop = nb["startingEndurance"] - nz["startingEndurance"]
                self.ok("21.5 buy", spent == DRIVER_PRICE[m] and d["modifier"] == m and d["hitsTaken"] == 0 and d["hits"] in hits
                        and not d.get("armWound") and d.get("blindLeft") is None and ez["driverExperience"] == 0 and not ez["driverKilled"]
                        and (1 <= drop <= 6 or nz["startingEndurance"] == 1) and nz["horses"] == nb["horses"],
                        "driver %s spent %d drop %d" % (nz["driver"], spent, drop))
                self.ok("21.3", z["balance"] >= 0)
        elif kind == "horse":
            i, spend = int(detail[0]), int(detail[1])
            horses = cb["team"]["horses"]
            allowed = (i < len(horses) and horses[i]["damage"] >= horses[i]["speed"]) or i == len(horses) < 4
            if self.ok("21.4", (allowed and b["balance"] >= spend) != bool(refused), "horse refused=%s dead %s" % (refused, allowed)) and not refused:
                speeds = {row[SPENDS.index(spend)] for row in NEW_HORSE.values()}
                nh = cz["team"]["horses"][i] if i < len(cz["team"]["horses"]) else {"speed": 0, "damage": 1}
                drop = nb["startingEndurance"] - nz["startingEndurance"]
                self.ok("21.4", spent == spend and nh["damage"] == 0 and nh["speed"] in speeds
                        and len(nz["horses"]) == max(len(nb["horses"]), i + 1)
                        and all(x == y for j, (x, y) in enumerate(zip(nb["horses"], nz["horses"])) if j != i), "horse %s spend %d" % (nh, spend))
                self.ok("21.4.3", 1 <= drop <= 6 or nz["startingEndurance"] == 1, "endurance drop %d" % drop)
                self.ok("21.3", z["balance"] >= 0)
        elif kind == "team":
            spends = [int(x) for x in detail[0].split(",")]
            cost = sum(spends)
            if self.ok("21.4", (b["balance"] >= cost) != bool(refused), "team refused=%s cost %d balance %d" % (refused, cost, b["balance"])) and not refused:
                ok = all(h["damage"] == 0 and h["speed"] in {row[SPENDS.index(s)] for row in NEW_HORSE.values()}
                         for h, s in zip(cz["team"]["horses"], spends))
                # Ruling: a new team rolls one die on the middle row of the Team Endurance Chart.
                self.ok("21.4", spent == cost and ok and len(cz["team"]["horses"]) == 4 and nz["startingEndurance"] in ENDURANCE[1]
                        and ez["teamExperience"] == 0 and nz["driver"] == nb["driver"], "team %s endurance %d spent %d" % (
                            nz["horses"], nz["startingEndurance"], spent))
                self.ok("21.3", z["balance"] >= 0)


def main():
    runs, out = sys.argv[1], sys.argv[2]
    audit = Series()
    index = os.path.join(runs, "index.json")
    # The last run's own files, not ones left from an earlier, larger run.
    files = [os.path.join(runs, n) for n in json.load(open(index))] if os.path.exists(index) else sorted(glob.glob(os.path.join(runs, "series-*.json")))
    legs = 0
    for fn in files:
        s = json.load(open(fn))
        legs += len(s["legs"])
        audit.run(s)
    lines = ["# Stable series audit", "", "%d series, %d races." % (len(files), legs), "",
             "| Rule | Title | Checks | Violations |", "|---|---|---|---|"]
    for rule, title in RULES.items():
        lines.append("| %s | %s | %d | %d |" % (rule, title, audit.checked[rule], len(audit.violations.get(rule, []))))
    lines += ["", "## Violations", ""]
    for rule, vs in audit.violations.items():
        for seed, leg, msg in vs[:20]:
            lines.append("- %s: seed %s, race %d: %s" % (rule, seed, leg + 1, msg))
    open(out, "w").write("\n".join(lines) + "\n")
    total = sum(len(v) for v in audit.violations.values())
    print("audited %d series, %d races: %d checks, %d violations in %d rules" % (
        len(files), legs, sum(audit.checked.values()), total, len(audit.violations)))


if __name__ == "__main__":
    main()
