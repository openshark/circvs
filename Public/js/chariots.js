import { shapeCenter } from "./track.js";
import * as figures from "./counters.js";
import * as chits from "./chits.js";
import { settings } from "./settings.js";
import { brief } from "./events.js";
import { badge } from "./emblems.js";
import { health } from "./health.js";
import { raceLogo } from "./logos.js";
import { teamName, teamTheme, themeOf } from "./botcard.js";
import { speedDetail } from "./speedtip.js";
import { presenceSlot, fillPresence } from "./presence.js";
import { whoText } from "./names.js";
import { strainTerms, roughStrain, skidText } from "./conditions.js";

const SVG = "http://www.w3.org/2000/svg";
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const art = () => (settings.counterStyle === "chits" ? chits : figures);
const boxes = (car, left) => (left ? car.leftBoxes : car.rightBoxes) ?? 10;
const BLADES = { regular: "scythe blades", long: "long scythe blades" };
const blades = (car) => [["left", car.leftBlades], ["right", car.rightBlades]].filter(([, b]) => b).map(([s, b]) => `${BLADES[b]} ${s}`);

function el(name, attrs = {}, text) {
  const node = document.createElementNS(SVG, name);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  if (text !== undefined) node.textContent = text;
  return node;
}

function details(e) {
  const { team, car, driver } = e.stats;
  const left = (h) => Math.max(h.speed - h.damage, 0);
  return [
    `${e.stats.name ? `${e.stats.name} · ` : ""}${e.faction} · ${e.ownerName ?? e.owner}${themeOf(e.owner) ? ` · ${themeOf(e.owner).title}` : ""}`,
    `Endurance ${team.endurance} of ${team.startingEndurance}${team.fatigue ? `, ${team.fatigue} tired` : ""}`,
    `Driver ${driver.hits - driver.hitsTaken} of ${driver.hits} hits left, modifier ${driver.modifier}, CDM ${driver.currentModifier}`,
    `Horses ${team.horses.map((h) => `${left(h)}/${h.speed}`).join(" ")}`,
    `Car ${car.type}, wheel damage ${car.leftWheelDamage} of ${boxes(car, true)} left, ${car.rightWheelDamage} of ${boxes(car, false)} right${blades(car).length ? `, ${blades(car).join(", ")}` : ""}`,
    `Whip: ${WHIP_MARK[whipKind(driver)].label.toLowerCase()}`,
    ...(driver.arms ? [`Arms: ${[driver.arms.dust && "dust", driver.arms.knife && "knife", driver.arms.spear && "spear", driver.arms.smallKnife && "small knife"].filter(Boolean).join(", ") || "none"}`] : []),
    ...(driver.daze?.blindSpeed != null ? [`Blinded: Turn Speed held at ${driver.daze.blindSpeed}`] : []),
    ...(roughStrain(e.faction) ? [`Corner strain roll: 3 dice ${strainTerms(e.faction)}`] : []),
    ...(skidText(e.faction) ? [`Lane change: ${skidText(e.faction)}`] : []),
    `Lap ${lapOf(e)} of 3`,
  ].join("\n");
}

function counter(markup, x, y, rotate, cls, square) {
  const g = el("g", { transform: `translate(${x} ${y}) rotate(${rotate})`, class: cls });
  // Clicks on a counter count as clicks on its square, for the move plotter.
  if (square != null) g.dataset.id = square;
  g.innerHTML = markup;
  return g;
}

/// 9.3.1.1, 9.4.1, 9.4.3, 9.6.3: combat effects waiting on the chariot's next move.
export function nextTags(next) {
  if (!next) return [];
  return [
    next.forcedBoost && { cls: "forced", text: `+${next.forcedBoost} MF`, title: `Must take +${next.forcedBoost} MF next move (lashed)` },
    next.optionalBoost && { cls: "optional", text: `+${next.optionalBoost} MF?`, title: `May take +${next.optionalBoost} MF next move (lashed)` },
    next.speedLoss && { cls: "loss", text: `−${next.speedLoss} spd`, title: `${next.speedLoss} less speed next move` },
  ].filter(Boolean);
}

