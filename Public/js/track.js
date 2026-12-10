const SVG = "http://www.w3.org/2000/svg";

function el(name, attrs = {}, text) {
  const node = document.createElementNS(SVG, name);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  if (text !== undefined) node.textContent = text;
  return node;
}

function polar(c, r, a) {
  return [c.x + r * Math.cos(a), c.y + r * Math.sin(a)];
}

export function shapePath(shape) {
  if (shape.polygon) return `M${shape.polygon.points.map((p) => `${p.x} ${p.y}`).join("L")}Z`;
  if (shape.rect) {
    const { origin: o, width: w, height: h } = shape.rect;
    return `M${o.x} ${o.y}h${w}v${h}h${-w}Z`;
  }
  const { center: c, innerRadius: ri, outerRadius: ro, startAngle: a0, endAngle: a1 } = shape.sector;
  const large = Math.abs(a1 - a0) > Math.PI ? 1 : 0;
  const sweep = a1 > a0 ? 1 : 0;
  const [ox0, oy0] = polar(c, ro, a0);
  const [ox1, oy1] = polar(c, ro, a1);
  if (ri === 0) {
    return `M${c.x} ${c.y}L${ox0} ${oy0}A${ro} ${ro} 0 ${large} ${sweep} ${ox1} ${oy1}Z`;
  }
  const [ix0, iy0] = polar(c, ri, a0);
  const [ix1, iy1] = polar(c, ri, a1);
  return `M${ix0} ${iy0}L${ox0} ${oy0}A${ro} ${ro} 0 ${large} ${sweep} ${ox1} ${oy1}` +
    `L${ix1} ${iy1}A${ri} ${ri} 0 ${large} ${1 - sweep} ${ix0} ${iy0}Z`;
}

export function shapeCenter(shape) {
  if (shape.polygon) {
    const pts = shape.polygon.points;
    return [pts.reduce((t, p) => t + p.x, 0) / pts.length, pts.reduce((t, p) => t + p.y, 0) / pts.length];
  }
  if (shape.rect) {
    const { origin: o, width: w, height: h } = shape.rect;
    return [o.x + w / 2, o.y + h / 2];
  }
  const { center: c, innerRadius: ri, outerRadius: ro, startAngle: a0, endAngle: a1 } = shape.sector;
  return polar(c, (ri + ro) / 2, (a0 + a1) / 2);
}

function bounds(shapes) {
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (const s of shapes) {
    const pts = s.polygon ? s.polygon.points.map((p) => [p.x, p.y]) : s.rect
      ? [[s.rect.origin.x, s.rect.origin.y], [s.rect.origin.x + s.rect.width, s.rect.origin.y + s.rect.height]]
      : [polar(s.sector.center, s.sector.outerRadius, 0), polar(s.sector.center, s.sector.outerRadius, Math.PI),
         polar(s.sector.center, s.sector.outerRadius, Math.PI / 2), polar(s.sector.center, s.sector.outerRadius, -Math.PI / 2)];
    for (const [x, y] of pts) {
      minX = Math.min(minX, x); minY = Math.min(minY, y);
      maxX = Math.max(maxX, x); maxY = Math.max(maxY, y);
    }
  }
  return { minX, minY, maxX, maxY };
}

function seatingPattern() {
  const defs = el("defs");
  const p = el("pattern", { id: "seating", width: 1, height: 0.8, patternUnits: "userSpaceOnUse" });
  p.append(el("rect", { width: 1, height: 0.8, class: "tier" }), el("rect", { y: 0.68, width: 1, height: 0.12, class: "tier-edge" }));
  defs.append(p);
  return defs;
}

/// Turning posts in the rounded ends, an obelisk mid-wall and statues on columns between the lap markers.
function monuments(r) {
  const cy = r.origin.y + r.height / 2, top = r.origin.y + 0.35, bottom = r.origin.y + r.height - 0.35;
  const parts = [];
  for (const x of [r.origin.x - 0.9, r.origin.x + r.width + 0.9]) {
    for (const [dx, dy] of [[-0.35, 0.5], [0.35, 0.5], [0, -0.1]]) {
      parts.push(el("path", { d: `M${x + dx - 0.2} ${cy + dy + 0.6} L${x + dx} ${cy + dy - 0.9} L${x + dx + 0.2} ${cy + dy + 0.6}Z`, class: "monument" }));
    }
  }
  const mid = r.origin.x + r.width / 2;
  parts.push(el("path", { d: `M${mid - 0.25} ${bottom} L${mid - 0.25} ${top + 0.5} L${mid} ${top} L${mid + 0.25} ${top + 0.5} L${mid + 0.25} ${bottom}Z`, class: "monument" }),
    el("rect", { x: mid - 0.5, y: bottom - 0.3, width: 1, height: 0.3, class: "monument-base" }));
  for (const f of [0.27, 0.38, 0.62, 0.73]) {
    const x = r.origin.x + r.width * f;
    parts.push(el("rect", { x: x - 0.1, y: cy - 0.6, width: 0.2, height: 1.6, class: "monument-base" }),
      el("circle", { cx: x, cy: cy - 0.8, r: 0.3, class: "monument" }));
  }
  return parts;
}

