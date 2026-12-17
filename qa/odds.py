"""Fits WinChance's weights to the rows from `SimRun odds`.

A softmax over each race's chariots, one set of weights for each stage (on the grid, in turn two, then after each half lap up to lap two).
Run with: python3 qa/odds.py <csv>... The last fifth of the races are held out to check the fit.
"""
import sys

import numpy as np

# Accelerate on a Mac raises these for finite matrix products.
np.seterr(all="ignore")

rows = np.concatenate([
    np.array([[float(v) for i, v in enumerate(line.split(",")) if i != 2] for line in open(p).read().splitlines()[1:]]) for p in sys.argv[1:]
])


def fit(x, won, race, l2=1.0):
    mean, scale = x.mean(0), x.std(0)
    scale[scale == 0] = 1
    z = (x - mean) / scale
    _, group = np.unique(race, return_inverse=True)
    n = group.max() + 1
    w = np.zeros(z.shape[1])
    for _ in range(50):
        s = np.exp(z @ w)
        p = s / np.bincount(group, s, n)[group]
        centre = np.stack([np.bincount(group, p * z[:, j], n) for j in range(z.shape[1])], 1)[group]
        grad = z.T @ (won - p) - l2 * w
        hess = ((z - centre) * p[:, None]).T @ (z - centre) + l2 * np.eye(len(w))
        step = np.linalg.solve(hess, grad)
        w += step
        if abs(step).max() < 1e-8:
            break
    return w / scale


def chance(x, w, race):
    s = np.exp(x @ w - (x @ w).max())
    _, group = np.unique(race, return_inverse=True)
    return s / np.bincount(group, s)[group]


for stage in range(6):
    r = rows[rows[:, 1] == stage]
    race, won, x = r[:, 0], r[:, 2], r[:, 3:]
    # A race whose winner had already left the rows can't teach anything.
    _, group = np.unique(race, return_inverse=True)
    keep = np.bincount(group, won)[group] == 1
    race, won, x = race[keep], won[keep], x[keep]
    test = race % 5 == 0
    w = fit(x[~test], won[~test], race[~test])
    p = chance(x[test], w, race[test])
    t = won[test] == 1
    _, g = np.unique(race[test], return_inverse=True)
    even = 1 / np.bincount(g)[g]
    print("stage %d: %d races, log loss %.3f, even chances %.3f, favourite won %.0f%%" % (
        stage, len(np.unique(race)), -np.log(p[t]).mean(), -np.log(even[t]).mean(),
        100 * np.mean([won[test][g == i][p[g == i].argmax()] for i in range(g.max() + 1)])))
    print("  weights [%s]" % ", ".join("%.3f" % v for v in fit(x, won, race)))
    for lo, hi in ((0, .05), (.05, .1), (.1, .2), (.2, .35), (.35, .6), (.6, 1.01)):
        b = (p >= lo) & (p < hi)
        if b.sum():
            print("  said %2.0f%%, won %2.0f%% (%d)" % (100 * p[b].mean(), 100 * won[test][b].mean(), b.sum()))
