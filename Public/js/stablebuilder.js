import { api } from "./api.js";
import { esc, CAR_COST, QUICK } from "./lobby.js";
import { loadTables, setupRanges } from "./events.js";
import { withDie } from "./randomnames.js";
import { loadThemes, nameFrom, rename, themeById, themePicker, wireThemePicker } from "./themes.js";

// Filled on first render: lobby.js and this module import each other, so QUICK is unset at load.
let PRESETS;
const TEAMS = {
  "All-rounders": ["Balanced", "Balanced", "Balanced", "Balanced", "Balanced"],
  Sprinters: ["Fast", "Fast", "Skilled", "Stayer", "Fast"],
  "Iron stable": ["Tough", "Tough", "Brawler", "Balanced", "Tough"],
  Mixed: ["Balanced", "Fast", "Tough", "Skilled", "Stayer"],
};
const SLOTS = 5;
/// What the server names a stable and its chariots when the player hasn't.
const DEFAULT_NAMES = ["Aquila", "Fulmen", "Ventus", "Sagitta", "Procella"];
const DEFAULT_STABLE = /'s stable$/;
const spent = (p) => p.driver + CAR_COST[p.car] + p.teamSpeed + p.endurance;
const presetOf = (p) => Object.keys(PRESETS).find((k) => ["driver", "car", "teamSpeed", "endurance"].every((f) => PRESETS[k][f] === p[f])) ?? "";
const shuffle = (xs) => { const a = [...xs]; for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; };
const options = (values, current, label = String) => values.map((v) => `<option value="${v}"${v === current ? " selected" : ""}>${label(v)}</option>`).join("");