export function drawTrack(svg, track) {
  svg.replaceChildren();
  const b = bounds(track.squares.map((s) => s.shape));
  // Extra room on the left for the "Lane N" start labels.
  const pad = 0.3, labelRoom = 2.3;
  svg.setAttribute("viewBox", `${b.minX - pad - labelRoom} ${b.minY - pad} ${b.maxX - b.minX + 2 * pad + labelRoom} ${b.maxY - b.minY + 2 * pad}`);

  const [vx, vy, vw, vh] = svg.getAttribute("viewBox").split(" ").map(Number);
  svg.append(seatingPattern(), el("rect", { x: vx, y: vy, width: vw, height: vh, class: "stands" }));

  const spina = el("g");
  for (const shape of track.spina) spina.append(el("path", { d: shapePath(shape), class: "spina" }));
  const wall = track.spina.find((s) => s.rect)?.rect;
  if (wall) spina.append(...monuments(wall));
  svg.append(spina);

  const squares = el("g", { class: "track-squares" });
  const startBoxes = el("g", { class: "start-boxes" });
  const labels = el("g");
  const startLabels = el("g", { class: "start-labels" });
  for (const sq of track.squares) {
    const cls = ["square", `seg-${sq.segment}`, sq.lane % 2 ? "lane-odd" : "lane-even"];
    if (sq.isStart) cls.push("start");
    const path = el("path", { d: shapePath(sq.shape), class: cls.join(" "), "data-id": sq.id });
    path.append(el("title", {}, `Lane ${sq.lane} · ${sq.segment} ${sq.index + 1}` +
      (sq.safeSpeed ? ` · safe speed ${sq.safeSpeed}` : "")));
    (sq.isStart ? startBoxes : squares).append(path);

    const run = track.squares.filter((o) => o.lane === sq.lane && o.segment === sq.segment);
    if (sq.safeSpeed && (sq.index === 0 || sq.index === run.length - 1)) {
      const [x, y] = shapeCenter(sq.shape);
      labels.append(el("text", { x, y, class: "speed" }, sq.safeSpeed));
    }
  }
  for (const start of track.startPositions) {
    // Left of the rearmost box, which the car covers.
    const [x, y] = shapeCenter(track.squares[start.car].shape);
    startLabels.append(el("text", { x: x - 0.6, y, class: "lane-label" }, `Lane ${start.lane}`));
  }
  svg.append(squares, labels, startBoxes, startLabels);

  const homeStart = track.squares.filter((s) => s.segment === "home" && s.index === 0 && s.shape.rect);
  if (homeStart.length) {
    const ys = homeStart.flatMap((s) => [s.shape.rect.origin.y, s.shape.rect.origin.y + s.shape.rect.height]);
    const x = homeStart[0].shape.rect.origin.x;
    svg.append(el("line", { x1: x, x2: x, y1: Math.min(...ys), y2: Math.max(...ys), class: "start-line" }));
  }

  const finish = track.squares.filter((s) => s.segment === track.finishSegment);
  const last = Math.max(...finish.map((s) => s.index));
  const ends = finish.filter((s) => s.index === last && s.shape.rect);
  if (ends.length) {
    const x = Math.min(...ends.map((s) => s.shape.rect.origin.x));
    const ys = ends.flatMap((s) => [s.shape.rect.origin.y, s.shape.rect.origin.y + s.shape.rect.height]);
    svg.append(el("line", { x1: x, x2: x, y1: Math.min(...ys), y2: Math.max(...ys), class: "finish" }));
  }
}

// Start boxes only matter while a chariot is still in one (3.8).
export function setStartPhase(svg, inStartPhase) {
  svg.classList.toggle("start-phase", inStartPhase);
}
