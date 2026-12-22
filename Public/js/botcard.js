import { BOTS, LAST_MOVES, PRESET_BOTS, TEMPERS, temperNote } from "./bots.js";
import { loadThemes, themeById } from "./themes.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

let teams = {};

/// Whose teams are in the race on screen: room members, with their bot type and theme.
export function setTeams(members) {
  teams = Object.fromEntries(members.map((m) => [m.id, m]));
}

export const themeTag = (theme) => (theme ? ` <span class="theme-name">${esc(theme.title)}</span>` : "");

export const themeOf = (owner) => teams[owner]?.theme;

export const teamTheme = (owner) => themeTag(themeOf(owner));

/// A bot's name opens its card; `html` is already escaped.
export const botName = (html, { bot, theme, name, temper }) => `<button type="button" class="bot-name" data-bot="${esc(bot)}" data-name="${esc(name)}"${
  temper ? ` data-temper="${esc(temper)}"` : ""}${
  theme ? ` data-theme="${esc(theme.title)}" data-emblem="${esc(theme.id)}"` : ""} aria-haspopup="dialog" title="How this bot drives">${html}</button>`;

/// A race team's name: a bot's opens its card, a player's is plain text, even with a bot standing in.
export function teamName(owner, html) {
  const m = teams[owner];
  return m?.bot && !m.left ? botName(html, m) : html;
}

function open({ bot, name, theme, emblem, temper }) {
  const [kind, what] = BOTS[bot] ?? [];
  if (!kind) return;
  const mood = TEMPERS[temper] && temper !== "even" ? TEMPERS[temper][0] : "";
  const note = temperNote(bot, temper);
  const card = document.createElement("dialog");
  card.className = "bot-card";
  card.setAttribute("aria-labelledby", "bot-card-name");
  card.innerHTML = `<header><img src="/api/logos/${encodeURIComponent(`bot:${bot}`)}" alt="">
      <div><h2 id="bot-card-name">${esc(name)}</h2><p>${mood ? `${mood} ` : ""}${kind} bot${theme ? ` · ${esc(theme)}` : ""}</p></div>${emblem ? `<img class="emblem" src="/api/logos/${encodeURIComponent(`theme:${emblem}`)}" alt="">` : ""}</header>
    ${emblem ? `<p class="motto"></p>` : ""}
    <p>${esc(what)}</p>
    ${note ? `<p><b>${mood}:</b> ${esc(note)}</p>` : ""}
    ${PRESET_BOTS.includes(bot) ? `<p>${esc(LAST_MOVES)}</p>` : ""}
    <footer><a href="/rules/controls#bots" target="_blank" rel="noopener">All bot types</a>
      <form method="dialog"><button type="submit">Close</button></form></footer>`;
  // Race shortcuts listen on the document.
  card.addEventListener("keydown", (e) => e.stopPropagation());
  card.addEventListener("close", () => card.remove());
  card.addEventListener("click", (e) => { if (e.target === card) card.close(); });
  document.body.append(card);
  card.showModal();
  if (emblem) loadThemes().then(() => { card.querySelector(".motto").textContent = themeById(emblem)?.motto ?? ""; });
}

document.addEventListener("click", (e) => {
  const at = e.target.closest?.("[data-bot], img.logo.bot, .stand-in");
  if (!at) return;
  // An icon stands beside the name it belongs to.
  const button = at.dataset.bot ? at : (at.closest(".stand-in") ?? at).parentElement?.querySelector("[data-bot]");
  if (!button) return;
  e.preventDefault();
  e.stopPropagation();
  open(button.dataset);
}, true);
