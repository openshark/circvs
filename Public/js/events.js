const RESULT = {
  none: "no effect",
  sideslip: "sideslip one lane out",
  doubleSideslip: "double sideslip, two lanes out",
  jostle: "driver jostled",
  leftHorse: "left horse injured",
  rightHorse: "right horse injured",
  flip: "FLIP",
};

const CAUSE = {
  cornerStrain: "flipped in the corner",
  wall: "hit the wall and flipped",
  exhaustedInCorner: "took a corner too fast with no endurance and flipped",
  wheel: "lost a wheel and flipped",
};

/// Plain-language lines for chance results, for the result card.
export function describe(event) {
  const [kind, p] = Object.entries(event)[0];
  const f = p._0;
  switch (kind) {
    case "standingStart": return `${f}: standing start, −${p.roll}`;
    case "strained": return `${f}: whipped, rolled ${p.roll}, +${p.added} MF`;
    case "cornerStrain":
      return p.roll == null ? null
        : `${f}: corner strain, ${p.points} points, −${p.enduranceLost} endurance. Rolled ${p.roll}: ${RESULT[p.result]}`;
    case "forcedSideslip": return `${f}: slid one lane out`;
    case "jostled": return `${f}: driver modifier now ${p.modifier}`;
    case "horseInjured":
      return `${f}: horse ${p.horse} rolled ${p.roll}, ${p.points} injury` + (p.dead ? `, dead (−${p.enduranceLost} endurance)` : "");
    case "wheelCheck": return `${f}: ${p.left ? "left" : "right"} wheel check, rolled ${p.roll} against damage ${p.damage}`;
    case "involuntaryRam": return `${f} rams ${p.against} involuntarily (driver modifier ${p.modifierPenalty}); resolved with combat`;
    case "stuck": return `${f}: stuck, −${p.enduranceLost} endurance`;
    case "exhausted": return `${f}: endurance gone, driver modifier −1`;
    case "flipped": return `${f} ${CAUSE[p._1]}`;
    default: return null;
  }
}

export function resultCard(events) {
  const lines = events.map(describe).filter(Boolean);
  if (!lines.length) return "";
  return `<div class="result-card"><h3>Results</h3><ul>${lines.map((l) => `<li>${l}</li>`).join("")}</ul></div>`;
}
