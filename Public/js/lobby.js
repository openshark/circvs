import { BOTS, PRESET_BOTS, WALK_AWAY } from "./bots.js";
import { api, inviteInLink, SOCKETS_FULL, socketRetry, socketsFull } from "./api.js";
import { heroArt } from "./home.js";
import { showVersion } from "./version.js";
import { knownIssues, reportLink } from "./problem.js";
import { fillSlot, latestNews, slotHTML } from "./slot.js";
import { raceKind, renderHostSetup, TEAMS, TIMERS } from "./hostsetup.js";
import { setupCharts, setupRanges } from "./events.js";
import { settings } from "./settings.js";
import * as spec from "./spec.js";
import { withDie } from "./randomnames.js";
import * as figures from "./counters.js";
import * as chits from "./chits.js";
import { renderHostWait, renderSeasonsPanel, renderStablePicker } from "./season.js";
import { logo, raceLogo } from "./logos.js";
import { teamName, teamTheme } from "./botcard.js";
import { rename, themePicker, wireThemePicker } from "./themes.js";

export const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);


const ago = (iso) => {
  const min = Math.round((Date.now() - Date.parse(iso)) / 60000);
  return min < 1 ? "just now" : min < 60 ? `${min} min ago` : `${Math.round(min / 60)} h ago`;
};

const logos = (r) => `<span class="logos">${r.entrants.map((e) => logo(e, { season: r.rules?.stableEntries ? r.rules.season ?? "stable" : null })).join("")}</span>`;

const NEEDS = { build: "Build yours", bets: "Place bets", orders: "Your Turn Speed", move: "Your move", next: "Next turn" };
// One named tab per race, so opening a race twice reuses its tab.
const tabName = (code) => `circvs-${code}`;

