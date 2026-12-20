import { site } from "./site.js";
import { lowMotion } from "./settings.js";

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
    if (c.noDust) effects.push("<b>No dust</b> can be thrown while it rains.");
    if (c.slowFoot) effects.push("A driver on foot or dragged covers a third of the hits, not half.");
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

const range = (f) => (f.length > 1 ? `${f[0]}–${f.at(-1)}` : `${f[0]}`);
const ALL_STRAIN = (mud) => `light car +${3 + mud}, normal +${2 + mud}, heavy +${1 + mud}`;
const ALL_SKID = "light car on a 5–6, normal on a 5, heavy never";

/// What the weather does now, as short chips: [label, tooltip, kind]. `faction` picks the strain and skid shown.
export function weatherChips(c, faction, who = "") {
  if (!c?.teamSpeedDrop) return [];
  const mud = c.weather === "mud" ? 1 : 0;
  const t = faction ? c.chariots?.[faction] : null;
  const out = [[`Speed −${c.teamSpeedDrop}`, `Every team ${c.teamSpeedDrop} slower`, "drm"]];
  if (c.cornerSpeedDrop) out.push([`Corners −${c.cornerSpeedDrop}`, `Every corner's safe speed ${c.cornerSpeedDrop} lower: the board shows the new speeds`, "drm"]);
  out.push(t?.weather
    ? [`Strain +${t.weather}`, `Corner strain roll${who ? ` for ${who}` : ""}: +${t.weather}. All cars: ${ALL_STRAIN(mud)}`, "drm"]
    : [`Strain +${1 + mud}–${3 + mud}`, `Corner strain roll: ${ALL_STRAIN(mud)}`, "drm"]);
  const faces = t?.skid;
  out.push(faces ? [faces.length ? `Skid ${range(faces)}` : "No skid", `Lane changes skid one lane further on 1 die: ${ALL_SKID}`, "drm"]
    : ["Skid 5–6 / 5", `Lane changes skid one lane further on 1 die: ${ALL_SKID}`, "drm"]);
  if (c.noDust) out.push(["No dust", "Dust can't be thrown while it rains", "ban"]);
  if (c.slowFoot) out.push(["Slow on foot", "Drivers on foot or dragged cover a third of the hits, not half", "ban"]);
  return out;
}

/// What may change next, in a few words.
export function weatherNext(c) {
  const out = [];
  if (c?.stopCheckTurn) out.push(`Rain may stop turn ${c.stopCheckTurn}`);
  if (c?.cornersToMud != null) out.push(c.cornersToMud > 0 ? `Mud in ${c.cornersToMud} corner${c.cornersToMud > 1 ? "s" : ""}` : "Mud next straight");
  if (c?.weather === "mud") out.push("Mud all race");
  if (c?.rerollLap) out.push(`Rolled again lap ${c.rerollLap}`);
  if (c?.weather === "unrolled") out.push("Rolled at turn 1's draw");
  if (c?.weather === "clear") out.push("Dry all race");
  return out;
}

