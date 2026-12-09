import { drawTrack, setStartPhase } from "./track.js";

const status = document.getElementById("status");

try {
  const res = await fetch("/api/tracks/oval");
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const track = await res.json();
  const board = document.getElementById("board");
  drawTrack(board, track);
  const toggle = document.getElementById("start-phase");
  setStartPhase(board, toggle.checked);
  toggle.addEventListener("change", () => setStartPhase(board, toggle.checked));
  status.textContent = `${track.name} · ${track.laneCount} lanes · ${track.squares.length} squares`;
} catch (err) {
  status.textContent = `Could not load the track (${err.message}).`;
}