export function renderHome(panel, me, { onError }) {
  document.body.classList.add("home-page");
  panel.innerHTML = `<div class="home">
    <a class="hero" href="/about">${heroArt()}<div class="hero-text"><h2>CIRCVS</h2>
      <p>Chariot racing in the great arena, for 2 to 8 players. Lock in your speed in secret, whip your team through the corners, and ram or lash anyone in your way.</p>
      <span class="hero-more">About the game ›</span></div></a>
    <section class="first-race" hidden><div><h2>New here? Learn by racing</h2>
      <p>You against three bots, with no clock. Each part of the game is explained the moment you reach it.</p></div>
      <button type="button" data-first-race>Start your first race</button></section>
    ${slotHTML("lobby-top", { kind: "news", label: "What's new", href: "/news", more: "More news" })}
    <div class="home-grid">
      <div class="home-col col-play">
        <section class="home-card"><h2>Enter a race</h2>
          <div id="yours"></div>
          <form id="join"><label>Join with a code <input name="code" maxlength="6" autocomplete="off" placeholder="ABC123"></label>
            <button type="submit">Go</button></form>
          <h3>Open races</h3><ul id="open" class="races"></ul></section>
        <section class="home-card seasons-card"><h2>Seasons</h2>
          <p>Up to ten races, one stable of five chariots, and injuries that carry from race to race.</p>
          <div id="seasons-panel"><p class="hint">…</p></div></section>
      </div>
      <div class="home-col col-host">
        <section class="home-card"><h2>Start a race</h2>
          <div id="host"></div></section>
      </div>
      <div class="home-col col-past">
        <section class="home-card"><h2>History</h2>
          <h3>Your record</h3><p id="record" class="record">…</p>
          <p class="hint"><a href="/history">Your race history</a>: every race, stats, bets and seasons</p>
          <h3>Running now</h3><ul id="running" class="races"></ul>
          <h3>Recent results</h3><ul id="recent" class="races"></ul></section>
        <section class="home-card"><h2>How to play</h2>
          <ol class="howto">
            <li><b>Build a chariot.</b> Spend points on driver, car, horses and endurance. Nobody sees yours until all are ready.</li>
            <li><b>Lock in a Turn Speed.</b> Every turn until the race is won, everyone locks in theirs in secret, then chariots move in a fresh random order.</li>
            <li><b>Take the corners.</b> Faster than the safe speed strains the team: endurance goes, and the chariot may slide or flip.</li>
            <li><b>Fight for position.</b> Ram wheels and horses, lash drivers, and steer around wrecks.</li>
            <li><b>Finish three laps.</b> The eggs and dolphins on the spina count the laps down.</li>
          </ol>
          <p class="hint">The Advanced Game adds critical hits, runaway teams, drivers on foot and optional rules such as weather and special weapons. Pick it under Race type when you host.</p>
          <p class="home-links"><button type="button" data-first-race>Take the walkthrough</button> <a class="button" href="/rules">Read the rules</a> <a class="button" href="/demo">Try the hot-seat demo</a>
            <button type="button" id="open-charts">Open the charts</button></p></section>
      </div>
    </div>
    <footer class="site-foot"><span>circvs is an independent fan project. <a class="version" href="/news"></a></span>
      <nav><a href="/about">About</a> <a href="/rules">Rules</a> <a href="/news">News</a> <a href="/leaderboard">Leaderboard</a> <a href="/privacy">Privacy</a> <a href="/tos">Terms</a> <a href="https://github.com/openshark/circvs" rel="noopener">Source code (AGPL)</a> ${reportLink()} ${knownIssues} <a href="/feedback#tell-us">Feedback</a></nav></footer></div>`;
  latestNews().then((news) => fillSlot(panel.querySelector('[data-slot="lobby-top"]'), news)).catch(() => {});
  showVersion(panel.querySelector(".site-foot .version"));
  panel.querySelector("#open-charts").addEventListener("click", () => document.querySelector("#charts-button")?.click());
  const guided = [...panel.querySelectorAll("[data-first-race]")];
  for (const b of guided) {
    b.addEventListener("click", () => {
      guided.forEach((x) => { x.disabled = true; });
      api.firstRace().then((r) => { location.href = `/r/${r.code}`; }).catch((err) => {
        guided.forEach((x) => { x.disabled = false; });
        onError(err);
      });
    });
  }
  let newcomer = false;
  let busy = false;
  const offerFirstRace = () => {
    panel.querySelector(".first-race").hidden = !newcomer || busy;
    guided.at(-1).hidden = busy;
  };
  api.stats().then((s) => {
    newcomer = s.races === 0 && !s.uncounted;
    offerFirstRace();
    const record = panel.querySelector("#record");
    record.innerHTML = s.races === 0 ? `${s.uncounted ? "No finished races that count yet." : "No finished races yet."} Your record builds as you race.`
      : `<a href="/history">${[`${s.races} ${s.races === 1 ? "race" : "races"}`, `${s.wins} ${s.wins === 1 ? "win" : "wins"}`,
        s.averageFinish != null ? `average finish ${s.averageFinish.toFixed(1).replace(/\.0$/, "")}` : null,
        s.favouriteFaction ? `favourite faction ${s.favouriteFaction}` : null].filter(Boolean).join(" · ")}</a>`;
  }).catch(onError);
  renderHostSetup(panel.querySelector("#host"), { onError });
  panel.querySelector("#join").addEventListener("submit", (e) => {
    e.preventDefault();
    const code = String(new FormData(e.target).get("code")).trim().toUpperCase();
    if (code) location.href = `/r/${code}`;
  });
  const endButton = (r, hosting) => (hosting && !r.season) || me?.admin
    ? `<button type="button" class="danger" data-stop="${r.code}" title="End this race for everyone in it">End</button>` : "";
  panel.addEventListener("click", (e) => {
    const code = e.target.closest("[data-stop]")?.dataset.stop;
    if (code && confirm(`End race ${code} for everyone in it? It stops where it is and can't be resumed.`)) {
      api.stopRace(code).then(draw).catch(onError);
    }
  });
  const draw = async () => {
    const [lobby, seasons] = await Promise.all([api.lobby(), api.seasons().catch(() => [])]);
    renderSeasonsPanel(panel.querySelector("#seasons-panel"), me, seasons, lobby.yours);
    const yours = lobby.yours;
    const mine = new Set(yours.map((r) => r.code));
    busy = yours.length > 0;
    offerFirstRace();
    panel.querySelector("#yours").innerHTML = yours.length ? `<h3>Your races</h3><ul class="races yours">${yours.map((r) => `<li>
      <span><span class="code">${r.code}</span> ${r.need ? `<span class="pill need">${NEEDS[r.need]}</span>` : ""}<span class="where">${raceKind(r.track, r.rules)} · ${r.status === "open" ? "waiting to start" : r.turn ? `turn ${r.turn}` : "building chariots"}${r.paused ? " · <strong>paused</strong>" : ""}</span></span>
      <span><a class="button${r.need ? " go" : ""}" href="/r/${r.code}" target="${tabName(r.code)}">Open</a>
        ${endButton(r, r.hosting)}</span></li>`).join("")}</ul>
      ${yours.length > 1 ? `<p class="hint">Each race opens in its own tab. Turn on Your-turn notifications in Settings to hear when a background race waits on you.</p>` : ""}` : "";
    panel.querySelector("#open").innerHTML = lobby.open.map((r) => `<li>
      <span>${logos(r)}<strong>${esc(r.host)}</strong> · ${r.rules?.quick ? `quick race · ${r.players.length} in` : `${r.players.length} of ${r.seats} players`}${r.rules?.teams && r.rules.teams !== "byTheBook" && !r.rules.quick ? ` · ${TEAMS[r.rules.teams][0].toLowerCase()}` : ""}${!r.rules?.byTheBook && r.rules?.undo === false ? " · no undo" : ""} · ${ago(r.created)}<span class="where">${raceKind(r.track, r.rules)}</span></span>
      ${mine.has(r.code) ? `<a class="button" href="/r/${r.code}" target="${tabName(r.code)}">Open</a>`
        : `<span>${r.rules?.season ? `<a class="button" href="/r/${r.code}">Watch</a>`
          : r.players.length >= r.seats ? "" : `<a class="button" href="/r/${r.code}">Join</a>`} ${endButton(r)}</span>`}</li>`).join("")
      || `<li class="hint">None yet.</li>`;
    panel.querySelector("#running").innerHTML = lobby.running.map((r) => `<li>
      <span>${logos(r)}${r.players.map(esc).join(", ")} · ${r.turn ? `turn ${r.turn}` : "preparing chariots"}${r.paused ? " · <strong>paused</strong>" : ""}<span class="where">${raceKind(r.track, r.rules)}</span></span>
      <span><a class="button" href="/r/${r.code}"${mine.has(r.code) ? ` target="${tabName(r.code)}">Open` : ">Watch"}</a>${mine.has(r.code) ? "" : ` ${endButton(r)}`}</span></li>`).join("")
      || `<li class="hint">None right now.</li>`;
    panel.querySelector("#recent").innerHTML = lobby.recent.map((r) => `<li>
      <span>${logos(r)}${r.players.map(esc).join(", ")} · ${r.status === "finished"
        ? `won by <strong>${esc(r.winner ?? "nobody")}</strong>` : r.turn ? `ended on turn ${r.turn}` : "ended before the start"}${r.turn && r.status === "finished" ? `, ${r.turn} turns` : ""}<span class="where">${raceKind(r.track, r)}</span></span>
      <span class="hint">${r.ended ? ago(r.ended) : ""}</span>${r.status === "finished" ? ` <a class="button" href="/r/${r.code}/results">Results</a>` : ""}</li>`).join("")
      || `<li class="hint">None yet.</li>`;
  };
  const listen = () => {
    const ws = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/api/lobby/live`);
    ws.onmessage = () => draw().catch(onError);
    ws.onclose = (e) => {
      if (e.code === SOCKETS_FULL) onError(socketsFull());
      setTimeout(listen, socketRetry(e));
    };
  };
  draw().catch(onError);
  listen();
  // The lobby feed doesn't tick with every move, so "Your move" badges refresh on a timer.
  setInterval(() => { if (busy && !document.hidden) draw().catch(() => {}); }, 8000);
}

function nameForm(me) {
  return `<form id="name"><label>Your name <input name="name" maxlength="24" value="${esc(me.name)}"></label>
    <button type="submit">Save</button></form>`;
}

function wireName(panel, onError, after) {
  panel.querySelector("#name")?.addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await api.rename(String(new FormData(e.target).get("name")));
      await after?.();
    } catch (err) { onError(err); }
  });
}

// A season race seats its own racers; everyone else watches, and its bettors bet.
// A private race takes new players only through its invite link.
export const canJoin = (room) => (!room.rules.season || (room.book?.bettor && !room.book.bettorOnly))
  && (!room.rules.isPrivate || !!room.rules.season || !!inviteInLink());

export function renderLobby(panel, room, me, { onError, onChange }) {
  const link = `${location.origin}/r/${room.code}`;
  // Players of a private race share the invite; the plain race link only lets others watch.
  const invite = room.invite ? `${link}?invite=${encodeURIComponent(room.invite)}` : null;
  const wireStart = () => panel.querySelector("#start")?.addEventListener("click", () => api.start().then(onChange).catch(onError));
  const joined = room.members.some((m) => m.id === me.id);
  const isHost = room.host === me.id;
  const quick = room.rules.quick;
  // With bots filling the empty lanes, the host may start alone.
  const fewest = room.rules.fillLanes && room.rules.teams !== "byTheBook" ? 1 : 2;
  const teams = room.rules.chariotsEach > 1 && room.members.length >= room.seats ? "One chariot each from your stable, with every lane taken. "
    : room.rules.chariotsEach > 1 ? `Up to ${room.rules.chariotsEach} chariots each from your stable; a second gets a lane once everyone has one. `
    : quick ? "Quick race: one team each, and bots take every other lane at the start. "
    : `Teams: ${TEAMS[room.rules.teams][0]}, ${TEAMS[room.rules.teams][1]}. `;
  panel.innerHTML = `<div class="controls wide"><h2>Race ${room.code}</h2>
    ${room.rules.isPrivate && !room.rules.season
      ? invite ? `<p class="hint"><b>Private race.</b> It isn't listed in the lobby. Send this invite link to the friends you want here: <a href="${esc(invite)}">${esc(invite)}</a> <button type="button" id="copy">Copy</button>
          ${isHost ? `<button type="button" id="reset-invite" title="The old link stops working; players already here stay">New link</button>` : ""}</p>
          <p class="hint">Anyone with the plain race link, <a href="${link}">${link}</a>, can watch but not join.</p>`
        : `<p class="hint"><b>Private race.</b> Only players with its invite link can join. You can watch it from here.</p>`
      : `<p class="hint">Share this link: <a href="${link}">${link}</a> <button type="button" id="copy">Copy</button></p>`}
    <ol class="members">${room.members.map((m) =>
      `<li>${raceLogo(m.id)}${teamName(m.id, esc(m.name))}${teamTheme(m.id)}${m.id === room.host ? " (host)" : ""}${m.id === me.id ? " · you" : ""}${m.bot
        ? `${isHost && m.id.startsWith("bot-") ? ` <button type="button" class="remove-bot" data-id="${esc(m.id)}" aria-label="Remove ${esc(m.name)}">×</button>` : ""}`
        : isHost && m.id !== room.host ? ` <button type="button" class="remove-player" data-id="${esc(m.id)}" title="Take ${esc(m.name)} out of the race" aria-label="Remove ${esc(m.name)}">×</button>` : ""}</li>`).join("")}</ol>
    ${isHost && room.members.length < room.seats ? `<form id="add-bot" class="add-bot"><label>Fill a seat with <select name="kind">${PRESET_BOTS.map((k) =>
      `<option value="${k}" title="${esc(BOTS[k][1])}">${BOTS[k][0]}</option>`).join("")}</select></label> <button type="submit">Add a bot</button>
      <span class="hint bot-what"></span></form>` : ""}
    <p class="hint">${quick ? `${room.members.length} in, room for ${room.seats - room.members.length} more.` : `${room.members.length} of ${room.seats} players.`} ${room.rules.byTheBook ? "By the book. " : ""}${room.rules.ruleset === "advanced" ? `Advanced game${room.rules.optionals?.length ? ` with ${room.rules.optionals.length} optional rule${room.rules.optionals.length === 1 ? "" : "s"}` : ""}` : "Standard game"}. ${teams}Undo is ${room.rules.undo ? "allowed" : "off"}. ${room.rules.fillLanes && !quick ? "Empty lanes fill with bots. " : ""}${room.rules.turnTimer ? `Turn timer: ${TIMERS[room.rules.turnTimer] ?? `${room.rules.turnTimer} s`}. ` : ""}If a player leaves: ${(WALK_AWAY[room.rules.walkAway ?? "bot"] ?? WALK_AWAY.bot)[0].toLowerCase()}.</p>
    ${isHost && !room.rules.season && !room.rules.byTheBook && fewest === 1 && room.members.filter((m) => !m.bot).length === 1
      ? `<p class="hint"><b>Start alone and take your time:</b> no turn timer, and pause as often and as long as you like.${room.rules.undo && !room.rules.stableEntries ? " Regret something final? Undo becomes a mulligan and takes it back, but the race then doesn't count." : ""} <a href="/rules/controls#solo" target="_blank" rel="noopener">Racing alone</a></p>` : ""}
    ${room.rules.season ? `<p class="hint">A <a href="/s/${room.rules.season}">season</a> race.</p>` : ""}
    ${joined && room.rules.stableEntries ? `<div id="stable-picks"></div>` : ""}
    ${joined && !room.rules.season ? themePicker(room.members.find((m) => m.id === me.id).theme?.id) : ""}
    ${joined ? nameForm(me) : canJoin(room) ? `<button type="button" id="join">Join this race</button>` : room.rules.season ? `<p class="hint">Only the season's racers take part. You can watch from here once it starts.</p>` : ""}
    ${isHost ? `<button type="button" id="start" ${room.members.length >= fewest ? "" : "disabled"}>Start the race</button>
      <button type="button" id="cancel">Cancel the race</button>`
      : joined ? `<div id="host-wait"><p class="hint">Waiting for the host to start.</p></div><button type="button" id="leave">Leave</button>` : ""}</div>`;
  panel.querySelector("#copy")?.addEventListener("click", () => navigator.clipboard?.writeText(invite ?? link));
  panel.querySelector("#reset-invite")?.addEventListener("click", () => {
    if (confirm("Make a new invite link? The old one stops working, and anyone who hasn't joined yet needs the new one.")) api.resetInvite().then(onChange).catch(onError);
  });
  for (const b of panel.querySelectorAll(".remove-player")) {
    b.addEventListener("click", () => {
      const name = room.members.find((m) => m.id === b.dataset.id)?.name ?? "this player";
      const again = room.rules.isPrivate ? " They can join again with the invite link unless you make a new one." : " They can join again from the lobby.";
      if (confirm(`Take ${name} out of the race?${again}`)) api.removePlayer(b.dataset.id).then(onChange).catch(onError);
    });
  }
  panel.querySelector("#join")?.addEventListener("click", () => api.join().then(onChange).catch(onError));
  const wait = panel.querySelector("#host-wait");
  if (wait && room.othersStartIn != null) {
    renderHostWait(wait, room.othersStartIn,
      (when) => `Waiting for the host to start. From ${when}, any racer here can.`,
      () => {
        wait.innerHTML = `<p class="hint">The host hasn't started the race, so any racer here can.</p><button type="button" id="start">Start the race</button>`;
        wireStart();
      });
  }
  wireStart();
  const addBot = panel.querySelector("#add-bot");
  if (addBot) {
    const what = () => { addBot.querySelector(".bot-what").textContent = BOTS[addBot.kind.value][1]; };
    addBot.kind.addEventListener("change", what);
    what();
    addBot.addEventListener("submit", (e) => { e.preventDefault(); api.addBot(addBot.kind.value).then(onChange).catch(onError); });
  }
  for (const b of panel.querySelectorAll(".remove-bot")) b.addEventListener("click", () => api.removeBot(b.dataset.id).then(onChange).catch(onError));
  const toLobby = () => { location.href = "/lobby"; };
  panel.querySelector("#leave")?.addEventListener("click", () => api.leave().then(toLobby).catch(onError));
  panel.querySelector("#cancel")?.addEventListener("click", () => {
    if (confirm("Cancel this race for everyone in it?")) api.cancel().then(toLobby).catch(onError);
  });
  wireThemePicker(panel, (id) => api.setTheme(id).then(onChange).catch(onError));
  wireName(panel, onError, async () => { await api.join(); await onChange(); });
  const picks = panel.querySelector("#stable-picks");
  if (picks) renderStablePicker(picks, room, me, { onError, onChange }).catch(onError);
}

