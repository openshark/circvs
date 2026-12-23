import { FANS, dressUp } from "./fans.js";
import { seeded } from "./random.js";

/// The crowd in the stands, the same people on every visit. The Realistic arena paints them;
/// the flat arenas draw them as strokes. Each block between two stairs backs one team in the race and dresses for its theme.

const { hypot, cos, sin, atan2, abs, max, PI } = Math;
const TIER_DEPTH = 0.8, TIERS = 16;
/// Two rows to a tier. The first stands at the wall, which is all of the stands that shows along the straights.
const ROWS = Array.from({ length: TIERS }, (_, k) => [0, 0.4].map((d) => 0.3 + k * TIER_DEPTH + (k ? 0.36 : 0.2) + d)).flat();
const SPACING = 0.37, STAIR = 0.46;

/// The rest of each block wears everyday clothes.
const LOYAL = 0.72;
/// Fans in the theme's hats and masks, against bare heads.
const DRESSED = 0.85;
/// A block with fewer people in view is only a sliver along a straight.
const SLIVER = 40;
const TEAMS = ["yellow", "green", "black", "red", "purple", "brown", "blue", "white"];
const TEAM_CLOTH = { yellow: "#d8b23a", red: "#b8443c", blue: "#4a71b8", green: "#4a9460", purple: "#8f5cc8", black: "#3a3a3e", brown: "#7a5030", white: "#ece6d8" };
const EVERYDAY = ["#e6dcc4", "#d8c8a4", "#c9b48c", "#b89a72", "#a8785a", "#8f6a4a", "#9a8f7c", "#c2a27c", "#7d6b55"];
const SKIN = ["#c99a72", "#a97850", "#8a5b3a", "#d8ae88"], HAIR = ["#2e2018", "#4a3322", "#6b4a2c", "#8f8474", "#1f1712"];
const pick = (list, t) => list[Math.floor(t * list.length)];

const rimOf = (track) => track.squares.filter((s) => !s.isStart && s.lane === track.laneCount);

/// The edges of a rim square that can face the stands: `at(f, d)` is the point `f` of the way along in race order
/// and `d` out from the track, as [x, y, angle away from the track].
function edges(shape, eastward) {
  if (shape.rect) {
    const { origin: o, height: h } = shape.rect, out = Math.sign(o.y + h / 2);
    return [{ length: () => 1, at: (f, d) => [o.x + (eastward ? f : 1 - f), o.y + (out > 0 ? h : 0) + out * d, out * PI / 2] }];
  }
  if (shape.sector) {
    const { center: c, outerRadius: r, startAngle: a0, endAngle: a1 } = shape.sector;
    return [{ length: (d) => (r + d) * abs(a1 - a0), at: (f, d) => {
      const a = a0 + (a1 - a0) * f;
      return [c.x + (r + d) * cos(a), c.y + (r + d) * sin(a), a];
    } }];
  }
  // A crossing square has stands on one side or the other.
  const [a, b, c, e] = shape.polygon.points;
  return [[a, b, e], [e, c, a]].map(([p, q, inner]) => {
    const nx = p.x - inner.x, ny = p.y - inner.y;
    return { length: () => 1, at: (f, d) => [p.x + (q.x - p.x) * f + nx * d, p.y + (q.y - p.y) * f + ny * d, atan2(ny, nx)] };
  });
}

/// How far a point is from a square, 0 inside it. Beyond the ends of a curved square it is Infinity: its neighbours cover those.
function gap(shape, x, y) {
  if (shape.rect) {
    const { origin: o, width: w, height: h } = shape.rect;
    return hypot(max(o.x - x, 0, x - o.x - w), max(o.y - y, 0, y - o.y - h));
  }
  if (shape.sector) {
    const { center: c, outerRadius: r, startAngle: a0, endAngle: a1 } = shape.sector;
    const off = atan2(y - c.y, x - c.x) - (a0 + a1) / 2;
    return abs(atan2(sin(off), cos(off))) <= abs(a1 - a0) / 2 ? max(hypot(x - c.x, y - c.y) - r, 0) : Infinity;
  }
  const [a, b, , d] = shape.polygon.points;
  const along = (x - a.x) * (b.x - a.x) + (y - a.y) * (b.y - a.y), across = (x - a.x) * (d.x - a.x) + (y - a.y) * (d.y - a.y);
  return hypot(max(-along, 0, along - 1), max(-across, 0, across - 1));
}

