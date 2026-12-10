import * as art from "./counters.js";

const chariot = (faction, x, y, s) => `<g class="chariot faction-${faction}" transform="translate(${x} ${y}) scale(${s})">
  <ellipse cx="-1.4" cy="0" rx="1.1" ry="0.32" class="dust"/>
  <g>${art.car(faction)}</g><g transform="translate(1 0)">${art.team(["", "", "", ""])}</g></g>`;

/// Original arena scene: stands, spina and a field of chariots at full gallop.
export function heroArt() {
  const arches = Array.from({ length: 25 }, (_, i) => `<path d="M${i - 0.38} 2.2 v-0.5 a0.38 0.38 0 0 1 0.76 0 v0.5z"/>`).join("");
  const markers = [0, 1, 2].map((i) => `<g transform="translate(${4.2 + i * 0.7} 3.05) scale(0.55)">${art.egg()}</g>`).join("")
    + [0, 1, 2].map((i) => `<g transform="translate(${18.4 + i * 0.7} 3.05) scale(0.55)">${art.dolphin()}</g>`).join("");
  return `<svg class="hero-art" viewBox="0 0 24 8" preserveAspectRatio="xMidYMid slice" role="img" aria-label="Chariots racing past the spina">
    <defs>
      <linearGradient id="hero-sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3b2a4a"/><stop offset="1" stop-color="#c9774a"/></linearGradient>
      <linearGradient id="hero-sand" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c9a46a"/><stop offset="1" stop-color="#e2c48d"/></linearGradient>
    </defs>
    <rect width="24" height="2.6" fill="url(#hero-sky)"/>
    <rect y="1.5" width="24" height="1.1" class="tiers"/>
    <g class="arches">${arches}</g>
    <rect y="2.55" width="24" height="5.45" fill="url(#hero-sand)"/>
    <rect x="2.5" y="3.25" width="19" height="0.5" rx="0.25" class="spina"/>
    <path d="M11.82 3.3 L11.92 0.9 L12 0.75 L12.08 0.9 L12.18 3.3 Z" class="obelisk"/>
    <g class="lap-markers">${markers}</g>
    ${chariot("red", 20.2, 4.35, 1.3)}
    ${chariot("blue", 16.6, 5.15, 1.45)}
    ${chariot("yellow", 12.6, 4.3, 1.3)}
    ${chariot("green", 9.2, 5.2, 1.45)}
    ${chariot("white", 5.2, 4.45, 1.3)}
  </svg>`;
}
