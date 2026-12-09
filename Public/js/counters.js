import { badge } from "./emblems.js";

// Counter art, one board square each, centred on 0,0 and facing +x.

const horse = (y, state) => `
  <g class="horse ${state}" transform="translate(0 ${y})">
    <path d="M-0.42 0 L-0.3 0" class="tail"/>
    <path d="M-0.31 0 C-0.31 -0.07 -0.15 -0.08 0 -0.072 C0.1 -0.066 0.15 -0.04 0.22 -0.034 L0.35 -0.03
             C0.4 -0.03 0.4 0.03 0.35 0.03 L0.22 0.034 C0.15 0.04 0.1 0.066 0 0.072 C-0.15 0.08 -0.31 0.07 -0.31 0 Z"/>
    <path d="M0.03 0 L0.26 0" class="mane"/>
    <path d="M0.25 -0.032 l0.03 -0.03 l0.01 0.03 M0.25 0.032 l0.03 0.03 l0.01 -0.03"/>
  </g>`;

export const car = (faction, wheels = ["", ""], driver = "") => `
  <line x1="0.2" y1="0" x2="0.5" y2="0" class="pole"/>
  <rect x="-0.2" y="-0.42" width="0.3" height="0.08" rx="0.03" class="wheel ${wheels[0]}"/>
  <rect x="-0.2" y="0.34" width="0.3" height="0.08" rx="0.03" class="wheel ${wheels[1]}"/>
  <rect x="-0.07" y="-0.35" width="0.04" height="0.7" class="axle"/>
  <path d="M-0.28 -0.28 H0.02 A0.28 0.28 0 0 1 0.02 0.28 H-0.28 Z" class="body"/>
  <path d="M-0.2 -0.2 H0.02 A0.2 0.2 0 0 1 0.02 0.2 H-0.2 Z" class="well"/>
  <circle cx="0.05" cy="0" r="0.1" class="driver ${driver}"/>
  <path d="M0.05 -0.1 A0.1 0.1 0 0 1 0.05 0.1 Z" class="helmet"/>
  <g transform="translate(-0.17 0) rotate(90) scale(0.27)">${badge(faction)}</g>`;

export const team = (horses) => `
  <line x1="-0.5" y1="0" x2="-0.12" y2="0" class="pole"/>
  <rect x="-0.14" y="-0.4" width="0.05" height="0.8" class="axle"/>
  ${[-0.3, -0.1, 0.1, 0.3].map((y, i) => horse(y, horses[i] ?? "")).join("")}
  <rect x="0.02" y="-0.42" width="0.07" height="0.84" rx="0.02" class="yoke"/>`;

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
