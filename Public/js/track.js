import { crowd, crowdStrokes, moodStrokes } from "./crowd.js";
import { paintTrack } from "./realtrack.js";
import { settings } from "./settings.js";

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

function rake(shape, f) {
  if (shape.rect) {
    const { origin: o, width: w, height: h } = shape.rect;
    return `M${o.x} ${o.y + h * f}h${w}`;
  }
  if (shape.polygon) {
    const [a, b, c, d] = shape.polygon.points;
    const at = (p, q) => `${p.x + (q.x - p.x) * f} ${p.y + (q.y - p.y) * f}`;
    return `M${at(a, d)}L${at(b, c)}`;
  }
  const { center: c, innerRadius: ri, outerRadius: ro, startAngle: a0, endAngle: a1 } = shape.sector;
  const r = ri + (ro - ri) * f;
  return `M${polar(c, r, a0).join(" ")}A${r} ${r} 0 0 ${a1 > a0 ? 1 : 0} ${polar(c, r, a1).join(" ")}`;
}

const TIERS = 16, TIER_DEPTH = 0.8, WALL = 0.28;

function stands(track) {
  const path = (squares) => squares.map((s) => shapePath(s.shape)).join("");
  const course = path(track.squares.filter((s) => s.lane === track.laneCount && !s.isStart));
  const boxes = path(track.squares.filter((s) => s.isStart));
  const g = el("g", { class: "stands" });
  const ring = (d, reach, cls) => g.append(el("path", { d, class: cls, "stroke-width": 2 * reach }));
  for (let k = TIERS; k > 0; k--) {
    ring(course, WALL + k * TIER_DEPTH, "tier-edge");
    ring(course, WALL + k * TIER_DEPTH - 0.1, "tier");
  }
  ring(course + boxes, WALL + 0.08, "wall-edge");
  ring(course + boxes, WALL, "wall");
  // Separate paths: the start boxes overlap a turn, and opposite windings in one path would cut holes.
  for (const isStart of [false, true]) {
    const area = track.squares.filter((s) => s.isStart === isStart && !(s.coincident > s.id));
    g.append(el("path", { d: path(area), class: "ground" }));
  }
  return g;
}

/// Turning posts in the rounded ends, an obelisk mid-wall and statues on columns between the lap markers.
function monuments(r) {
  const cy = r.origin.y + r.height / 2, top = r.origin.y + 0.45, bottom = r.origin.y + r.height - 0.6;
  const parts = [];
  const spire = (x, half, y0, y1, shoulder) => parts.push(
    el("path", { d: `M${x - half} ${y1}L${x - half * shoulder} ${y0 + half * 2}L${x} ${y0}L${x + half * shoulder} ${y0 + half * 2}L${x + half} ${y1}Z`, class: "monument" }),
    el("path", { d: `M${x} ${y1}L${x} ${y0}L${x + half * shoulder} ${y0 + half * 2}L${x + half} ${y1}Z`, class: "monument-shade" }));
  const base = (x, y, w) => parts.push(el("rect", { x: x - w / 2, y, width: w, height: 0.22, rx: 0.04, class: "monument-base" }));
  for (const x of [r.origin.x - 0.7, r.origin.x + r.width + 0.7]) {
    for (const [dx, dy] of [[0, -0.15], [-0.38, 0.1], [0.38, 0.1]]) spire(x + dx, 0.19, cy + dy - 0.85, cy + 0.75, 0.35);
    base(x, cy + 0.72, 1.4);
  }
  const mid = r.origin.x + r.width / 2;
  spire(mid, 0.26, top, bottom, 0.75);
  base(mid, bottom - 0.04, 1);
  // A short spina has no room for the outer pair beside the lap markers.
  for (const f of r.width < 20 ? [0.38, 0.62] : [0.27, 0.38, 0.62, 0.73]) {
    const x = r.origin.x + r.width * f;
    parts.push(el("rect", { x: x - 0.1, y: cy - 0.4, width: 0.2, height: 1.15, class: "monument" }),
      el("rect", { x, y: cy - 0.4, width: 0.1, height: 1.15, class: "monument-shade" }),
      el("circle", { cx: x, cy: cy - 0.65, r: 0.27, class: "monument" }),
      el("path", { d: `M${x} ${cy - 0.92}a0.27 0.27 0 0 1 0 0.54Z`, class: "monument-shade" }));
    base(x, cy + 0.72, 0.6);
  }
  return parts;
}