/// Team speed and maximum Turn Speed, term by term (6.1.2, 8.4.3).
export function speedBreakdown(stats) {
  const { team, driver } = stats;
  const lines = team.horses.map((h, i) => [`Horse ${i + 1}`, `${h.speed}${h.damage ? ` − ${h.damage} injured = ${Math.max(h.speed - h.damage, 0)}` : ""}`]);
  const horses = team.horses.reduce((t, h) => t + Math.max(h.speed - h.damage, 0), 0);
  const tired = team.fatigue ?? 0;
  const wet = team.weather ?? 0;
  const speed = Math.max(horses - tired - wet, 0);
  const mod = driver.currentModifier ?? driver.modifier;
  const max = Math.max(speed + mod, 0);
  if (tired || wet) lines.push(["Horses total", horses, "sum"]);
  if (tired) lines.push(["Tired (endurance gone)", `−${tired}`]);
  if (wet) lines.push([wet > 1 ? "Mud" : "Rain", `−${wet}`]);
  lines.push(["Team speed", speed, "sum"], ["Driver modifier", signed(mod)], ["Maximum Turn Speed", max, "sum"]);
  return { speed, max, lines, title: lines.map(([k, v]) => `${k}: ${v}`).join("\n") };
}

/// What a counter shows, from the chariot's stats (counters.js, chits.js).
export function lookOf({ team, car, driver }) {
  const cut = team.cutLoose ?? [];
  const left = [...team.horses];
  const horses = [0, 1, 2, 3].map((place) => (cut.includes(place) ? null : left.shift() ?? null));
  const start = team.horses.reduce((t, h) => t + h.speed, 0) + (team.cutSpeed ?? 0);
  const { speed } = speedBreakdown({ team, driver });
  return {
    type: car.type,
    wheels: [true, false].map((l) => ({ boxes: boxes(car, l), left: boxes(car, l) - (l ? car.leftWheelDamage : car.rightWheelDamage), blades: l ? car.leftBlades : car.rightBlades })),
    hits: Math.min(driver.hitsTaken, driver.hits), hitBoxes: driver.hits,
    modifier: driver.currentModifier, weakened: driver.currentModifier < driver.modifier, whip: driver.hasWhip,
    horses, speed, reduced: speed < start,
    // Endurance can end a few points below zero.
    stamina: Math.max(team.endurance, 0) / team.startingEndurance,
    // Cut points fall between the Performance Chart's three speed columns.
    quality: start >= 20 ? "fast" : start >= 17 ? "average" : "slow",
  };
}

// 10.1: six half laps, so a lap is two corners entered.
const lapOf = (c) => Math.min(Math.floor((c.cornersEntered ?? 0) / 2) + 1, 3);

export function drawChariots(svg, track, entrants) {
  svg.querySelector(".chariots")?.remove();
  const layer = el("g", { class: "chariots" });
  // The turn glow spills into the next lanes, so it lies under every chariot, not only its own.
  const under = el("g");
  layer.append(under);
  for (const e of entrants) {
    if (e.status === "runaway") {
      layer.append(runaway(track, e, under));
      continue;
    }
    if (e.status === "finished") {
      const parked = finishBay(track, e, entrants);
      if (parked) layer.append(finisher(e, ...parked));
      continue;
    }
    if (e.status !== "racing") continue;
    const [cx, cy] = shapeCenter(track.squares[e.car].shape);
    const [tx, ty] = shapeCenter(track.squares[e.team].shape);
    const g = el("g", { class: `chariot faction-${e.faction}${e.active ? " active" : ""}` });
    g.append(el("title", {}, details(e)));
    const heading = (Math.atan2(ty - cy, tx - cx) * 180) / Math.PI;
    const look = lookOf(e.stats);
    const halo = haloFor(e, [cx, cy], [tx, ty], heading);
    if (halo) (e.clash ? g : under).append(halo);
    g.append(counter(art().car(e.faction, look, heading), cx, cy, heading, "car", e.car), counter(art().team(look, heading), tx, ty, heading, "team", e.team));
    const done = lapOf(e) - 1;
    if (done) {
      const [lx, ly] = [(cx + tx) / 2, (cy + ty) / 2 + 0.5];
      const laps = el("g", { class: "laps-done" });
      for (let k = 0; k < done; k++) laps.append(el("circle", { cx: lx + (k - (done - 1) / 2) * 0.24, cy: ly, r: 0.08 }));
      g.append(laps);
    }
    // Behind the car, in the chariot's own lane, so the marker can't be read as the lane beside it.
    const len = Math.hypot(tx - cx, ty - cy) || 1;
    const marker = el("g", { class: "marker", transform: `translate(${cx - (tx - cx) / len * 0.9} ${cy - (ty - cy) / len * 0.9})` });
    const scaled = el("g", { class: "marker-scale" });
    scaled.innerHTML = badge(e.faction);
    marker.append(scaled);
    g.append(marker);
    const tags = nextTags(e.next);
    if (tags.length) {
      const text = tags.map((t) => t.text).join(" ");
      const w = 0.2 * text.length + 0.25;
      const [bx, by] = [(cx + tx) / 2, (cy + ty) / 2 - 0.62];
      const tag = el("g", { class: `next-tag ${tags[0].cls}` });
      tag.append(el("rect", { x: bx - w / 2, y: by - 0.19, width: w, height: 0.38, rx: 0.1 }), el("text", { x: bx, y: by + 0.1 }, text));
      g.append(tag);
    }
    layer.append(g);
  }
  svg.append(layer);
}

