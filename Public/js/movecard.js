import { ordinal, speedBreakdown } from "./chariots.js";

/// One finished move in numbers. `before` and `after` are the mover's table rows, `events` its move from the
/// moment its Turn Speed `d` was revealed; `dry`: the race has no weather, so the printed corner speeds hold.
export function moveFacts({ d, events, before, after, places, track, dry }) {
  const f = d.faction, next = before.next ?? {};
  const of = (kind) => events.map((e) => e[kind]).filter((p) => p?._0 === f);
  // A driver recovers as the turn starts, but the table row showing it is only logged at the end of the move.
  const currentModifier = Math.max(before.stats.driver.currentModifier, after.stats.driver.currentModifier);
  const { max, title } = speedBreakdown({ ...before.stats, driver: { ...before.stats.driver, currentModifier } });
  const start = (of("standingStart")[0]?.roll ?? 0) + (of("acceleration")[0]?.lost ?? 0);
  const driven = Math.max(Math.min(d.speed, max, max - (next.speedLoss ?? 0)) - start, 0);
  const lashed = (next.forcedBoost ?? 0) + (d.optionalMFs ?? 0);
  const whipped = of("strained")[0]?.added ?? 0;
  const moves = of("moved");
  // A check forced by a sideslip is on a square the chariot never moved to.
  const strains = of("cornerStrain").filter((s) => !s.detail?.swerve);
  const squares = [...moves.filter((m) => m._1.type !== "brake").map((m) => m.team), ...strains.map((s) => s.square)];
  const safe = squares.map((id) => track.squares[id].safeSpeed).filter(Boolean);
  const { endurance, startingEndurance } = after.stats.team;
  return { written: d.speed, max, title, driven, lashed, whipped,
    // 9.3.1: MFs spent evading count toward the corner speed.
    corner: dry && safe.length ? { speed: driven + lashed + whipped + (next.evaded ?? 0), safe: Math.min(...safe), strained: strains.length > 0 } : null,
    braked: moves.reduce((t, m) => t + (m._1.type === "brake" ? m._1.count : 0), 0),
    endurance, startingEndurance, spent: before.stats.team.endurance - endurance,
    lanes: [before, after].map((c) => track.squares[c.team].lane), places: after.status === "racing" ? places : null };
}

const change = ([a, b]) => a === b ? b : `${a} → <b>${b}</b>`;

export function moveCard(m) {
  const n = (value, label, cls = "") => `<span class="${cls}"><b>${value}</b><small>${label}</small></span>`;
  const speeds = [n(m.written, "written", "ts-written"), n(m.max, "max", "ts-max"), m.driven < m.written && n(m.driven, "driven", "ts-cut"),
    m.lashed && n(`+${m.lashed}`, "lashed", "ts-added"), m.whipped && n(`+${m.whipped}`, "whipped", "ts-added")].filter(Boolean).join("");
  const rows = [m.places && ["Place", change(m.places.map(ordinal))], ["Lane", change(m.lanes)],
    m.corner && ["Corner", `${m.corner.speed} at safe ${m.corner.safe}${m.corner.speed <= m.corner.safe && !m.corner.strained ? ", no strain" : ""}`],
    m.braked && ["Braked", `${m.braked} MF`],
    ["Endurance", `${m.endurance} of ${m.startingEndurance}${m.spent > 0 ? ` <b>(−${m.spent})</b>` : ""}`]].filter(Boolean);
  return `<div class="move-speeds" title="${m.title}">${speeds}</div>
    <dl class="move-facts">${rows.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("")}</dl>`;
}
