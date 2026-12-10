import { api } from "./api.js";
import { drawTrack, setStartPhase } from "./track.js";
import { drawChariots, drawCombat, drawLapMarkers, renderRoster, ordinal, nextTags } from "./chariots.js";
import { MovePlotter } from "./plotter.js";
import { resultCard, attackLine, loadTables } from "./events.js";
import { raceLog } from "./racelog.js";
import { playDice } from "./dice.js";
import { renderHome, renderLobby, renderSetup } from "./lobby.js";

const status = document.getElementById("status");
const board = document.getElementById("board");
const panel = document.getElementById("panel");
const roster = document.getElementById("roster");
new MutationObserver(() => playDice(panel)).observe(panel, { childList: true, subtree: true });

let track;
let plotter;
let seen = null;
let card = "";
let cards = 0;
let me = null;
let room = null;
let names = {};

const online = () => room != null;
const ownerOf = (view, f) => view.chariots.find((c) => c.faction === f)?.owner;
const mine = (view, f) => !online() || ownerOf(view, f) === me.id;
const nameOf = (view, f) => names[ownerOf(view, f)] ?? ownerOf(view, f);

function waiting(view, f, doing) {
  panel.innerHTML = top(view) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span>${f} ${doing}</h2>
    <p class="hint">Waiting for ${nameOf(view, f)}.</p></div>`;
}

/// Result card for events since the last view, and the mover's race log.
function top(view, f = view.stage.faction) {
  const c = f && view.chariots.find((x) => x.faction === f);
  return `<div class="live-info">${card}</div>${c ? raceLog(c, view.phase, view.turn, view.written?.[f]) : ""}`;
}

function takeNewEvents(view) {
  const start = view.eventCount - view.events.length;
  const from = seen == null ? view.events.length : Math.max(seen - start, 0);
  const fresh = view.events.slice(from);
  seen = view.eventCount;
  // A refetch with nothing new keeps the last card; online, every action is seen twice.
  if (fresh.length || !online()) card = resultCard(fresh, ++cards, view.dice.slice(from));
}

function show(view) {
  const active = view.phase?.pendingAttack?.defender ?? view.stage.faction;
  for (const c of view.chariots) {
    c.ownerName = names[c.owner] ?? c.owner;
    c.active = c.faction === active;
    c.written = view.written?.[c.faction];
  }
  const inStart = view.chariots.some((c) => track.squares[c.team].isStart || track.squares[c.car].isStart);
  setStartPhase(board, inStart);
  drawLapMarkers(board, track, view.markers);
  drawChariots(board, track, view.chariots);
  drawCombat(board, track, view.phase?.pendingAttack, view.chariots);
  renderRoster(roster, view.chariots.map((c) => ({
    ...c, lane: track.squares[c.team].lane, chariot: c.stats, place: view.standings.indexOf(c.faction) + 1 || null,
  })));
}

let resyncing = false;

/// A rejected action means this screen is stale (another tab, a lost response): reload the real state.
async function fail(err) {
  status.textContent = err.message;
  if (err.message.startsWith("No race with code")) {
    panel.innerHTML = `<div class="controls wide"><h2>This race no longer exists</h2>
      <p class="hint">The link may be mistyped, or the race was lost when the server restarted.</p>
      <p><a href="/lobby">Back to the lobby</a></p></div>`;
    return;
  }
  if (resyncing || !track) return;
  resyncing = true;
  try {
    if (online()) await loadRoom();
    else if (location.pathname === "/demo") await refresh();
  } catch { /* keep the original message */ } finally {
    resyncing = false;
    status.textContent = err.message;
  }
}

function renderOrders(view) {
  const due = view.chariots.filter((c) => c.status === "racing" && mine(view, c.faction) && view.awaitingOrders.includes(c.faction));
  if (!due.length) {
    const others = [...new Set(view.awaitingOrders.map((f) => nameOf(view, f)))];
    panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}: Turn Speeds</h2>
      <p class="hint">Yours are in. Waiting for ${others.join(", ")}.</p></div>`;
    return;
  }
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}: write Turn Speeds</h2>
    <p class="hint">${online() ? "Secret until everyone has written theirs" : "Hot seat: each faction's speed"}: 0 up to team speed plus driver modifier (6.1.2).</p>
    <form id="orders">${due.map((c) => {
      const team = Math.max(c.stats.team.horses.reduce((t, h) => t + Math.max(h.speed - h.damage, 0), 0) - c.stats.team.fatigue, 0);
      const max = Math.max(team + c.stats.driver.currentModifier, 0);
      const tags = nextTags(c.next).map((t) => `<span class="next-tag ${t.cls}" title="${t.title}">${t.text}</span>`).join(" ");
      return `<label class="speed faction-${c.faction}"><span class="swatch"></span><span class="name">${c.faction}</span>
        <input type="number" name="${c.faction}" min="0" max="${max}" value="${max}"><span class="max">/ ${max}</span><span class="tags">${tags}</span></label>`;
    }).join("")}<button type="submit">Set Turn Speeds</button></form></div>`;
  panel.querySelector("form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const speeds = Object.fromEntries([...new FormData(e.target)].map(([k, v]) => [k, Number(v)]));
    try { await refresh(await api.orders(speeds)); } catch (err) { fail(err); }
  });
}

function renderAwaitingStart(view) {
  const f = view.stage.faction;
  if (!mine(view, f)) return waiting(view, f, "to move");
  const c = view.chariots.find((x) => x.faction === f);
  const n = c.next;
  const dead = c.stats.team.horses.some((h) => h.damage >= h.speed);
  const notes = [
    view.turn === 1 && "standing start: a die comes off the Turn Speed",
    dead && "a dead horse must be cut free first: one die per live horse, less CDM, comes off the Turn Speed",
    n.speedLoss && `−${n.speedLoss} speed from combat`,
    n.forcedBoost && `+${n.forcedBoost} MF forced by a lash`,
  ].filter(Boolean);
  panel.innerHTML = top(view) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span>${f} to move</h2>
    <p class="hint">Turn ${view.turn} · drawn so far: ${view.order.join(", ")}</p>
    ${notes.map((x) => `<p class="hint">${x}</p>`).join("")}
    <p class="written">Turn Speed written: <strong>${view.written[f] ?? "?"}</strong>${n.forcedBoost ? ` + ${n.forcedBoost} forced` : ""}${n.speedLoss ? `, −${n.speedLoss} from combat` : ""}</p>
    ${n.optionalBoost ? `<label class="hint"><input type="checkbox" id="boost"> Optional: take +${n.optionalBoost} MF (held-off lash, 9.4.1)</label>` : ""}
    <button id="go" type="button">Move</button>
    <button id="whip" type="button" ${view.canStrain && !dead ? "" : "disabled"}>Whip and move</button></div>`;
  const begin = (strain) => api.begin(strain, panel.querySelector("#boost")?.checked ?? false).then(refresh).catch(fail);
  panel.querySelector("#go").addEventListener("click", () => begin(false));
  panel.querySelector("#whip").addEventListener("click", () => begin(true));
}

