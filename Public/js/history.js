import { api } from "./api.js";
import { buildLabel } from "./buildcode.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const ordinal = (n) => `${n}${["th", "st", "nd", "rd"][n % 100 > 10 && n % 100 < 14 ? 0 : Math.min(n % 10, 4) % 4] ?? "th"}`;
const plural = (n, one, many = `${one}s`) => `${n.toLocaleString()} ${n === 1 ? one : many}`;
const pct = (a, b) => (b ? `${Math.round((a / b) * 100)}%` : "–");
const coins = (n) => (n > 0 ? `+${n.toLocaleString()}` : n.toLocaleString());
const FATES = { finished: "Finished", retired: "Retired", driverKilled: "Driver killed", flipped: "Flipped", wrecked: "Wrecked", running: "Running at the end" };
const rulesLabel = (r) => `${r.ruleset === "advanced" ? "Advanced" : "Basic"}${r.byTheBook ? ", by the book" : ""}`;
const PAGE = 25;

const form = document.getElementById("filters");
let data = null;
let page = 0;

function filtered() {
  const f = Object.fromEntries(new FormData(form));
  return data.races.filter((r) => (!f.track || (r.trackID ?? r.track) === f.track)
    && (!f.rules || (f.rules === "book" ? r.byTheBook : r.ruleset === f.rules))
    && (!f.kind || (f.kind === "season") === Boolean(r.season))
    && (!f.build || r.mine.some((c) => c.buildCode === f.build)));
}

/// Races are newest first.
function tally(races) {
  const wins = races.filter((r) => r.won).length;
  const placed = races.filter((r) => r.place != null);
  let best = 0, run = 0;
  for (const r of [...races].reverse()) { run = r.won ? run + 1 : 0; best = Math.max(best, run); }
  const current = races.findIndex((r) => !r.won);
  const chariots = races.flatMap((r) => r.mine);
  return {
    races: races.length, wins, losses: races.length - wins, podiums: races.filter((r) => r.place != null && r.place <= 3).length,
    average: placed.length ? placed.reduce((s, r) => s + r.place, 0) / placed.length : null,
    placed: placed.length, best, current: current === -1 ? races.length : current,
    finished: chariots.filter((c) => c.fate === "finished").length, out: chariots.filter((c) => !["finished", "running"].includes(c.fate)).length,
    chariots: chariots.length,
  };
}

const tile = (value, label, hint = "") => `<div class="tile"><b>${value}</b><span>${label}</span>${hint ? `<small>${hint}</small>` : ""}</div>`;

function drawTiles(races) {
  const t = tally(races);
  document.getElementById("tiles").innerHTML = t.races === 0 ? "<p>No finished races match. Your record builds as you race.</p>" : [
    tile(t.races, t.races === 1 ? "Race" : "Races"),
    tile(`${t.wins}–${t.losses}`, "Won–lost"),
    tile(pct(t.wins, t.races), "Win rate"),
    tile(t.podiums, "Top three", pct(t.podiums, t.races)),
    tile(t.average == null ? "–" : t.average.toFixed(1).replace(/\.0$/, ""), "Average finish", t.placed < t.races ? `in ${t.placed} of ${plural(t.races, "race")}` : ""),
    tile(t.best, "Best win streak", t.current ? `${plural(t.current, "win")} running now` : ""),
    tile(`${t.finished} of ${t.chariots}`, "Chariots home", t.out ? `${t.out} out of the race` : ""),
  ].join("");

  const seasonRaces = races.filter((r) => r.money != null);
  const bets = races.map((r) => r.bets).filter(Boolean);
  const sum = (key) => bets.reduce((s, b) => s + b[key], 0);
  const placed = sum("placed"), sides = sum("sideBets");
  document.getElementById("money-section").hidden = !seasonRaces.length && !bets.length;
  document.getElementById("money").innerHTML = [
    seasonRaces.length ? tile(coins(seasonRaces.reduce((s, r) => s + r.money, 0)), "Net coins", `${plural(seasonRaces.length, "season race")}`) : "",
    placed ? tile(plural(placed, "bet"), "On the tote", `${sum("won")} paid · ${pct(sum("won"), placed)}`) : "",
    placed ? tile(coins(sum("returned") - sum("staked")), "Tote net", `${sum("staked").toLocaleString()} staked`) : "",
    sides ? tile(`${sum("sideBetsWon")}–${sides - sum("sideBetsWon")}`, "Side bets won–lost") : "",
  ].join("");
}

