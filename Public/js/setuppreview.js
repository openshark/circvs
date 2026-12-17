import { renderSetup } from "./lobby.js";
import { loadTables } from "./events.js";
const detailed = new URLSearchParams(location.search).has("detailed");
document.getElementById("preview-mode").innerHTML = detailed
  ? `Showing detailed chariots (27.1). <a href="/rules/setup">Show the standard setup</a>.`
  : `Showing the standard setup (3). <a href="/rules/setup?detailed">Show detailed chariots</a>.`;
const panel = document.getElementById("panel");
const said = document.getElementById("preview-said");
panel.addEventListener("submit", (e) => {
  e.preventDefault();
  e.stopPropagation();
  said.textContent = "Ready pressed. In a race this chariot would now wait for the others.";
}, true);
const room = {
  members: [{ id: "you" }, { id: "rival" }],
  setup: {
    detailed, weapons: detailed, yours: {},
    entrants: [
      { faction: "red", owner: "you", lane: 3, submitted: false },
      { faction: "blue", owner: "you", lane: 6, submitted: false },
      { faction: "green", owner: "rival", lane: 1, submitted: true },
      { faction: "yellow", owner: "rival", lane: 4, submitted: false },
    ],
  },
};
await loadTables();
renderSetup(panel, room, { id: "you" }, { you: "You", rival: "Rival" }, { onError: () => {}, onChange: () => {} });
