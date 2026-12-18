// 27.1: the 32-point Specification Chart.
export const TOTAL = 32;
const range = (a, b, step = 1) => Array.from({ length: (b - a) / step + 1 }, (_, i) => a + i * step);
const WHIP = { none: 0, regular: 2, long: 4 };
const BLADE = { "": 0, regular: 4, long: 6 };
const BOTH = { regular: 7, long: 11 };

export const DEFAULT = { horses: [6, 5, 4, 5], driver: 1, hits: 6, whip: "regular", leftWheel: 8, rightWheel: 8, endurance: 25 };

const bladeCost = (s) => (s.leftBlades && s.leftBlades === s.rightBlades ? BOTH[s.leftBlades] : BLADE[s.leftBlades ?? ""] + BLADE[s.rightBlades ?? ""]);

const ARMS = { dust: 1, knife: 2, spear: 4 };

export const cost = (s) => Object.entries(ARMS).reduce((t, [k, v]) => t + (s[k] ? v : 0), 0) + s.horses.reduce((t, h) => t + h - 1, 0) + 5 * s.driver + (s.hits / 2 - 1) + WHIP[s.whip]
  + (s.leftWheel / 2 - 1) + (s.rightWheel / 2 - 1) + (s.endurance - 20) / 5 + bladeCost(s);

/// 27.1: what each choice costs, for the charts panel.
export const COSTS = [
  ["Each horse, speed 1–8", "speed − 1"],
  ["Driver modifier +0 to +3", "5 each"],
  ["Driver hit boxes 2–12", "hits ÷ 2 − 1"],
  ["Whip", `regular ${WHIP.regular}, long ${WHIP.long}`],
  ["Each wheel, 2–10 boxes", "boxes ÷ 2 − 1"],
  ["Blades, one wheel", `regular ${BLADE.regular}, long ${BLADE.long}`],
  ["Blades, both wheels alike", `regular ${BOTH.regular}, long ${BOTH.long}`],
  ["Endurance 20–80", "1 for each 5 over 20"],
  ["Weapons", `dust ${ARMS.dust}, knife ${ARMS.knife}, spear ${ARMS.spear}`],
];

/// 27.1.2a: horse one fastest, then four, two, three.
export function orderProblem([h1, h2, h3, h4]) {
  if (h4 > h1) return "Horse 4 may not be faster than horse 1.";
  if (h2 > h4) return "Horse 2 may not be faster than horse 4.";
  if (h3 > h2) return "Horse 3 may not be faster than horse 2.";
  return null;
}

const pts = (n) => `${n} pt${n === 1 ? "" : "s"}`;
const select = (name, values, label, costOf, value) => `<label class="spec-field"><span>${label}</span><select name="${name}">${values.map((v) =>
  `<option value="${v}"${String(v) === String(value) ? " selected" : ""}>${v === "" ? "none" : v} · ${pts(costOf(v))}</option>`).join("")}</select></label>`;

export const chart = (id, text) => `<a href="/lobby#chart-${id}" target="_blank" rel="noopener">${text}</a>`;

export function fields(s = DEFAULT, weapons = false) {
  const horse = (i) => select(`h${i}`, range(1, 8), `Horse ${i + 1}`, (v) => v - 1, s.horses[i]);
  return `<fieldset class="spec team"><legend>Team</legend>${[0, 1, 2, 3].map(horse).join("")}
      <div class="horse-bars" aria-hidden="true"></div>
      ${select("endurance", range(20, 80, 5), "Endurance", (v) => (v - 20) / 5, s.endurance)}
      <p class="means">Fastest to slowest: horse 1, 4, 2, 3. Going over a lane's ${chart("safe-speed", "safe corner speed")} costs endurance and rolls on the ${chart("strain", "corner strain chart")}.</p></fieldset>
    <fieldset class="spec"><legend>Driver</legend>
      ${select("driver", range(0, 3), "Modifier", (v) => 5 * v, s.driver)}
      ${select("hits", range(2, 12, 2), "Hit boxes", (v) => v / 2 - 1, s.hits)}
      ${select("whip", Object.keys(WHIP), "Whip", (v) => WHIP[v], s.whip)}
      <p class="means">The modifier counts on the ${chart("strain", "corner strain")}, ${chart("lash", "driver lash")} and ${chart("car", "car damage")} charts.
        A long whip moves lashes on the driver two columns right on the ${chart("lash", "lash chart")}.</p></fieldset>
    <fieldset class="spec"><legend>Car</legend>
      ${select("leftWheel", range(2, 10, 2), "Left wheel", (v) => v / 2 - 1, s.leftWheel)}
      ${select("rightWheel", range(2, 10, 2), "Right wheel", (v) => v / 2 - 1, s.rightWheel)}
      ${select("leftBlades", ["", "regular", "long"], "Left blades", (v) => BLADE[v], s.leftBlades ?? "")}
      ${select("rightBlades", ["", "regular", "long"], "Right blades", (v) => BLADE[v], s.rightBlades ?? "")}
      <p class="means">Rams roll on the ${chart("horse", "horse injury")} and ${chart("wheel", "wheel damage")} charts. Blades add 2 (long 4) to ram damage with that wheel. Both wheels alike cost 7 (long 11).
        Mismatched blades: +2 on ${chart("strain", "corner strain")} rolls, −1 on wheel checks.</p></fieldset>
    ${weapons ? `<fieldset class="spec arms"><legend>Weapons</legend>
      ${[["dust", "Pouch of dust"], ["knife", "Throwing knife"], ["spear", "Spear"]].map(([k, label]) =>
        `<label class="spec-check"><input type="checkbox" name="${k}"${s[k] ? " checked" : ""}> ${label} · ${pts(ARMS[k])}</label>`).join("")}
      <p class="means">${chart("dust", "Dust")}: once, at an adjacent driver, not in rain. ${chart("knife", "Knife")}: once, up to 3 squares away plus your modifier. ${chart("spear", "Spear")}: an adjacent driver or team each turn, but it can hurt you when you strain or ram.</p></fieldset>` : ""}`;
}

/// Bar height is the horse's speed, which is also the injury points that kill it.
export const horseBars = (horses) => horses.map((h, i) =>
  `<span><b>${h}</b><i><i style="height:${h / 8 * 100}%"></i></i>${i + 1}</span>`).join("");

export function read(form) {
  const armed = Object.fromEntries(Object.keys(ARMS).filter((k) => form.elements[k]?.checked).map((k) => [k, true]));
  const d = Object.fromEntries(new FormData(form));
  return {
    horses: [0, 1, 2, 3].map((i) => Number(d[`h${i}`])),
    driver: Number(d.driver), hits: Number(d.hits), whip: d.whip,
    leftWheel: Number(d.leftWheel), rightWheel: Number(d.rightWheel), endurance: Number(d.endurance),
    ...(d.leftBlades ? { leftBlades: d.leftBlades } : {}), ...(d.rightBlades ? { rightBlades: d.rightBlades } : {}),
    ...armed,
  };
}

export const line = (s) => `Horses ${s.horses.join("-")} · Driver +${s.driver}, ${s.hits} hits · Endurance ${s.endurance}`;