/// The halo under a chariot: both sides of an attack being settled (`e.clash` is "attacker" or "defender"),
/// otherwise whose turn it is.
function haloFor(e, car, team, heading) {
  if (e.clash) return haloShape(car, team, heading, { class: `clash-halo ${e.clash}` });
  return e.active ? turnHalo(car, team, heading) : null;
}

const TURN_PULSE_MS = 1600;

/// Whose turn it is: a wide amber glow and a bright ring under the car and team, pulsing together (steady when motion is low).
function turnHalo(car, team, heading) {
  const g = el("g", { class: "turn-halo" });
  // Every redraw builds a new halo: tie the pulse to the clock, or it restarts at its faintest each time.
  g.style.animationDuration = `${TURN_PULSE_MS}ms`;
  g.style.animationDelay = `${-(performance.now() % TURN_PULSE_MS)}ms`;
  g.append(haloShape(car, team, heading, { class: "glow" }, 0.12), haloShape(car, team, heading, { class: "ring" }));
  return g;
}

function haloShape([cx, cy], [tx, ty], heading, attrs, grow = 0) {
  const [mx, my] = [(cx + tx) / 2, (cy + ty) / 2];
  const w = Math.hypot(tx - cx, ty - cy) + 1 + 2 * grow, h = 0.92 + 2 * grow;
  return el("rect", { ...attrs, x: mx - w / 2, y: my - h / 2, width: w, height: h, rx: h / 2,
    transform: `rotate(${heading} ${mx} ${my})` });
}

/// Marks both chariots of `attack` (or none) on `chariots`, for drawChariots.
export function markClash(chariots, attack) {
  for (const c of chariots) c.clash = c.faction === attack?.defender ? "defender" : c.faction === attack?.attacker ? "attacker" : null;
  return chariots;
}

/// Finishers park in their lane straight on past the finish line, not round the corner; a later finisher in the same lane queues behind.
function finishBay(track, e, entrants) {
  const lane = track.squares[e.team]?.lane;
  const straight = track.squares.filter((s) => s.segment === track.finishSegment && s.lane === lane).sort((a, b) => a.index - b.index);
  if (straight.length < 2) return null;
  const [px, py] = shapeCenter(straight.at(-2).shape), [lx, ly] = shapeCenter(straight.at(-1).shape);
  const len = Math.hypot(lx - px, ly - py) || 1;
  const [dx, dy] = [(lx - px) / len, (ly - py) / len];
  const ahead = entrants.filter((o) => o.status === "finished" && o.faction !== e.faction && track.squares[o.team]?.lane === lane
    && ((o.place ?? 99) - (e.place ?? 99) || o.faction.localeCompare(e.faction)) < 0).length;
  const at = (k) => [lx + dx * (k + ahead * 3.6), ly + dy * (k + ahead * 3.6)];
  return [at(1), at(2), at(3.1), (Math.atan2(dy, dx) * 180) / Math.PI];
}

