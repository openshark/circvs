import { api } from "./api.js";
import { drawTrack, setStartPhase } from "./track.js";
import { drawChariots, drawLapMarkers, renderRoster, ordinal } from "./chariots.js";
import { MovePlotter } from "./plotter.js";
import { resultCard, attackLine } from "./events.js";
import { raceLog } from "./racelog.js";
import { playDice } from "./dice.js";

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

/// Result card for events since the last view, then the mover's race log.
function top(view, f = view.stage.faction) {
  const c = f && view.chariots.find((x) => x.faction === f);
  return `<div class="live-info">${card}${c ? raceLog(c, view.phase, view.turn) : ""}</div>`;
}

function takeNewEvents(view) {
  const start = view.eventCount - view.events.length;
  const from = seen == null ? view.events.length : Math.max(seen - start, 0);
  seen = view.eventCount;
  card = resultCard(view.events.slice(from), ++cards, view.dice.slice(from));
}

function show(view) {
  const inStart = view.chariots.some((c) => track.squares[c.team].isStart || track.squares[c.car].isStart);
  setStartPhase(board, inStart);
  drawLapMarkers(board, track, view.markers);
  drawChariots(board, track, view.chariots);
  renderRoster(roster, view.chariots.map((c) => ({
    ...c, lane: track.squares[c.team].lane, chariot: c.stats, place: view.standings.indexOf(c.faction) + 1 || null,
  })));
}

function fail(err) {
  status.textContent = err.message;
}

function renderOrders(view) {
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}: write Turn Speeds</h2>
    <p class="hint">Hot seat: each faction's speed, 0 up to team speed plus driver modifier (6.1.2).</p>
    <form id="orders">${view.chariots.filter((c) => c.status === "racing").map((c) => {
      const team = Math.max(c.stats.team.horses.reduce((t, h) => t + Math.max(h.speed - h.damage, 0), 0) - c.stats.team.fatigue, 0);
      const max = Math.max(team + c.stats.driver.currentModifier, 0);
      return `<label class="faction-${c.faction}"><span class="swatch"></span>${c.faction}
        <input type="number" name="${c.faction}" min="0" max="${max}" value="${Math.min(max, 12)}"> / ${max}</label>`;
    }).join("")}<button type="submit">Start turn</button></form></div>`;
  panel.querySelector("form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const speeds = Object.fromEntries([...new FormData(e.target)].map(([k, v]) => [k, Number(v)]));
    try { await refresh(await api.orders(speeds)); } catch (err) { fail(err); }
  });
}

function renderAwaitingStart(view) {
  const f = view.stage.faction;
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
    <p class="hint">Turn ${view.turn} · order ${view.order.join(", ")}</p>
    ${notes.map((x) => `<p class="hint">${x}</p>`).join("")}
    ${n.optionalBoost ? `<label class="hint"><input type="checkbox" id="boost"> Take +${n.optionalBoost} MF from a held-off lash</label>` : ""}
    <button id="go" type="button">Move</button>
    <button id="whip" type="button" ${view.canStrain && !dead ? "" : "disabled"}>Whip and move</button></div>`;
  const begin = (strain) => api.begin(strain, panel.querySelector("#boost")?.checked ?? false).then(refresh).catch(fail);
  panel.querySelector("#go").addEventListener("click", () => begin(false));
  panel.querySelector("#whip").addEventListener("click", () => begin(true));
}

function renderDefence(view) {
  const a = view.phase.pendingAttack;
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
      <span class="swatch" title="${c.faction}"></span>${c.owner}<span class="note">${note}</span></li>`;
  }).join("");
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Race over</h2>
    <ol class="standings">${rows}</ol>
    <p class="hint">Finishers by MFs left at the line, then draw order (10.4, 10.5); the rest by distance covered.</p></div>`;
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
  status.textContent = `${track.name} · turn ${view.turn} · ${raceState(view)}`;
  if (view.stage.kind === "over") renderOver(view);
  else if (view.stage.kind === "orders") renderOrders(view);
  else if (view.stage.kind === "awaitingStart") renderAwaitingStart(view);
  else if (view.phase.pendingAttack) renderDefence(view);
  else plotter = new MovePlotter({ board, panel, track, view, show, top, onCommitted: refresh, onError: fail });
}

try {
  track = await api.track("oval");
  drawTrack(board, track);
  document.getElementById("new-race").addEventListener("click", () => {
    seen = null;
    api.newRace().then(refresh).catch(fail);
  });
  await refresh();
} catch (err) {
  fail(err);
}
