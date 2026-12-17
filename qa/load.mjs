// Simulated players racing over the real API: node qa/load.mjs [--races 5] [--players 4] [--think 2] [--minutes 10] [--pid <server>]
// Local servers only. Each player has its own address (Fly-Client-IP), so the per-address limits apply as they would to separate homes.
import { execFileSync } from "node:child_process";

const arg = (name, or) => { const i = process.argv.indexOf(`--${name}`); return i < 0 ? or : process.argv[i + 1]; };
const base = new URL(arg("url", "http://localhost:8080"));
if (!["localhost", "127.0.0.1"].includes(base.hostname)) throw new Error("Only a local server: never load the live site.");
const races = Number(arg("races", 5)), each = Number(arg("players", 4)), think = Number(arg("think", 2)) * 1000;
const deadline = Date.now() + Number(arg("minutes", 10)) * 60_000, pid = arg("pid");

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const pick = (list) => list[Math.floor(Math.random() * list.length)];
const times = new Map(), failures = new Map();
const count = (key) => failures.set(key, (failures.get(key) ?? 0) + 1);
let refused = 0, reconnects = 0, finished = 0;

class Player {
  constructor(n) { this.n = n; this.address = `198.51.${n >> 8}.${n & 255}`; this.cookie = ""; }

  async call(method, path, body, label = path) {
    const from = performance.now();
    const res = await fetch(new URL(path, base), { method, body: body && JSON.stringify(body),
      headers: { "Content-Type": "application/json", "Fly-Client-IP": this.address, cookie: this.cookie } }).catch((err) => ({ ok: false, status: err.cause?.code ?? err.message }));
    const text = res.text ? await res.text() : "";
    const key = `${method} ${label}`;
    if (!times.has(key)) times.set(key, []);
    times.get(key).push(performance.now() - from);
    const cookie = res.headers?.get("set-cookie");
    if (cookie) this.cookie = cookie.split(";")[0];
    if (res.ok) { try { return text ? JSON.parse(text) : {}; } catch { return text; } }
    // These are the game saying no: the race moved on, or a random choice wasn't legal.
    if ([400, 403, 409, 422].includes(res.status)) refused += 1; else count(`${key} ${res.status} ${text.slice(0, 80)}`);
    return null;
  }

  async open() {
    for (const page of ["/lobby", "/css/style.css", "/js/main.js", "/js/lobby.js", "/api/tracks", "/api/me", "/api/lobby"]) await this.call("GET", page);
    await this.call("PATCH", "/api/me", { name: `Load ${this.n}` });
  }

  room(path = "", body) { return this.call(body ? "POST" : "GET", `/api/rooms/${this.code}${path}`, body, `/api/rooms/:code${path}`); }

  listen() {
    const ws = new WebSocket(`ws://${base.host}/api/rooms/${this.code}/live`, { headers: { cookie: this.cookie, "Fly-Client-IP": this.address } });
    ws.onmessage = () => { this.stale = true; };
    ws.onclose = () => { if (!this.done) { reconnects += 1; setTimeout(() => this.listen(), 2000); } };
    this.ws = ws;
  }

  async play(race) {
    this.listen();
    this.stale = true;
    while (Date.now() < deadline) {
      if (!this.stale) { await sleep(50); continue; }
      this.stale = false;
      const view = await this.room();
      if (!view) { await sleep(500); this.stale = true; continue; }
      if (view.race?.stage.kind === "over") { this.done = true; race.over = true; break; }
      if (await this.act(view)) this.stale = true;
    }
    this.done = true;
    this.ws.close();
  }