function renderDefence(view) {
  const a = view.phase.pendingAttack;
  if (!mine(view, a.defender)) return waiting(view, a.defender, "defends");
  const d = view.chariots.find((x) => x.faction === a.defender);
  const pick = a.fromAhead
    ? `<label class="hint">Horse to take it <select id="horse">${d.stats.team.horses.map((h, i) =>
        `<option value="${i}">${i + 1} (${Math.max(h.speed - h.damage, 0)} left)</option>`).join("")}</select></label>` : "";
  const help = {
    hold: "take the attack",
    brake: "back one square, −2 endurance",
    evade: "lane change away, paid from the next move",
  };
  panel.innerHTML = top(view, a.defender) + `<div class="controls"><h2 class="faction-${a.defender}"><span class="swatch"></span>${a.defender} defends</h2>
    <p>${attackLine(a)}.</p>
    <p class="hint">Brake or evade needs 2 dice + CDM at least equal to the attacker's (9.3.2).</p>
    ${pick}
    <div class="actions">${view.defenceOptions.map((o) =>
      `<button type="button" data-defence="${o}" title="${help[o]}">${o[0].toUpperCase() + o.slice(1)}</button>`).join("")}</div></div>`;
  panel.querySelectorAll("[data-defence]").forEach((b) => b.addEventListener("click", () => {
    const horse = panel.querySelector("#horse");
    api.defend(b.dataset.defence, horse ? Number(horse.value) : undefined).then(refresh).catch(fail);
  }));
}

/// Distance along the course: half laps done, then position in the current segment.
function progress(c) {
  const sq = track.squares[c.team];
  const seg = track.segments.find((x) => x.id === sq.segment);
  const mid = (sq.span.lower + sq.span.upper) / 2;
  if (seg.kind === "start") return mid / 100;
  const len = Math.max(...track.squares.filter((x) => x.segment === sq.segment && x.lane === sq.lane).map((x) => x.span.upper));
  const within = mid / len / 2;
  return c.cornersEntered + (seg.kind === "corner" ? within : 0.5 + within);
}

