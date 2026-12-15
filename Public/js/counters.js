import { EMBLEMS } from "./emblems.js";

// Counter art, one board square each, centred on 0,0 and facing +x.
// `look` comes from lookOf (chariots.js); without one the art is a fresh normal chariot.

const signed = (n) => (n > 0 ? `+${n}` : n < 0 ? `−${-n}` : "0");
/// Text and icons turn back by the heading, so they read upright all round the track.
const upright = (heading, x, y, markup) => `<g transform="translate(${x} ${y}) rotate(${-heading})">${markup}</g>`;
const value = (text, size) => `<text y="${size * 0.36}" font-size="${size}">${text}</text>`;
const hit = (x, y) => `<circle cx="${x.toFixed(3)}" cy="${y.toFixed(3)}" r="0.042" class="hit"/>`;

const WHEEL = { light: [0.28, 0.055, 0.36], normal: [0.32, 0.085, 0.38], heavy: [0.34, 0.1, 0.4] };
const BLADE = { regular: 0.08, long: 0.13 };

function wheel(side, type, { left = 10, boxes = 10, blades } = {}) {
  const [length, width, offset] = WHEEL[type], y = side * offset, x = -0.05 - length / 2;
  const sound = Math.max(left, 0) / boxes;
  const rect = (w, cls) => `<rect x="${x}" y="${(y - width / 2).toFixed(4)}" width="${w.toFixed(4)}" height="${width}" rx="0.025" class="${cls}"/>`;
  const tip = y + side * (width / 2 + (BLADE[blades] ?? 0)), rim = y + side * width / 2;
  return (blades ? `<path d="M-0.1 ${rim} L-0.05 ${tip} L0 ${rim}Z" class="blade"/>` : "")
    + rect(length, sound < 1 ? "wheel lost" : "wheel") + (sound < 1 && sound > 0 ? rect(length * sound, "tread") : "");
}

const SHELL = "M-0.28 -0.28 H0.02 A0.28 0.28 0 0 1 0.02 0.28 H-0.28 Z";
const BODY = {
  light: `<path d="M-0.16 -0.22 H0.02 A0.22 0.22 0 0 1 0.02 0.22 H-0.16 A0.22 0.22 0 0 1 -0.16 -0.22 Z" class="body"/>`,
  normal: `<path d="${SHELL}" class="body"/><path d="M-0.2 -0.2 H0.02 A0.2 0.2 0 0 1 0.02 0.2 H-0.2 Z" class="well"/>`,
  heavy: `<path d="${SHELL}" class="body"/><path d="M-0.28 -0.255 H0.02 A0.255 0.255 0 0 1 0.02 0.255 H-0.28" class="rim"/>`
    + [[-0.2, -0.255], [-0.06, -0.255], [0.2, -0.18], [0.275, 0], [0.2, 0.18], [-0.06, 0.255], [-0.2, 0.255]]
      .map(([x, y]) => `<circle cx="${x}" cy="${y}" r="0.016" class="stud"/>`).join(""),
};

const NO_WHIP = `<circle r="0.13" class="alert"/><path d="M-0.07 0.06 C-0.03 -0.09 0.07 -0.08 0.05 0.01" class="lash"/><path d="M-0.09 -0.09 L0.09 0.09" class="slash"/>`;

export function car(faction, look = {}, heading = 0) {
  const { type = "normal", wheels = [], hits = 0, weakened = false, modifier = 0, whip = true } = look;
  const [x, scale] = type === "light" ? [-0.07, 0.66] : [-0.03, 0.74];
  // On the screen's upper side, clear of the lap dots below the chariot.
  const top = Math.cos((heading * Math.PI) / 180) >= 0 ? -1 : 1;
  return `
  <line x1="0.2" y1="0" x2="0.5" y2="0" class="pole"/>
  <rect x="-0.07" y="-0.36" width="0.04" height="0.72" class="axle"/>
  ${wheel(-1, type, wheels[0])}${wheel(1, type, wheels[1])}
  ${BODY[type]}
  ${upright(heading, x, 0, `<g class="emblem" transform="scale(${scale})">${EMBLEMS[faction]?.[1] ?? ""}</g>`)}
  ${Array.from({ length: hits }, (_, i) => hit(-0.43 + Math.floor(i / 5) * 0.1, -0.22 + (i % 5) * 0.11)).join("")}
  ${weakened ? `<g class="factor reduced">${upright(heading, 0.36, 0, `<circle r="0.125"/>${value(signed(modifier), 0.17)}`)}</g>` : ""}
  ${whip ? "" : upright(heading, 0.37, top * 0.33, NO_WHIP)}`;
}