function finisher(e, [cx, cy], [tx, ty], [px, py], heading) {
  const g = el("g", { class: `chariot finisher faction-${e.faction}` });
  const left = e.finishRemaining ?? 0;
  g.append(el("title", {}, `${whoText(e.faction)} finished${e.place ? `, ${ordinal(e.place)}` : ""} with ${left} MF left`));
  const [mx, my] = [(cx + tx) / 2, (cy + ty) / 2];
  const w = Math.hypot(tx - cx, ty - cy) + 1.1;
  g.append(el("rect", { class: "finish-glow", x: mx - w / 2, y: my - 0.5, width: w, height: 1, rx: 0.3,
    transform: `rotate(${heading} ${mx} ${my})` }));
  const look = lookOf(e.stats);
  g.append(counter(art().car(e.faction, look, heading), cx, cy, heading, "car"), counter(art().team(look, heading), tx, ty, heading, "team"));
  const mf = el("g", { class: "finish-mf" });
  const text = `${left} MF`, pill = 0.26 * text.length + 0.3;
  mf.append(el("rect", { x: px - pill / 2, y: py - 0.32, width: pill, height: 0.64, rx: 0.32 }), el("text", { x: px, y: py }, text));
  g.append(mf);
  return g;
}

/// 15, 16: the team alone, with its driver's badge in the square behind while he is dragged; 16.7: the empty car there too.
function runaway(track, e, under) {
  const [tx, ty] = shapeCenter(track.squares[e.team].shape);
  const behind = track.squares[e.team].previous ?? e.team;
  const [cx, cy] = shapeCenter(track.squares[e.dragging ? e.car : behind].shape);
  const heading = (Math.atan2(ty - cy, tx - cx) * 180) / Math.PI;
  const g = el("g", { class: `chariot runaway faction-${e.faction}${e.active ? " active" : ""}` });
  const what = e.emptyCar ? `, pulling its empty car${e.dragging ? " with the driver tangled on it" : ""}` : e.dragging ? ", dragging its driver" : "";
  g.append(el("title", {}, `${whoText(e.faction)} runaway team${what} · ${e.ownerName ?? e.owner}`));
  const halo = haloFor(e, [cx, cy], [tx, ty], heading);
  if (halo) (e.clash ? g : under).append(halo);
  if (e.emptyCar) g.append(counter(art().car(e.faction, lookOf(e.stats), heading), cx, cy, heading, "car", e.car));
  g.append(counter(art().team({ horses: lookOf(e.stats).horses }, heading), tx, ty, heading, "team", e.team));
  if (e.dragging) {
    const driver = el("g", { class: "dragged", transform: `translate(${cx} ${cy})` });
    driver.dataset.id = e.car;
    driver.innerHTML = badge(e.faction);
    g.append(driver);
  }
  return g;
}

/// 12: flipped cars left on the track, under the chariots; 17: drivers on foot.
export function drawWrecks(svg, track, wrecks = [], drivers = [], chariots = []) {
  svg.querySelector(".wrecks")?.remove();
  const layer = el("g", { class: "wrecks" });
  for (const d of drivers) {
    const [x, y] = shapeCenter(track.squares[d.square].shape);
    const g = el("g", { class: `on-foot faction-${d.faction}`, transform: `translate(${x} ${y})` });
    g.dataset.id = d.square;
    g.innerHTML = badge(d.faction);
    g.prepend(el("title", {}, `${whoText(d.faction)}'s driver on foot, running for cover; a chariot that runs him down loses a die of MFs`));
    layer.append(g);
  }
  for (const w of wrecks) {
    const [x, y] = shapeCenter(track.squares[w.square].shape);
    if (w.carcass) {
      const g = counter(figures.carcass(), x, y, 20, "chariot carcass", w.square);
      g.prepend(el("title", {}, "A dead horse: jumped like a wreck at −1"));
      layer.append(g);
      continue;
    }
    const type = chariots.find((c) => c.faction === w.faction)?.stats.car.type;
    const g = counter(art().car(w.faction, { type }, 35), x, y, 35, `chariot wreck faction-${w.faction}`, w.square);
    g.prepend(el("title", {}, `${whoText(w.faction)} wreck: a chariot crossing it pays a die of endurance and rolls on the wreck chart`));
    layer.append(g);
  }
  const above = svg.querySelector(".chariots");
  above ? svg.insertBefore(layer, above) : svg.append(layer);
}