/// Finishers by place, then the rest by distance covered, flipped chariots last.
function finishingOrder(view) {
  const finishers = view.standings.map((f) => view.chariots.find((c) => c.faction === f));
  const rest = view.chariots.filter((c) => c.status !== "finished")
    .sort((a, b) => (a.status === "flipped") - (b.status === "flipped") || progress(b) - progress(a));
  return [...finishers, ...rest];
}

function renderOver(view) {
  const rows = finishingOrder(view).map((c, i) => {
    const note = c.status === "finished" ? `${c.finishRemaining} MF left` : c.status === "flipped" ? "flipped" : "did not finish";
    return `<li class="faction-${c.faction} ${c.status}"><span class="place">${ordinal(i + 1)}</span>
      <span class="swatch" title="${c.faction}"></span>${c.ownerName}<span class="note">${note}</span></li>`;
  }).join("");
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Race over</h2>
    <ol class="standings">${rows}</ol>
    <p class="hint">Finishers by MFs left at the line, then draw order (10.4, 10.5); the rest by distance covered.</p>
    ${online() ? `<a class="button" href="/lobby">Back to lobby</a>` : ""}</div>`;
}

function raceState(view) {
  if (view.stage.kind === "over") return "race over";
  if (view.finalTurn) return "final turn";
  if (view.markers.dolphins === 0 && view.markers.eggs === 1) return "last stretch";
  return `${6 - view.markers.eggs - view.markers.dolphins} of 6 half laps led`;
}

async function refresh(view) {
  view ??= await api.race();
  plotter?.stop();
  plotter = null;
  takeNewEvents(view);
  show(view);
  status.textContent = `${room ? `Race ${room.code} · ` : ""}${track.name} · turn ${view.turn} · ${raceState(view)}`;
  if (view.stage.kind === "over") renderOver(view);
  else if (view.stage.kind === "orders") renderOrders(view);
  else if (view.stage.kind === "awaitingStart") renderAwaitingStart(view);
  else if (view.phase.pendingAttack) renderDefence(view);
  else if (!mine(view, view.stage.faction)) waiting(view, view.stage.faction, "moving");
  else plotter = new MovePlotter({ board, panel, track, view, show, top, onCommitted: refresh, onError: fail });
}

const handlers = { onError: fail, onChange: () => loadRoom() };

async function loadRoom() {
  const fresh = await api.room(seen ?? undefined);
  room = fresh;
  names = Object.fromEntries(fresh.members.map((m) => [m.id, m.name]));
  if (fresh.phase !== "racing") status.textContent = `Race ${fresh.code} · ${fresh.phase}`;
  if (fresh.phase === "lobby") return renderLobby(panel, fresh, me, handlers);
  if (fresh.phase === "setup") return renderSetup(panel, fresh, me, names, handlers);
  if (plotter && !plotter.done && mine(fresh.race, plotter.faction) && fresh.race.stage.faction === plotter.faction
      && !fresh.race.phase?.pendingAttack) return;
  await refresh(fresh.race);
}

function listen(code) {
  const ws = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/api/rooms/${code}/live`);
  let last = -1;
  ws.onmessage = (e) => {
    const version = Number(e.data);
    if (version > last) { last = version; loadRoom().catch(fail); }
  };
  ws.onclose = () => setTimeout(() => listen(code), 2000);
}

try {
  [track] = await Promise.all([api.track("oval"), loadTables()]);
  drawTrack(board, track);
  const newRace = document.getElementById("new-race");
  const path = location.pathname;
  const code = path.match(/^\/r\/([A-Za-z0-9]+)/)?.[1]?.toUpperCase();
  if (path === "/demo") {
    newRace.addEventListener("click", () => {
      seen = null;
      api.newRace().then(refresh).catch(fail);
    });
    await refresh();
  } else {
    newRace.textContent = code ? "Lobby" : "Hot-seat demo";
    newRace.addEventListener("click", () => { location.href = code ? "/lobby" : "/demo"; });
    me = await api.me();
    // Coming back to the site returns a player to their race; /lobby shows the lobby regardless.
    if (path === "/" && me.race) {
      location.replace(`/r/${me.race}`);
    } else if (code) {
      api.useRoom(code);
      room = await api.room();
      if (room.phase === "lobby" && !room.members.some((m) => m.id === me.id)) await api.join().catch(() => {});
      listen(code);
      await loadRoom();
    } else {
      status.textContent = "Chariot racing, online";
      renderHome(panel, me, handlers);
    }
  }
} catch (err) {
  fail(err);
}