function drawSplits(races) {
  const groups = (key) => {
    const map = new Map();
    for (const r of races) for (const k of key(r)) { if (!map.has(k.id)) map.set(k.id, { ...k, races: [] }); map.get(k.id).races.push(r); }
    return [...map.values()].sort((a, b) => b.races.length - a.races.length);
  };
  // Theme and build count the race once each, and win when that chariot won.
  const perChariot = (idOf, label, link) => {
    const map = new Map();
    for (const r of races) {
      for (const c of r.mine) {
        const id = idOf(c);
        if (id == null) continue;
        const g = map.get(id) ?? { id, label: label(id, c), link: link?.(id), races: new Set(), wins: new Set(), podiums: new Set() };
        g.races.add(r.code);
        if (c.place === 1) g.wins.add(r.code);
        if (c.place != null && c.place <= 3) g.podiums.add(r.code);
        map.set(id, g);
      }
    }
    return [...map.values()].map((g) => ({ ...g, n: g.races.size, w: g.wins.size, p: g.podiums.size })).sort((a, b) => b.n - a.n);
  };
  const asRows = (gs) => gs.map((g) => { const t = tally(g.races); return { label: g.label, n: t.races, w: t.wins, p: t.podiums }; });
  const table = (title, rows) => rows.length ? `<div class="split"><h3>${title}</h3><table class="board"><thead><tr><th></th><th class="num">Races</th><th class="num">W–L</th><th class="num">Win %</th><th class="num">Top 3</th></tr></thead><tbody>${rows.map((r) => `<tr><td class="who">${r.link ? `<a href="${r.link}">${r.label}</a>` : r.label}</td><td class="num">${r.n}</td><td class="num">${r.w}–${r.n - r.w}</td><td class="num">${pct(r.w, r.n)}</td><td class="num">${r.p}</td></tr>`).join("")}</tbody></table></div>` : "";
  document.getElementById("splits").innerHTML = races.length ? [
    table("Track", asRows(groups((r) => [{ id: r.trackID ?? r.track, label: esc(r.track) }]))),
    table("Rules", asRows(groups((r) => [{ id: rulesLabel(r), label: rulesLabel(r) }]))),
    table("Kind", asRows(groups((r) => [r.season ? { id: "s", label: "Season" } : { id: "c", label: "Casual" }]))),
    // Only worth a table once a theme has been raced; older results have none.
    races.some((r) => r.mine.some((c) => c.theme)) ? table("Theme", perChariot((c) => c.theme?.id ?? "", (id, c) => id
      ? `<img class="logo" src="/api/logos/${encodeURIComponent(`theme:${id}`)}" alt="">${esc(c.theme.title)}` : "No theme")) : "",
    table("Team build", perChariot((c) => c.buildCode, (b) => `<span class="build-code" title="${esc(buildLabel(b))}">${esc(b)}</span>`, (b) => `/leaderboard?build=${encodeURIComponent(b)}`)),
  ].join("") : "";
}

