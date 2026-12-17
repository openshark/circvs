"""Season audit (rules 20, 21, 24-26 and the Seasons and Betting rulings).

Reads season-*.json from Tests/AppTests/SeasonSim.swift and works out every sesterce from the rulebook.
"""
import collections
import copy
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from series import EXPERIENCE, heal, injury, norm, out_of_action  # noqa: E402

PLACE_POINTS = {place: row[0] for place, row in EXPERIENCE.items()}
BOT_STAKE = 1000
DEFAULT_STAKE = 100

RULES = {
    "20.1": "10,000 sesterces each, five chariots for each entrant",
    "20.2": "The season runs its planned races",
    "20.2.2": "At most two chariots each",
    "22.4": "Only chariots fit to race, the least injured first",
    "22.2": "Every entrant's chariots heal a point after each race",
    "22.2.1": "Drugs and bribes are gone after the race",
    "23.1": "Experience for the first four places",
    "21.3": "Never overdrawn",
    "21.1": "Each purse moves by exactly what the rules pay and charge",
    "21.2": "Loans repaid when due, or the borrower is bankrupt",
    "26.1": "Pre-race bets: own chariots backed, others never more, in 100s",
    "26.1 refusals": "Legal bets are taken and illegal ones refused",
    "26.1 side": "Side bets: the loser pays what they risked",
    "26.2": "Odds: the race total over the chariot's total, rounded down",
    "26.3": "Lap bets: one round, never above the bet before the race, at the same odds",
    "26.4": "Winning bets pay odds times stake",
    "26.4.1": "A short pool cuts the player owed least first",
    "26.5": "The richest player wins",
    "24.1": "One rival faction a race",
    "24.3": "Bribes: one die, 500 a pip, against bribery security",
    "24.4": "Drugs: a point for each 500 over security",
    "24.5": "Sabotage: one die, 100 a pip; two points, then one per 1,000",
    "24.3.1": "Everything planned is spent",
}


def is_player(i):
    return len(i) == 36