function drawSpina(shapes) {
  const g = el("g", { class: "spinas" });
  for (const cls of ["spina-edge", "spina"]) g.append(...shapes.map((s) => el("path", { d: shapePath(s), class: cls })));
  for (const { rect: r } of shapes.filter((s) => s.rect)) {
    const inset = 0.35, half = r.height / 2 - inset;
    g.append(el("rect", {
      x: r.origin.x - half, y: r.origin.y + inset, width: r.width + 2 * half, height: 2 * half, rx: half, class: "spina-bed",
    }), ...monuments(r));
  }
  return g;
}

function crossLine(squares, x, cls) {
  const ys = squares.flatMap((s) => [s.shape.rect.origin.y, s.shape.rect.origin.y + s.shape.rect.height]);
  const y1 = Math.min(...ys), y2 = Math.max(...ys);
  const g = el("g", { class: cls });
  g.append(el("line", { x1: x, x2: x, y1, y2, class: "line-edge" }), el("line", { x1: x, x2: x, y1, y2, class: "line" }));
  for (const y of [y1, y2]) g.append(el("circle", { cx: x, cy: y, r: 0.2, class: "post" }));
  return g;
}

/// Neutral ground has no inside or outside: the squares both ways of a Figure 8 share.
export const isNeutral = (track, id) => track.squares[id]?.coincident != null;

/// "left" or "right" for a side at a square, from the driver's seat.
export function hand(track, id, side) {
  const insideOnLeft = track.segments.find((s) => s.id === track.squares[id]?.segment)?.insideOnLeft ?? true;
  return (side === "inside") === insideOnLeft ? "left" : "right";
}

/// A light tint and a dashed edge round the shared squares.
function neutralGround(track) {
  const shared = track.squares.filter((s) => s.id < s.coincident);
  if (!shared.length) return [];
  const points = shared.flatMap((s) => s.shape.polygon.points);
  // The block stands on one corner, so its corners are its outermost points.
  const far = (key, way) => points.reduce((a, b) => (way * b[key] > way * a[key] ? b : a));
  const edge = [far("x", -1), far("y", -1), far("x", 1), far("y", 1)];
  return [el("path", { d: `M${edge.map((p) => `${p.x} ${p.y}`).join("L")}Z`, class: "neutral-ground" })];
}

let drawn;

/// Painting takes a moment and a lot of memory, so the flat arenas skip it.
function layRealistic() {
  if (!drawn?.people || settings.arenaLook !== "real" || drawn.svg.querySelector(".painting")) return;
  const { svg, track, box, people } = drawn;
  const [x, y, width, height] = box;
  const canvas = paintTrack(track, box, people);
  const href = canvas.toDataURL("image/jpeg", 0.9);
  canvas.width = canvas.height = 0;
  const image = (attrs) => el("image", { href, x, y, width, height, preserveAspectRatio: "none", class: "painting", ...attrs });
  // The start boxes lie over a turn: repeating the sand there covers its squares and numbers.
  const yard = el("clipPath", { id: "start-yard" });
  yard.append(...track.squares.filter((s) => s.isStart).map((s) => el("path", { d: shapePath(s.shape) })));
  svg.prepend(yard, image());
  svg.querySelector(".start-boxes").prepend(image({ "clip-path": "url(#start-yard)" }));
}

/// The flat arenas' crowd, under the wall so a front-row shoulder never overlaps it.
function seatCrowd() {
  if (!drawn?.people || settings.arenaLook === "real" || drawn.svg.querySelector(".crowd")) return;
  const g = el("g", { class: "crowd" });
  for (const path of crowdStrokes(drawn.people)) g.append(el("path", path));
  drawn.svg.querySelector(".stands .wall-edge").before(g);
}

const dressArena = () => { layRealistic(); seatCrowd(); };
document.addEventListener("arenatheme", dressArena);

/// Paints the arena with fans of these teams, [{ faction, theme }]; with none, all eight colours turn out.
/// drawTrack leaves this to the caller, so a race's arena is painted once, when its teams are known.
export function seatFans(teams = []) {
  if (!drawn) return;
  const key = teams.map((t) => `${t.faction}:${t.theme ?? ""}`).sort().join();
  if (drawn.key === key) return;
  Object.assign(drawn, { key, people: crowd(drawn.track, drawn.box, teams), mood: "" });
  drawn.svg.querySelectorAll(".painting, #start-yard, .crowd, .mood").forEach((old) => old.remove());
  dressArena();
}

