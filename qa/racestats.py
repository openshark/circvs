"""Race stats over SimRun audit files: wins, finishes and wrecks by bot, temper and track.

python3 -I qa/racestats.py <runs dir>... > stats.md
"""
import collections
import glob
import json
import os
import sys


def rows(dirs):
    for d in dirs:
        for fn in glob.glob(os.path.join(d, "race-*.json")):
            yield json.load(open(fn))


def main():
    by = collections.defaultdict(lambda: collections.Counter())
    causes, turns, no_winner, killed = collections.Counter(), collections.defaultdict(list), [], 0
    for rec in rows(sys.argv[1:]):
        race, track = rec["race"], rec.get("track", "oval")
        over = [e["raceOver"]["standings"] for e in race["events"] if "raceOver" in e]
        winner = over[-1][0] if over and over[-1] else None
        if winner is None:
            no_winner.append(rec["seed"])
        turns[track].append(race["turn"])
        flipped = {}
        for e in race["events"]:
            if "flipped" in e and e["flipped"]["_0"] not in flipped:
                flipped[e["flipped"]["_0"]] = e["flipped"]["_1"]
            killed += "driverKilled" in e
        causes.update(flipped.values())
        tempers = rec.get("tempers") or {}
        for c in race["chariots"]:
            f = c["faction"]
            bot = rec["bots"].get(f, "?")
            row = collections.Counter(raced=1, won=f == winner, finished=c["status"] == "finished", wrecked=f in flipped)
            for k in ("all " + bot, track + " " + bot, "temper %s %s" % (tempers.get(f, "-"), bot), "temper %s" % tempers.get(f, "-")):
                by[k].update(row)
    out = ["| Group | Raced | Wins | Win % of seats | Finished % | Wrecked % |", "|---|---|---|---|---|---|"]
    for k in sorted(by):
        r = by[k]
        pct = lambda x: "%.0f%%" % (100 * r[x] / max(r["raced"], 1))
        out.append("| %s | %d | %d | %s | %s | %s |" % (k, r["raced"], r["won"], pct("won"), pct("finished"), pct("wrecked")))
    out += ["", "Average turns: " + ", ".join("%s %.1f (%d races)" % (t, sum(v) / len(v), len(v)) for t, v in sorted(turns.items())),
            "", "Flip causes: " + ", ".join("%s %d" % kv for kv in causes.most_common()) + "; drivers killed %d" % killed,
            "", "No winner (%d): %s" % (len(no_winner), ", ".join(map(str, sorted(no_winner))))]
    print("\n".join(out))


if __name__ == "__main__":
    main()
