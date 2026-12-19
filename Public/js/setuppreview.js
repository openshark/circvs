import { renderSetup } from "./lobby.js";
import { loadThemes, themeById } from "./themes.js";
import { loadTables } from "./events.js";
const detailed = new URLSearchParams(location.search).has("detailed");
document.getElementById("preview-mode").innerHTML = detailed
  ? `Showing detailed chariots. <a href="/rules/setup">Show the standard setup</a>.`
  : `Showing the standard setup. <a href="/rules/setup?detailed">Show detailed chariots</a>.`;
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
await loadThemes();
const draw = () => renderSetup(panel, room, { id: "you" }, { you: "You", rival: "Rival" },
  { onError: () => {}, onChange: draw, onTheme: async (id) => { room.members[0].theme = themeById(id); } });
draw();