/// `first` is the leading faction, whose fans cheer; the fans of the factions in `glum` slump. Neither is set before there is a lead.
export function setMood({ first, glum = [] } = {}) {
  const mood = `${first ?? ""}/${[...glum].sort()}`;
  if (!drawn?.people || drawn.mood === mood) return;
  drawn.mood = mood;
  drawn.svg.querySelector(".mood")?.remove();
  // Flags at the rim reach past the arena image, and a phone shows what is outside it.
  const [x, y, width, height] = drawn.box, edge = el("clipPath", { id: "mood-edge" });
  edge.append(el("rect", { x, y, width, height }));
  const g = el("g", { class: "mood", "clip-path": "url(#mood-edge)" });
  g.append(edge);
  for (const path of moodStrokes(drawn.people, { first, glum })) g.append(el("path", path));
  drawn.svg.querySelector(".track-squares").before(g);
}

export function drawTrack(svg, track) {
  svg.replaceChildren();
  const b = bounds(track.squares.map((s) => s.shape));
  // Extra room on the left for the "Lane N" start labels.
  const pad = 0.6, labelRoom = 2.3;
  svg.setAttribute("viewBox", `${b.minX - pad - labelRoom} ${b.minY - pad} ${b.maxX - b.minX + 2 * pad + labelRoom} ${b.maxY - b.minY + 2 * pad}`);

  drawn = { svg, track, box: svg.getAttribute("viewBox").split(" ").map(Number) };
  svg.append(stands(track), drawSpina(track.spina));

  const squares = el("g", { class: "track-squares" });
  const startBoxes = el("g", { class: "start-boxes" });
  const labels = el("g");
  const startLabels = el("g", { class: "start-labels" });
  for (const sq of track.squares) {
    const cls = ["square", `seg-${sq.segment}`, sq.lane % 2 ? "lane-odd" : "lane-even"];
    if (sq.isStart) cls.push("start");
    const path = el("path", { d: shapePath(sq.shape), class: cls.join(" "), "data-id": sq.id });
    const where = `Lane ${sq.lane} · ${sq.segment} ${sq.index + 1}${isNeutral(track, sq.id) ? " · neutral ground: any lane change here costs 1 MF" : ""}`;
    // conditions.js lowers the safe speeds in mud, from data-safe.
    path.append(el("title", sq.safeSpeed ? { "data-safe": sq.safeSpeed, "data-base": where } : {},
      where + (sq.safeSpeed ? ` · safe speed ${sq.safeSpeed}` : "")));
    (sq.isStart ? startBoxes : squares).append(path);

    const run = track.squares.filter((o) => o.lane === sq.lane && o.segment === sq.segment);
    if (sq.safeSpeed && (sq.index === 0 || sq.index === run.length - 1)) {
      const [x, y] = shapeCenter(sq.shape);
      labels.append(el("text", { x, y, class: "speed", "data-safe": sq.safeSpeed }, sq.safeSpeed));
    }
  }
  for (const start of track.startPositions) {
    // Left of the rearmost box, which the car covers.
    const [x, y] = shapeCenter(track.squares[start.car].shape);
    startLabels.append(el("text", { x: x - 0.95, y, class: "lane-label" }, `Lane ${start.lane}`));
  }
  // The crossing has no raked grain: two courses share its squares.
  const grain = track.squares.filter((s) => !s.isStart && s.coincident == null);
  const raked = el("path", { d: grain.flatMap((s) => [0.35, 0.65].map((f) => rake(s.shape, f))).join(""), class: "rake" });
  svg.append(squares, raked, ...neutralGround(track), labels, startBoxes, startLabels);

  const homeStart = track.squares.filter((s) => s.segment === "home" && s.index === 0 && s.shape.rect);
  if (homeStart.length) svg.append(crossLine(homeStart, homeStart[0].shape.rect.origin.x, "start-line"));

  const finish = track.squares.filter((s) => s.segment === track.finishSegment);
  const last = Math.max(...finish.map((s) => s.index));
  const ends = finish.filter((s) => s.index === last && s.shape.rect);
  if (ends.length) svg.append(crossLine(ends, Math.min(...ends.map((s) => s.shape.rect.origin.x)), "finish"));
}

// Start boxes only matter while a chariot is still in one (3.8).
export function setStartPhase(svg, inStartPhase) {
  svg.classList.toggle("start-phase", inStartPhase);
}
