import { randomName } from "./randomnames.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const GROUPS = { historical: "History, myth and legend", creatures: "Creatures and machines" };

let themes = [], loading;

/// The presets, fetched once. Await it before drawing a picker.
export const loadThemes = () => (loading ??= fetch("/data/themes.json").then((r) => (r.ok ? r.json() : [])).catch(() => []).then((found) => (themes = found)));

export const themeById = (id) => themes.find((t) => t.id === id);

const pool = (id) => Object.values(themeById(id)?.names ?? {}).flat();

/// A name from the theme not among `taken`; with no theme, or none left, any random name.
export function nameFrom(id, taken = []) {
  const free = pool(id).filter((n) => !taken.includes(n));
  return free.length ? free[Math.floor(Math.random() * free.length)] : randomName(taken);
}

/// `names` after a change of theme: empty ones and the old theme's are replaced, anything else typed stays.
export function rename(names, from, to, { defaults = [], blank = false, taken = [] } = {}) {
  const old = new Set(["", ...pool(from), ...defaults]);
  const kept = names.map((n) => (old.has(n.trim()) ? null : n));
  const used = [...taken, ...kept.filter(Boolean)];
  return kept.map((n) => {
    if (n != null) return n;
    if (!to && blank) return "";
    used.push(nameFrom(to, used));
    return used.at(-1);
  });
}

export function themePicker(id) {
  const theme = themeById(id);
  const group = ([key, label]) => `<optgroup label="${label}">${themes.filter((t) => t.group === key).map((t) =>
    `<option value="${esc(t.id)}"${t.id === id ? " selected" : ""}>${esc(t.title)}</option>`).join("")}</optgroup>`;
  return `<div class="theme-picker">${theme ? `<img class="logo md" src="/api/logos/${encodeURIComponent(`theme:${id}`)}" alt="">` : ""}
    <label>Theme <select data-theme-pick><option value="">No theme</option>${Object.entries(GROUPS).map(group).join("")}</select></label>
    <span class="hint">${theme ? `<i>${esc(theme.motto)}</i>` : "Names and an emblem for your team, only for show"}</span></div>`;
}

/// Calls `pick` with the chosen theme's ID, or null for none.
export function wireThemePicker(el, pick) {
  el.querySelector("[data-theme-pick]")?.addEventListener("change", (e) => pick(e.target.value || null));
}

document.addEventListener("click", (e) => {
  const die = e.target.closest("[data-random-name]");
  if (!die) return;
  const input = die.previousElementSibling;
  // A theme names chariots, not the stable.
  const theme = input.name === "stable" ? null : die.closest("[data-names-from]")?.dataset.namesFrom;
  input.value = nameFrom(theme, [...document.querySelectorAll(".name-box input")].map((i) => i.value));
  input.dispatchEvent(new Event("input", { bubbles: true }));
});
