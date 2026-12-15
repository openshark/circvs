import { shapeCenter, shapePath } from "./track.js";

/// The Realistic arena: an aerial view painted once into a bitmap that sits under the squares,
/// so zooming moves one image instead of redrawing textures.

const SUN = { x: 0.8, y: 0.6 };
const TIERS = 16, TIER_DEPTH = 0.8, WALL = 0.3;

function seeded(seed) {
  return () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function canvas(w, h) {
  const c = document.createElement("canvas");
  c.width = Math.max(1, Math.round(w));
  c.height = Math.max(1, Math.round(h));
  return c;
}

/// Phone browsers cap total canvas memory, and wait for garbage collection to give it back.
const release = (c) => { c.width = c.height = 0; };

export function paintTrack(track, [vx, vy, vw, vh]) {
  const scale = Math.min(64, 3600 / vw);
  const random = seeded(7);
  const W = vw * scale, H = vh * scale;

  const layer = () => {
    const c = canvas(W, H), g = c.getContext("2d");
    g.scale(scale, scale);
    g.translate(-vx, -vy);
    g.lineJoin = "round";
    return g;
  };
  const stamp = (g, source, mode = "source-over", alpha = 1, dx = 0, dy = 0) => {
    g.save();
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.globalCompositeOperation = mode;
    g.globalAlpha = alpha;
    g.drawImage(source.canvas ?? source, dx * scale, dy * scale, g.canvas.width, g.canvas.height);
    g.restore();
  };
  const blotches = (cell, opaque = true) => {
    const c = canvas(vw / cell, vh / cell), g = c.getContext("2d"), px = g.createImageData(c.width, c.height);
    for (let i = 0; i < px.data.length; i += 4) {
      const v = random() * 255;
      px.data.set(opaque ? [v, v, v, 255] : [0, 0, 0, v], i);
    }
    g.putImageData(px, 0, 0);
    return c;
  };
  const texture = (g, broad, fine) => {
    for (const [cell, alpha] of [[3.5, 0.5 * broad], [1.1, 0.35 * broad], [0.3, 0.3 * broad], [0.07, 0.35 * fine], [1 / scale, 0.35 * fine]]) {
      const noise = blotches(cell);
      stamp(g, noise, "soft-light", alpha);
      release(noise);
    }
  };
  const path = (shapes) => new Path2D(shapes.map(shapePath).join(""));
  const each = (g, shapes) => { for (const s of shapes) { const p = new Path2D(shapePath(s)); g.fill(p); g.stroke(p); } };
  const mask = (shapes) => {
    const g = layer();
    g.lineWidth = 0.03;
    each(g, shapes);
    return g;
  };
  const shade = (ground, caster, reach, outside) => {
    const sum = layer(), one = layer(), steps = 8;
    for (let i = 1; i <= steps; i++) {
      const dx = SUN.x * reach * i / steps, dy = SUN.y * reach * i / steps;
      one.clearRect(vx, vy, vw, vh);
      if (outside) {
        one.fillRect(vx, vy, vw, vh);
        stamp(one, caster, "destination-out", 1, dx, dy);
      } else stamp(one, caster, "source-over", 1, dx, dy);
      stamp(sum, one, "source-over", 0.2);
    }
    stamp(sum, ground, "destination-in");
    stamp(board, sum, "source-over", 0.38);
    release(one.canvas);
    release(sum.canvas);
  };

  const board = layer();
  const running = track.squares.filter((s) => !s.isStart);
  const rim = running.filter((s) => s.lane === track.laneCount);
  const boxes = track.squares.filter((s) => s.isStart);
  const course = path(rim.map((s) => s.shape)), walled = path([...rim, ...boxes].map((s) => s.shape));
  const ring = (p, reach, style) => { board.lineWidth = 2 * reach; board.strokeStyle = style; board.stroke(p); };

  board.fillStyle = "#9d8d72";
  board.fillRect(vx, vy, vw, vh);
  for (let k = TIERS; k > 0; k--) {
    const foot = WALL + (k - 1) * TIER_DEPTH;
    ring(course, foot + TIER_DEPTH, k % 2 ? "#ab9b7f" : "#a39377");
    ring(course, foot + 0.3, "#8b7b60");
    ring(course, foot + 0.1, "#6a5b44");
    ring(course, foot + 0.04, "#c3b496");
  }
  const aisles = rim.filter((s, i) => s.shape.rect ? s.index % 6 === 3 : s.shape.sector && s.segment.startsWith("turn") && s.index % 4 === 2);
  for (const { shape } of aisles) {
    const at = (f) => {
      const [x, y] = rakeMid(shape, f);
      return { x, y };
    };
    const a = at(0), b = at(1);
    const out = shape.rect ? { x: 0, y: Math.sign(a.y + b.y) } : { x: b.x - a.x, y: b.y - a.y };
    const edge = shape.rect ? { x: a.x, y: shape.rect.origin.y + (out.y > 0 ? 1 : 0) } : b;
    const line = new Path2D(`M${edge.x} ${edge.y}L${edge.x + out.x * 14} ${edge.y + out.y * 14}`);
    board.lineWidth = 0.62; board.strokeStyle = "#75664e"; board.stroke(line);
    board.lineWidth = 0.5; board.strokeStyle = "#b7a88a"; board.stroke(line);
    board.setLineDash([0.05, 0.15]); board.strokeStyle = "#85765b"; board.stroke(line);
    board.setLineDash([]);
  }
  texture(board, 0.7, 0.9);
  ring(walled, WALL + 0.14, "rgb(50 36 20 / 0.5)");
  ring(walled, WALL, "#cfc1a3");
  ring(walled, WALL - 0.12, "#e2d6bc");

  const ground = mask(track.squares.map((s) => s.shape));
  const sand = layer();
  sand.fillStyle = "#dcc196";
  sand.fillRect(vx, vy, vw, vh);

  const ruts = layer();
  for (let lane = 1; lane <= track.laneCount; lane++) {
    const run = running.filter((s) => s.lane === lane);
    const wear = 1.15 - lane * 0.06;
    const groove = (f, width, style, phase = 0, drift = 0) => {
      const line = new Path2D();
      let last;
      for (const [i, sq] of run.entries()) {
        const p = rakeMid(sq.shape, f + drift * Math.sin(i * 0.31 + phase) + drift * 0.5 * Math.sin(i * 0.83 + phase * 2));
        const joined = last && run[i - 1].segment === sq.segment;
        if (joined) line.quadraticCurveTo(...last, (last[0] + p[0]) / 2, (last[1] + p[1]) / 2);
        else line.moveTo(...p);
        last = p;
      }
      ruts.lineWidth = width;
      ruts.strokeStyle = style;
      ruts.stroke(line);
    };
    groove(0.5, 0.5, `rgb(96 62 28 / ${0.1 * wear})`);
    for (let i = 0; i < 5; i++) {
      const at = 0.5 + (random() - 0.5) * 0.2, phase = random() * 6;
      for (const wheel of [-0.34, 0.34]) {
        groove(at + wheel, 0.05, `rgb(84 52 22 / ${0.24 * wear})`, phase, 0.1);
        groove(at + wheel + 0.045, 0.03, `rgb(255 242 214 / ${0.32 * wear})`, phase, 0.1);
      }
    }
  }
  stamp(ruts, blotches(1.6, false), "destination-out", 0.8);
  stamp(ruts, blotches(0.5, false), "destination-out", 0.6);
  stamp(sand, ruts);
  texture(sand, 0.3, 1.5);
  stamp(sand, ground, "destination-in");
  stamp(board, sand);
  release(ruts.canvas);
  release(sand.canvas);
  shade(ground, ground, 0.55, true);

  const island = mask(track.spina);
  shade(ground, island, 0.6, false);
  release(ground.canvas);
  const marble = layer();
  marble.fillStyle = marble.strokeStyle = "#e9dfcb";
  marble.lineWidth = 0.03;
  each(marble, track.spina);
  for (const { rect } of track.spina.filter((s) => s.rect)) paintSpina(marble, rect);
  texture(marble, 0.4, 0.5);
  stamp(marble, island, "destination-in");
  stamp(board, marble);
  release(marble.canvas);
  release(island.canvas);

  const light = board.createLinearGradient(vx, vy, vx + vw, vy + vh);
  light.addColorStop(0, "rgb(255 238 200 / 0.14)");
  light.addColorStop(0.5, "rgb(255 238 200 / 0)");
  light.addColorStop(1, "rgb(40 24 10 / 0.16)");
  board.fillStyle = light;
  board.fillRect(vx, vy, vw, vh);
  return board.canvas;
}

function rakeMid(shape, f) {
  if (shape.polygon) {
    const [a, , , d] = shape.polygon.points, [x, y] = shapeCenter(shape);
    return [x + (d.x - a.x) * (f - 0.5), y + (d.y - a.y) * (f - 0.5)];
  }
  if (shape.rect) return [shape.rect.origin.x + shape.rect.width / 2, shape.rect.origin.y + shape.rect.height * f];
  const { center: c, innerRadius: ri, outerRadius: ro, startAngle: a0, endAngle: a1 } = shape.sector;
  const r = ri + (ro - ri) * f, a = (a0 + a1) / 2;
  return [c.x + r * Math.cos(a), c.y + r * Math.sin(a)];
}

function paintSpina(g, r) {
  const cy = r.origin.y + r.height / 2, left = r.origin.x, right = left + r.width, mid = (left + right) / 2;
  const half = r.height / 2 - 0.35;
  const pill = (x0, x1, h, style) => {
    g.beginPath();
    g.roundRect(x0, cy - h, x1 - x0, 2 * h, h);
    g.fillStyle = style;
    g.fill();
  };
  pill(left - half - 0.05, right + half + 0.05, half + 0.05, "#a3957a");
  pill(left - half + 0.05, right + half, half - 0.02, "#d3c6ab");
  g.save();
  g.clip();
  g.strokeStyle = "rgb(120 102 74 / 0.35)";
  g.lineWidth = 0.025;
  for (let row = -2; row < 2; row++) {
    const y = cy + row * 0.83;
    g.strokeRect(left - half, y, r.width + 2 * half, 0.83);
    for (let x = left - half + (row % 2 ? 0.6 : 0); x < right + half; x += 1.2) g.strokeRect(x, y, 1.2, 0.83);
  }
  g.restore();

  const shadow = (x, y, w0, w1, length) => {
    const [ex, ey] = [x + SUN.x * length, y + SUN.y * length], [nx, ny] = [-SUN.y, SUN.x];
    g.beginPath();
    g.moveTo(x + nx * w0, y + ny * w0);
    g.lineTo(ex + nx * w1, ey + ny * w1);
    g.lineTo(ex - nx * w1, ey - ny * w1);
    g.lineTo(x - nx * w0, y - ny * w0);
    g.fillStyle = "rgb(48 32 14 / 0.36)";
    g.fill();
  };
  const dome = (x, y, radius, pale, dark) => {
    const shine = g.createRadialGradient(x - radius * 0.4, y - radius * 0.35, radius * 0.05, x, y, radius);
    shine.addColorStop(0, pale);
    shine.addColorStop(1, dark);
    g.beginPath();
    g.arc(x, y, radius, 0, 2 * Math.PI);
    g.fillStyle = shine;
    g.fill();
  };
  const block = (x, y, size, style) => {
    g.fillStyle = style;
    g.fillRect(x - size / 2, y - size / 2, size, size);
  };

  // Clear of the lap markers at either end and the obelisk in the middle.
  if (r.width > 20) for (const [x0, x1] of [[left + 4.2, mid - 1.6], [mid + 1.6, right - 4.2]]) {
    pill(x0 - 0.12, x1 + 0.12, 0.82, "#f1e9d8");
    pill(x0, x1, 0.7, "#2f5f66");
    const water = g.createLinearGradient(x0, cy - 0.7, x0, cy + 0.7);
    water.addColorStop(0, "#3d727a");
    water.addColorStop(1, "#6fa3a3");
    pill(x0 + 0.1, x1, 0.6, water);
    for (let x = x0 + 1; x <= x1 - 0.9; x += 2.9) for (const y of [cy - 1.22, cy + 1.22]) {
      shadow(x, y, 0.12, 0.1, 0.55);
      block(x, y, 0.34, "#c9bb9d");
      dome(x, y, 0.14, "#fffaf0", "#b5a586");
    }
  } else for (const x of [mid - 1.7, mid + 1.7]) {
    shadow(x, cy, 0.2, 0.15, 1);
    block(x, cy, 0.62, "#c9bb9d");
    dome(x, cy, 0.26, "#fffaf0", "#a89876");
  }

  for (const x of [left - 0.7, right + 0.7]) {
    const cones = [[0, -0.55], [0, 0], [0, 0.55]];
    for (const [dx, dy] of cones) shadow(x + dx, cy + dy, 0.2, 0.02, 1);
    for (const [dx, dy] of cones) {
      dome(x + dx, cy + dy, 0.24, "#f6e7bd", "#97713a");
      dome(x + dx - 0.02, cy + dy - 0.02, 0.07, "#fffbe9", "#e2c071");
    }
  }

  shadow(mid, cy, 0.3, 0.12, 2);
  block(mid, cy, 1.15, "#b9aa8b");
  block(mid, cy, 0.95, "#e4d9c1");
  const s = 0.32, t = 0.13;
  const facet = (style, ...pts) => {
    g.beginPath();
    pts.forEach(([x, y], i) => g[i ? "lineTo" : "moveTo"](mid + x, cy + y));
    g.fillStyle = style;
    g.fill();
  };
  facet("#f3cfa6", [-s, -s], [s, -s], [t, -t], [-t, -t]);
  facet("#e3b88b", [-s, -s], [-t, -t], [-t, t], [-s, s]);
  facet("#9c6f48", [s, -s], [s, s], [t, t], [t, -t]);
  facet("#84593a", [-s, s], [-t, t], [t, t], [s, s]);
  facet("#ffe9b8", [-t, -t], [t, -t], [0, 0]);
  facet("#f2d089", [-t, -t], [0, 0], [-t, t]);
  facet("#b98a45", [t, -t], [t, t], [0, 0]);
  facet("#9a6f35", [-t, t], [0, 0], [t, t]);
}
