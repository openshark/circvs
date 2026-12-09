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

export function renderRoster(table, entrants) {
  const rows = [...entrants].sort((a, b) => a.lane - b.lane).map((e) => {
    const c = e.chariot;
    const cells = [
      e.lane, e.faction, e.owner,
      c ? `${c.driver.modifier >= 0 ? "+" : ""}${c.driver.modifier} / ${c.driver.hits}` : "–",
      c ? c.car.type : "–",
      c ? c.team.horses.map((h) => h.speed).join(" ") : "–",
      c ? c.team.horses.reduce((t, h) => t + h.speed, 0) : "–",
      c ? `${c.team.endurance} / ${c.team.startingEndurance}` : "–",
    ];
    return `<tr class="faction-${e.faction}">${cells.map((v, i) =>
      i === 1 ? `<td><span class="swatch"></span>${v}</td>` : `<td>${v}</td>`).join("")}</tr>`;
  });
  table.innerHTML = `<thead><tr><th>Lane</th><th>Faction</th><th>Player</th><th>Driver mod / hits</th>
    <th>Car</th><th>Horses</th><th>Team speed</th><th>Endurance</th></tr></thead><tbody>${rows.join("")}</tbody>`;
}