/// A declared attack waiting on the defence: attacker's car to the struck counter, labelled ram or lash.
export function drawCombat(svg, track, attack, chariots) {
  svg.querySelector(".combat")?.remove();
  if (!attack) return;
  const by = chariots.find((c) => c.faction === attack.attacker);
  const at = chariots.find((c) => c.faction === attack.defender);
  if (!by || !at) return;
  const [x1, y1] = shapeCenter(track.squares[by.car].shape);
  const [x2, y2] = shapeCenter(track.squares[at[attack.target]].shape);
  const word = attack.involuntary ? "FORCED RAM" : attack.kind.toUpperCase();
  const [mx, my] = [(x1 + x2) / 2, (y1 + y2) / 2];
  const w = 0.22 * word.length + 0.3;
  const layer = el("g", { class: `combat ${attack.kind}` });
  layer.append(
    el("circle", { class: "struck", cx: x2, cy: y2, r: 0.62 }),
    el("line", { class: "strike", x1, y1, x2, y2 }),
    el("rect", { class: "badge", x: mx - w / 2, y: my - 0.22, width: w, height: 0.44, rx: 0.12 }),
    el("text", { class: "badge-text", x: mx, y: my + 0.11 }, word),
  );
  svg.append(layer);
}

// 24-unit icons: ram is two arrows colliding, lash a whip with a handle.
const ATTACK_ICON = {
  ram: [["path", { d: "M2.5 12h7M6.5 8l4 4-4 4M21.5 12h-7M17.5 8l-4 4 4 4", class: "stroke" }]],
  lash: [["path", { d: "M4 20l5-5", class: "stroke handle" }],
    ["path", { d: "M9 15c3-3 1-7 4-9s6 1 4 4-6 2-4 6 5 3 6 2", class: "stroke thin" }]],
};

/// This turn so far: each chariot's path in its colour, its Turn Speed on the square it started from, and a badge for each attack.
export function drawHistory(svg, track, trails = [], clashes = [], speeds = []) {
  svg.querySelector(".history")?.remove();
  const layer = el("g", { class: "history" });
  const centre = (id) => shapeCenter(track.squares[id].shape);
  for (const t of trails) {
    const points = t.squares.map(centre);
    const g = el("g", { class: `trail faction-${t.faction}` });
    g.append(el("polyline", { points: points.map((p) => p.join(",")).join(" ") }));
    for (const [x, y] of points.slice(0, -1)) g.append(el("circle", { cx: x, cy: y, r: 0.1 }));
    layer.append(g);
  }
  for (const d of speeds) {
    const [x, y] = centre(d.square);
    const g = el("g", { class: `declared faction-${d.faction}` });
    g.append(el("title", {}, `${whoText(d.faction)} wrote Turn Speed ${d.speed}`),
      el("rect", { x: x - 0.3, y: y - 0.2, width: 0.6, height: 0.4, rx: 0.12 }), el("text", { x, y }, String(d.speed)));
    layer.append(g);
  }
  for (const c of clashes) {
    const [x1, y1] = centre(c.from), [x2, y2] = centre(c.at);
    const [mx, my] = [(x1 + x2) / 2, (y1 + y2) / 2];
    const g = el("g", { class: `clash ${c.kind}${c.involuntary ? " forced" : ""}` });
    const icon = el("g", { transform: `translate(${mx - 0.19} ${my - 0.19}) scale(${0.38 / 24})` });
    for (const [tag, attrs] of ATTACK_ICON[c.kind]) icon.append(el(tag, attrs));
    const head = `${c.attacker} ${c.involuntary ? "was forced to ram" : c.kind === "lash" ? "lashed" : "rammed"} ${c.defender}`;
    const lines = (c.outcome ?? []).map(brief).filter(Boolean);
    g.append(el("title", {}, [head, ...lines].join("\n")),
      el("line", { x1, y1, x2, y2 }), el("circle", { class: "badge", cx: mx, cy: my, r: 0.27 }), icon);
    layer.append(g);
  }
  const chariots = svg.querySelector(".chariots");
  chariots ? svg.insertBefore(layer, chariots) : svg.append(layer);
}

// 3.7: eggs at the start/finish end of the spina, dolphins at the far end, by turn 1, where
// they come down (10.1). On a track with two spinas (Figure 8) that end is on the second one.
export function drawLapMarkers(svg, track, markers) {
  svg.querySelector(".lap-markers")?.remove();
  const rects = track.spina.filter((s) => s.rect).map((s) => s.rect);
  if (!rects.length) return;
  const [home, far] = [rects[0], rects.at(-1)];
  const layer = el("g", { class: "lap-markers" });
  const row = (count, rect, x0, dir, draw, cls) => {
    const y = rect.origin.y + rect.height / 2;
    for (let i = 0; i < count; i++) layer.append(counter(draw(), x0 + dir * i * 0.9, y, 0, cls));
  };
  row(markers.eggs, home, home.origin.x + 1, 1, art().egg, "egg");
  row(markers.dolphins, far, far.origin.x + far.width - 1, -1, art().dolphin, "dolphin");
  svg.append(layer);
}

