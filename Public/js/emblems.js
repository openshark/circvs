const ink = 'fill="currentColor"';
const line = (w) => `fill="none" stroke="currentColor" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"`;

const star = Array.from({ length: 10 }, (_, i) => {
  const r = i % 2 ? 0.13 : 0.31, a = -Math.PI / 2 + (i * Math.PI) / 5;
  return `${i ? "L" : "M"}${(r * Math.cos(a)).toFixed(3)} ${(r * Math.sin(a)).toFixed(3)}`;
}).join(" ");

const grapes = [[0, -0.12], [-0.1, -0.12], [0.1, -0.12], [-0.05, -0.02], [0.05, -0.02], [-0.1, 0.08], [0.1, 0.08],
  [0, 0.08], [-0.05, 0.18], [0.05, 0.18], [0, 0.27]];

/// One mark per faction, drawn in unit space around 0,0 so a shape alone tells factions apart.
export const EMBLEMS = {
  yellow: ["sun", `<circle r="0.15" ${ink}/>` + Array.from({ length: 8 }, (_, i) =>
    `<path d="M0 -0.22 L0 -0.31" ${line(0.06)} transform="rotate(${i * 45})"/>`).join("")],
  red: ["flame", `<path ${ink} d="M0 -0.32 C0.12 -0.18 0.22 -0.06 0.2 0.08 C0.18 0.22 0.08 0.3 0 0.3 C-0.08 0.3 -0.2 0.22 -0.2 0.08
    C-0.2 -0.02 -0.12 -0.08 -0.1 -0.16 C-0.04 -0.08 -0.02 -0.02 0.02 0 C0.04 -0.12 0.02 -0.22 0 -0.32Z"/>`],
  blue: ["wave", [-0.06, 0.12].map((y) => `<path d="M-0.28 ${y} q0.07 -0.1 0.14 0 t0.14 0 t0.14 0 t0.14 0" ${line(0.07)}/>`).join("")],
  green: ["laurel", `<path d="M0 0.3 C-0.02 0.1 0 -0.12 0.04 -0.3" ${line(0.04)}/>` + [-0.2, -0.06, 0.08].map((y) =>
    `<ellipse cx="-0.09" cy="${y}" rx="0.09" ry="0.04" transform="rotate(-35 -0.09 ${y})" ${ink}/>` +
    `<ellipse cx="0.1" cy="${y + 0.04}" rx="0.09" ry="0.04" transform="rotate(35 0.1 ${y + 0.04})" ${ink}/>`).join("")],
  purple: ["grapes", grapes.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="0.058" ${ink}/>`).join("") +
    `<path d="M0 -0.18 L0.04 -0.3 M0.03 -0.25 q0.1 -0.06 0.14 0.02" ${line(0.04)}/>`],
  black: ["crescent", `<path ${ink} d="M-0.015 -0.27 A0.27 0.27 0 1 0 0.205 0.133 A0.23 0.23 0 1 1 -0.015 -0.27Z"/>`],
  brown: ["horns", `<path ${ink} d="M-0.3 -0.24 C-0.28 0 -0.14 0.1 0 0.1 C0.14 0.1 0.28 0 0.3 -0.24 C0.2 -0.08 0.12 -0.04 0 -0.04
    C-0.12 -0.04 -0.2 -0.08 -0.3 -0.24Z"/><ellipse cy="0.18" rx="0.11" ry="0.09" ${ink}/>`],
  white: ["star", `<path ${ink} d="${star}Z"/>`],
};

export const badge = (faction) => `<circle r="0.44" class="badge"/><g class="emblem">${EMBLEMS[faction]?.[1] ?? ""}</g>`;

// Swatches are plain spans across the UI, so each one gets its emblem from CSS rather than markup.
const uri = (markup) =>
  `url("data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="-0.5 -0.5 1 1">${markup}</svg>`)}")`;
const style = document.createElement("style");
style.textContent = Object.entries(EMBLEMS).map(([f, [, m]]) => `.faction-${f} { --emblem: ${uri(m)}; }`).join("\n");
document.head.append(style);