const NS = "http://www.w3.org/2000/svg";
const svgEl = (tag, attrs = {}, text) => {
  const e = document.createElementNS(NS, tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  if (text != null) e.textContent = text;
  return e;
};
/// No text measuring: the board can be hidden (phone tabs). Pills are sized from this estimate.
const textWidth = (s, size) => [...s].length * size * 0.56;

function skyIcon(sky, x, y, r) {
  const g = svgEl("g", { class: "icon" });
  const cloud = () => g.append(svgEl("path", { class: "cloud", d: `M${x - r} ${y + r * 0.2}a${r * 0.45} ${r * 0.45} 0 0 1 ${r * 0.5}-${r * 0.6}a${r * 0.55} ${r * 0.55} 0 0 1 ${r * 1.05}-${r * 0.1}a${r * 0.4} ${r * 0.4} 0 0 1 ${r * 0.45} ${r * 0.7}Z` }));
  if (sky === "rain") {
    cloud();
    for (const dx of [-0.55, 0, 0.55]) g.append(svgEl("path", { class: "drop", d: `M${x + dx * r} ${y + r * 0.4}l${-r * 0.15} ${r * 0.5}` }));
  } else if (sky === "mud") {
    g.append(svgEl("ellipse", { class: "puddle", cx: x, cy: y + r * 0.45, rx: r, ry: r * 0.4 }));
    for (const [dx, tilt] of [[-0.5, -0.35], [0, 0], [0.5, 0.35]]) {
      g.append(svgEl("path", { class: "splash", d: `M${x + dx * r} ${y + r * 0.15}l${tilt * r} ${-r * 0.55}` }));
    }
  } else if (sky === "clear") {
    g.append(svgEl("circle", { class: "sun", cx: x, cy: y, r: r * 0.45 }));
    for (let a = 0; a < 8; a++) {
      const [s, cs] = [Math.sin(a * Math.PI / 4), Math.cos(a * Math.PI / 4)];
      g.append(svgEl("path", { class: "ray", d: `M${x + cs * r * 0.65} ${y + s * r * 0.65}L${x + cs * r * 0.95} ${y + s * r * 0.95}` }));
    }
  } else cloud();
  return g;
}

/// The infield of each spina between the lap markers, in board units.
function infields(track, markers) {
  const rects = track.spina.filter((s) => s.rect).map((s) => s.rect);
  return rects.map((r, i) => {
    let x0 = r.origin.x + 0.4, x1 = r.origin.x + r.width - 0.4;
    // Clear of the eggs (first spina) and dolphins (last), as drawLapMarkers places them.
    if (i === 0 && markers?.eggs) x0 = r.origin.x + 1 + (markers.eggs - 1) * 0.9 + 0.6;
    if (i === rects.length - 1 && markers?.dolphins) x1 = r.origin.x + r.width - 1 - (markers.dolphins - 1) * 0.9 - 0.6;
    return { x0, x1, y0: r.origin.y + 0.3, y1: r.origin.y + r.height - 0.3 };
  });
}

/// Greedy wrap of chips into lines no wider than `width`.
function wrap(chips, size, pad, gap, width) {
  const lines = [[]];
  let used = 0;
  for (const chip of chips) {
    const w = textWidth(chip[0], size) + 2 * pad;
    if (lines.at(-1).length && used + gap + w > width) { lines.push([]); used = 0; }
    used += (lines.at(-1).length ? gap : 0) + w;
    lines.at(-1).push({ chip, w });
  }
  return lines.filter((l) => l.length);
}

/// The weather board on the spina: the sky, its modifiers and restrictions, and what's next. Part of the
/// drawing, so it zooms and pans with the track; the lap markers, chariots and turn halo stay clear of it.
export function drawSkyBoard(svg, track, view, faction, who) {
  const c = view?.conditions;
  const key = c?.weather ? JSON.stringify([c, faction, who, view.markers]) : "";
  const old = svg.querySelector(".sky-board");
  if (old?.dataset.key === key) return;
  old?.remove();
  if (!key) return;
  const areas = infields(track, view.markers);
  if (!areas.length) return;
  const sky = c.weather;
  const wet = sky === "rain" || sky === "mud";
  const g = svgEl("g", { class: `sky-board sky-${sky}`, "data-conditions": "", role: "button", tabindex: "-1" });
  g.dataset.key = key;
  g.append(svgEl("title", {}, `${(SKY[sky] ?? [sky])[0]}: ${(SKY[sky] ?? ["", ""])[1]}. Click for what it does now.`));
  const word = (SKY[sky] ?? [sky])[0];
  const head = { word, next: weatherNext(c).join(" · "), size: wet ? 1.25 : 0.85 };
  head.small = head.size * (wet ? 0.6 : 0.8);
  let chips = weatherChips(c, faction, who);
  // A short spina (Figure 8) has no room beside the word: what's next becomes chips.
  if (textWidth(word, head.size) * 1.3 + textWidth(`  ${head.next}`, head.small) + 2.5 > areas[0].x1 - areas[0].x0) {
    chips = [...weatherNext(c).map((n) => [n, "What may change next", "next"]), ...chips];
    head.next = "";
  }
  // The headline takes the first infield; chips fill what's left there, then the next spina's.
  // Smaller chips when they don't all fit.
  const layout = (size) => {
    const plan = areas.map((_, i) => ({ head: i ? null : head, lines: [] }));
    let rest = chips;
    areas.forEach((a, i) => {
      const room = a.y1 - a.y0 - (plan[i].head ? head.size + 0.35 : 0) - 0.2;
      const lines = wrap(rest, size, size * 0.4, 0.3, a.x1 - a.x0 - 0.6);
      const fit = Math.max(Math.floor(room / (size * 1.4)), 0);
      plan[i].lines = lines.slice(0, fit);
      rest = lines.slice(fit).flat().map((l) => l.chip);
    });
    return { plan, size, left: rest.length };
  };
  const { plan, size } = [0.8, 0.7, 0.6, 0.5].map(layout).find((l) => !l.left) ?? layout(0.5);
  const gap = 0.3, lh = size * 1.4;
  const headWidth = textWidth(word, head.size) * 1.3 + (head.next ? textWidth(`  ${head.next}`, head.small) : 0);
  const icon = head.size * 1.6;

  areas.forEach((a, i) => {
    const p = plan[i];
    if (!p.head && !p.lines.length) return;
    const height = (p.head ? head.size + 0.35 : 0) + p.lines.length * lh + 0.2;
    const cx = (a.x0 + a.x1) / 2;
    const top = wet ? (a.y0 + a.y1 - height) / 2 : a.y0;
    const width = wet ? a.x1 - a.x0 : Math.min(headWidth + icon + 1.2, a.x1 - a.x0);
    g.append(svgEl("rect", { class: "panel", x: cx - width / 2, y: top, width, height, rx: 0.45 }));
    let y = top + 0.15;
    if (p.head) {
      const start = cx - (icon + headWidth) / 2;
      const line = svgEl("text", { class: "head", x: start + icon, y: y + head.size * 0.5 + 0.1, "font-size": head.size, "text-anchor": "start" });
      line.append(svgEl("tspan", { class: "word" }, word));
      if (head.next) line.append(svgEl("tspan", { class: "next", "font-size": head.small }, `  ${head.next}`));
      g.append(line, skyIcon(sky, start + icon * 0.4, y + head.size * 0.45, head.size * 0.5));
      y += head.size + 0.35;
    }
    for (const line of p.lines) {
      const total = line.reduce((s, l) => s + l.w, 0) + gap * (line.length - 1);
      let x = cx - total / 2;
      for (const { chip: [label, title, kind], w } of line) {
        const chip = svgEl("g", { class: `chip ${kind}` });
        chip.append(svgEl("title", {}, title), svgEl("rect", { x, y, width: w, height: lh - 0.14, rx: (lh - 0.14) / 2 }),
          svgEl("text", { x: x + w / 2, y: y + (lh - 0.14) / 2, "font-size": size }, label));
        g.append(chip);
        x += w + gap;
      }
      y += lh;
    }
  });
  const markers = svg.querySelector(".lap-markers");
  markers ? svg.insertBefore(g, markers) : svg.append(g);
}

/// Phones: one scrolling line over the board, as the spina is too small to read there.
export function skyStrip(wrap, c, faction, who) {
  let strip = wrap.querySelector("#sky-strip");
  if (!c?.weather) return strip?.remove();
  if (!strip) {
    strip = Object.assign(document.createElement("div"), { id: "sky-strip" });
    strip.dataset.conditions = "";
    wrap.prepend(strip);
  }
  strip.className = `sky-${c.weather}`;
  const chips = weatherChips(c, faction, who).map(([label, title, kind]) => `<span class="chip ${kind}" title="${esc(title)}">${esc(label)}</span>`);
  const next = weatherNext(c).map((n) => `<span class="next">${esc(n)}</span>`);
  strip.innerHTML = `<b class="word">${(SKY[c.weather] ?? [c.weather])[0]}</b>${chips.join("")}${next.join("")}`;
}

const SEEN = "circvs.sky";
const shown = new Map();

/// The weather each race was last announced with, so a reload doesn't repeat a banner.
function announced(race, sky) {
  let stored = {};
  try { stored = JSON.parse(localStorage.getItem(SEEN) ?? "{}"); } catch { stored = {}; }
  const was = shown.get(race) ?? stored[race];
  shown.set(race, sky);
  if (race && !race.startsWith("demo")) {
    delete stored[race];
    localStorage.setItem(SEEN, JSON.stringify(Object.fromEntries([...Object.entries(stored), [race, sky]].slice(-50))));
  }
  return was;
}

function bannerLines(c, sky, faction, who) {
  if (sky === "clear") return ["Teams are back to full speed and corner strain rolls to dry.", "Lane changes no longer skid."];
  const mud = sky === "mud" ? 1 : 0;
  const out = [mud ? `Every team <b>2 slower</b>, and every corner <b>3 slower</b>: the board shows the new safe speeds.` : "Every team <b>1 slower</b>.",
    `Corner strain rolls rougher: ${ALL_STRAIN(mud)}.`,
    `Lane changes may skid one lane further: ${ALL_SKID}.`];
  if (c.noDust) out.push("<b>No dust</b> can be thrown while it rains.");
  if (c.slowFoot) out.push("Drivers on foot or dragged cover a third of the hits, not half.");
  const t = faction && c.chariots?.[faction];
  if (t) out.push(`<b>${esc(who || "This chariot")}:</b> strain +${t.weather}, ${t.skid?.length ? `skid on a ${range(t.skid)}` : "no skid"}.`);
  const next = weatherNext(c);
  if (next.length) out.push(`${next.join(" · ")}.`);
  return out;
}

/// The race starts wet, or the sky changes: a banner over the board until a click, a key, or the timeout.
/// Once per race and weather in this browser, so a reload doesn't bring it back.
export function weatherBanner(wrap, race, c, faction, who) {
  const sky = ({ rain: "rain", mud: "mud", clear: "clear", unsettled: "clear" })[c?.weather];
  if (!sky || !wrap) return;
  const was = announced(race, sky);
  if (was === sky || (sky === "clear" && !["rain", "mud"].includes(was))) return;
  wrap.querySelector(".sky-banner")?.remove();
  const b = document.createElement("div");
  b.className = `sky-banner sky-${sky}${lowMotion() ? " still" : ""}`;
  b.setAttribute("role", "status");
  const word = sky === "clear" ? "The rain stops" : sky === "mud" ? "Mud" : "Rain";
  b.innerHTML = `<div class="sky-title">${word}</div><ul>${bannerLines(c, sky, faction, who).map((l) => `<li>${l}</li>`).join("")}</ul>
    <p class="hint">${sky === "clear" ? "" : "Shown on the spina all race; click it for more. "}Click or press any key to close.</p>`;
  wrap.append(b);
  const close = () => {
    b.remove();
    clearTimeout(timer);
    document.removeEventListener("pointerdown", close, true);
    document.removeEventListener("keydown", close, true);
  };
  const timer = setTimeout(close, (site.weatherBanner ?? 10) * 1000);
  document.addEventListener("pointerdown", close, true);
  document.addEventListener("keydown", close, true);
}