export const CAR_COST = { light: 0, normal: 1, heavy: 2 };
const LAST_BUILD = "circvs.lastBuild";
const LAST_SPEC = "circvs.lastSpec";
export const QUICK = {
  Balanced: { driver: 1, car: "normal", teamSpeed: 1, endurance: 1 },
  Fast: { driver: 1, car: "light", teamSpeed: 2, endurance: 1 },
  Tough: { driver: 0, car: "heavy", teamSpeed: 0, endurance: 2 },
  Skilled: { driver: 2, car: "light", teamSpeed: 1, endurance: 1 },
};
const CHOICES = [
  ["driver", "Driver", [0, 1, 2], (v) => `+${v}`, (v) => v],
  ["car", "Car", ["light", "normal", "heavy"], (v) => v[0].toUpperCase() + v.slice(1), (v) => CAR_COST[v]],
  ["teamSpeed", "Team speed", [0, 1, 2], String, (v) => v],
  ["endurance", "Endurance", [0, 1, 2], String, (v) => v],
];
const spent = (p) => p.driver + CAR_COST[p.car] + p.teamSpeed + p.endurance;
const signed = (n) => (n > 0 ? `+${n}` : `${n}`);

function meaning(key, p, r) {
  if (!r) return "";
  if (key === "driver") return `${signed(p.driver)} to Turn Speed and driving rolls; ${r.hits[p.driver]} hit boxes.`;
  if (key === "car") return r.damage[p.car] ? `Damage rolls against chariots it hits: ${signed(r.damage[p.car])}.` : "No change to damage rolls against chariots it hits.";
  if (key === "teamSpeed") return `Four horses totalling ${r.speed[p.teamSpeed]}.`;
  return `${r.endurance[p.endurance]} endurance.`;
}