/// A faster horse is longer and deeper in the chest; each hit is a dot on its back.
function horse(y, { speed, damage }) {
  const dead = damage >= speed;
  const marks = dead ? `<path d="M-0.33 -0.07 L-0.03 0.07 M-0.33 0.07 L-0.03 -0.07" class="cross"/>`
    : Array.from({ length: damage }, (_, i) => hit(-0.3 + i * 0.085, 0)).join("");
  return `<g transform="translate(0 ${y})">
    <g class="horse${dead ? " dead" : ""}" transform="scale(${(0.8 + (speed - 2) * 0.055).toFixed(3)} ${(0.72 + (speed - 2) * 0.13).toFixed(3)})">
      <path d="M-0.42 0 L-0.3 0" class="tail"/>
      <path d="M-0.31 0 C-0.31 -0.07 -0.15 -0.08 0 -0.072 C0.1 -0.066 0.15 -0.04 0.22 -0.034 L0.35 -0.03
               C0.4 -0.03 0.4 0.03 0.35 0.03 L0.22 0.034 C0.15 0.04 0.1 0.066 0 0.072 C-0.15 0.08 -0.31 0.07 -0.31 0 Z"/>
      <path d="M0.03 0 L0.26 0" class="mane"/>
      <path d="M0.25 -0.032 l0.03 -0.03 l0.01 0.03 M0.25 0.032 l0.03 0.03 l0.01 -0.03"/>
    </g>${marks}</g>`;
}

const PLATE = {
  slow: `<circle r="0.2"/>`,
  average: `<rect x="-0.2" y="-0.176" width="0.4" height="0.352" rx="0.03"/>`,
  fast: `<rect x="-0.25" y="-0.226" width="0.5" height="0.452" rx="0.05"/><rect x="-0.2" y="-0.176" width="0.4" height="0.352" rx="0.03"/>`,
};
const FRESH = Array(4).fill({ speed: 4, damage: 0 });

export function team(look = {}, heading = 0) {
  const { horses = FRESH, speed, reduced = false, quality = "average", stamina = 1 } = look;
  return `
  <line x1="-0.5" y1="0" x2="-0.12" y2="0" class="pole"/>
  <rect x="-0.14" y="-0.4" width="0.05" height="0.8" class="axle"/>
  ${[-0.3, -0.1, 0.1, 0.3].map((y, i) => (horses[i] ? horse(y, horses[i]) : "")).join("")}
  <rect x="0.02" y="-0.42" width="0.07" height="0.84" rx="0.02" class="yoke"/>
  ${stamina > 0.5 ? "" : `<rect x="-0.49" y="-0.4" width="0.07" height="0.8" rx="0.02" class="gauge"/>
    <rect x="-0.49" y="${(0.4 - 0.8 * stamina).toFixed(3)}" width="0.07" height="${(0.8 * stamina).toFixed(3)}" class="gauge-fill${stamina < 0.25 ? " low" : ""}"/>`}
  ${speed == null ? "" : `<g class="factor${reduced ? " reduced" : ""}">${upright(heading, 0.29, 0, PLATE[quality] + value(speed, 0.28))}</g>`}`;
}

export const carcass = () => horse(0, { speed: 4, damage: 4 });

export const egg = () => `
  <rect x="-0.16" y="0.26" width="0.32" height="0.08" rx="0.02" class="stand"/>
  <path d="M0 -0.36 C0.2 -0.36 0.24 -0.02 0.22 0.08 C0.2 0.22 0.1 0.27 0 0.27 C-0.1 0.27 -0.2 0.22 -0.22 0.08 C-0.24 -0.02 -0.2 -0.36 0 -0.36Z" class="shell"/>
  <path d="M-0.1 -0.18 Q-0.04 -0.28 0.04 -0.27" class="gloss"/>`;

export const dolphin = () => `
  <rect x="-0.16" y="0.28" width="0.32" height="0.08" rx="0.02" class="stand"/>
  <path d="M-0.36 0.2 C-0.3 -0.12 -0.08 -0.3 0.2 -0.22 C0.3 -0.19 0.36 -0.12 0.42 -0.08 C0.34 -0.05 0.3 -0.04 0.24 -0.05
           C0.16 0 0.04 0.02 -0.06 0.06 C-0.14 0.1 -0.2 0.16 -0.24 0.2 L-0.16 0.3 L-0.38 0.28 L-0.44 0.1 Z" class="skin"/>
  <path d="M0 -0.26 L-0.08 -0.38 L0.1 -0.25Z" class="skin"/>
  <circle cx="0.24" cy="-0.15" r="0.022" class="eye"/>`;
