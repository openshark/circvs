import { EMBLEMS } from "./emblems.js";
import { health } from "./health.js";

// Chit counters, same contract as counters.js. Glyphs stay upright: the board turns the counter
// to its heading, so each glyph turns back by it and only the notch and horse row show direction.

const upright = (heading, markup) => `<g transform="rotate(${-heading})">${markup}</g>`;
const notch = `<path d="M0.47 0 l-0.11 -0.09 v0.18z" class="chit-notch"/>`;

const level = (w) => (w ? health(w.left, w.boxes) : "");

export const car = (faction, { wheels = [], hits = 0, hitBoxes = 1 } = {}, heading = 0) => `
  <circle r="0.44" class="chit"/>
  <path d="M-0.2 -0.39 A0.39 0.39 0 0 1 0.2 -0.39" class="chit-wheel ${level(wheels[0])}"/>
  <path d="M0.2 0.39 A0.39 0.39 0 0 1 -0.2 0.39" class="chit-wheel ${level(wheels[1])}"/>
  <circle r="0.33" class="chit-rim driver ${health(hitBoxes - hits, hitBoxes)}"/>
  ${notch}
  ${upright(heading, `<g class="emblem" transform="scale(0.85)">${EMBLEMS[faction]?.[1] ?? ""}</g>`)}`;

export const team = ({ horses } = {}) => `
  <circle r="0.44" class="chit"/>
  <circle r="0.37" class="chit-rim"/>
  ${[-0.18, -0.06, 0.06, 0.18].map((y, i) => (horses && !horses[i] ? ""
    : `<path d="M-0.18 ${y} H0.2" class="chit-horse ${horses ? health(horses[i].speed - horses[i].damage, horses[i].speed) : ""}"/>`)).join("")}
  ${notch}`;

export const egg = () => `
  <circle r="0.44" class="chit-neutral"/>
  <ellipse cy="0.01" rx="0.15" ry="0.21" class="chit-glyph"/>`;

export const dolphin = () => `
  <circle r="0.44" class="chit-neutral"/>
  <path d="M-0.24 0.12 C-0.2 -0.1 0 -0.2 0.17 -0.13 L0.31 -0.1 L0.19 -0.04 C0.04 -0.07 -0.1 0 -0.16 0.14 Z
           M-0.02 -0.16 L-0.09 -0.27 L0.07 -0.17 Z M-0.2 0.1 L-0.33 0.06 L-0.25 0.17 L-0.24 0.29 Z" class="chit-glyph"/>`;