/// 20.1: five chariots of four Preparation Points each (3.6), rolled by the server when confirmed.
export async function renderStableBuilder(card, season, stable, { chariotName, onError, onDone, onCancel }) {
  PRESETS ??= {
    ...QUICK,
    Stayer: { driver: 1, car: "light", teamSpeed: 1, endurance: 2 },
    Brawler: { driver: 2, car: "heavy", teamSpeed: 0, endurance: 0 },
  };
  await Promise.all([loadTables().catch(() => null), loadThemes()]);
  const el = document.createElement("div");
  card.replaceChildren(el);
  const ranges = setupRanges();
  let slots = stable.entries.slice(0, SLOTS).map((e) => ({ name: e.name, ...PRESETS.Balanced }));
  let stableName = stable.name, theme = stable.theme?.id ?? null;
  // Names the player didn't type, so a change of theme may replace them.
  const filled = new Set(DEFAULT_NAMES);

  // Defaults set since the server named this stable. Names from a theme or the player stay.
  const names = slots.map((p) => p.name), plain = names.findIndex((n) => filled.has(n));
  if (chariotName && plain >= 0 && !names.includes(chariotName)) names[plain] = chariotName;
  if (theme) rename(names, null, theme, { defaults: DEFAULT_NAMES.filter((n) => n !== chariotName) }).forEach((n, i) => { names[i] = n; });
  names.forEach((n, i) => {
    if (n !== slots[i].name && n !== chariotName) filled.add(n);
    slots[i].name = n;
  });

  const preview = (p) => ranges
    ? `${ranges.hits[p.driver]} hits · speed ${ranges.speed[p.teamSpeed]} · end. ${ranges.endurance[p.endurance]}` : "";
  const row = (p, i) => {
    const n = spent(p);
    return `<tr data-slot="${i}"><td>${withDie(`<input name="name" maxlength="24" value="${esc(p.name)}" aria-label="Chariot ${i + 1} name">`)}</td>
      <td><select name="preset" aria-label="Preset">${options(["", ...Object.keys(PRESETS)], presetOf(p), (k) => k || "Custom")}</select></td>
      <td data-label="Driver"><select name="driver" aria-label="Driver">${options([0, 1, 2], p.driver, (v) => `+${v}`)}</select></td>
      <td data-label="Car"><select name="car" aria-label="Car">${options(["light", "normal", "heavy"], p.car, (v) => v[0].toUpperCase() + v.slice(1))}</select></td>
      <td data-label="Speed"><select name="teamSpeed" aria-label="Team speed">${options([0, 1, 2], p.teamSpeed)}</select></td>
      <td data-label="End."><select name="endurance" aria-label="Endurance">${options([0, 1, 2], p.endurance)}</select></td>
      <td class="num ${n === 4 ? "" : "over"}">${n}/4</td><td class="hint">${preview(p)}</td></tr>`;
  };
  const draw = () => {
    const ok = slots.every((p) => spent(p) === 4);
    el.innerHTML = `<h2>Build your stable</h2>
      <p class="hint">Five chariots, four Preparation Points each. Dice are rolled when you confirm; you can rebuild until your first race.</p>
      <div class="builder-bar"><label>Stable ${withDie(`<input name="stable" maxlength="24" value="${esc(stableName)}">`)}</label>
        <span class="teams">${Object.keys(TEAMS).map((t) => `<button type="button" data-team="${t}">${t}</button>`).join("")}</span>
        <button type="button" class="primary" data-auto>Build it for me</button></div>
      ${themePicker(theme)}
      <div class="table-scroll"><table class="season-table builder-table"><thead><tr><th>Chariot</th><th>Preset</th><th>Driver</th><th>Car</th><th>Speed</th><th>End.</th><th class="num">Points</th><th>Rolls</th></tr></thead>
        <tbody>${slots.map(row).join("")}</tbody></table></div>
      <p class="builder-actions"><button type="button" class="primary" data-confirm${ok ? "" : " disabled"}>Build stable</button>
        <button type="button" data-cancel>Cancel</button>${ok ? "" : ` <span class="hint">Every chariot spends exactly 4 points.</span>`}</p>`;
    if (theme) el.dataset.namesFrom = theme; else delete el.dataset.namesFrom;
    wireThemePicker(el, pickTheme);
  };
  const pickTheme = (id) => {
    const names = rename(slots.map((p) => p.name), theme, id, { defaults: filled });
    names.filter((n, i) => n !== slots[i].name).forEach((n) => filled.add(n));
    slots = slots.map((p, i) => ({ ...p, name: names[i] }));
    if (!stableName.trim() || DEFAULT_STABLE.test(stableName) || stableName === themeById(theme)?.title) {
      stableName = themeById(id)?.title ?? (DEFAULT_STABLE.test(stable.name) ? stable.name : "");
    }
    theme = id;
    draw();
  };
  const applyTeam = (names) => { slots = slots.map((p, i) => ({ ...p, ...PRESETS[names[i]] })); draw(); };

  el.addEventListener("input", (e) => {
    if (e.target.name === "stable") stableName = e.target.value;
    else if (e.target.name === "name") slots[Number(e.target.closest("tr").dataset.slot)].name = e.target.value;
  });
  el.addEventListener("change", (e) => {
    const tr = e.target.closest("tr[data-slot]");
    if (!tr) return;
    const i = Number(tr.dataset.slot), key = e.target.name, v = e.target.value;
    if (key === "preset") { if (v) slots[i] = { ...slots[i], ...PRESETS[v] }; }
    else if (key !== "name") slots[i] = { ...slots[i], [key]: key === "car" ? v : Number(v) };
    draw();
  });
  el.addEventListener("click", (e) => {
    const team = e.target.closest("[data-team]")?.dataset.team;
    if (team) return applyTeam(TEAMS[team]);
    if (e.target.closest("[data-auto]")) {
      const names = chariotName ? [chariotName] : [];
      while (names.length < SLOTS) names.push(nameFrom(theme, names));
      names.filter((n) => n !== chariotName).forEach((n) => filled.add(n));
      slots = shuffle(Object.keys(PRESETS)).slice(0, SLOTS).map((k, i) => ({ name: names[i], ...PRESETS[k] }));
      return draw();
    }
    if (e.target.closest("[data-cancel]")) return onCancel();
    if (e.target.closest("[data-confirm]")) {
      api.rebuildStable(season, stableName, slots, theme).then(onDone).catch(onError);
    }
  });
  draw();
  el.scrollIntoView({ block: "start", behavior: "smooth" });
}