/// Stairs between the blocks: where each starts at the track's edge, and its direction out.
export function stairs(track) {
  return rimOf(track)
    .filter((s) => (s.shape.rect ? s.index % 6 === 3 : s.shape.sector && s.segment.startsWith("turn") && s.index % 4 === 2))
    .map((square) => {
      const [x, y, away] = edges(square.shape)[0].at(0.5, 0);
      return { square, x, y, dx: cos(away), dy: sin(away) };
    });
}

/// Everyone in view, back row first: where they are, which way is away from the track, and whose fans they are.
/// `teams` is [{ faction, theme }], or empty for all eight colours.
export function crowd(track, [bx, by, bw, bh], teams = []) {
  const random = seeded(11);
  const rim = rimOf(track), steps = stairs(track), boxes = track.squares.filter((s) => s.isStart);
  const gates = track.startPositions.map((p) => track.squares[p.car].shape.rect.origin);
  const stairAt = new Set(steps.map((s) => s.square));
  const second = new Map(rim.filter((s) => s.index === 1 && s.shape.rect).map((s) => [s.segment, s.shape.rect.origin.x]));
  const first = new Map(rim.filter((s) => s.index === 0 && s.shape.rect).map((s) => [s.segment, s.shape.rect.origin.x]));
  const seats = rim.map((s) => ({ stair: stairAt.has(s), edges: edges(s.shape, second.get(s.segment) > first.get(s.segment)), home: s.segment === "home" }));
  // The seats before the home straight's first stairs belong to the last block of the turn behind it.
  const start = seats.findIndex((s) => s.home), opening = start + seats.slice(start).findIndex((s) => s.stair);
  const people = [];
  for (const d of ROWS) {
    let block = 0, next = 0;
    for (const [i, seat] of seats.entries()) {
      for (const edge of seat.edges) {
        const length = edge.length(d);
        for (; next < length; next += SPACING) {
          const f = next / length;
          const [empty, sway, turn, loyal, tone, arms] = Array.from({ length: 6 }, random);
          const [x, y, away] = edge.at(f, d + (sway - 0.5) * 0.1);
          if (empty > 0.95 || x < bx - 0.3 || y < by - 0.3 || x > bx + bw + 0.3 || y > by + bh + 0.3) continue;
          if (rim.some((s) => gap(s.shape, x, y) < d - 0.12) || boxes.some((s) => gap(s.shape, x, y) < 0.62)) continue;
          // Room for the lane names beside the start boxes.
          if (gates.some((o) => x > o.x - 2.3 && x < o.x && y > o.y - 0.1 && y < o.y + 1.1)) continue;
          if (steps.some((s) => (x - s.x) * s.dx + (y - s.y) * s.dy > -1 && abs((x - s.x) * s.dy - (y - s.y) * s.dx) < STAIR)) continue;
          const at = i >= start && (i < opening || (i === opening && f < 0.5)) ? "last" : block + (seat.stair && f >= 0.5 ? 1 : 0);
          people.push({ x, y, away: away + (turn - 0.5) * 0.5, block: at, loyal: loyal < LOYAL, tone, arms: arms < 0.12 });
        }
        next -= length;
      }
      if (seat.stair) block += 1;
    }
  }
  const last = seats.filter((s) => s.stair).length;
  for (const p of people) if (p.block === "last") p.block = last;
  const backing = shareOut(people, teams.length ? [...teams].sort((a, b) => TEAMS.indexOf(a.faction) - TEAMS.indexOf(b.faction)) : TEAMS.map((faction) => ({ faction })));
  return people.reverse().map((p) => ({ ...p, ...backing.get(p.block) }));
}

/// Teams take turns round the arena, the blocks in full view first, so everyone has fans that show.
function shareOut(people, teams) {
  const size = new Map();
  for (const { block } of people) size.set(block, (size.get(block) ?? 0) + 1);
  const blocks = [...size.keys()].sort((a, b) => a - b);
  const full = blocks.filter((b) => size.get(b) >= SLIVER), rest = blocks.filter((b) => size.get(b) < SLIVER);
  return new Map([...full, ...rest].map((b, i) => [b, teams[i % teams.length]]));
}

