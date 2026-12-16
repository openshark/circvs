import { driverCell, CAR_LETTER, enduranceCell, wheelsCell, speedBreakdown } from "./chariots.js";
import { health } from "./health.js";
import { who } from "./names.js";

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
    ["Team speed", (({ speed, max, title }) => `<span class="calc" title="${title}">${speed} (max Turn Speed ${max})</span>`)(speedBreakdown(s))],
    ["Turn speed", phase ? `${phase.turnSpeed}${phase.strainAdded ? ` + ${phase.strainAdded} whip` : ""}` : written != null ? `${written} locked in` : "–"],
    ["Endurance", `${enduranceCell(s.team)}${c.exhausted ? " (spent)" : ""}`],
    ["Driver", driverCell(s.driver)],
    ["Horses", horses + (s.team.fatigue ? ` <small>−${s.team.fatigue} tired</small>` : "")],
    ["Car", `<span class="car-type car-${s.car.type}">${CAR_LETTER[s.car.type]}</span> · wheels ${wheelsCell(s.car)}`],
    ["Whip", s.driver.hasWhip ? "yes" : "lost"],
  ];
  if (bans.length) rows.push(["This turn", bans.join(", ")]);
  return `<dl class="race-log faction-${c.faction}"><dt class="whose">Chariot</dt><dd class="whose"><span class="swatch"></span>${who(c.faction)}</dd>${rows.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("")}</dl>`;
}