const signed = (n) => `${n >= 0 ? "+" : ""}${n}`;

/// Same value, same tint, so modifier and CDM compare at a glance.

export const tag = (value, left, full, title = "") =>
  `<span class="hp-${health(left, full)}"${title ? ` title="${title}"` : ""}>${value}</span>`;

export function horsesCell(team) {
  return team.horses.map((h, i) => {
    const left = Math.max(h.speed - h.damage, 0);
    return tag(left, left, h.speed, `Horse ${i + 1}: ${left} of ${h.speed}`);
  }).join(" ");
}

export function wheelsCell(car) {
  const wheel = (d, left) => tag(d, boxes(car, left) - d, boxes(car, left), `${left ? "Left" : "Right"} wheel: ${d} damage of ${boxes(car, left)}`);
  return `${wheel(car.leftWheelDamage, true)}/${wheel(car.rightWheelDamage, false)}`;
}

export const enduranceCell = (team) =>
  tag(team.endurance, team.endurance, team.startingEndurance, `of ${team.startingEndurance}`);

/// Whip mark, then the modifier, then one pip per hit box: filled left, hollow taken.
const WHIP_HANDLE = `<path class="handle" d="M2.5 13.5 L5.5 10"/>`;
const WHIP_MARK = {
  none: { label: "No whip", title: "No whip: none at the start, or lost in the race. Can't whip the team for speed or lash a rival.",
    svg: `<path class="lash" d="M3 13 L7 8 C9 5 12 4 13 6 C14 8 11 9 10 7"/><path class="slash" d="M2.5 2.5 L13.5 13.5"/>` },
  regular: { label: "Whip", title: "Whip: can whip the team for speed and lash a rival.",
    svg: `${WHIP_HANDLE}<path class="lash" d="M5.5 10 L7 8 C9 5 12 4 13 6 C14 8 11 9 10 7"/>` },
  long: { label: "Long whip", title: "Long whip: as a whip, and a lash at a driver reads two columns further right on the lash chart.",
    svg: `${WHIP_HANDLE}<path class="lash" d="M5.5 10 C7 7 9 2.5 12.5 2 C15 1.8 15 5.5 13 6.5 C11 7.5 9.5 6 10.5 4.5"/>` },
};
export const whipKind = (d) => (!d.hasWhip ? "none" : d.longWhip ? "long" : "regular");
export function whipMark(d) {
  const kind = whipKind(d);
  const { label, title, svg } = WHIP_MARK[kind];
  return `<span class="whip-mark whip-${kind}" role="img" aria-label="${label}" title="${title}"><svg viewBox="0 0 16 16" aria-hidden="true">${svg}</svg></span>`;
}

export function driverCell(d) {
  const left = Math.max(d.hits - d.hitsTaken, 0);
  const now = d.currentModifier ?? d.modifier;
  const shift = now < d.modifier ? "down" : now > d.modifier ? "up" : "";
  const mod = shift
    ? `<span class="mod-${shift}" title="Driver modifier ${signed(now)} now, ${signed(d.modifier)} at the start">${signed(now)}</span>`
    : `<span class="mod" title="Driver modifier, unchanged">${signed(now)}</span>`;
  return `<span class="whip-slot">${whipMark(d)}</span>${mod} <span class="pips hp-${health(left, d.hits)}" title="${left} of ${d.hits} hits left">${"●".repeat(left)}${"○".repeat(d.hits - left)}</span>`;
}

export const ordinal = (n) => `${n}${["th", "st", "nd", "rd"][n % 100 > 10 && n % 100 < 14 ? 0 : Math.min(n % 10, 4) % 4] ?? "th"}`;

