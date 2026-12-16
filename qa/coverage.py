"""Engine code coverage of SimRun races, from `make simcov`.

usage: coverage.py <SimRun binary> <dir of .profraw> [<baseline dir>] [--lines]

Swift reports regions (each arm of a branch is one) but no separate branch count.
"""
import glob
import json
import os
import subprocess
import sys
import tempfile

ENGINE = "/Sources/RaceEngine/"


def tool(*args, text_in=None):
    return subprocess.run(["xcrun", *args], check=True, capture_output=True, text=True, input=text_in).stdout


def load(binary, folder):
    raw = sorted(glob.glob(os.path.join(folder, "*.profraw")))
    if not raw:
        sys.exit("no .profraw files in %s" % folder)
    with tempfile.TemporaryDirectory() as tmp:
        merged = os.path.join(tmp, "all.profdata")
        tool("llvm-profdata", "merge", "-o", merged, *raw)
        return json.loads(tool("llvm-cov", "export", binary, "-instr-profile=" + merged))["data"][0]


def short(path):
    return path.split(ENGINE)[1]


def files(data):
    return {short(f["filename"]): f["summary"] for f in data["files"] if ENGINE in f["filename"]}


def functions(data):
    """Keyed by where the body starts, as a generic function is listed once per type it is compiled for."""
    out = {}
    for f in data["functions"]:
        if ENGINE not in f["filenames"][0] or not f["regions"]:
            continue
        key = (short(f["filenames"][0]), f["regions"][0][0], f["regions"][0][1])
        name, count = out.get(key, (f["name"], 0))
        out[key] = (name, count + f["count"])
    return out


def missed_lines(data):
    out = {}
    for f in data["files"]:
        if ENGINE not in f["filename"]:
            continue
        src = open(f["filename"]).read().split("\n")
        segs = [s for s in f["segments"]]
        gone = set()
        for a, b in zip(segs, segs[1:]):
            if a[3] and a[2] == 0 and not (len(a) > 5 and a[5]):
                last = b[0] if b[1] > 1 else b[0] - 1
                gone.update(range(a[0], last + 1))
        out[short(f["filename"])] = [(n, src[n - 1].strip()) for n in sorted(gone) if n <= len(src) and src[n - 1].strip() not in ("", "}")]
    return out


def percent(summary, kind):
    s = summary[kind]
    return 100.0 * s["covered"] / s["count"] if s["count"] else 100.0


def total(table, kind):
    return 100.0 * sum(s[kind]["covered"] for s in table.values()) / sum(s[kind]["count"] for s in table.values())


def main():
    args = [a for a in sys.argv[1:] if a != "--lines"]
    if len(args) not in (2, 3):
        sys.exit(__doc__)
    data = load(args[0], args[1])
    now, fns = files(data), functions(data)
    base = load(args[0], args[2]) if len(args) == 3 else None
    old, old_fns = (files(base), functions(base)) if base else ({}, {})

    kinds = ("lines", "regions", "functions")
    print("| File | Lines | Regions | Functions |" + (" Regions before |" if base else ""))
    print("|---|---|---|---|" + ("---|" if base else ""))
    for name in sorted(now, key=lambda n: percent(now[n], "regions")):
        row = " | ".join("%.1f%%" % percent(now[name], k) for k in kinds)
        print("| %s | %s |%s" % (name, row, " %.1f%% |" % percent(old[name], "regions") if base else ""))
    print("| **Total** | %s |%s" % (" | ".join("%.1f%%" % total(now, k) for k in kinds), " %.1f%% |" % total(old, "regions") if base else ""))

    def listing(title, keys):
        names = tool("swift-demangle", "-simplified", text_in="\n".join(fns[k][0].split(":")[-1] for k in keys)).split("\n") if keys else []
        # A closure's body is in the line listing.
        named = [(k, n) for k, n in zip(keys, names) if "closure #" not in n and not n.startswith("variable init")]
        print("\n## %s (%d)\n" % (title, len(named)))
        for k, n in named:
            print("- %s:%d %s" % (k[0], k[1], n))

    if base:
        listing("Functions newly reached", sorted(k for k in fns if fns[k][1] and not old_fns.get(k, ("", 0))[1]))
    listing("Functions never reached", sorted(k for k in fns if not fns[k][1]))
    if "--lines" in sys.argv:
        print("\n## Code never reached")
        for name, lines in missed_lines(data).items():
            for n, text in lines:
                print("%s:%d  %s" % (name, n, text))


main()
