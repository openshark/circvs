import { trayHTML } from "./dice.js";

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
  driverDown: "lost its driver and flipped",
};

const LASH = {
  none: "no effect",
  brake: "forced to brake",
  swerve: "swerves away",
  movementLoss: "loses movement",
  wound: "driver wounded",
  whipGrabbed: "grabs the whip",
};

const CAR = {
  attacker: "attacker's car damaged",
  both: "both cars damaged",
  none: "no damage",
  defender: "defender's car damaged",
};

export const TARGET = { team: "horses", car: "car" };

export function attackLine(a) {
  const what = a.kind === "lash" && a.target === "car" ? "driver" : TARGET[a.target];
  return `${a.attacker} ${a.involuntary ? "is forced into" : a.kind === "lash" ? "lashes" : "rams"} ${a.defender}'s ${what}`
    + (a.involuntary ? ` (ram${a.modifierPenalty ? `, attacker CDM ${a.modifierPenalty}` : ""})` : "");
}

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
    case "attacked": return attackLine(p._0);
    case "defended":
      return p._1 === "hold" ? `${f} holds`
        : `${f} tries to ${p._1}: ${p.defenderTotal} against ${p.attackerTotal}, ${p.succeeded ? "made it" : "failed and holds"}`;
    case "braked": return `${f} brakes back a square (−2 endurance)`;
    case "evaded": return `${f} evades a lane, paid next move`;
    case "lashedTeam":
      return p.enduranceLost === 0 && p.boost === 0 ? `${f}: lash on a spent team, no effect`
        : `${f}'s horses lashed (${p.attackerTotal} against ${p.defenderTotal}): −${p.enduranceLost} endurance, `
          + `${p.forced ? `must gain` : `may gain`} ${p.boost} MF next move`;
    case "lashedDriver": return `${f}'s driver lashed, factor ${p.factor >= 0 ? "+" : ""}${p.factor}, rolled ${p.roll}: ${LASH[p.result]}`;
    case "swerved": return `${f} swerves a lane`;
    case "movementLoss": return `${f} loses ${p.roll} speed next move`;
    case "wounded": return `${f}'s driver wounded, ${p.hitsLeft} hits left, modifier ${p.modifier}`;
    case "whipGrabbed": return `${f} loses the whip${p.keptBy ? `, ${p.keptBy} keeps it` : ""}`;
    case "carRam": return `${f} rams a car, total ${p.total}: ${CAR[p.result]}`;
    case "wheelDamaged": return `${f}: ${p.left ? "left" : "right"} wheel takes ${p.points} (rolled ${p.roll})`;
    case "markerRemoved":
      return `${f} first into the corner: ${p.egg ? "an egg" : "a dolphin"} comes down (${p.eggs} eggs, ${p.dolphins} dolphins left)`;
    case "finalTurn": return `${f} completes the last stretch: this is the final turn`;
    case "finished": return `${f} crosses the finish line with ${p.remaining} MF left`;
    case "raceOver": return p.standings.length ? `Race over. Winner: ${p.standings[0]}` : "Race over, no finishers";
    case "cutFree": return `${f} cuts a dead horse free, rolled ${p.roll}: ${p.success ? "free" : "failed, no move this turn"}`;
    case "stuck": return `${f}: stuck, −${p.enduranceLost} endurance`;
    case "exhausted": return `${f}: endurance gone, driver modifier −1`;
    case "flipped": return `${f} ${CAUSE[p._1]}`;
    default: return null;
  }
}

/// The event's own roll is its last group of dice; opposed rolls before it only set modifiers.
function tray(event, groups) {
  const p = Object.values(event)[0];
  const faces = groups?.at(-1);
  const total = p.roll ?? p.total;
  return faces && total != null ? trayHTML(faces, total) : "";
}

export function resultCard(events, id, dice = []) {
  const lines = events.map((e, i) => [describe(e), tray(e, dice[i])]).filter(([text]) => text);
  if (!lines.length) return "";
  return `<div class="result-card" data-card="${id}"><h3>Results</h3><ul>${lines.map(([text, tray]) =>
    `<li${tray ? ' class="rolled"' : ""}>${tray}<span>${text}</span></li>`).join("")}</ul></div>`;
}
