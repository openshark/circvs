import { driverCell, whipKind, CAR_LETTER, enduranceCell, wheelsCell, speedBreakdown } from "./chariots.js";
import { speedDetail } from "./speedtip.js";
import { health } from "./health.js";
import { who } from "./names.js";
import { conditions, strainTerms, roughStrain, skidText } from "./conditions.js";

/// Tier 1 of the tables plan: the moving chariot's race log, always in view.
export function raceLog(c, phase, turn, written) {
  const s = c.stats;
  const horses = s.team.horses.map((h, i) => {
    const left = Math.max(h.speed - h.damage, 0);
    return `<span class="horse hp-${health(left, h.speed)}" title="Horse ${i + 1}: ${left} of ${h.speed}">${left}${h.damage ? `<small>/${h.speed}</small>` : ""}</span>`;
  }).join("");
  const bans = [];
  if ((c.noStrainThroughTurn ?? 0) >= turn || s.driver.currentModifier < 0) bans.push("no straining");
  if ((c.noInsideThroughTurn ?? 0) >= turn) bans.push("no moving in");
  const rows = [
    ["Team speed", ((b) => `${speedDetail(`log ${c.faction}`, `${b.speed} (max Turn Speed ${b.max})`, b)}${
      s.team.weather ? ` <small class="sky-term">−${s.team.weather} ${s.team.weather > 1 ? "mud" : "rain"}</small>` : ""}`)(speedBreakdown(s))],
    ["Turn speed", phase ? `${phase.turnSpeed}${phase.strainAdded ? ` + ${phase.strainAdded} whip` : ""}` : written != null ? `${written} locked in` : "–"],
    ["Endurance", `${enduranceCell(s.team)}${c.exhausted ? " (spent)" : ""}`],
    ["Driver", driverCell(s.driver)],
    ["Horses", horses + (s.team.fatigue ? ` <small>−${s.team.fatigue} tired</small>` : "")],
    ["Car", `<span class="car-type car-${s.car.type}">${CAR_LETTER[s.car.type]}</span> · wheels ${wheelsCell(s.car)}`],
    ["Whip", { none: "none", regular: "regular", long: "long" }[whipKind(s.driver)]],
  ];
  // Public conditions that change this chariot's corners and lane changes.
  const cond = conditions();
  if (cond?.cornerSpeedDrop) rows.push(["Corners", `<span class="sky-term">safe speeds −${cond.cornerSpeedDrop} (mud)</span>`]);
  if (roughStrain(c.faction, cond)) rows.push(["Strain roll", `3 dice <span class="sky-term">${strainTerms(c.faction, cond)}</span>`]);
  if (skidText(c.faction, cond)) rows.push(["Lane change", `<span class="sky-term">${skidText(c.faction, cond)}</span>`]);
  if (bans.length) rows.push(["This turn", bans.join(", ")]);
  return `<dl class="race-log faction-${c.faction}"><dt class="whose">Chariot</dt><dd class="whose"><span class="swatch"></span>${who(c.faction)}</dd>${rows.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("")}</dl>`;
}
