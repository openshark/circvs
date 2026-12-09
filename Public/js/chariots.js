import { shapeCenter } from "./track.js";

const SVG = "http://www.w3.org/2000/svg";

function el(name, attrs = {}, text) {
  const node = document.createElementNS(SVG, name);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  if (text !== undefined) node.textContent = text;
  return node;
}

export function drawChariots(svg, track, entrants) {
  svg.querySelector(".chariots")?.remove();
  const layer = el("g", { class: "chariots" });
  for (const e of entrants) {
    if (e.status === "flipped") continue;
    const [cx, cy] = shapeCenter(track.squares[e.car].shape);
    const [tx, ty] = shapeCenter(track.squares[e.team].shape);
    const g = el("g", { class: `chariot faction-${e.faction}` });
    g.append(el("title", {}, `${e.faction} · ${e.owner}`));
    g.append(el("line", { x1: cx, y1: cy, x2: tx, y2: ty, class: "harness" }));
    g.append(el("rect", { x: tx - 0.35, y: ty - 0.3, width: 0.7, height: 0.6, rx: 0.12, class: "team" }));
    g.append(el("circle", { cx, cy, r: 0.32, class: "car" }));
    layer.append(g);
  }
  svg.append(layer);
}

// 3.7: eggs at the start/finish end of the spina, dolphins at the far end.
export function drawLapMarkers(svg, track, markers) {
  svg.querySelector(".lap-markers")?.remove();
  const rect = track.spina.find((s) => s.rect)?.rect;
  if (!rect) return;
  const layer = el("g", { class: "lap-markers" });
  const y = rect.origin.y + rect.height / 2;
  const row = (count, x0, dir, cls) => {
    for (let i = 0; i < count; i++) {
      layer.append(el("ellipse", { cx: x0 + dir * i * 0.9, cy: y, rx: 0.28, ry: 0.38, class: cls }));
    }
  };
  row(markers.eggs, rect.origin.x + 1, 1, "egg");
  row(markers.dolphins, rect.origin.x + rect.width - 1, -1, "dolphin");
  svg.append(layer);
}

const signed = (n) => `${n >= 0 ? "+" : ""}${n}`;

/// Same value, same tint, so modifier and CDM compare at a glance.
export const modifierTag = (n) => `<span class="mv mv-${n < 0 ? "neg" : Math.min(n, 2)}">${signed(n)}</span>`;

/// full → worn (half or more left) → bad → dead, for colour coding.
export function health(left, full) {
  if (left <= 0) return "dead";
  if (left >= full) return "full";
  return left / full >= 0.5 ? "worn" : "bad";
}

export const tag = (value, left, full, title = "") =>
  `<span class="hp-${health(left, full)}"${title ? ` title="${title}"` : ""}>${value}</span>`;

export function horsesCell(team) {
  return team.horses.map((h, i) => {
    const left = Math.max(h.speed - h.damage, 0);
    return tag(left, left, h.speed, `Horse ${i + 1}: ${left} of ${h.speed}`);
  }).join(" ");
}

export function wheelsCell(car) {
  const wheel = (d, side) => tag(d, 10 - d, 10, `${side} wheel: ${d} damage of 10`);
  return `${wheel(car.leftWheelDamage, "Left")}/${wheel(car.rightWheelDamage, "Right")}`;
}

export const enduranceCell = (team) =>
  tag(team.endurance, team.endurance, team.startingEndurance, `of ${team.startingEndurance}`);

/// Modifier, then one pip per hit box: filled left, hollow taken.
export function driverCell(d) {
  const left = Math.max(d.hits - d.hitsTaken, 0);
  return `${modifierTag(d.modifier)} <span class="pips hp-${health(left, d.hits)}" title="${left} of ${d.hits} hits left">${"●".repeat(left)}${"○".repeat(d.hits - left)}</span>`;
}

export const CAR_LETTER = { light: "L", normal: "N", heavy: "H" };

// Ln, CDM, Spd, End, Whl.
const NUMERIC = new Set([0, 3, 6, 7, 8]);

export function renderRoster(table, entrants) {
  const rows = [...entrants].sort((a, b) => a.lane - b.lane).map((e) => {
    const c = e.chariot;
    const out = e.status === "flipped";
    const cdm = c ? modifierTag(c.driver.currentModifier) : "–";
    const cells = [
      `<span title="Currently in lane ${e.lane}">${e.lane}</span>`,
      `<span class="swatch" title="${e.faction}"></span>${e.owner}`,
      c ? driverCell(c.driver) : "–",
      cdm,
      c ? `<span class="car-type car-${c.car.type}" title="${c.car.type}">${CAR_LETTER[c.car.type]}</span>` : "–",
      c ? horsesCell(c.team) : "–",
      c ? Math.max(c.team.horses.reduce((t, h) => t + Math.max(h.speed - h.damage, 0), 0) - (c.team.fatigue ?? 0), 0) : "–",
      c ? enduranceCell(c.team) : "–",
      c ? wheelsCell(c.car) : "–",
      out ? "out" : "",
    ];
    return `<tr class="faction-${e.faction} ${out ? "out" : ""}">${cells.map((v, i) =>
      `<td${NUMERIC.has(i) ? ' class="num"' : ""}>${v}</td>`).join("")}</tr>`;
  });
  table.innerHTML = `<thead><tr><th class="num" title="Current lane">Ln</th><th>Player</th><th title="Driver modifier, then hit boxes">Driver</th>
    <th class="num" title="Current driver modifier">CDM</th><th title="Car: light, normal, heavy">Car</th>
    <th>Horses</th><th class="num" title="Team speed">Spd</th><th class="num" title="Endurance left">End</th>
    <th class="num" title="Wheel damage left / right">Whl</th><th></th></tr></thead><tbody>${rows.join("")}</tbody>`;
}
