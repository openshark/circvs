import { trayHTML } from "./dice.js";
import { settings } from "./settings.js";
import { carType, who, whoOwner } from "./names.js";
import { COSTS } from "./spec.js";

const plain = who;
const expanded = () => settings.expandCharts ? " open" : "";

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
  noHorses: "cut its last horse free and is out of the race",
  reared: "was flipped by its rearing horses",
  pulledOut: "lost its driver to the whip; the team runs on with the empty car",
  wreck: "came to grief on a wreck and flipped",
  thrownOut: "lost its driver to the dust; the team runs away with the car",
  slain: "lost its driver to a blade; the team runs away with the car",
  swerve: "flipped swerving out of a head-on ram",
};

const WEAPON = { dust: "dust", knife: "a knife", smallKnife: "the small knife", spear: "the spear" };
const WEAPON_RESULT = {
  thrownOut: "falls out and is dragged", swerveInto: "swerves into the thrower, both cars damaged",
  eyeWound: "eye wound, straight ahead for two turns", sideslip: "swerves away two lanes",
  blinded: "blinded: two hits, Turn Speed held at half team speed until a 5 or 6",
  blowback: "the wind blows it back: the thrower takes the eye wound",
  killed: "driver killed", majorWound: "major wound, a die of hits", minorWound: "minor wound, one hit",
  horseWound: "nearest horse takes a hit", majorHorseWound: "nearest horse takes a die of hits", horseKilled: "nearest horse killed",
};

const WRECK_LANDING = {
  2: "1 lane left, 3 forward", 3: "2 lanes right, 5 forward", 4: "where it flipped", 5: "2 forward", 6: "1 forward",
  7: "1 lane right, 3 forward", 8: "1 lane left, 1 forward", 9: "1 lane right, 4 forward", 10: "3 lanes right, 2 forward",
  11: "4 lanes right, 6 forward", 12: "3 lanes left, 4 forward",
};

const WRECK_JUMP = { none: "clears it safely", jostle: "driver jostled", carDamaged: "car damaged", flip: "flips" };