function chariotArt(faction, type = "normal") {
  const art = settings.counterStyle === "chits" ? chits : figures;
  return `<svg class="prep-art" viewBox="-0.55 -0.55 2.1 1.1" aria-hidden="true"><g class="chariot faction-${faction}">
    <g>${art.car(faction, { type })}</g><g transform="translate(1 0)">${art.team()}</g></g></svg>`;
}

const buildLine = (p) => `Driver +${p.driver} · ${p.car[0].toUpperCase()}${p.car.slice(1)} · Speed ${p.teamSpeed} · Endurance ${p.endurance}`;
let selected = null;
/// The race and theme the chariot names were last filled for.
let named = {};

function renderWatchingSetup(panel, setup, names) {
  const rows = [...setup.entrants].sort((a, b) => a.lane - b.lane).map((e) => `<li class="faction-${e.faction}${e.submitted ? " done" : ""}"><span class="swatch"></span>
    ${raceLogo(e.owner)}${teamName(e.owner, esc(names[e.owner] ?? e.owner))}${teamTheme(e.owner)} · lane ${e.lane}<span class="state">${e.submitted ? "ready" : "choosing"}</span></li>`).join("");
  panel.innerHTML = `<div class="controls setup"><h2>Watching: chariots being prepared</h2>
    <p class="hint">Builds are secret until every chariot is ready; the race starts then.</p>
    <ul class="entrants">${rows}</ul></div>`;
}