  async act({ you, setup, race, timerHeld, timerKey }) {
    if (timerHeld?.includes(you)) await this.room("/ready", { key: timerKey });
    if (setup) {
      const mine = setup.entrants.filter((e) => e.owner === you && !e.submitted);
      for (const e of mine) { await sleep(think * Math.random() * 2); await this.room("/prepare", { faction: e.faction, preparation: pick(setup.options) }); }
      return mine.length > 0;
    }
    if (!race) return false;
    const mine = race.chariots.filter((c) => c.owner === you), own = (f) => mine.some((c) => c.faction === f);
    if (race.stage.kind === "orders") {
      const due = race.awaitingOrders.filter(own);
      if (!due.length) return false;
      await sleep(think * Math.random() * 2);
      const speeds = Object.fromEntries(due.map((f) => [f, 6 + Math.floor(Math.random() * 8)]));
      if (!await this.room("/orders", { speeds })) await this.room("/orders", { speeds: Object.fromEntries(due.map((f) => [f, 3])) });
      return true;
    }
    const attacked = race.phase?.pendingAttack?.defender ?? race.wreckRam?.defender;
    if (race.defenceOptions.length && own(attacked)) {
      await sleep(think * Math.random());
      await this.room("/defend", { defence: pick(race.defenceOptions), horse: 0, rearDamage: "driver" });
      return true;
    }
    if (race.defenceOptions.length || !own(race.stage.faction)) return false;
    await sleep(think * Math.random() * 2);
    if (race.stage.kind === "awaitingStart") { await this.room("/begin", { strain: false, boost: false }); return true; }
    // As the page does: the reachability map, a preview of each plotted path, then the move.
    await this.room("/reach", { path: [] });
    const ahead = race.options.filter((o) => o.action.type === "forward"), rest = race.options.filter((o) => o.action.type !== "brake");
    const step = (ahead.length && Math.random() < 0.85 ? ahead : rest.length ? rest : race.options)[0];
    if (!step) { await this.room("/commit", { path: [] }); return true; }
    const path = [step.action];
    while (step.action.type === "forward" && path.length < 4) {
      const next = await this.room("/preview", { path: [...path, step.action] });
      if (!next) break;
      path.push(step.action);
    }
    if (!await this.room("/commit", { path })) await this.room("/commit", { path: [pick(race.options).action] });
    return true;
  }
}

async function race(r) {
  const players = Array.from({ length: each }, (_, i) => new Player(r * each + i + 1));
  for (const p of players) await p.open();
  const [host, ...guests] = players;
  const made = await host.call("POST", "/api/rooms", { seats: 8, teams: "oneEach", ruleset: "advanced", fillLanes: true, turnTimer: 60 });
  if (!made) return;
  const state = {};
  for (const p of players) p.code = made.code;
  for (const p of guests) await p.room("/join", {});
  await host.room("/start", {});
  await Promise.all(players.map((p) => p.play(state)));
  if (state.over) finished += 1;
  console.log(`race ${made.code} ${state.over ? "finished" : "ran out of time"} after ${Math.round((Date.now() - started) / 1000)} s`);
}

const usage = () => execFileSync("ps", ["-o", "rss=,cputime=", "-p", pid], { encoding: "utf8" }).trim().split(/\s+/);
const seconds = (t) => t.split(":").reduce((sum, part) => sum * 60 + Number(part), 0);
const started = Date.now();
const first = pid ? usage() : null;
let peak = 0, busiest = 0, last = first && seconds(first[1]), at = Date.now();
const sampler = pid && setInterval(() => {
  const [rss, cpu] = usage(), now = Date.now();
  peak = Math.max(peak, Number(rss));
  busiest = Math.max(busiest, (seconds(cpu) - last) / ((now - at) / 1000));
  [last, at] = [seconds(cpu), now];
}, 5000);

await Promise.all(Array.from({ length: races }, (_, r) => race(r)));
clearInterval(sampler);
const ran = (Date.now() - started) / 1000;
const at95 = (list, q) => list.toSorted((a, b) => a - b)[Math.min(list.length - 1, Math.floor(list.length * q))];
const all = [...times.values()].flat();
console.log(`\n${races * each} players, ${races} races, ${finished} finished, ${Math.round(ran)} s`);
console.log(`${all.length} requests, ${(all.length / ran).toFixed(1)} a second; ${refused} refused by the rules, ${reconnects} reconnects`);
console.log("request".padEnd(34), "count".padStart(7), "median".padStart(8), "95%".padStart(8), "slowest".padStart(8), " ms");
for (const [key, list] of [["all", all], ...[...times].sort((a, b) => b[1].length - a[1].length)]) {
  console.log(key.padEnd(34), String(list.length).padStart(7), ...[at95(list, 0.5), at95(list, 0.95), at95(list, 1)].map((t) => t.toFixed(1).padStart(8)));
}
if (pid) console.log(`server: ${(seconds(usage()[1]) - seconds(first[1])).toFixed(1)} CPU seconds, busiest 5 s at ${(busiest * 100).toFixed(0)}% of a core, peak ${Math.round(peak / 1024)} MB`);
console.log(failures.size ? "FAILURES" : "No failures.", ...[...failures].map(([key, n]) => `\n${n}× ${key}`));
process.exit(failures.size ? 1 : 0);