const CRITICAL = {
  pulledOut: "pulled out of the car by the whip; the attacker loses the whip",
  severeWound: "severe wound, driver modifier −1",
  armWound: "arm wound, voluntary strain rolls halved for the race",
  eyeWound: "eye wound, can't evade from that side for the race",
  surprise: "taken by surprise, the lash repeats one factor lower",
  deepWound: "deep wound, one more hit",
  none: "no further effect",
  entangled: "entangled in the whip",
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
export const APPROACH = { rear: " from behind", front: " head-on" };

export function attackLine(a) {
  if (a.fromWreck) return `${who(a.attacker)}'s falling wreck lands on ${who(a.defender)}'s ${TARGET[a.target]}`;
  const what = a.kind === "lash" && a.target === "car" ? "driver" : TARGET[a.target];
  return `${who(a.attacker)} ${a.involuntary ? "is forced into" : a.kind === "lash" ? "lashes" : "rams"} ${who(a.defender)}'s ${what}${APPROACH[a.approach] ?? ""}`
    + (a.involuntary ? ` (ram${a.modifierPenalty ? `, attacker CDM ${a.modifierPenalty}` : ""})` : "");
}

const SWERVE = { stay: "stays the course", left: "swerves left", right: "swerves right" };

/// Plain-language lines for chance results, for the result card.
export function describe(event, who = plain) {
  const [kind, p] = Object.entries(event)[0];
  const f = p._0;
  switch (kind) {
    case "standingStart": return `${who(f)}: standing start, −${p.roll}`;
    case "acceleration": return `${who(f)}: first-turn acceleration, 2 dice ${p.roll} − modifier: −${p.lost}`;
    case "criticalHorseHit": return `${who(f)}: critical horse hit on horse ${p.horse}, rolled ${p.roll}: ${p.killed ? "horse killed" : p.extra ? `${p.extra} more hit${p.extra === 1 ? "" : "s"}` : "no more"}`;
    case "weaponThrown": return `${who(f)} uses ${WEAPON[p.weapon]} on ${who(p.at)}, rolled ${p.roll}, total ${p.total}: ${p.hit ? "hit" : "miss"}`;
    case "weaponHit": return `${who(f)} rolls ${p.roll} against ${WEAPON[p.weapon]}: ${WEAPON_RESULT[p.result]}`;
    case "spearSlip": return `${who(f)} checks the spear, rolled ${p.roll}: ${p.hurt ? "hurt by it" : "safe"}`;
    case "blindRecovery": return `${who(f)} tries to clear the dust, rolled ${p.roll}: ${p.recovered ? "sees again" : "still blind"}`;
    case "noKnife": return `${who(f)} has no knife left to cut free with`;
    case "heldOn": return `${who(f)}'s driver hangs on, hoping his team carries him over the line`;
    case "weather": return `Weather, rolled ${p.roll}: ${p.mud ? `mud${p.raining ? " and rain" : ", the rain has stopped"}. Teams −2 speed, corners 3 slower, rougher strain rolls, lane changes may skid`
      : p.raining ? "rain. Teams −1 speed, rougher strain rolls, lane changes may skid" : p.roll === 2 ? "clear for now, rolled again next lap" : p.roll === 1 ? "the rain stops" : "clear"}`;
    case "skid": return `${who(f)} changes lane in the wet, rolled ${p.roll}: ${p.skidded ? "slides one more lane" : "holds the line"}`;
    case "carcass": return `${who(f)}'s dead horse is left on the track, jumped like a wreck at −1`;
    case "strained": return `${who(f)}: whipped, rolled ${p.roll}, +${p.added} MF`;
    case "cornerStrain":
      return p.roll == null ? null
        : `${who(f)}: ${p.detail?.swerve ? "swerve" : "corner"} strain, ${p.points} points, −${p.enduranceLost} endurance. Rolled ${strainTotal(p)}: ${RESULT[p.result]}`;
    case "forcedSideslip": return `${who(f)}: pushed one lane sideways`;
    case "jostled": return `${who(f)}: driver modifier now ${p.modifier}`;
    case "horseInjured":
      return `${who(f)}: horse ${p.horse} rolled ${p.roll}, ${p.points} injury${p.left != null && p.points ? `, health ${p.left + p.points} → ${p.left}` : ""}` + (p.dead ? `, dead (−${p.enduranceLost} endurance)` : "");
    case "wheelCheck":
      return `${who(f)}: ${p.left ? "left" : "right"} wheel check, rolled ${p.roll} against damage ${p.damage}: `
        + (p.roll > p.damage ? "holds" : p.roll === p.damage ? "holds, +1 damage" : "wheel lost");
    case "attacked": return attackLine(p._0);
    case "showdown":
      return `Chicken: ${who(f)} ${SWERVE[p.pick]}, ${who(p.defender)} ${SWERVE[p.answer]}: `
        + (p.crash ? "head-on crash, both hurt" : p.pick === "stay" ? `${who(p.defender)} strains the team` : p.answer === "stay" ? `${who(f)} strains the team` : "a clean miss");
    case "defended":
      return p._1 === "hold" ? `${who(f)} holds`
        : `${who(f)} tries to ${p._1} out of the attack: 2 dice + CDM, ${p.defenderTotal} against the attacker's ${p.attackerTotal}: `
          + `${p.succeeded ? "equal or higher, it works" : "lower, it fails and holds"}`;
    case "braked": return `${who(f)} brakes back a square (−2 endurance)`;
    case "evaded": return `${who(f)} evades a lane, paid next move`;
    case "lashedTeam":
      return p.enduranceLost === 0 && p.boost === 0 ? `${who(f)}: lash on a spent team, no effect`
        : `${who(f)}'s horses lashed (${p.attackerTotal} against ${p.defenderTotal}): −${p.enduranceLost} endurance, `
          + `${p.forced ? `must gain` : `may gain`} ${p.boost} MF next move`;
    case "lashedDriver": return `${who(f)}'s driver lashed, factor ${p.factor >= 0 ? "+" : ""}${p.factor}, rolled ${p.roll}: ${LASH[p.result]}`;
    case "swerved": return `${who(f)} swerves a lane`;
    case "movementLoss": return `${who(f)} loses ${p.roll} speed next move`;
    case "wounded": return `${who(f)}'s driver wounded, ${p.hitsLeft} hits left, modifier ${p.modifier}`;
    case "criticalHit": return `${who(f)}: critical hit, rolled ${p.roll}: ${CRITICAL[p.result]}`;
    case "cutLoose": return `${who(f)}'s driver tries to cut loose: 2 dice ${p.roll} − modifier = ${p.total}, ${p.freed ? "free of the team" : "still dragged"}`;
    case "dragged": return `${who(f)}'s driver is dragged: rolled ${p.roll}, ${p.hits} hit${p.hits === 1 ? "" : "s"}`;
    case "driverKilled": return `${who(f)}'s driver is killed${p.overWreck ? " dragged over a wreck" : " by the dragging"}`;
    case "onFoot": return `${who(f)}'s driver is on his feet and will run for cover`;
    case "ranForCover": return `${who(f)}'s driver runs ${p.path.length} square${p.path.length === 1 ? "" : "s"}`;
    case "climbedWall": return `${who(f)}'s driver tries the wall: rolled ${p.roll}, ${p.escaped ? "over and safe" : "falls back"}`;
    case "ranDown": return `${who(f)} runs down ${who(p.driver)}'s driver, who is killed`;
    case "runDownLoss": return `${who(f)} loses ${p.roll} MF hitting the driver${p.roll > p.now ? `, ${p.roll - p.now} of them off next turn's speed` : ""}`;
    case "draggedRam": return `${who(f)}'s dragged driver is rammed: rolled ${p.roll}, ${p.points} wheel damage taken as ${2 * p.points} hit${p.points === 0 ? "s" : ""}`;
    case "carWrecked": return `${who(f)}'s empty car flips and is wrecked`;
    case "teamDown": return `${who(f)}'s runaway team is stopped by a dead horse and is a wreck now, jumped at +3`;
    case "bolted": return `${who(f)}'s runaway team in the crossing: rolled ${p.roll}, ${p.left === true ? "bolts left" : p.left === false ? "bolts right" : "runs straight on"}`;
    case "teamLeft": return `${who(f)}'s runaway team leaves the track with no driver`;
    case "withdrew": return `${who(f)} leaves the race with its player`;
    case "wreckLanded": return `${who(f)}'s wreck lands, rolled ${p.roll}: ${WRECK_LANDING[p.roll] ?? ""}${p.on ? `, on top of ${who(p.on)}` : ""}`;
    case "wreckJump": return `${who(f)} runs over a wreck: −${p.enduranceLost} endurance of ${p.enduranceRoll}, `
      + `3 dice ${p.roll} − CDM${p.enduranceRoll > p.enduranceLost ? ` + ${p.enduranceRoll - p.enduranceLost} unpaid` : ""} = ${p.total}: ${WRECK_JUMP[p.result]}`;
    case "whipTangle": return `Whip tangle: 2 dice + driver hits left, ${who(f)} ${p.attackerTotal} against ${p.defenderTotal}: `
      + `${p.pulledOut ? `${who(p.pulledOut)} is pulled out` : "a tie, nobody falls"}; ${who(f)} loses the whip`;
    case "whipGrabbed": return `${who(f)} loses the whip${p.keptBy ? `, ${who(p.keptBy)} keeps it` : ""}`;
    case "carRam": return `${who(f)} rams a car, total ${p.total}: ${CAR[p.result]}`;
    case "wheelDamaged": return `${who(f)}: ${p.left ? "left" : "right"} wheel takes ${p.points} (rolled ${p.roll})`;
    case "driverHit": return `${who(f)}: the driver takes the ram, ${p.points} hit${p.points > 1 ? "s" : ""} (rolled ${p.roll})`;
    case "reared": return `${who(f)}'s horses rear: 5 dice + CDM ${p.total} against ${p.speed} MFs: ${p.flipped ? "over it goes" : "the car stays up"}`;
    case "markerRemoved":
      return `${who(f)} first into the corner: ${p.egg ? "an egg" : "a dolphin"} comes down (${p.eggs} eggs, ${p.dolphins} dolphins left)`;
    case "finalTurn": return `${who(f)} completes the last stretch: this is the final turn`;
    case "finished": return `${who(f)} crosses the finish line with ${p.remaining} MF left`;
    case "raceOver": return p.standings.length ? `Race over. Winner: ${whoOwner(p.standings[0])}` : "Race over, no finishers";
    case "foulPlay": return foulPlay(p._0);
    case "bribeOff": return `${who(f)}'s bribe is off: attacked by ${who(p.by)}`;
    case "cutFree": return `${who(f)} cuts a dead horse free, rolled ${p.roll}: ${p.success ? "free" : "failed, no move this turn"}`;
    case "stuck": return `${who(f)}: stuck, −${p.enduranceLost} endurance`;
    case "exhausted": return `${who(f)}: endurance gone, driver modifier −1`;
    case "flipped": return `${who(f)} ${CAUSE[p._1]}`;
    default: return null;
  }
}

const sum = (n) => `${n.toLocaleString()} s`;
const DEVICE = { noAttack: "bribe not to attack", slow: "bribe to slow down", drug: "drugs", sabotage: "sabotage" };

export function foulPlay(p) {
  const head = `${who(p.target)}: ${DEVICE[p.device]}, ${sum(p.spent)} against ${sum(p.security)} security`;
  const rolled = p.roll == null ? "" : `, rolled ${p.roll}`;
  if (!p.effect) return `${head}${rolled}: no effect`;
  switch (p.device) {
    case "noAttack": return `${head}${rolled}: the driver won't attack the briber`;
    case "slow": return `${head}${rolled}: team speed −${p.effect} for the race`;
    case "drug": return `${head}: ${p.effect} injury point${p.effect === 1 ? "" : "s"} on horse${p.horses.length === 1 ? "" : "s"} ${p.horses.join(", ")}, for this race`;
    case "sabotage": return `${head}${rolled}: ${p.left ? "left" : "right"} wheel takes ${p.effect}`;
  }
}

/// One short line per consequence, for the board's clash badges.
export function brief(event) {
  const [kind, p] = Object.entries(event)[0];
  const f = p._0;
  switch (kind) {
    case "showdown": return p.crash ? "chicken: head-on crash" : p.pick === "stay" ? `chicken: ${who(p.defender)} swerves` : p.answer === "stay" ? `chicken: ${who(f)} swerves` : "chicken: both swerve";
    case "defended":
      return p._1 === "hold" ? `${who(f)} holds`
        : `${who(f)} ${p._1}s ${p.defenderTotal}–${p.attackerTotal}: ${p.succeeded ? "escapes" : "fails"}`;
    case "horseInjured": return `${who(f)} horse ${p.horse}: ${p.dead ? "dead" : p.points ? `−${p.points}` : "unhurt"}`;
    case "lashedTeam": return p.enduranceLost || p.boost ? `${who(f)} team −${p.enduranceLost} end, +${p.boost} MF` : `${who(f)} team: no effect`;
    case "lashedDriver": return `${who(f)} driver ${p.attackerTotal}–${p.defenderTotal}: ${LASH[p.result]}`;
    case "wounded": return `${who(f)} driver wounded, ${p.hitsLeft} hits left`;
    case "criticalHit": return `${who(f)} critical: ${CRITICAL[p.result].split(",")[0]}`;
    case "wreckJump": return `${who(f)} wreck jump: ${WRECK_JUMP[p.result]}`;
    case "cutLoose": return `${who(f)} driver ${p.freed ? "cut loose" : "still dragged"}`;
    case "heldOn": return `${who(f)} driver hangs on`;
    case "driverKilled": return `${who(f)} driver killed`;
    case "ranDown": return `${who(f)} ran down ${who(p.driver)}'s driver`;
    case "climbedWall": return p.escaped ? `${who(f)} driver over the wall` : `${who(f)} driver fell back`;
    case "whipTangle": return p.pulledOut ? `${who(p.pulledOut)} pulled out` : "whip tangle: tie";
    case "whipGrabbed": return `${who(f)} loses the whip`;
    case "carRam": return `cars: ${CAR[p.result]}`;
    case "wheelDamaged": return `${who(f)} ${p.left ? "left" : "right"} wheel −${p.points}`;
    case "driverHit": return `${who(f)} driver −${p.points}`;
    case "reared": return `${who(f)} horses rear: ${p.flipped ? "flips" : "stays up"}`;
    case "movementLoss": return `${who(f)} −${p.roll} MF next move`;
    case "swerved": return `${who(f)} swerves`;
    case "braked": return `${who(f)} brakes back`;
    case "evaded": return `${who(f)} evades a lane`;
    case "flipped": return `${who(f)} flips`;
    default: return describe(event)?.replace(/<[^>]+>/g, "") ?? null;
  }
}

let tables = null;

export async function loadTables() {
  tables = await (await fetch("/api/tables")).json();
}

const span = (b) => b.low == null ? `${b.high} or less` : b.high == null ? `${b.low}+` : b.low === b.high ? `${b.low}` : `${b.low}–${b.high}`;
const hits = (b, n) => (b.low == null || n >= b.low) && (b.high == null || n <= b.high);

function bandTable(title, head, bands, n, label, open = expanded()) {
  return `<details class="chart"${open}><summary>${title}</summary><table><tr><th>${head}</th><th>Result</th></tr>${bands.map((b) =>
    `<tr${hits(b, n) ? ' class="hit"' : ""}><td>${span(b)}</td><td>${label(b.result)}</td></tr>`).join("")}</table></details>`;
}

const LASH_CODE = { none: "—", brake: "B", swerve: "S", movementLoss: "M", wound: "W", whipGrabbed: "G" };

const STRAIN_CODE = { none: "—", sideslip: "S", doubleSideslip: "SS", jostle: "J", leftHorse: "LH", rightHorse: "RH", flip: "F" };

/// 7.3.2: rows are 3 dice minus CDM (4 or less to 18 or more), columns strain points; `full` shows all rows, else those around this check.
function cornerChart(p, full = false, open = expanded()) {
  const first = 4, last = first + tables.corner.length - 1;
  const col = p.points == null ? null : Math.min(p.points, 9);
  const top = full || p.row == null ? first : Math.max(first, Math.min(p.row - 2, last - 4));
  const rows = tables.corner.slice(top - first, full ? undefined : top - first + 5).map((row, k) => {
    const r = top + k;
    const label = r === first ? `${r}−` : r === last ? `${r}+` : r;
    return `<tr${r === p.row ? ' class="hit-row"' : ""}><th>${label}</th>${row.map((x, i) =>
      `<td${r === p.row && i + 1 === col ? ' class="hit"' : ""}>${STRAIN_CODE[x]}</td>`).join("")}</tr>`;
  }).join("");
  const head = [1, 2, 3, 4, 5, 6, 7, 8, "9+"].map((c, i) => `<th${i + 1 === col ? ' class="hit"' : ""}>${c}</th>`).join("");
  return `<details class="chart"${open}><summary>Corner strain chart</summary><table><tr><th>Roll</th>${head}</tr>${rows}</table>
    <p class="hint">Row: 3 dice, plus rain or mud and a lopsided car, minus CDM. Column: strain points. S sideslip · SS double sideslip · J jostle · LH/RH left/right horse · F flip</p></details>`;
}

const signed = (n) => n < 0 ? `−${-n}` : `+${n}`;

const CAR_MOD = { light: -3, normal: 0, heavy: 3 };
const add = (faces) => faces.reduce((a, b) => a + b, 0);

/// The parts of a roll's modifier, `a` being the attack it belongs to; empty when the event doesn't say where it came from.
function modifierTerms(kind, p, mod, a, attacking) {
  const split = (extra, name, rest = "CDM") => [[mod - extra, rest], [extra, name]];
  switch (kind) {
    case "wheelCheck": return [[mod, "lopsided car"]];
    case "whipTangle": return [[mod, "hits left"]];
    case "carRam": return split(a?.modifierPenalty ?? 0, "forced ram", "CDM difference");
    case "weaponHit": return [[mod, "CDM"]];
    case "defended": case "lashedTeam": case "lashedDriver":
      return attacking ? split(a?.modifierPenalty ?? 0, "forced ram") : split(kind === "defended" && p._1 === "evade" && a?.approach === "rear" ? -2 : 0, "from behind");
    case "horseInjured": case "wheelDamaged": case "driverHit": {
      if (!a) return [];
      const other = p._0 === a.attacker ? a.defender : a.attacker, type = carType(other), car = CAR_MOD[type] ?? 0;
      return [[car, `${other === a.attacker ? "attacker" : "defender"}'s ${type} car`], [mod - car, a.approach === "front" ? "head-on crash" : "wheel blades"]];
    }
    default: return [];
  }
}

/// "9 −3 attacker's light car = 6", or nothing for a roll with no modifier.
function working(kind, p, faces, total, a, attacking) {
  const terms = total === add(faces) ? [] : modifierTerms(kind, p, total - add(faces), a, attacking).filter(([n]) => n);
  return terms.length ? `${add(faces)} ${terms.map(([n, w]) => `${signed(n)} ${w}`).join(" ")} = ${total < 0 ? signed(total) : total}` : "";
}

/// The calculation goes at the top of the roll's chart, or in a fold of its own when it has none.
function withWorking(html, lines, tone = "") {
  if (tone === "bad") html = html.replace('<details class="chart', '<details class="chart bad');
  const calc = lines.filter(Boolean).map((l) => `<p class="working">${l}</p>`).join("");
  if (!calc) return html;
  return html.includes("</summary>") ? html.replace("</summary>", `</summary>${calc}`)
    : `<details class="chart modifiers"${expanded()}><summary>Modifiers</summary>${calc}</details>`;
}

const strainTotal = ({ roll, detail: d }) => roll - (d?.modifier ?? 0) + (d?.weatherRoll ?? 0) + (d?.lopsided ?? 0);

/// 7.3.2, 27.8.3, 27.9.2: the roll and what was added to reach its chart row.
function strainSum(p) {
  const d = p.detail ?? {};
  const terms = [d.modifier && `${signed(-d.modifier)} CDM`,
    d.weatherRoll && `<span class="weather">${signed(d.weatherRoll)} ${d.mud ? "mud" : "rain"}</span>`,
    d.lopsided && `${signed(d.lopsided)} lopsided car`].filter(Boolean);
  return terms.length ? `${p.roll} ${terms.join(" ")} = ${strainTotal(p)}` : "";
}

/// Races logged before `StrainDetail` lack the CDM. It is taken from the table only if it accounts for the row.
export function withCdm(event, cdms) {
  const p = event.cornerStrain;
  if (p?.row == null || p.detail) return event;
  const last = 3 + (tables?.corner.length ?? 15);
  const modifier = cdms.find((m) => Math.min(Math.max(p.roll - m, 4), last) === p.row);
  return modifier == null ? event : { cornerStrain: { ...p, detail: { modifier } } };
}

/// Races logged before `left` get it from `chariots` as they stood after these events, walked back through the injuries.
export function withHealth(events, chariots) {
  const left = {};
  for (let k = events.length - 1; k >= 0; k--) {
    const p = events[k].horseInjured;
    const h = p && chariots.find((c) => c.faction === p._0)?.stats.team.horses[p.horse - 1];
    if (!h || p.left != null) continue;
    const key = `${p._0}${p.horse}`, now = left[key] ?? Math.max(h.speed - h.damage, 0);
    left[key] = now + p.points;
    events[k] = { horseInjured: { ...p, left: now } };
  }
}

/// 6.5.1.1, 27.9.3: how a check's points came about, weather included.
export function strainWorking(p) {
  const d = p.detail;
  if (d?.swerve) return `<p class="strain-working">Swerving out of a head-on ram: ${p.points} points</p>`;
  if (d?.speed == null) return "";
  const parts = [d.turnSpeed != null ? `Turn Speed ${d.turnSpeed}` : "speed of its last move",
    d.strainAdded && `whip +${d.strainAdded}`, d.lashAdded && `lash +${d.lashAdded}`, d.evasion && `evasion owed +${d.evasion}`].filter(Boolean);
  const corner = d.mud ? `<strong class="weather">Lane ${d.lane} corner speed ${d.cornerSpeed}</strong> (${d.laneSpeed}, mud −${d.laneSpeed - d.cornerSpeed})`
    : `Lane ${d.lane} corner speed ${d.cornerSpeed}`;
  const speed = `Speed ${d.speed} MF (${parts.join(", ")}) against ${corner}: ${p.points} point${p.points === 1 ? "" : "s"}`;
  return `<p class="strain-working">${speed}</p>`;
}

/// The latest roll read against each chart, for the charts panel.
const lastRolls = {};

/// 7.3.2, 9.4.2, 9.5, 9.5.4, 9.5.5: the chart behind a roll, with the row (or cell) it landed on.
function chart(event) {
  if (!tables) return "";
  const [kind, p] = Object.entries(event)[0];
  if (kind === "weaponHit") lastRolls[p.weapon === "smallKnife" ? "knife" : p.weapon] = p;
  if (["carRam", "wheelDamaged", "horseInjured", "lashedDriver", "criticalHit", "wreckLanded", "wreckJump", "criticalHorseHit", "bolted"].includes(kind) || (kind === "cornerStrain" && p.row != null)) {
    lastRolls[kind] = p;
  }
  if (kind === "carRam") return bandTable("Car damage table", "3 dice + CDM", tables.carRam, p.total, (r) => CAR[r]);
  if (kind === "wheelDamaged") return bandTable("Wheel damage chart", "2 dice ± car", tables.wheel, p.roll, (r) => `${r} points`);
  if (kind === "horseInjured") {
    return bandTable("Horse injury table", "2 dice ± car", tables.horse, p.roll, (r) => r ? `${r} point${r > 1 ? "s" : ""}` : "no injury");
  }
  if (kind === "cornerStrain") return p.row == null ? "" : strainWorking(p) + withWorking(cornerChart(p), [strainSum(p)], toneOf(kind, p));
  if (kind !== "lashedDriver") return "";
  return lashChart(p);
}

function lashChart(p, open = expanded()) {
  const col = p.factor == null ? -1 : Math.min(Math.max(p.factor, -4), 5) + 4;
  const head = [-4, -3, -2, -1, 0, 1, 2, 3, 4, 5].map((f, i) => `<th${i === col ? ' class="hit"' : ""}>${f > 0 ? "+" : ""}${who(f)}</th>`).join("");
  const rows = tables.lash.map((row, r) => `<tr${r + 2 === p.roll ? ' class="hit-row"' : ""}><th>${r + 2}</th>${row.map((x, i) =>
    `<td${r + 2 === p.roll && i === col ? ' class="hit"' : ""}>${LASH_CODE[x]}</td>`).join("")}</tr>`).join("");
  return `<details class="chart lash"${open}><summary>Lash factor chart</summary><table><tr><th>Roll</th>${head}</tr>${rows}</table>
    <p class="hint">B brake · S swerve · M movement loss · W wound · G whip grabbed · — no effect</p></details>`;
}

function tray(p, groups) {
  const total = p.roll ?? p.total;
  return groups?.length && total != null ? trayHTML(groups.at(-1), total, typeof p._0 === "string" ? p._0 : undefined) : "";
}

/// What a roll did to a chariot, as opposed to the roll itself.
const OUTCOMES = new Set(["braked", "evaded", "swerved", "movementLoss", "wounded", "whipGrabbed", "flipped", "whipTangle",
  "forcedSideslip", "jostled", "exhausted", "stuck", "showdown", "finished", "finalTurn", "raceOver"]);

/// Kinds that open a new event on the card; the rest are consequences of the one before.
const OPENERS = new Set(["attacked", "cornerStrain", "wreckJump", "weaponThrown", "blindRecovery", "strained", "cutFree", "cutLoose", "skid",
  "weather", "foulPlay", "acceleration", "standingStart", "bolted", "markerRemoved", "finished", "teamLeft", "withdrew", "raceOver"]);

/// Whether a result went well for the chariot it names, not for the attacker.
function toneOf(kind, p) {
  const good = {
    defended: () => p.succeeded, cornerStrain: () => p.result === "none", wreckJump: () => p.result === "none",
    horseInjured: () => !p.points, wheelDamaged: () => !p.points, driverHit: () => !p.points,
    lashedDriver: () => p.result === "none" || p.result === "whipGrabbed", lashedTeam: () => !p.enduranceLost,
    carRam: () => p.result === "none" ? null : p.result === "defender", wheelCheck: () => p.roll > p.damage,
    skid: () => !p.skidded, cutFree: () => p.success, cutLoose: () => p.freed, climbedWall: () => p.escaped,
    blindRecovery: () => p.recovered, weaponThrown: () => p.hit, spearSlip: () => !p.hurt, reared: () => !p.flipped, criticalHorseHit: () => !p.killed && !p.extra,
    criticalHit: () => p.result === "none", strained: () => true, braked: () => true, evaded: () => true, finished: () => true,
    weaponHit: () => false, swerved: () => false, movementLoss: () => false, wounded: () => false, whipGrabbed: () => false, flipped: () => false,
    forcedSideslip: () => false, jostled: () => false, exhausted: () => false, stuck: () => false, dragged: () => false, driverKilled: () => false,
  }[kind]?.();
  return good == null ? "" : good ? "good" : "bad";
}

const mark = (tone) => tone ? `<b class="${tone}">${tone === "good" ? "✓" : "✗"}</b> ` : "";
const strong = (tone, text) => `<strong class="verdict ${tone}">${text}</strong>`;
const tag = (faction) => `<span class="name-tag faction-${faction}"><span class="swatch"></span>${who(faction)}</span>`;
const capital = (html) => html.replace(/^(<[^>]+>)?([a-z])/, (_, open, c) => (open ?? "") + c.toUpperCase());

/// The event's text without the name that opens it, which stands over the dice; the result is the text after its last colon.
function detail(event, faction, tone) {
  const lead = faction ? tag(faction) : "";
  const text = describe(event, tag);
  const rest = lead && text.startsWith(lead) ? text.slice(lead.length) : text;
  const at = rest.lastIndexOf(": ");
  const marked = at < 0 ? rest : `${rest.slice(0, at + 2)}${strong(tone, rest.slice(at + 2))}`;
  return mark(tone) + (rest === text ? marked : capital(marked.replace(/^(?:'s|:)?\s*/, "")));
}

const side = (label, dice = "", cls = "") => `<div class="side ${cls}">${label}${dice}</div>`;

function attackWords(a) {
  const verb = a.fromWreck ? "wreck hits" : a.involuntary ? "forced to ram" : a.kind === "lash" ? "lashes" : "rams";
  const target = a.kind === "lash" && a.target === "car" ? "driver" : TARGET[a.target];
  const notes = [APPROACH[a.approach]?.trim(), a.modifierPenalty && `CDM ${signed(a.modifierPenalty)}`].filter(Boolean);
  return `<div class="attack-words"><span>${verb}</span> <span>${target}</span>${notes.map((n) => ` <small>${n}</small>`).join("")}</div>`;
}

const isOpposed = (l) => l?.p.attackerTotal != null && l.p.defenderTotal != null && l.dice?.length >= 2;
const saysOutcome = (l, next) => (l?.kind === "defended" && l.p.succeeded && ["braked", "evaded"].includes(next?.kind))
  || (l?.kind === "lashedDriver" && next?.kind === "wounded");

/// Ties go to the defender (9.3.2, 9.4.1); a driver lash has no winner, only a factor.
function opposedLine({ e, kind, p, dice, attacker, attack }, before, after) {
  const tie = p.attackerTotal === p.defenderTotal;
  const winner = p.attackerTotal > p.defenderTotal ? "attacker" : tie && kind === "lashedDriver" ? null : "defender";
  const cls = (s) => winner ? winner === s ? "won" : "lost" : "";
  const tone = toneOf(kind, p);
  let text = detail(e, p._0, tone);
  if (kind === "defended") {
    text = mark(tone) + strong(tone, saysOutcome({ kind, p }, after) ? describe(after.e, tag) : `${p._1 === "brake" ? "Brake" : "Evade"} ${p.succeeded ? "works" : "fails"}`);
  } else if (kind === "lashedDriver") {
    const wound = after?.kind === "wounded" ? `, ${after.p.hitsLeft} hits left, modifier ${after.p.modifier}` : "";
    text = `${mark(tone)}Factor ${signed(p.factor)}, rolled ${p.roll}: ${strong(tone, LASH[p.result] + wound)}`;
  }
  const chartRoll = kind === "lashedDriver" && dice.length >= 3
    ? side(`<span class="chart-label">Chart roll</span>`, trayHTML(dice.at(-1), p.roll, attacker), "chart-roll") : "";
  const sums = [["Attack", dice[0], p.attackerTotal, true], ["Defence", dice[1], p.defenderTotal, false]].map(([word, faces, total, attacking]) => {
    const sum = working(kind, p, faces, total, attack, attacking);
    return sum && `${word}: ${sum}`;
  });
  return `<li class="opposed">${side(tag(attacker), trayHTML(dice[0], p.attackerTotal, attacker), cls("attacker"))}`
    + (before?.kind === "attacked" ? attackWords(before.p._0) : "")
    + side(tag(p._0), trayHTML(dice[1], p.defenderTotal, p._0), cls("defender"))
    + `${chartRoll}<p>${text}${tie && winner ? ` <small class="tie">defender wins tie</small>` : ""}</p>${withWorking(chart(e), sums, tone)}</li>`;
}

function resultLine(l, before, after) {
  const { e, kind, p } = l;
  if (kind === "attacked") {
    if (isOpposed(after)) return "";
    const held = after?.kind === "defended" && after.p._1 === "hold";
    return `<li class="unopposed">${tag(p._0.attacker)} ${attackWords(p._0)} ${tag(p._0.defender)}${held ? " holds" : ""}</li>`;
  }
  if ((kind === "defended" && p._1 === "hold") || saysOutcome(before, l)) return "";
  if (isOpposed(l)) return opposedLine(l, before, after);
  const faction = typeof p._0 === "string" ? p._0 : null;
  const tone = toneOf(kind, p);
  const roll = tray(kind === "cornerStrain" && p.roll != null ? { ...p, roll: strainTotal(p) } : p, l.dice);
  const total = p.roll ?? p.total;
  const sums = roll && kind !== "cornerStrain" ? [working(kind, p, l.dice.at(-1), total, l.attack)] : [];
  if (roll) return `<li class="rolled">${side(faction ? tag(faction) : "", roll)}<span class="detail">${detail(e, faction, tone)}</span>${withWorking(chart(e), sums, tone)}</li>`;
  const text = describe(e, tag);
  return OUTCOMES.has(kind) ? `<li class="outcome ${tone}">${mark(tone)}${text}</li>` : `<li>${text}</li>`;
}

const isForced = (e) => e.attacked?._0?.involuntary === true;

/// The attack still being settled when a card opens with its defence or damage.
export const lastAttack = (earlier) => earlier.findLast((e) => e.attacked)?.attacked._0;

/// `stacked`: an older card, collapsed to its first line. A forced attack stays open until acknowledged.
/// `attack`: see `lastAttack`.
export function resultCard(events, id, dice = [], { stacked = false, acked = false, attack } = {}) {
  let attacker = attack?.attacker, group = 0;
  const lines = events.map((e, i) => {
    const [kind, p] = Object.entries(e)[0];
    if (kind === "attacked") attacker = p._0.attacker;
    if (OPENERS.has(kind) || kind === "moved") {
      group += 1;
      attack = kind === "attacked" ? p._0 : null;
    }
    return { e, kind, p, dice: dice[i], attacker, attack, group, text: describe(e) };
  }).filter((l) => l.text);
  if (!lines.length) return "";
  const forced = events.some(isForced);
  const groups = [];
  lines.forEach((l, i) => {
    if (groups.at(-1)?.group !== l.group) {
      const actor = l.kind === "attacked" ? l.attacker : l.p._0;
      groups.push({ group: l.group, faction: typeof actor === "string" ? ` faction-${actor}` : "", html: "" });
    }
    groups.at(-1).html += resultLine(l, lines[i - 1], lines[i + 1]);
  });
  const body = groups.map((g) => `<ul class="event${g.faction}">${g.html}</ul>`).join("");
  const hold = forced && !acked;
  const ok = hold ? `<button type="button" class="ack" data-ack="${id}">OK</button>` : "";
  const cls = `result-card${forced ? " forced" : ""}`;
  if (stacked && !hold) {
    return `<details class="${cls}" data-card="${id}"><summary>${lines[0].text}${lines.length > 1 ? ` <small>+${lines.length - 1} more</small>` : ""}</summary>${body}</details>`;
  }
  const title = forced ? "Results: forced attack" : "Results";
  return `<div class="${cls}" data-card="${id}"><h3>${title}</h3>${body}${ok}</div>`;
}

const grid = (title, head, rows, note = "") => `<details class="chart" open><summary>${title}</summary><table>
  <tr>${head.map((h) => `<th>${h}</th>`).join("")}</tr>${rows.map((r) => `<tr>${r.map((c, i) => i ? `<td>${c}</td>` : `<th>${c}</th>`).join("")}</tr>`).join("")}
  </table>${note ? `<p class="hint">${note}</p>` : ""}</details>`;

/// One result per roll from `first` up, neighbours alike joined into a band; `open`: the ends catch everything beyond.
function bands(results, first, open = false) {
  const out = [];
  results.forEach((result, i) => {
    if (out.length && out.at(-1).result === result) out.at(-1).high = first + i;
    else out.push({ low: first + i, high: first + i, result });
  });
  if (open) { out[0].low = null; out.at(-1).high = null; }
  return out;
}

const anchored = (id, html) => html.replace("<details", `<details id="chart-${id}"`);

const rolled = (id, title, head, rows, n, label, note = "") =>
  anchored(id, bandTable(title, head, rows, n, label, " open").replace("</details>", `${note ? `<p class="hint">${note}</p>` : ""}</details>`));

/// Every chart, each highlighting the last roll made on it. /lobby#chart-ID opens one.
export function allCharts(track) {
  if (!tables) return "<p class=\"hint\">Charts are loading.</p>";
  const open = " open";
  const last = (k) => lastRolls[k] ?? {};
  const lanes = [...new Set(Object.values(track.squares).filter((s) => s.safeSpeed).map((s) => `${s.lane}:${s.safeSpeed}`))]
    .map((x) => x.split(":").map(Number)).sort((a, b) => a[0] - b[0]);
  const pts = ["0 points", "1 point", "2 points"];
  return `<section class="chart-group"><h3>Movement and corners</h3>
    ${anchored("safe-speed", grid("Safe corner speed by lane", ["Lane", "Safe speed"], lanes))}
    ${anchored("strain", cornerChart({ points: last("cornerStrain").points, row: last("cornerStrain").row }, true, open))}</section>
  <section class="chart-group"><h3>Combat</h3>
    ${anchored("lash", lashChart({ factor: last("lashedDriver").factor, roll: last("lashedDriver").roll }, open))}
    ${anchored("horse", bandTable("Horse injury table", "2 dice ± car", tables.horse, last("horseInjured").roll, (r) => r ? `${r} point${r > 1 ? "s" : ""}` : "no injury", open))}
    ${anchored("car", bandTable("Car damage table", "3 dice + CDM", tables.carRam, last("carRam").total, (r) => CAR[r], open))}
    ${anchored("wheel", bandTable("Wheel damage chart", "2 dice ± car", tables.wheel, last("wheelDamaged").roll, (r) => `${r} points`, open))}</section>
  <section class="chart-group"><h3>Preparing a chariot</h3>
    ${grid("Driver hit boxes", ["d6 + driver points", "Hits"], tables.driverHits.map((h, i) => [i + 1, h]))}
    ${grid("Team speed", ["Points", 1, 2, 3, 4, 5, 6], tables.teamSpeed.map((row, i) => [pts[i], ...row.map((s) => s.join(" "))]),
      "Horse speeds, horse 1 first, by d6.")}
    ${grid("Endurance", ["Points", 1, 2, 3, 4, 5, 6], tables.endurance.map((row, i) => [pts[i], ...row]), "By d6.")}
    ${grid("Cars", ["Car", "Points", "Opponent's damage rolls"], tables.cars.map((c) => [c.type, c.cost, c.opponentDamageModifier > 0 ? `+${c.opponentDamageModifier}` : c.opponentDamageModifier]))}</section>
  <section class="chart-group"><h3>Advanced Game</h3>
    ${rolled("critical", "Critical hits", "2 dice", bands(tables.critical, 2), last("criticalHit").roll, (r) => CRITICAL[r],
      "After each wound from a lash at the driver. Entangled: each driver rolls 2 dice + hits left, and the lower is pulled out.")}
    ${rolled("wreck-landing", "Wreck location", "2 dice", bands(Object.values(WRECK_LANDING), 2), last("wreckLanded").roll, (r) => r,
      "From the square it flipped in: forward first, then the driver's left or right.")}
    ${rolled("wreck-jump", "Running over wrecks", "3 dice − CDM", bands(tables.wreckJump, 3, true), last("wreckJump").total, (r) => WRECK_JUMP[r],
      "A die of endurance is paid first; add what the team can't pay. Add 3 for a runaway team stopped by a dead horse, take 1 off for a horse carcass. Car damaged: each wheel takes a die − 3.")}</section>
  <section class="chart-group"><h3>Optional rules</h3>
    ${anchored("spec", grid("Specification Chart", ["Choice", "Points"], COSTS, "Up to 32 points for each chariot."))}
    ${rolled("dust", "Pouch of dust", "2 dice + target's CDM", bands(tables.dust, 2, true), last("dust").roll, (r) => WEAPON_RESULT[r],
      "Costs 1 MF. Hits on 10 or more: 2 dice + CDM.")}
    ${rolled("knife", "Knives", "2 dice + target's CDM", bands(tables.knife, 2, true), last("knife").roll, (r) => WEAPON_RESULT[r],
      "Costs 1 MF. Hits on 3 or less: a die for each square of range, − CDM. The small knife adds 1 for each square.")}
    ${rolled("spear", "Spear", "2 dice", bands(tables.spear, 2), last("spear").roll, (r) => WEAPON_RESULT[r],
      "Costs 2 MF. Hits on 10 or more: 2 dice + CDM. When the carrier strains in a corner, rams or is rammed, 2 dice − CDM of 10 or more turns it on him.")}
    ${rolled("horse-critical", "Critical horse hits", "2 dice", bands(tables.criticalHorse, 2), last("criticalHorseHit").roll,
      (r) => r == null ? "horse killed" : r ? `${r} more point${r > 1 ? "s" : ""}` : "no more", "After each ram on the horses that leaves the horse alive.")}
    ${anchored("weather", grid("Weather", ["1 die", "Result"], [["1", "rain; roll again, and a 1 is mud at once"], ["2", "clear, rolled again when the leader starts a lap"], ["3–6", "clear"]],
      "Rolled before turn 1. In rain, a 1 on any even turn stops it. Rain turns to mud once a chariot has come through three corners in it."))}
    ${anchored("rain", grid("Rain and mud", ["Effect", "Rain", "Mud"], [["Team speed", "−1", "−2"], ["Safe corner speed", "—", "−3"],
      ["Corner strain roll, light car", "+3", "+4"], ["normal car", "+2", "+3"], ["heavy car", "+1", "+2"],
      ["Lane change slides on, light car", "5–6", "5–6"], ["normal car", "5", "5"], ["heavy car", "never", "never"]]))}</section>
  <section class="chart-group"><h3>Figure 8</h3>
    ${rolled("bolting", "Runaway team at the crossing", "1 die", bands(["bolts left", ...Array(4).fill("runs straight on"), "bolts right"], 1), last("bolted").roll, (r) => r)}</section>`;
}

const pickTable = (title, head, rows, hit, note = "") => `<details class="chart" open><summary>${title}</summary><table>
  <tr>${head.map((h) => `<th>${h}</th>`).join("")}</tr>${rows.map((r, k) => `<tr${k === hit ? ' class="hit-row"' : ""}>${r.map((c, i) =>
    i ? `<td${k === hit ? ' class="hit"' : ""}>${c}</td>` : `<th>${c}</th>`).join("")}</tr>`).join("")}
  </table>${note ? `<p class="hint">${note}</p>` : ""}</details>`;

/// 3.6: the charts behind each preparation choice, the chosen row highlighted.
export function setupCharts(p) {
  if (!tables) return "<p class=\"hint\">Charts are loading.</p>";
  const pts = ["0 pts", "1 pt", "2 pts"];
  const d6 = [1, 2, 3, 4, 5, 6];
  const car = tables.cars.findIndex((c) => c.type === p.car);
  return `${pickTable("Driver hit boxes", ["Driver", ...d6], pts.map((l, i) => [`+${i}`, ...d6.map((r) => tables.driverHits[r + i - 1])]), p.driver, "By d6.")}
    ${pickTable("Cars", ["Car", "Cost", "Damage rolls against chariots it hits"], tables.cars.map((c) => [c.type, c.cost, c.opponentDamageModifier > 0 ? `+${c.opponentDamageModifier}` : c.opponentDamageModifier]), car)}
    ${pickTable("Endurance", ["Points", ...d6], tables.endurance.map((row, i) => [pts[i], ...row]), p.endurance, "By d6.")}
    ${pickTable("Team speed", ["Points", ...d6], tables.teamSpeed.map((row, i) => [pts[i], ...row.map((s) => s.join(" "))]), p.teamSpeed, "Horse speeds, horse 1 first, by d6.")}`;
}

export function setupRanges() {
  if (!tables) return null;
  const range = (xs) => { const lo = Math.min(...xs), hi = Math.max(...xs); return lo === hi ? `${lo}` : `${lo}–${hi}`; };
  return {
    hits: [0, 1, 2].map((i) => range([1, 2, 3, 4, 5, 6].map((r) => tables.driverHits[r + i - 1]))),
    speed: tables.teamSpeed.map((row) => range(row.map((s) => s.reduce((a, b) => a + b, 0)))),
    endurance: tables.endurance.map((row) => range(row)),
    damage: Object.fromEntries(tables.cars.map((c) => [c.type, c.opponentDamageModifier])),
  };
}
