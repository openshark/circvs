import { drawTrack, setStartPhase } from "./track.js";
import { drawChariots, drawLapMarkers, renderRoster } from "./chariots.js";

const status = document.getElementById("status");
const board = document.getElementById("board");
const roster = document.getElementById("roster");
const toggle = document.getElementById("start-phase");

async function getJSON(url) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.json();
}

try {
  const track = await getJSON("/api/tracks/oval");
  drawTrack(board, track);
  setStartPhase(board, toggle.checked);
  toggle.addEventListener("change", () => setStartPhase(board, toggle.checked));

  const reroll = async () => {
    const setup = await getJSON("/api/demo/setup");
    drawLapMarkers(board, track, setup.markers);
    drawChariots(board, track, setup.entrants);
    renderRoster(roster, setup.entrants);
  };
  document.getElementById("reroll").addEventListener("click", () =>
    reroll().catch((err) => { status.textContent = `Could not roll a setup (${err.message}).`; }));
  await reroll();
  status.textContent = `${track.name} · ${track.laneCount} lanes · ${track.squares.length} squares`;
} catch (err) {
  status.textContent = `Could not load the track (${err.message}).`;
}