class Season:
    def __init__(self):
        self.checked = collections.Counter()
        self.violations = collections.defaultdict(list)
        self.seen = collections.Counter()

    def ok(self, rule, cond, msg=""):
        assert rule in RULES, rule
        self.checked[rule] += 1
        if not cond:
            self.violations[rule].append((self.seed, self.leg, msg))
        return cond

    def run(self, s):
        self.seed, self.leg = s["seed"], 0
        for note in s["stuck"]:
            self.seen["stopped: " + note.split(": ", 1)[-1]] += 1
        self.coins = collections.defaultdict(lambda: collections.defaultdict(list))
        for c in s["ledger"]:
            self.coins[c.get("race")][c["player"]].append(c)
        for leg in s["legs"]:
            self.leg = leg["number"]
            self.race(leg)
        self.leg = 0
        started = {c["player"]: c["amount"] for c in s["ledger"] if c["kind"] == "starting"}
        self.ok("20.1", all(v == 10000 for v in started.values()) and len(started) == len(s["standings"]), "starting money %s" % started)
        self.ok("20.2", (s["status"] == "finished") == (len(s["legs"]) == s["races"]), "%s after %d of %d" % (s["status"], len(s["legs"]), s["races"]))
        self.standings(s)

    def race(self, leg):
        before = {p["player"]: p for p in leg["before"]}
        after = {p["player"]: p for p in leg["after"]}
        if leg["number"] == 1:
            self.ok("20.1", all(p["balance"] == 10000 or leg["debtsBefore"] for p in leg["before"])
                    and all(len(p["entries"]) == (0 if p["bettor"] else 5) for p in leg["before"]))
        for p in list(before.values()) + list(after.values()):
            self.ok("21.3", p["balance"] >= 0, "%s has %d" % (p["player"][:8], p["balance"]))
        self.ok("21.3", leg["boughtDuring"] == 0, "%d purchases during the race" % leg["boughtDuring"])
        owner = {c["faction"]: c["owner"] for c in leg["chariots"]}
        own = collections.defaultdict(list)
        for f, o in owner.items():
            own[o].append(f)
        self.entries(leg, before, after, own)
        standings = [p["faction"] for p in sorted((p for p in leg["placings"] if p.get("place")), key=lambda p: p["place"])]
        delta = collections.Counter()
        self.bets(leg, own, standings, delta)
        self.side(leg, standings, delta)
        self.plots(leg, own, owner, delta)
        self.refusals(leg, own)
        self.loans(leg, before, after, delta)

    # 20.2.2, 22, 23

    def entries(self, leg, before, after, own):
        raced = {v: k for k, v in leg["factions"].items()}
        end = {c["faction"]: c for c in leg["chariots"]}
        place = {p["faction"]: p for p in leg["placings"]}
        for player, p in before.items():
            mine = [e for e in p["entries"] if e["id"] in raced]
            self.ok("20.2.2", len(mine) == len(own[player]) <= 2, "%s raced %d, owns %d" % (player[:8], len(mine), len(own[player])))
            ready = sorted(injury(e["chariot"]) for e in p["entries"] if not out_of_action(e))
            used = sorted(injury(e["chariot"]) for e in mine)
            self.ok("22.4", not any(out_of_action(e) for e in mine) and used == ready[:len(used)], "raced injuries %s of %s" % (used, ready))
            if p["bankrupt"]:
                self.ok("21.2", not mine, "a bankrupt raced")
            z = {e["id"]: e for e in after[player]["entries"]}
            for e in p["entries"]:
                a = z[e["id"]]
                if e["id"] not in raced:
                    self.ok("22.2", norm(a["chariot"]) == norm(heal(e["chariot"])) and a["races"] == e["races"], "%s benched" % e["name"])
                    continue
                f = raced[e["id"]]
                c = copy.deepcopy(end[f]["stats"])
                for h in c["team"]["horses"]:
                    h["damage"] -= h.pop("drugged", None) or 0
                want, got = norm(heal(c)), norm(a["chariot"])
                self.ok("22.2", got["horses"] == want["horses"] and got["driver"][2:] == want["driver"][2:] and a["races"] == e["races"] + 1,
                        "%s raced: %s want %s" % (e["name"], got, want))
                self.ok("22.2.1", not a["chariot"]["team"].get("bribed") and not any(h.get("drugged") for h in a["chariot"]["team"]["horses"]), e["name"])
                at, margin = place[f].get("place"), place[f].get("margin")
                pts = 0
                if at in EXPERIENCE:
                    base, six, eleven = EXPERIENCE[at]
                    gap = 10 ** 6 if margin is None else margin
                    pts = base + (six if gap >= 6 else 0) + (eleven if gap >= 11 else 0)
                self.ok("23.1", a["driverExperience"] - e["driverExperience"] == pts == a["teamExperience"] - e["teamExperience"], "%s place %s" % (e["name"], at))

    # 26

    def bets(self, leg, own, standings, delta):
        pre = [b for b in leg["bets"] if b["timing"] == "pre"]
        by = collections.defaultdict(list)
        for b in pre:
            by[b["bettor"]].append(b)
        bettors = {b["id"]: b for b in leg["bettors"]}
        for who, fs in list(own.items()):
            if fs and not is_player(who):
                self.ok("26.1", sorted((b["selections"][0], b["stake"]) for b in by[who]) == sorted((f, BOT_STAKE) for f in fs), "bot stakes")
        for who, bs in by.items():
            if not is_player(who):
                continue
            on = collections.Counter()
            for b in bs:
                on[b["selections"][0]] += b["stake"]
            mine = sum(on[f] for f in own[who])
            others = sum(on.values()) - mine
            self.ok("26.1", all(b["stake"] > 0 and b["stake"] % 100 == 0 for b in bs), "stakes")
            if own[who]:
                self.ok("26.1", all(on[f] > 0 for f in own[who]) and others <= mine, "own %d others %d" % (mine, others))
        for who in list(own):
            if own[who] and is_player(who) and not by[who]:
                # Ruling: nothing is staked only by a racer who can't put 100 on each chariot.
                self.ok("26.1", bettors[who]["purse"] - self.held(leg, who) < DEFAULT_STAKE * len(own[who]), "%s bet nothing with %d" % (who[:8], bettors[who]["purse"]))
                self.seen["racer too poor to bet"] += 1
        total = sum(b["stake"] for b in pre)
        on = collections.Counter()
        for b in pre:
            on[b["selections"][0]] += b["stake"]
        odds = {f: total // n for f, n in on.items()}
        self.ok("26.2", odds == leg["odds"], "odds %s want %s" % (leg["odds"], odds))
        rounds = collections.defaultdict(collections.Counter)
        for b in leg["bets"]:
            f = b["selections"][0]
            self.ok("26.2", b.get("odds") == odds.get(f), "bet at %s, odds %s" % (b.get("odds"), odds.get(f)))
            if b["timing"] != "pre":
                rounds[(b["bettor"], b["timing"])][f] += b["stake"]
        for (who, timing), got in rounds.items():
            limit = collections.Counter()
            for b in by[who]:
                limit[b["selections"][0]] += b["stake"]
            self.ok("26.3", all(n <= limit[f] and n % 100 == 0 for f, n in got.items()), "%s %s over %s" % (timing, dict(got), dict(limit)))

        pool = sum(b["stake"] for b in leg["bets"])
        winner = standings[0] if standings else None
        owed = collections.Counter()
        for b in leg["bets"]:
            if b["selections"][0] == winner:
                owed[b["bettor"]] += b["stake"] * odds.get(winner, 0)
        paid = self.payoffs(owed, pool)
        got = {p: sum(c["amount"] for c in self.coins[leg["code"]][p] if c["kind"] == "payout") for p in bettors}
        short = sum(owed.values()) > pool
        self.seen["races with a short pool"] += short
        self.seen["races with no winner"] += winner is None
        people = {p: paid.get(p, 0) for p in bettors}
        if short and len(set(owed.values())) < len(owed):
            # Players owed the same: the book doesn't say who is cut first.
            self.ok("26.4.1", sum(got.values()) <= sum(owed[p] for p in bettors) and sum(got.values()) <= pool, "tied shortfall")
            people = got
        else:
            self.ok("26.4.1" if short else "26.4", got == people, "pool %d owed %s paid %s want %s" % (
                pool, {k[:8]: v for k, v in owed.items()}, {k[:8]: v for k, v in got.items() if v}, {k[:8]: v for k, v in people.items() if v}))
            people = got
        for b in leg["bets"]:
            delta[b["bettor"]] -= b["stake"]
        for p, n in people.items():
            delta[p] += n

    @staticmethod
    def payoffs(owed, pool):
        """26.4.1: the smallest payee takes the shortfall, then the next smallest."""
        paid = dict(owed)
        gap = sum(owed.values()) - pool
        for p, n in sorted(owed.items(), key=lambda x: x[1]):
            if gap <= 0:
                break
            cut = min(gap, n)
            paid[p] -= cut
            gap -= cut
        return paid

    def held(self, leg, who):
        plot = leg["plots"].get(who) or {}
        return self.cost(plot) + sum(b["stake"] for b in leg["side"] if b["state"] in ("offered", "accepted") and b["from"] == who)

    def side(self, leg, standings, delta):
        rank = {f: i for i, f in enumerate(standings)}
        for b in leg["side"]:
            self.ok("26.1 side", b["state"] != "offered", "an offer outlived the race")
            if b["state"] != "accepted":
                continue
            sel = b["selections"]
            self.ok("26.1 side", b["taker"] != b["from"] and b.get("to") in (None, b["taker"]) and b["stake"] % 100 == 0 == b["against"] % 100, "terms")
            if b["proposition"] == "wins":
                backed = rank.get(sel[0]) == 0
            elif sel[0] not in rank and sel[1] not in rank:
                self.seen["void side bets"] += 1
                continue
            else:
                backed = rank.get(sel[0], 99) < rank.get(sel[1], 99)
            n = b["against"] if backed else -b["stake"]
            delta[b["from"]] += n
            delta[b["taker"]] -= n
            rows = {p: sum(c["amount"] for c in self.coins[leg["code"]][p] if c.get("reference") == b["id"]) for p in (b["from"], b["taker"])}
            self.ok("26.1 side", rows == {b["from"]: n, b["taker"]: -n}, "%s want %d" % (rows, n))

    # 24, 25

    @staticmethod
    def cost(plot):
        s = plot.get("security") or {}
        return (plot.get("bribeAmount") or 0) + (plot.get("drug") or 0) + (plot.get("sabotage") or 0) + sum(s.values())

    def plots(self, leg, own, owner, delta):
        played = collections.defaultdict(list)
        for f in leg["foulPlay"]:
            played[(f["by"], f["device"])].append(f)
        expected = set()
        for who, plot in leg["plots"].items():
            devices = [k for k in ("bribeAmount", "drug", "sabotage") if plot.get(k)]
            if devices:
                self.ok("24.1", plot["target"] in owner and plot["target"] not in own[who], "target %s" % plot.get("target"))
            for key, device in (("drug", "drug"), ("sabotage", "sabotage"), ("bribeAmount", plot.get("bribe"))):
                if not plot.get(key) or (key == "bribeAmount" and not plot.get("revealed")):
                    continue
                expected.add((who, device))
                fs = played[(who, device)]
                rule = {"drug": "24.4", "sabotage": "24.5"}.get(device, "24.3")
                if not self.ok(rule, len(fs) == 1 and fs[0]["target"] == plot["target"] and fs[0]["spent"] == plot[key], "%s played %d times" % (device, len(fs))):
                    continue
                self.effect(leg, fs[0], plot, owner, rule)
            spent = -sum(c["amount"] for c in self.coins[leg["code"]][who] if c["kind"] in ("skullduggery", "security"))
            self.ok("24.3.1", spent == self.cost(plot), "spent %d, planned %d" % (spent, self.cost(plot)))
            delta[who] -= self.cost(plot)
        self.ok("24.1", {k for k, v in played.items() if v} <= expected, "foul play nobody planned")

    def effect(self, leg, f, plot, owner, rule):
        kind = {"drug": "drugs", "sabotage": "sabotage"}.get(f["device"], "bribery")
        security = ((leg["plots"].get(owner[f["target"]]) or {}).get("security") or {}).get(kind, 0)
        self.ok(rule, f["security"] == security, "security %d, bought %d" % (f["security"], security))
        net, roll = f["spent"] - security, f.get("roll")
        self.seen["%s, %s" % (f["device"], "took" if f["effect"] else "no effect")] += 1
        if f["device"] == "drug":
            self.ok(rule, f["spent"] >= 500 and f["effect"] == max(net, 0) // 500, "net %d effect %d" % (net, f["effect"]))
        elif f["device"] == "sabotage":
            want = 2 + (net - 100) // 1000 if roll and roll * 100 <= net else 0
            self.ok(rule, f["spent"] >= 1000 and (roll is not None) == (net >= 100) and f["effect"] == want and f["left"] == plot["sabotageLeft"],
                    "net %d roll %s effect %d want %d" % (net, roll, f["effect"], want))
        else:
            took = roll is not None and roll * 500 <= net
            want = (min(net, 3000) // 500 if f["device"] == "slow" else 1) if took else 0
            self.ok(rule, f["spent"] >= 500 and (roll is None or net >= 500) and f["effect"] == want, "net %d roll %s effect %d want %d" % (net, roll, f["effect"], want))

    def refusals(self, leg, own):
        field = {c["faction"] for c in leg["chariots"]}
        pre = {(b["bettor"], b["selections"][0]): 0 for b in leg["bets"]}
        for b in leg["bets"]:
            if b["timing"] == "pre":
                pre[(b["bettor"], b["selections"][0])] += b["stake"]
        for w in leg["wagers"]:
            who, plot = w["player"], w.get("plot") or {}
            on = collections.Counter()
            for s in w["slips"]:
                on[s["selections"][0]] += s["stake"]
            legal = bool(w["slips"]) and all(s["stake"] > 0 and s["stake"] % 100 == 0 and s["selections"][0] in field for s in w["slips"])
            legal = legal and sum(on.values()) + self.cost(plot) <= w["free"]
            if w["window"] == "pre":
                mine = sum(on[f] for f in own[who])
                if own[who]:
                    legal = legal and all(on[f] > 0 for f in own[who]) and sum(on.values()) - mine <= mine
                if any(plot.get(k) for k in ("bribeAmount", "drug", "sabotage")):
                    legal = legal and plot["target"] not in own[who]
                if plot.get("bribeAmount"):
                    legal = legal and (plot["bribe"] == "slow" or bool(own[who]))
            else:
                legal = legal and all(n <= pre.get((who, f), 0) for f, n in on.items())
            self.ok("26.1 refusals", legal == (not w.get("refused")), "%s legal %s refused %s: %s free %d cost %d" % (
                w["window"], legal, w.get("refused"), dict(on), w["free"], self.cost(plot)))

    # 21

    def loans(self, leg, before, after, delta):
        was = {d["id"]: d for d in leg["debtsBefore"]}
        for d in leg["debtsAfter"]:
            o = was[d["id"]]
            if o["state"] != "active":
                self.ok("21.2", d["state"] == o["state"], "loan %s became %s in a race" % (o["state"], d["state"]))
                continue
            if d["state"] == "active":
                self.ok("21.2", d["dueAfter"] > leg["number"] and not after[d["borrower"]]["bankrupt"], "due after %d still open" % d["dueAfter"])
                continue
            self.seen["loans " + d["state"]] += 1
            early = o["dueAfter"] > leg["number"]
            self.ok("21.2", (d["state"] == "repaid") == (d["paid"] == d["repay"]) and (not early or after[d["borrower"]]["bankrupt"]), "settled %s paid %d of %d" % (d["state"], d["paid"], d["repay"]))
            if d["state"] == "defaulted":
                self.ok("21.2", after[d["borrower"]]["bankrupt"], "a defaulter plays on")
            delta[d["borrower"]] -= d["paid"]
            delta[d["lender"]] += d["paid"]
        for p in before:
            moved = after[p]["balance"] - before[p]["balance"]
            self.ok("21.1", moved == delta[p], "%s moved %d, rules say %d" % (p[:8], moved, delta[p]))

    def standings(self, s):
        if not s["legs"]:
            return
        points, wins = collections.Counter(), collections.Counter()
        for leg in s["legs"]:
            for p in leg["placings"]:
                if p.get("player"):
                    points[p["player"]] += PLACE_POINTS.get(p.get("place"), 0)
                    wins[p["player"]] += p.get("place") == 1
        rows = s["standings"]
        for r in rows:
            self.ok("26.5", r["points"] == points[r["player"]] and r["wins"] == wins[r["player"]], "%s points %d want %d" % (r["player"][:8], r["points"], points[r["player"]]))
            self.ok("21.1", r["coins"] == sum(c["amount"] for c in s["ledger"] if c["player"] == r["player"]), "standing differs from the ledger")
        key = [(r["bankrupt"], -r["coins"], -r["points"], -r["wins"]) for r in rows]
        self.ok("26.5", key == sorted(key), "standings out of order")


def main():
    runs, out = sys.argv[1], sys.argv[2]
    audit, races = Season(), 0
    names = json.load(open(os.path.join(runs, "index.json")))
    for n in names:
        s = json.load(open(os.path.join(runs, n)))
        races += len(s["legs"])
        audit.run(s)
    lines = ["# Season audit", "", "%d seasons, %d races." % (len(names), races), "", "| Rule | Title | Checks | Violations |", "|---|---|---|---|"]
    for rule, title in RULES.items():
        lines.append("| %s | %s | %d | %d |" % (rule, title, audit.checked[rule], len(audit.violations.get(rule, []))))
    lines += ["", "## Seen", ""] + ["- %s: %d" % x for x in sorted(audit.seen.items())] + ["", "## Violations", ""]
    for rule, vs in audit.violations.items():
        lines += ["- %s: seed %s, race %s: %s" % ((rule,) + v) for v in vs[:20]]
    open(out, "w").write("\n".join(lines) + "\n")
    print("audited %d seasons, %d races: %d checks, %d violations in %d rules" % (
        len(names), races, sum(audit.checked.values()), sum(map(len, audit.violations.values())), len(audit.violations)))


if __name__ == "__main__":
    main()