function drawLog(races) {
  const pages = Math.max(1, Math.ceil(races.length / PAGE));
  page = Math.min(page, pages - 1);
  const shown = races.slice(page * PAGE, (page + 1) * PAGE);
  const date = (d) => (d ? new Date(d).toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" }) : "–");
  document.getElementById("log").innerHTML = shown.length ? shown.map((r) => `<tr class="${r.won ? "won" : ""}">
    <td>${date(r.ended)}</td>
    <td><a class="code" href="/r/${r.code}/results">${r.code}</a></td>
    <td>${esc(r.track)}</td>
    <td>${rulesLabel(r)}${r.season ? `<br><a href="/s/${r.season}">${esc(r.seasonName ?? "season")}${r.seasonRace ? ` race ${r.seasonRace}` : ""}</a>` : ""}</td>
    <td class="who">${r.mine.map((c) => `<span class="dot faction-${esc(c.faction)}"></span>${esc(c.name)}`).join("<br>")}</td>
    <td>${r.mine.map((c) => c.buildCode ? `<a class="build-code" href="/leaderboard?build=${encodeURIComponent(c.buildCode)}" title="${esc(buildLabel(c.buildCode))}">${esc(c.buildCode)}</a>` : "–").join("<br>")}</td>
    <td class="num">${r.mine.map((c) => c.place ? `${ordinal(c.place)} of ${r.field}` : c.finalOrder ? `<i title="Order at the end, not a placing: it didn't finish">${ordinal(c.finalOrder)} of ${r.field}</i>` : "–").join("<br>")}</td>
    <td>${r.mine.map((c) => (FATES[c.fate] ?? c.fate) + (c.mfToFinish == null ? "" : `, ${c.mfToFinish} MF short`)).join("<br>")}${r.turns ? `<br><small>${plural(r.turns, "turn")}</small>` : ""}</td>
    <td>${r.won ? "<strong>You</strong>" : esc(r.winner ?? "nobody")}</td>
    <td class="num">${r.money == null ? "–" : coins(r.money)}${r.bets?.placed ? `<br><small>${plural(r.bets.placed, "bet")}</small>` : ""}</td>
    <td class="links"><a class="button" href="/r/${r.code}/results">Results</a> <a class="button" href="/r/${r.code}/replay?watch">Replay</a></td></tr>`).join("")
    : '<tr><td colspan="11">No finished races match.</td></tr>';
  const pager = document.getElementById("pager");
  pager.hidden = pages < 2;
  pager.querySelector("span").textContent = `Page ${page + 1} of ${pages}`;
  pager.querySelector('[data-page="-1"]').disabled = page === 0;
  pager.querySelector('[data-page="1"]').disabled = page >= pages - 1;
}

function drawSeasons() {
  document.getElementById("seasons-section").hidden = !data.seasons.length;
  const status = { forming: "forming", running: "running", finished: "finished" };
  document.getElementById("seasons").innerHTML = data.seasons.map((s) => `<tr>
    <td class="who"><a href="/s/${s.id}">${esc(s.name)}</a></td>
    <td class="who">${s.bettor ? "Bettor only" : esc(s.stable)}</td>
    <td class="num">${s.bankrupt ? "Bankrupt" : `${ordinal(s.rank)} of ${s.of}`}</td>
    <td class="num">${s.coins.toLocaleString()}</td><td class="num">${s.starts}</td><td class="num">${s.wins}</td>
    <td>${s.racesRun} of ${s.racesPlanned} · ${status[s.status]}</td></tr>`).join("");
}

function draw() {
  const races = filtered();
  drawTiles(races);
  drawSplits(races);
  drawLog(races);
}

function fill(name, options) {
  const select = form.elements[name];
  for (const [value, label] of options) select.add(new Option(label, value));
}

async function load() {
  try {
    data = await api.history();
  } catch (e) {
    document.getElementById("tiles").innerHTML = `<p>${esc(e.message)}</p>`;
    return;
  }
  if (data.name) document.getElementById("title").textContent = `${data.name}'s race history`;
  document.getElementById("guest-note").hidden = !data.guest || !data.races.length;
  fill("track", [...new Map(data.races.map((r) => [r.trackID ?? r.track, r.track])).entries()]);
  const builds = [...new Set(data.races.flatMap((r) => r.mine.map((c) => c.buildCode).filter(Boolean)))].sort();
  fill("build", builds.map((b) => [b, buildLabel(b)]));
  drawSeasons();
  draw();
}

form.addEventListener("change", () => { page = 0; draw(); });
document.getElementById("pager").addEventListener("click", (e) => {
  const step = Number(e.target.closest("[data-page]")?.dataset.page);
  if (step) { page += step; draw(); window.scrollTo({ top: document.getElementById("log").closest("section").offsetTop }); }
});
load();