const points = (n) => `${n} point${n === 1 ? "" : "s"}`;

function showBudget(form, spent, total, { problems = [], note }) {
  const budget = form.querySelector(".budget");
  budget.classList.toggle("bad", problems.length > 0);
  budget.classList.toggle("full", !problems.length && spent === total);
  budget.querySelector(".spent").textContent = spent;
  budget.querySelector(".verdict").textContent = problems.join(" ") || note;
  budget.querySelector(".meter").innerHTML = Array.from({ length: Math.max(total, spent) }, (_, i) =>
    `<i class="${i < spent ? (i < total ? "on" : "over") : ""}"></i>`).join("");
}

/// 3.6: each of your factions spends four preparation points, secretly.
export function renderSetup(panel, room, me, names, { onError, onChange, onTheme = api.setTheme, onDefaults }) {
  const setup = room.setup;
  // Another player's submit re-renders this screen; keep what is half chosen.
  const kept = Object.fromEntries([...panel.querySelectorAll("form.prep")].map((f) => [f.dataset.faction, Object.fromEntries(new FormData(f))]));
  if (!room.members.some((m) => m.id === me.id)) return renderWatchingSetup(panel, setup, names);
  const mine = setup.entrants.filter((e) => e.owner === me.id).sort((a, b) => a.lane - b.lane);
  const pending = mine.filter((e) => !e.submitted);
  if (!pending.some((e) => e.faction === selected)) selected = pending[0]?.faction ?? null;
  const detailed = setup.detailed === true;
  const theme = room.members.find((m) => m.id === me.id).theme?.id ?? null;
  const stored = (key) => { try { return JSON.parse(localStorage.getItem(key)); } catch { return null; } };
  const last = stored(LAST_BUILD);
  const lastSpec = stored(LAST_SPEC);
  const quick = { ...QUICK, ...(last ? { "Last race": last } : {}) };
  const basic = `<div class="quick">${Object.keys(quick).map((k) => `<button type="button" data-quick="${esc(k)}">${esc(k)}</button>`).join("")}</div>
        ${CHOICES.map(([key, label, values, text, cost]) => `<fieldset class="choice" data-key="${key}"><legend>${label}</legend>
          <div class="bubbles">${values.map((v) => `<label><input type="radio" name="${key}" value="${v}"${v === QUICK.Balanced[key] ? " checked" : ""}>
            <span>${text(v)}<small>${cost(v)} pt${cost(v) === 1 ? "" : "s"}</small></span></label>`).join("")}</div>
          <p class="means"></p></fieldset>`).join("")}`;
  const body = detailed ? spec.fields(setup.weapons ? (lastSpec ?? spec.DEFAULT) : { ...spec.DEFAULT, ...lastSpec, dust: false, knife: false, spear: false }, setup.weapons) : basic;
  const cards = pending.map((e) => `<form class="prep faction-${e.faction}" data-faction="${e.faction}" role="tabpanel"${e.faction === selected ? "" : " hidden"}>
      <div class="prep-main">
        <header>${chariotArt(e.faction)}<div><h3><span class="swatch"></span>Lane ${e.lane}</h3>
          ${withDie(`<input name="name" maxlength="24" placeholder="Name your chariot" autocomplete="off" aria-label="Chariot name">`)}</div></header>
        ${body}
      </div>
      ${detailed ? "" : `<div class="prep-charts"></div>`}
      <div class="budget">
        <p class="tally" aria-live="polite" aria-atomic="true"><b class="spent"></b> <span>of ${detailed ? spec.TOTAL : 4} points</span></p>
        <p class="verdict" aria-live="polite"></p>
        <div class="meter" aria-hidden="true"></div>
        <button type="submit" class="ready">Ready</button>
      </div></form>`).join("");
  const status = setup.entrants.map((e) => `<li class="faction-${e.faction}${e.submitted ? " done" : ""}"><span class="swatch"></span>
    ${raceLogo(e.owner)}${teamName(e.owner, esc(names[e.owner] ?? e.owner))}${teamTheme(e.owner)} · lane ${e.lane}<span class="state">${e.submitted ? "ready" : "choosing"}</span></li>`).join("");
  const tabs = mine.map((e) => {
    const p = setup.yours?.[e.faction];
    return `<button type="button" role="tab" class="prep-tab faction-${e.faction}${e.submitted ? " done" : ""}" data-faction="${e.faction}"
      aria-selected="${e.faction === selected}"${e.submitted ? " disabled" : ""}>${chariotArt(e.faction, p?.detail ? undefined : p?.car)}
      <span class="tab-text"><b class="tab-name">${p?.name ? esc(p.name) : `Lane ${e.lane}`}</b><span class="tab-build">${p ? (p.detail ? spec.line(p.detail) : buildLine(p)) : ""}</span>
      <span class="tab-state">${e.submitted ? "Ready" : ""}</span></span></button>`;
  }).join("");
  const others = setup.entrants.filter((e) => e.owner !== me.id);
  const waiting = [...new Set(others.filter((e) => !e.submitted).map((e) => esc(names[e.owner] ?? e.owner)))];
  panel.innerHTML = `<div class="controls wide setup"${theme ? ` data-names-from="${esc(theme)}"` : ""}><h2>Prepare your chariots</h2>
    <p class="hint">${detailed ? `Spend up to 32 points on each chariot off the ${spec.chart("spec", "Specification Chart")}. Nothing is rolled: you race what you buy.` : "Spend exactly 4 points on each chariot."} Others see your choices only once everyone is ready.
      ${others.length ? (waiting.length ? `Still choosing: ${waiting.join(", ")}.` : "Everyone else is ready.") : ""}</p>
    ${pending.length && !room.rules?.season ? themePicker(theme) : ""}
    ${pending.length && onDefaults ? `<p class="save-defaults"><button type="button" data-save-defaults title="Start your new races and stables with this theme and chariot name"></button></p>` : ""}
    <div class="prep-tabs" role="tablist">${tabs}</div>
    <div class="setup-cards">${cards}</div>
    ${pending.length ? "" : `<p>Your chariots are ready. ${waiting.length ? `Waiting for ${waiting.join(", ")}.` : ""}</p>`}</div>`;
  for (const tab of panel.querySelectorAll(".prep-tab:not(.done)")) {
    tab.addEventListener("click", () => {
      selected = tab.dataset.faction;
      for (const t of panel.querySelectorAll(".prep-tab")) t.setAttribute("aria-selected", t === tab);
      for (const f of panel.querySelectorAll("form.prep")) f.hidden = f.dataset.faction !== selected;
    });
  }
  wireThemePicker(panel, (id) => onTheme(id).then(onChange).catch(onError));
  const forms = [...panel.querySelectorAll("form.prep")];
  for (const form of forms) {
    for (const [key, value] of Object.entries(kept[form.dataset.faction] ?? {})) {
      if (form.elements[key]) form.elements[key].value = value;
    }
  }
  if (named.race !== room.code) {
    named = { race: room.code, theme: null };
    // One chariot goes by the player's default name; a theme names the rest.
    if (me.chariotName && forms.length && pending.length === mine.length) forms[0].elements.name.value ||= me.chariotName;
  }
  if (named.theme !== theme) {
    const inputs = forms.map((f) => f.elements.name);
    const taken = Object.values(setup.yours ?? {}).map((p) => p?.name).filter(Boolean);
    rename(inputs.map((i) => i.value), named.theme, theme, { blank: true, taken }).forEach((n, i) => { inputs[i].value = n; });
    named.theme = theme;
  }
  const saver = panel.querySelector("[data-save-defaults]");
  if (saver) {
    const shownName = () => forms.find((f) => !f.hidden)?.elements.name.value.trim() ?? "";
    const sync = () => {
      const saved = theme === (me.theme?.id ?? null) && shownName() === (me.chariotName ?? "");
      saver.disabled = saved;
      saver.textContent = saved ? "These are your defaults" : "Make these my defaults";
    };
    saver.addEventListener("click", () => {
      saver.disabled = true;
      onDefaults(theme, shownName()).then(onChange).catch((err) => { sync(); onError(err); });
    });
    for (const form of forms) form.elements.name.addEventListener("input", sync);
    for (const tab of panel.querySelectorAll(".prep-tab:not(.done)")) tab.addEventListener("click", sync);
    sync();
  }
  const ranges = setupRanges();
  for (const form of forms) {
    const tab = panel.querySelector(`.prep-tab[data-faction="${form.dataset.faction}"]`);
    const lane = mine.find((e) => e.faction === form.dataset.faction).lane;
    if (detailed) {
      const update = () => {
        const s = spec.read(form);
        const n = spec.cost(s);
        const problems = [n > spec.TOTAL && `${points(n - spec.TOTAL)} too many.`, spec.orderProblem(s.horses)].filter(Boolean);
        form.querySelector(".horse-bars").innerHTML = spec.horseBars(s.horses);
        showBudget(form, n, spec.TOTAL, { problems, note: n < spec.TOTAL ? `${points(spec.TOTAL - n)} unspent.` : "All points spent." });
        form.querySelector(".ready").disabled = problems.length > 0;
        tab.querySelector(".tab-name").textContent = form.elements.name.value.trim() || `Lane ${lane}`;
        tab.querySelector(".tab-build").textContent = spec.line(s);
        tab.querySelector(".tab-state").textContent = problems.length ? "fix" : `${n} of ${spec.TOTAL}`;
      };
      form.elements.name.addEventListener("input", update);
      form.addEventListener("change", update);
      update();
      form.addEventListener("submit", (e) => {
        e.preventDefault();
        const detail = spec.read(form);
        localStorage.setItem(LAST_SPEC, JSON.stringify(detail));
        api.prepare(form.dataset.faction, { detail, name: form.elements.name.value }).then(onChange).catch(onError);
      });
      continue;
    }
    const read = () => {
      const d = Object.fromEntries(new FormData(form));
      return { driver: Number(d.driver), car: d.car, teamSpeed: Number(d.teamSpeed), endurance: Number(d.endurance), name: d.name };
    };
    const update = () => {
      const p = read();
      const n = spent(p);
      for (const set of form.querySelectorAll("fieldset.choice")) {
        const key = set.dataset.key;
        const [, , , , cost] = CHOICES.find(([k]) => k === key);
        for (const input of set.querySelectorAll("input")) {
          const v = key === "car" ? input.value : Number(input.value);
          input.parentElement.classList.toggle("over", n - cost(p[key]) + cost(v) > 4);
        }
        set.querySelector(".means").textContent = meaning(key, p, ranges);
      }
      showBudget(form, n, 4, {
        problems: n > 4 ? [`${points(n - 4)} too many.`] : [],
        note: n < 4 ? `${points(4 - n)} left to spend.` : "All points spent.",
      });
      form.querySelector(".ready").disabled = n !== 4;
      form.querySelector(".prep-charts").innerHTML = setupCharts(p);
      tab.querySelector(".tab-name").textContent = p.name?.trim() || `Lane ${lane}`;
      tab.querySelector(".tab-build").textContent = buildLine(p);
      tab.querySelector(".tab-state").textContent = n === 4 ? "4 of 4" : n < 4 ? `${4 - n} left` : `${n - 4} over`;
    };
    form.elements.name.addEventListener("input", update);
    form.addEventListener("change", update);
    form.querySelector(".quick").addEventListener("click", (e) => {
      const build = quick[e.target.closest("button")?.dataset.quick];
      if (!build) return;
      for (const [key] of CHOICES) {
        const input = form.querySelector(`input[name="${key}"][value="${build[key]}"]`);
        if (input) input.checked = true;
      }
      update();
    });
    update();
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      const p = read();
      localStorage.setItem(LAST_BUILD, JSON.stringify({ driver: p.driver, car: p.car, teamSpeed: p.teamSpeed, endurance: p.endurance }));
      api.prepare(form.dataset.faction, p).then(onChange).catch(onError);
    });
  }
}
