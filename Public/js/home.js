import * as art from "./counters.js";

// The right-hand turn of the oval as painted in /img/arena-turn.webp, in board units.
const TURN = { x: 34, y: 0 };

/// `angle` runs anticlockwise round the turn: 0 is halfway, negative is past it.
function onTurn(angle, radius) {
  const a = (angle * Math.PI) / 180;
  const turn = (Math.atan2(-Math.cos(a), Math.sin(a)) * 180) / Math.PI;
  return `translate(${TURN.x + radius * Math.cos(a)} ${TURN.y + radius * Math.sin(a)}) rotate(${turn})`;
}

const SIZE = 1.5;

function chariot(faction, angle, radius) {
  const ahead = ((SIZE / radius) * 180) / Math.PI;
  const at = (offset, drawing, cls = "") => `<g transform="${onTurn(angle - offset * ahead, radius)} scale(${SIZE})" class="${cls}">${drawing}</g>`;
  const dust = [[-0.75, 0.5, 0.5], [-1.4, 0.65, 0.34], [-2.1, 0.8, 0.2]]
    .map(([offset, r, opacity]) => at(offset, `<circle r="${r}" fill="url(#hero-dust)" opacity="${opacity}"/>`)).join("");
  return `${dust}<g class="chariot faction-${faction}">${at(0, art.car(faction))}${at(1, art.team(["", "", "", ""]))}</g>`;
}

export function heroArt() {
  return `<svg class="hero-art" viewBox="22.5 -4 24 8" preserveAspectRatio="xMidYMid slice" role="img" aria-label="Chariots rounding the turn, seen from above">
    <defs><radialGradient id="hero-dust"><stop offset="0" stop-color="#fff1d0"/><stop offset="1" stop-color="#fff1d0" stop-opacity="0"/></radialGradient></defs>
    <image href="/img/arena-turn.webp" x="22.5" y="-4" width="24" height="8"/>
    ${chariot("red", -42, 3.3)}
    ${chariot("yellow", -12, 5.4)}
    ${chariot("blue", 6, 3.4)}
    ${chariot("white", 29, 5.2)}
    ${chariot("green", 8, 7.5)}
  </svg>`;
}
