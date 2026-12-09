import { api } from "./api.js";
import { drawTrack, setStartPhase } from "./track.js";
import { drawChariots, drawLapMarkers, renderRoster } from "./chariots.js";
import { MovePlotter } from "./plotter.js";

const status = document.getElementById("status");
const board = document.getElementById("board");
const panel = document.getElementById("panel");
const roster = document.getElementById("roster");

let track;
let plotter;

function show(view) {
  const inStart = view.chariots.some((c) => track.squares[c.team].isStart || track.squares[c.car].isStart);
  setStartPhase(board, inStart);
  drawLapMarkers(board, track, view.markers);
  drawChariots(board, track, view.chariots);
  renderRoster(roster, view.chariots.map((c) => ({ ...c, lane: track.squares[c.team].lane, chariot: c.stats })));
}

function fail(err) {
  status.textContent = err.message;
}

function renderOrders(view) {
  panel.innerHTML = `<h2>Turn ${view.turn}: write Turn Speeds</h2>
    <p class="hint">Hot seat: each faction's speed, 0 up to team speed plus driver modifier (6.1.2).</p>
    <form id="orders">${view.chariots.map((c) => {
      const max = c.stats.team.horses.reduce((t, h) => t + Math.max(h.speed - h.damage, 0), 0) + c.stats.driver.currentModifier;
      return `<label class="faction-${c.faction}"><span class="swatch"></span>${c.faction}
        <input type="number" name="${c.faction}" min="0" max="${max}" value="${Math.min(max, 12)}"> / ${max}</label>`;
    }).join("")}<button type="submit">Start turn</button></form>`;
  panel.querySelector("form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const speeds = Object.fromEntries([...new FormData(e.target)].map(([k, v]) => [k, Number(v)]));
    try { await refresh(await api.orders(speeds)); } catch (err) { fail(err); }
  });
}

function renderAwaitingStart(view) {
  const f = view.stage.faction;
  panel.innerHTML = `<h2 class="faction-${f}"><span class="swatch"></span>${f} to move</h2>
    <p class="hint">Turn ${view.turn} · order ${view.order.join(", ")}${view.turn === 1 ? " · standing start: a die comes off the Turn Speed" : ""}</p>
    <button id="go" type="button">Move</button>
    <button id="whip" type="button" ${view.canStrain ? "" : "disabled"}>Whip and move</button>`;
  const begin = (strain) => api.begin(strain).then(refresh).catch(fail);
  panel.querySelector("#go").addEventListener("click", () => begin(false));
  panel.querySelector("#whip").addEventListener("click", () => begin(true));
}

async function refresh(view) {
  view ??= await api.race();
  plotter?.stop();
  plotter = null;
  show(view);
  status.textContent = `${track.name} · turn ${view.turn}`;
  if (view.stage.kind === "orders") renderOrders(view);
  else if (view.stage.kind === "awaitingStart") renderAwaitingStart(view);
  else plotter = new MovePlotter({ board, panel, track, view, show, onCommitted: refresh, onError: fail });
}

try {
  track = await api.track("oval");
  drawTrack(board, track);
  document.getElementById("new-race").addEventListener("click", () => api.newRace().then(refresh).catch(fail));
  await refresh();
} catch (err) {
  fail(err);
}