/// From above: shoulders side-on to the track, a head with whatever is on it, and now and then raised arms.
export function paintCrowd(g, people) {
  const oval = (x, y, rx, ry, style) => {
    g.beginPath();
    g.ellipse(x, y, rx, ry, 0, 0, 2 * PI);
    g.fillStyle = style;
    g.fill();
  };
  for (const p of people) {
    const look = FANS[p.theme], skin = pick(look?.skin ?? SKIN, p.tone * 7 % 1);
    const cloth = p.loyal ? TEAM_CLOTH[p.faction] : pick(look?.cloth ?? EVERYDAY, p.tone);
    g.save();
    g.translate(p.x, p.y);
    oval(0.07, 0.055, 0.15, 0.17, "rgb(38 26 12 / 0.4)");
    g.rotate(p.away);
    oval(0.02, 0, 0.1, 0.17, cloth);
    oval(-0.08, 0, 0.09, 0.09, cloth);
    if (p.arms) {
      g.beginPath();
      for (const side of [-1, 1]) { g.moveTo(0, side * 0.14); g.lineTo(-0.17, side * 0.17); }
      g.strokeStyle = skin;
      g.lineWidth = 0.05;
      g.lineCap = "round";
      g.stroke();
    }
    oval(-0.035, 0, 0.078, 0.078, skin);
    oval(-0.01, 0, 0.075, 0.075, pick(HAIR, p.tone * 13 % 1));
    if (look && p.tone * 17 % 1 < DRESSED) dressUp(g, pick(look.wear, p.tone * 31 % 1));
    g.restore();
  }
}

/// The same people as a few strokes, each { class, d, stroke }: the shoulders by cloth, then the heads by theme.
export function crowdStrokes(people) {
  const at = (n) => n.toFixed(2), cloths = new Map(), heads = new Map();
  const add = (paths, key, d, more) => paths.set(key, { ...more, d: (paths.get(key)?.d ?? "") + d });
  for (const { x, y, away, faction, loyal, theme, tone } of people) {
    const cloth = loyal ? `faction-${faction}` : tone < 0.5 ? "linen" : "wool", sx = -sin(away) * 0.08, sy = cos(away) * 0.08;
    add(cloths, cloth, `M${at(x - sx)} ${at(y - sy)}L${at(x + sx)} ${at(y + sy)}`, { class: cloth });
    const look = tone * 17 % 1 < DRESSED ? FANS[theme] : null;
    add(heads, look ? theme : "", `M${at(x - cos(away) * 0.03)} ${at(y - sin(away) * 0.03)}h0`,
      { class: look?.wide ? "head wide" : "head", ...(look && { style: `stroke: ${look.head}` }) });
  }
  return [...cloths.values(), ...heads.values()];
}

/// Share of the leader's fans on their feet, and with a flag.
const CHEERING = 0.6, FLAGS = 0.16;

/// Laid over the crowd, so a change of leader redraws a few strokes and not the arena: raised arms and team flags for the
/// leader's fans; the glum sit in shadow, heads in hands. Each is { class, d }.
export function moodStrokes(people, { first, glum = [] }) {
  const at = (n) => n.toFixed(2), paths = { gloom: "", hands: "", arms: "", poles: "", flags: "" };
  for (const { x, y, away, faction, tone } of people) {
    const c = cos(away), s = sin(away), point = (u, v) => `${at(x + u * c - v * s)} ${at(y + u * s + v * c)}`;
    if (glum.includes(faction)) {
      paths.gloom += `M${point(0, -0.09)}L${point(0, 0.09)}`;
      if (tone * 23 % 1 < 0.5) paths.hands += `M${point(-0.02, -0.14)}L${point(-0.07, -0.05)}M${point(-0.02, 0.14)}L${point(-0.07, 0.05)}`;
    } else if (faction === first && tone * 23 % 1 < CHEERING) {
      if (tone * 41 % 1 >= FLAGS / CHEERING) paths.arms += `M${point(0, -0.14)}L${point(-0.2, -0.2)}M${point(0, 0.14)}L${point(-0.2, 0.2)}`;
      else {
        paths.poles += `M${at(x)} ${at(y)}v-0.55`;
        paths.flags += `M${at(x)} ${at(y - 0.57)}l0.5 0.14l-0.5 0.16Z`;
      }
    }
  }
  return Object.entries(paths).filter(([, d]) => d).map(([cls, d]) => ({ class: cls === "flags" ? `flags faction-${first}` : cls, d }));
}
