# Load test

`qa/load.mjs` plays whole races through the real API, the way the page does: one live connection per player, and a fresh view after every change. It refuses any server that isn't local.

```bash
node qa/load.mjs --url http://localhost:8080 --races 5 --players 4 --think 5 --minutes 8 --pid <server process>
```

`--think` is the average wait before each decision, in seconds. Bots fill the other lanes, so every race has eight chariots.

## Results, 2026-12-17

Version 0.1.0-alpha (`3774e23`), release build in production mode with the live limits on, on an Apple M4 with a local Postgres 16.

| | 20 players, 5 s to think | 20 players, 0.2 s | 80 players, 1 s |
|---|---|---|---|
| Races | 5, stopped at 8 min | 5, all finished | 20, stopped at 4 min |
| Requests a second | 12 | 224 | 225 |
| Answer time, median / 95% / slowest | 6 / 22 / 110 ms | 4 / 11 / 37 ms | 4 / 11 / 60 ms |
| Server CPU, average of one core | 4% | 62% | 63% |
| Server memory, peak | 37 MB | 73 MB | 112 MB |
| Failed requests | 0 | 0 | 0 |

## What it means for the live site

- **Memory** is no concern: the machine has 512 MB.
- **CPU is the limit.** The live machine is a `shared-cpu-1x`. Fly guarantees it [6.25% of a core](https://docs.fly.io/machines/cpu-performance) and lets it go faster on saved-up time, 500 s at most. Twenty quick players used 4% of an M4 core. A Fly core is slower, by an amount this test didn't measure, so the same load may sit near or above the guarantee. Saved-up time should carry an evening of it. A new machine starts with only 5 s saved, so don't deploy just before a busy evening.
- If the site gets slow with many players on, look at the CPU balance in Fly's metrics first. A `shared-cpu-2x` doubles the guarantee.

Not covered: the network, Fly's own hardware, seasons with betting, and browsers drawing the board.
