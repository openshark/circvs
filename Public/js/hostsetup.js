import { api } from "./api.js";
import { WALK_AWAY } from "./bots.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const KEY = "circvs.presets";

export const TIMERS = { 0: "Off", 120: "2 min", 45: "45 s", 15: "15 s" };
const DEFAULT_TIMER = 45;

export const TEAMS = {
  byTheBook: ["By the book", "every lane filled; a roll-off decides who gets extra teams (3.3, 3.4)"],
  oneEach: ["One team each", "one chariot per player; other lanes stay empty"],
  equal: ["Equal teams", "the same number per player; spare lanes stay empty"],
};

const BUILT_IN = [
  { name: "Duel", seats: 2, track: "oval", teams: "oneEach", undo: true },
  { name: "Full field", seats: 8, track: "oval", teams: "byTheBook", undo: true },
  { name: "Club night", seats: 4, track: "oval", teams: "equal", undo: false },
];

// Presets live in this browser only until players have accounts.
const saved = () => { try { return JSON.parse(localStorage.getItem(KEY)) ?? []; } catch { return []; } };
const store = (list) => localStorage.setItem(KEY, JSON.stringify(list));

/// 27: the optional rules built so far.
export const OPTIONALS = {
  horseCarcasses: ["Horse carcasses", "A dead horse cut free stays on the track, jumped like a wreck at −1 (27.3)"],
  criticalHorseHits: ["Critical horse hits", "A ram on the horses may add up to 3 more hits, or kill the horse on 12 (27.4)"],
  firstTurnAcceleration: ["First-turn acceleration", "Turn 1 loses 2 dice less the driver modifier instead of 1 die (27.5)"],
  detailedSpec: ["Detailed chariots", "Buy each chariot off the 32-point Specification Chart, with whips and scythe blades, instead of the 4-point roll (27.1)"],
  specialWeapons: ["Special weapons", "Dust, a throwing knife and a spear, bought with Detailed chariots; everyone can throw the small knife but then can't cut free (27.2)"],
  weather: ["Weather", "Rolled before the start: rain slows teams, roughens corners and makes lane changes slide; long rain turns to mud (27.7–27.9)"],
  voluntaryStraining: ["Strain on the order", "Write an S with the Turn Speed to strain that turn; no S, no voluntary strain (27.6)"],
};

