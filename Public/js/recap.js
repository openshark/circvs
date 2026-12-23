import { who } from "./names.js";

export const CAUSE = {
  cornerStrain: "flipped in a corner", wall: "hit the wall", exhaustedInCorner: "cornered with no endurance left",
  wheel: "lost a wheel", driverDown: "lost its driver", noHorses: "cut its last horse free", reared: "reared and flipped",
  pulledOut: "lost its driver to the whip", wreck: "came to grief on a wreck", thrownOut: "lost its driver to the dust",
  slain: "lost its driver to a blade", swerve: "flipped playing chicken",
};
export const KIND = { lash: "lashed", ram: "rammed", dust: "threw dust at", knife: "knifed", smallKnife: "knifed", spear: "speared" };
const CRITICAL = {
  pulledOut: "pulled out", severeWound: "severe wound", armWound: "arm wound", eyeWound: "eye wound",
  surprise: "taken by surprise", deepWound: "deep wound", entangled: "entangled",
};

const swatch = (f) => `<span class="swatch faction-${f}"></span>`;
const named = (f) => `<span class="faction-${f}">${swatch(f)}${who(f)}</span>`;
const plural = (n, one, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;
const watch = (at) => `<button type="button" class="link" data-watch="${at}" title="Watch this on the board">Watch</button>`;

const ORDER = ["flipped", "driverKilled", "horseKilled", "critical", "wounds", "wheel", "horseHurt", "endurance", "carDamaged"];

function effectText(kind, p) {
  switch (kind) {
    case "flipped": return "flipped";
    case "driverKilled": return "driver killed";
    case "horseKilled": return "horse killed";
    case "horseHurt": return `horse hurt ${p.points}`;
    case "wounds": return plural(p._1, "wound");
    case "critical": return CRITICAL[p._1] ?? p._1;
    case "wheel": return `wheel −${p.points}`;
    case "endurance": return `endurance −${p._1}`;
    case "carDamaged": return "car damaged";
    default: return kind;
  }
}

/// The defender's damage, worst first; the attacker's own damage as a short aside.
export function effectsLine(hit) {
  const parsed = hit.effects.map((e) => Object.entries(e)[0]).sort((a, b) => ORDER.indexOf(a[0]) - ORDER.indexOf(b[0]));
  const on = (f) => parsed.filter(([, p]) => p._0 === f).map(([k, p]) => effectText(k, p));
  const own = on(hit.attacker);
  // A wheel hit already implies the car took damage.
  const tidy = (list) => list.some((t) => t.startsWith("wheel")) ? list.filter((t) => t !== "car damaged") : list;
  return tidy(on(hit.defender)).join(", ") + (own.length ? ` <span class="hint">(backfire: ${tidy(own).join(", ")})</span>` : "");
}

/// A tally of who held the lead turn by turn, drawn as one cell per turn.
function leadStrip(leaders) {
  const cells = leaders.map((l, i) => {
    const change = i > 0 && leaders[i - 1].leader !== l.leader;
    return `<i class="faction-${l.leader}${change ? " change" : ""}" title="Turn ${l.turn}: ${who(l.leader)} leads"></i>`;
  }).join("");
  return `<div class="lead-strip" role="img" aria-label="Leader after each turn">${cells}</div>
    <div class="lead-turns"><span>Turn 1</span><span>Turn ${leaders.at(-1)?.turn ?? 1}</span></div>`;
}

/// Since when the winner (or the last leader) held the lead unbroken.
function ledFrom(leaders) {
  let i = leaders.length - 1;
  while (i > 0 && leaders[i - 1].leader === leaders.at(-1).leader) i -= 1;
  return leaders[i]?.turn;
}

export function headline(recap, winner) {
  const changes = plural(recap.leadChanges, "lead change");
  const wrecks = plural(recap.wrecks.length, "wreck");
  const counts = `<br><span class="hint">${changes} · ${wrecks}</span>`;
  if (!winner) return `Nobody finished.${counts}`;
  const from = ledFrom(recap.leaders);
  const by = recap.margin == null ? "" : recap.margin === 0 ? " on the draw" : ` by ${plural(recap.margin, "MF")}`;
  const led = recap.leaders.at(-1)?.leader !== winner ? "" : from === 1 ? ", leading from the first turn" : `, in front from turn ${from}`;
  return `${named(winner)} won${by}${led}.${counts}`;
}

/// Issue 49: lead changes, wrecks and biggest hits under the final standings.
export function recapHTML(recap, winner, { replay = true } = {}) {
  if (!recap) return "";
  const hits = recap.hits.map((h) => {
    const effects = effectsLine(h);
    return `<li><span class="turn">T${h.turn}</span><span>${named(h.attacker)} ${KIND[h.kind] ?? h.kind} ${named(h.defender)}: ${effects}</span>${replay ? watch(h.at) : ""}</li>`;
  }).join("");
  const wrecks = recap.wrecks.map((w) =>
    `<li><span class="turn">T${w.turn}</span><span>${named(w.faction)} ${CAUSE[w.cause] ?? w.cause}${w.by ? `, hit by ${named(w.by)}` : ""}</span>${replay ? watch(w.at) : ""}</li>`).join("");
  const fast = recap.fastest;
  return `<section class="recap" aria-label="Race summary">
    <h3>The story of the race</h3>
    <p class="headline">${headline(recap, winner)}</p>
    ${recap.leaders.length > 1 ? leadStrip(recap.leaders) : ""}
    ${hits ? `<h4>Biggest hits</h4><ol class="moments">${hits}</ol>` : ""}
    ${wrecks ? `<h4>Wrecks</h4><ol class="moments">${wrecks}</ol>` : ""}
    ${fast ? `<h4>Fastest move</h4><ol class="moments"><li><span class="turn">T${fast.turn}</span><span>${named(fast.faction)}, ${fast.mfs} MF</span>${replay ? watch(fast.at) : ""}</li></ol>` : ""}
  </section>`;
}
