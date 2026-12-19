import { api } from "./api.js";
import { BOTS } from "./bots.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const VERSION = "circvs.logoVersion";
const SIDE = 192;

/// `season`: a season's ID for that stable's logo, "stable" for the standalone stable, else the player's own.
const query = (season) => (season === "stable" ? "stable=1" : season ? `season=${season}` : "");

/// Logos are cached for minutes, so this browser's own change needs a new address to show at once.
const src = (owner, season, theme) => `/api/logos/${encodeURIComponent(owner)}?${[query(season), theme && `theme=${encodeURIComponent(theme)}`, `v=${localStorage.getItem(VERSION) ?? 0}`].filter(Boolean).join("&")}`;

export function logo(owner, { season, theme, size = "" } = {}) {
  const bot = owner.startsWith("bot:") ? BOTS[owner.slice(4)] : null;
  return `<img class="logo ${size}${bot ? " bot" : ""}" alt="${bot ? `${bot[0]} bot` : ""}"${bot ? ` title="${esc(`${bot[0]} bot: ${bot[1]}`)}"` : ""} src="${esc(src(owner, season, theme))}">`;
}

let race = null;

export function setRaceLogos(room) {
  race = {
    season: room.rules.stableEntries ? room.rules.season ?? "stable" : null,
    bots: Object.fromEntries(room.members.filter((m) => m.bot).map((m) => [m.id, `bot:${m.bot}`])),
    themes: Object.fromEntries(room.members.filter((m) => m.theme).map((m) => [m.id, m.theme.id])),
  };
}

/// A chariot owner's logo in the room's race; empty in the hot-seat demo, whose owners aren't players.
export function raceLogo(owner) {
  if (!race || !owner) return "";
  const bot = race.bots[owner];
  const filler = owner.startsWith("bot-"), theme = race.themes[owner];
  if (filler && !theme) return logo(bot ?? "bot:steady");
  // The race's theme, which may not be the player's default.
  const own = filler ? logo(`theme:${theme}`) : logo(owner, { season: race.season, theme: theme ?? "none" });
  // A themed bot, or one standing in for a player who left: the team's own logo, marked with the bot's icon.
  return bot ? `<span class="stand-in">${own}${logo(bot)}</span>` : own;
}

/// The middle square of a picture file, as base64 PNG.
async function square(file) {
  const picture = await createImageBitmap(file).catch(() => { throw new Error("That file isn't a picture this browser can read"); });
  const side = Math.min(picture.width, picture.height);
  const canvas = Object.assign(document.createElement("canvas"), { width: SIDE, height: SIDE });
  const g = canvas.getContext("2d");
  g.imageSmoothingQuality = "high";
  g.drawImage(picture, (picture.width - side) / 2, (picture.height - side) / 2, side, side, 0, 0, SIDE, SIDE);
  return canvas.toDataURL("image/png").split(",")[1];
}

/// The logo choices, for a player or (with `season`) one of their stables.
export async function renderLogoPicker(el, me, { season, onError, onChange }) {
  const { source } = await api.logo(query(season));
  const chosen = source ?? (season ? "mine" : "emblem");
  const row = (key, title, hint, control = "", art = "") => `<div class="logo-option${chosen === key ? " on" : ""}" data-source="${key}">
    ${chosen === key ? logo(me.id, { season, size: "md" }) : art}<div><b>${title}</b><small>${hint}</small></div>${control}</div>`;
  const use = (key, label = "Use") => (chosen === key ? "" : `<button type="button" data-use="${key}">${label}</button>`);
  el.innerHTML = `${season ? row("mine", "Same as yours", "Follows your player logo", use("mine"), logo(me.id, { size: "md" })) : ""}
    ${row("upload", "Your picture", "Cropped to a circle", `<button type="button" data-pick>${chosen === "upload" ? "Change" : "Upload"}</button>
      <input type="file" accept="image/*" hidden aria-label="Logo picture">`)}
    ${me.google ? (me.googlePicture
      ? row("google", "Google picture", "Other players see it once you pick it", use("google"), `<img class="logo md" alt="" referrerpolicy="no-referrer" src="${esc(me.googlePicture)}">`)
      : row("google", "Google picture", "Sign out and in with Google once to use it")) : ""}
    ${row("gravatar", "Gravatar", "We look the email up once and don't keep it", use("gravatar", "Look up"))}
    <form class="logo-email" hidden><input type="email" name="email" required autocomplete="email" placeholder="you@example.com" aria-label="Gravatar email">
      <button type="submit">Use</button></form>
    ${row("emblem", "Emblem", season ? "Your theme's, or drawn for this stable" : "Your theme's, or drawn for you", use("emblem"))}`;
  const save = async (work) => {
    el.inert = true;
    try {
      await work();
      localStorage.setItem(VERSION, Date.now());
      await onChange();
    } catch (err) { onError(err); } finally { el.inert = false; }
  };
  const set = (body) => save(() => api.setLogo(query(season), body));
  const file = el.querySelector('input[type="file"]'), form = el.querySelector(".logo-email");
  el.querySelector("[data-pick]").addEventListener("click", () => file.click());
  file.addEventListener("change", () => { if (file.files[0]) save(async () => api.setLogo(query(season), { source: "upload", image: await square(file.files[0]) })); });
  form.addEventListener("submit", (e) => { e.preventDefault(); set({ source: "gravatar", email: form.email.value }); });
  for (const b of el.querySelectorAll("[data-use]")) b.addEventListener("click", () => {
    const key = b.dataset.use;
    if (key === "gravatar") { form.hidden = !form.hidden; if (!form.hidden) form.email.focus(); }
    else if (key === "mine") save(() => api.clearLogo(query(season)));
    else set({ source: key });
  });
}