export function renderHostSetup(host, { onError }) {
  host.innerHTML = `<form id="create" class="host-setup">
    <fieldset class="presets"><legend>Presets</legend><div class="preset-list"></div></fieldset>
    <fieldset><legend>Race</legend>
      <label>Players <select name="seats">${[2, 3, 4, 5, 6, 7, 8].map((n) => `<option>${n}</option>`).join("")}</select></label>
      <label>Track <select name="track"><option value="oval">Oval</option></select></label>
      <label title="Advanced adds the rules from 11 on as they are built; see Race info in a race">Rules <select name="ruleset">
        <option value="standard">Standard game</option><option value="advanced">Advanced game</option></select></label>
    </fieldset>
    <fieldset class="optionals"><legend>Optional rules (27)</legend>
      ${Object.entries(OPTIONALS).map(([k, [name, what]]) => `<label title="${what}"><input type="checkbox" name="optional" value="${k}"> ${name}</label>`).join("")}
    </fieldset>
    <fieldset><legend>House options</legend>
      <label>Teams <select name="teams">${Object.entries(TEAMS).map(([k, [name, what]]) =>
        `<option value="${k}" title="${what}">${name}</option>`).join("")}</select></label>
      <label title="Rule 11: time to write a Turn Speed, start a move, take each step or defend; then the player's chosen behaviour decides">Turn timer <select name="turnTimer">
        ${Object.entries(TIMERS).map(([k, name]) => `<option value="${k}"${Number(k) === DEFAULT_TIMER ? " selected" : ""}>${name}</option>`).join("")}</select></label>
      <label class="fill-lanes" title="Each lane the teams leave empty gets a bot of a random preset"><input type="checkbox" name="fillLanes"> Fill empty lanes with bots</label>
      <label title="Players may take back steps that only moved their own chariot"><input type="checkbox" name="undo"> Allow undo</label>
      <label>If a player leaves <select name="walkAway">${Object.entries(WALK_AWAY).map(([k, [name, what]]) =>
        `<option value="${k}" title="${what}">${name}</option>`).join("")}</select></label>
      <p class="hint teams-hint"></p>
    </fieldset>
    <div class="actions"><button type="submit">Host a race</button>
      <button type="button" class="save-preset">Save as preset</button></div></form>`;
  const form = host.querySelector("#create");

  const read = () => {
    const d = new FormData(form);
    const ruleset = d.get("ruleset");
    return { seats: Number(d.get("seats")), track: d.get("track"), ruleset, teams: d.get("teams"), undo: d.get("undo") === "on", walkAway: d.get("walkAway"), fillLanes: d.get("teams") !== "byTheBook" && d.get("fillLanes") === "on", turnTimer: Number(d.get("turnTimer")),
      optionals: ruleset === "advanced" ? d.getAll("optional") : [] };
  };
  const fill = (p) => {
    form.seats.value = String(p.seats);
    if ([...form.track.options].some((o) => o.value === p.track)) form.track.value = p.track;
    form.teams.value = p.teams;
    form.undo.checked = p.undo;
    form.walkAway.value = p.walkAway ?? "bot";
    form.fillLanes.checked = !!p.fillLanes;
    form.turnTimer.value = String(p.turnTimer ?? DEFAULT_TIMER);
    form.ruleset.value = p.ruleset ?? "standard";
    for (const box of form.querySelectorAll("[name=optional]")) box.checked = (p.optionals ?? []).includes(box.value);
    sync();
  };
  const same = (a, b) => a.seats === b.seats && a.track === b.track && (a.ruleset ?? "standard") === (b.ruleset ?? "standard")
    && a.teams === b.teams && a.undo === b.undo && (a.walkAway ?? "bot") === (b.walkAway ?? "bot") && !!a.fillLanes === !!b.fillLanes && (a.turnTimer ?? DEFAULT_TIMER) === (b.turnTimer ?? DEFAULT_TIMER) && [...(a.optionals ?? [])].sort().join() === [...(b.optionals ?? [])].sort().join();
  const sync = () => {
    const now = read();
    form.querySelector(".teams-hint").textContent = `Teams: ${TEAMS[now.teams][1]}.`;
    form.querySelector(".optionals").hidden = now.ruleset !== "advanced";
    form.querySelector(".fill-lanes").hidden = now.teams === "byTheBook";
    for (const b of form.querySelectorAll(".preset-list .preset")) b.classList.toggle("on", same(JSON.parse(b.dataset.preset), now));
  };
  const drawPresets = () => {
    const mine = saved();
    form.querySelector(".preset-list").innerHTML = [...BUILT_IN.map((p) => [p, false]), ...mine.map((p) => [p, true])]
      .map(([p, own]) => `<span class="preset-item"><button type="button" class="preset" data-preset='${esc(JSON.stringify(p))}'
        title="${p.seats} players · ${p.ruleset === "advanced" ? "Advanced" : "Standard"} · ${TEAMS[p.teams][0]} · undo ${p.undo ? "on" : "off"}">${esc(p.name)}</button>${own
        ? `<button type="button" class="drop" data-name="${esc(p.name)}" title="Delete this preset" aria-label="Delete preset ${esc(p.name)}">×</button>` : ""}</span>`)
      .join("");
    sync();
  };

  form.addEventListener("change", sync);
  form.querySelector(".preset-list").addEventListener("click", (e) => {
    const drop = e.target.closest(".drop");
    if (drop) { store(saved().filter((p) => p.name !== drop.dataset.name)); drawPresets(); return; }
    const pick = e.target.closest(".preset");
    if (pick) fill(JSON.parse(pick.dataset.preset));
  });
  form.querySelector(".save-preset").addEventListener("click", () => {
    const name = prompt("Name this preset")?.trim().slice(0, 24);
    if (!name) return;
    if (BUILT_IN.some((p) => p.name === name)) { alert("That name is taken by a built-in preset."); return; }
    store([...saved().filter((p) => p.name !== name), { name, ...read() }]);
    drawPresets();
  });
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const room = await api.createRoom(read());
      location.href = `/r/${room.code}`;
    } catch (err) { onError(err); }
  });

  fill(saved()[0] ?? BUILT_IN[0]);
  drawPresets();
  api.tracks().then((tracks) => {
    const keep = form.track.value;
    form.track.innerHTML = tracks.map((t) => `<option value="${esc(t.id)}">${esc(t.name)}</option>`).join("");
    if (tracks.some((t) => t.id === keep)) form.track.value = keep;
    sync();
  }).catch(() => {});
  return form;
}