/// A finisher's place, in a laurel wreath's company.
const WREATH = `<svg viewBox="0 0 16 16" aria-hidden="true"><ellipse cx="9.5" cy="13.5" rx="1" ry="2" transform="rotate(40 9.5 13.5)"/><ellipse cx="6.5" cy="13.5" rx="1" ry="2" transform="rotate(-40 6.5 13.5)"/><ellipse cx="12.0" cy="12.0" rx="1" ry="2" transform="rotate(10 12.0 12.0)"/><ellipse cx="4.0" cy="12.0" rx="1" ry="2" transform="rotate(-10 4.0 12.0)"/><ellipse cx="13.5" cy="9.5" rx="1" ry="2" transform="rotate(-20 13.5 9.5)"/><ellipse cx="2.5" cy="9.5" rx="1" ry="2" transform="rotate(20 2.5 9.5)"/><ellipse cx="13.5" cy="6.5" rx="1" ry="2" transform="rotate(-50 13.5 6.5)"/><ellipse cx="2.5" cy="6.5" rx="1" ry="2" transform="rotate(50 2.5 6.5)"/><ellipse cx="12.0" cy="4.0" rx="1" ry="2" transform="rotate(-80 12.0 4.0)"/><ellipse cx="4.0" cy="4.0" rx="1" ry="2" transform="rotate(80 4.0 4.0)"/></svg>`;
const award = (place) => `<span class="award">${WREATH} ${place ? ordinal(place) : "home"}</span>`;

export const CAR_LETTER = { light: "L", normal: "N", heavy: "H" };

// Ln, Draw, Spd, TS, End, Whl.
const NUMERIC = new Set([0, 1, 6, 7, 8, 9]);
/// On a phone each row is a card, which names its own values.
const CARD = [{ label: "Lane" }, { cls: "drawn" }, { cls: "player" }, { cls: "driver", label: "Driver" }, { label: "Car" }, { label: "Horses" }, { label: "Team speed" },
  { label: "Turn Speed" }, { label: "Endurance" }, { label: "Wheels" }, {}];

export function renderRoster(table, entrants) {
  const rows = [...entrants].sort((a, b) => (a.rank ?? a.lane) - (b.rank ?? b.lane)).map((e) => {
    const c = e.chariot;
    const out = e.status !== "racing";
    const cells = [
      `<span title="Currently in lane ${e.lane}">${e.lane}</span>`,
      e.drawn ? `<span class="draw-badge" title="Drawn ${ordinal(e.drawn)} to move this turn">${e.drawn}</span>` : "",
      `<span class="swatch" title="${e.faction}"></span>${raceLogo(e.owner)}${c?.name ? `<span class="chariot-name">${esc(c.name)}</span> ` : ""}${teamName(e.owner, esc(e.ownerName ?? e.owner))}${teamTheme(e.owner)}${presenceSlot(e.owner, !out)}`,
      c ? driverCell(c.driver) : "–",
      c ? `<span class="car-type car-${c.car.type}" title="${c.car.type}">${CAR_LETTER[c.car.type]}</span>` : "–",
      c ? horsesCell(c.team) : "–",
      c ? ((b) => speedDetail(`table ${e.faction}`, b.speed, b))(speedBreakdown(c)) : "–",
      e.written ?? "",
      c ? enduranceCell(c.team) : "–",
      c ? wheelsCell(c.car) : "–",
      e.status === "finished" ? award(e.place) : out ? "out"
        : nextTags(e.next).map((t) => `<span class="next-tag ${t.cls}" title="${t.title}">${t.text}</span>`).join(" "),
    ];
    return `<tr class="faction-${e.faction} ${e.status === "finished" ? "home" : out ? "out" : ""}${e.active ? " active" : ""}">${cells.map((v, i) =>
      `<td class="${NUMERIC.has(i) ? "num" : ""} ${CARD[i].cls ?? ""}"${CARD[i].label ? ` data-label="${CARD[i].label}"` : ""}>${v}</td>`).join("")}</tr>`;
  });
  table.innerHTML = `<thead><tr><th class="num" title="Current lane">Ln</th><th class="num" title="Order drawn to move this turn">Draw</th><th>Player</th><th title="Current driver modifier (red if reduced, green if raised), then hit boxes">Driver</th>
    <th title="Car: light, normal, heavy">Car</th>
    <th>Horses</th><th class="num" title="Team speed">Spd</th><th class="num" title="Turn Speed locked in, shown once the chariot has moved">TS</th><th class="num" title="Endurance left">End</th>
    <th class="num" title="Wheel damage left / right">Whl</th><th></th></tr></thead><tbody>${rows.join("")}</tbody>`;
  fillPresence(table);
}
