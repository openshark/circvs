import { site, ms } from "./site.js";

/// Weather and other public conditions that bear on every move: the header badge, the Conditions
/// section of Race info, and the terms the race log and roster show. `view.conditions` comes from the server.
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const signed = (n) => (n > 0 ? `+${n}` : n < 0 ? `−${-n}` : "±0");
const CAR = { light: "light", normal: "normal", heavy: "heavy" };

let current = null;
/// The latest conditions, for code that draws without a view to hand (roster tooltips).
export function setConditions(c) { current = c ?? null; }
export const conditions = () => current;

export const SKY = {
  unrolled: ["Weather to come", "Rolled when turn 1's order is drawn"],
  clear: ["Clear", "Dry all race"],
  unsettled: ["Unsettled", "Clear for now, rolled again each lap"],
  rain: ["Rain", "Teams slower, corners rougher, lane changes skid"],
  mud: ["Mud", "Teams much slower, corners 3 slower, lane changes skid"],
};

/// The header badge: the weather in a word, coloured; nil without the weather rule.
export function skyBadge(c = current) {
  if (!c?.weather) return null;
  const [word, what] = SKY[c.weather] ?? [c.weather, ""];
  const b = Object.assign(document.createElement("button"), { type: "button", className: `sky sky-${c.weather}` });
  b.dataset.conditions = "";
  b.title = `${word}: ${what}. Click for what it does now.`;
  b.textContent = word;
  return b;
}

/// "+2 rain · +2 uneven blades · driver −1": what goes on a chariot's Corner Strain roll, besides the 3 dice.
export function strainTerms(faction, c = current, sky = c?.weather) {
  const t = c?.chariots?.[faction];
  if (!t) return "";
  const out = [];
  if (t.weather) out.push(`${signed(t.weather)} ${sky === "mud" ? "mud" : "rain"}`);
  if (t.uneven) out.push(`${signed(t.uneven)} uneven blades`);
  out.push(`driver ${signed(-t.driver)}`);
  return out.join(" · ");
}

/// Something other than the driver changes the roll.
export const roughStrain = (faction, c = current) => !!(c?.chariots?.[faction]?.weather || c?.chariots?.[faction]?.uneven);

/// The lane-change skid in the wet, or "" when dry.
export function skidText(faction, c = current) {
  const faces = c?.chariots?.[faction]?.skid;
  if (!faces) return "";
  if (!faces.length) return "no skid (heavy car)";
  return `skid on a ${faces.length > 1 ? `${faces[0]}–${faces.at(-1)}` : faces[0]} (1 die), one more lane free`;
}

/// The Conditions section of Race info: the weather now, what it does, what's next, and each chariot's numbers.
export function conditionsSection(view, whoOf = (f) => f, mineOf = () => false) {
  const c = view?.conditions;
  if (!c) return "";
  const rows = [];
  if (c.weather) {
    const [word, what] = SKY[c.weather] ?? [c.weather, ""];
    rows.push(`<p class="sky-now"><span class="sky sky-${c.weather}">${word}</span> ${what}.</p>`);
    const effects = [];
    if (c.teamSpeedDrop) effects.push(`Team speed <b>−${c.teamSpeedDrop}</b> for every chariot, so the most each can write is lower too.`);
    if (c.cornerSpeedDrop) effects.push(`Every corner's safe speed is <b>${c.cornerSpeedDrop} lower</b>. The board shows the new speeds.`);
    if (c.teamSpeedDrop) effects.push(`Corner Strain rolls are rougher: <b>+3</b> light car, <b>+2</b> normal, <b>+1</b> heavy${c.weather === "mud" ? ", and 1 more in mud" : ""}.`);
    if (c.teamSpeedDrop) effects.push("A lane change may skid one lane further the same way, free: a light car on a 5–6 (1 die), a normal car on a 5. A heavy car never skids.");
    if (c.stopCheckTurn) effects.push(`The rain stops on a 1, rolled as turn ${c.stopCheckTurn}'s order is drawn (every even turn).`);
    if (c.cornersToMud != null) effects.push(c.cornersToMud > 0
      ? `Mud comes once a chariot has come through ${c.cornersToMud} more corner${c.cornersToMud > 1 ? "s" : ""} in the rain.`
      : "Mud comes as soon as the leading chariot in the rain leaves its corner.");
    if (c.weather === "mud") effects.push("Mud stays for the rest of the race.");
    if (c.rerollLap) effects.push(`Rolled again when the leader starts lap ${c.rerollLap}: a 1 brings rain.`);
    if (c.weather === "unrolled") effects.push("A 1 brings rain (and a second 1, mud at once); a 2 is clear but rolled again each lap.");
    if (effects.length) rows.push(`<ul class="effects">${effects.map((e) => `<li>${e}</li>`).join("")}</ul>`);
  }
  const list = (view.chariots ?? []).filter((ch) => c.chariots?.[ch.faction]);
  if (list.length) {
    const wet = c.teamSpeedDrop > 0;
    rows.push(`<table class="terms"><tr><th>Chariot</th><th>Car</th><th>Corner strain roll</th>${wet ? "<th>Lane change</th>" : ""}</tr>${list.map((ch) =>
      `<tr class="faction-${ch.faction}${mineOf(ch) ? " mine" : ""}"><th scope="row"><span class="swatch"></span>${esc(whoOf(ch.faction))}</th><td>${CAR[ch.stats.car.type]}</td>
        <td>3 dice ${strainTerms(ch.faction, c)}</td>${wet ? `<td>${skidText(ch.faction, c)}</td>` : ""}</tr>`).join("")}</table>
      <p class="hint">The strain roll is read on the Corner Strain chart: higher is worse.</p>`);
  }
  return `<section id="conditions" class="conditions"><h3>Conditions now</h3>${rows.join("")}</section>`;
}

/// In mud, corner labels and square titles on the board show the lowered safe speed.
export function setCornerSpeeds(svg, drop = 0) {
  for (const t of svg.querySelectorAll("text.speed[data-safe]")) {
    const safe = Number(t.dataset.safe);
    t.classList.toggle("lowered", drop > 0);
    t.textContent = drop > 0 ? String(Math.max(safe - drop, 0)) : String(safe);
  }
  for (const title of svg.querySelectorAll("path.square > title[data-safe]")) {
    const safe = Number(title.dataset.safe);
    title.textContent = title.dataset.base + (drop > 0 ? ` · safe speed ${Math.max(safe - drop, 0)} in mud (${safe} dry)` : ` · safe speed ${safe}`);
  }
}

/// A weather roll that changes the sky gets a banner across the board for a few seconds.
export function announceWeather(wrap, events, before) {
  const roll = events.map((e) => e.weather).filter(Boolean).at(-1);
  if (!roll || !wrap) return;
  const now = roll.mud ? "mud" : roll.raining ? "rain" : "clear";
  if (now === before) return;
  const text = { rain: "Rain! Teams −1 speed, rougher corners, lane changes may skid",
    mud: "Mud! Teams −2 speed, corners 3 slower", clear: before ? "The rain stops" : "" }[now];
  if (!text) return;
  wrap.querySelector(".sky-banner")?.remove();
  const b = Object.assign(document.createElement("div"), { className: `sky-banner sky-${now}`, textContent: text });
  b.setAttribute("role", "status");
  b.style.animationDuration = `${site.weatherBanner}s`;
  wrap.append(b);
  setTimeout(() => b.remove(), ms("weatherBanner"));
}
