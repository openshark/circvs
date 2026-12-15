import { settings, lowMotion } from "./settings.js";
import { playSound } from "./sound.js";

const PIPS = {
  1: [[50, 50]],
  2: [[28, 28], [72, 72]],
  3: [[27, 27], [50, 50], [73, 73]],
  4: [[28, 28], [72, 28], [28, 72], [72, 72]],
  5: [[27, 27], [73, 27], [50, 50], [27, 73], [73, 73]],
  6: [[28, 25], [72, 25], [28, 50], [72, 50], [28, 75], [72, 75]],
};
const ROMAN = ["", "I", "II", "III", "IV", "V", "VI"];

// Opposite faces sum to 7; the cube turns so the rolled face ends up in front.
const TURN = { 1: [0, 0], 6: [0, 180], 3: [0, -90], 4: [0, 90], 2: [-90, 0], 5: [90, 0] };
const SPIN_MS = 560;
const TUMBLE_MS = 420;
const FLICK_MS = 70;
const STAGGER_MS = 45;
const FADE_MS = 120;

// Every face carries pips and a numeral; the body's dice-* class picks which shows, so a style change needs no re-render.
const face = (v) => `<svg class="face f${v}" viewBox="0 0 100 100" aria-hidden="true">
  <rect x="4" y="4" width="92" height="92" rx="20" class="body" />
  <rect x="12" y="12" width="76" height="76" rx="3" class="inset" />
  <path d="M14 22 q30 -10 70 -4" class="gloss" />
  ${PIPS[v].map(([x, y]) => `<circle cx="${x}" cy="${y}" r="8.5" class="pip" />`).join("")}
  <text x="50" y="52" class="numeral" font-size="${v === 3 ? 34 : 40}">${ROMAN[v]}</text></svg>`;

const ALL_FACES = [1, 2, 3, 4, 5, 6].map(face).join("");
const rest = (v) => `rotateX(${TURN[v][0]}deg) rotateY(${TURN[v][1]}deg)`;

document.body.insertAdjacentHTML("afterbegin", `<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>
  <radialGradient id="die-bone" cx="35%" cy="30%" r="80%"><stop offset="0" stop-color="#f6efdc"/><stop offset=".7" stop-color="#e2d5b6"/><stop offset="1" stop-color="#c9b78f"/></radialGradient>
  <radialGradient id="die-hole" cx="40%" cy="35%" r="70%"><stop offset="0" stop-color="#1a120b"/><stop offset="1" stop-color="#4a3424"/></radialGradient>
  <linearGradient id="die-bronze" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#e2b877"/><stop offset=".45" stop-color="#b07a3c"/><stop offset="1" stop-color="#6e4723"/></linearGradient>
</defs></svg>`);

export function dieHTML(v) {
  return `<span class="die" data-v="${v}" role="img" aria-label="${v}"><span class="cube" style="transform:${rest(v)}">${ALL_FACES}</span></span>`;
}

/// The total can differ from the faces' sum: some tables add a modifier to the roll.
/// `faction` colours Enamel dice as the roller's.
export function trayHTML(faces, total, faction) {
  const mod = total - faces.reduce((a, b) => a + b, 0);
  const modTag = mod ? `<span class="mod">${mod > 0 ? "+" : "−"}${Math.abs(mod)}</span>` : "";
  return `<span class="tray${faction ? ` faction-${faction}` : ""}">${faces.map(dieHTML).join("")}${modTag}<b class="total">${total}</b></span>`;
}

const played = new Set();

/// A card whose dice already rolled elsewhere (a playback frame) appears settled.
export const markPlayed = (id) => played.add(String(id));

/// Rolls the dice of each result card the first time it appears; re-renders show it settled.
export function playDice(root) {
  let rolled = false;
  for (const card of root.querySelectorAll(".result-card[data-card]")) {
    const id = card.dataset.card;
    if (played.has(id)) continue;
    played.add(id);
    roll(card);
    rolled ||= card.querySelector(".die") != null;
  }
  if (rolled && settings.diceMotion !== "off") playSound("dice");
}

/// Plays back faces already on the card; nothing here picks a rolled value.
function roll(card) {
  const dice = [...card.querySelectorAll(".die")];
  if (!dice.length) return;
  card._settle?.();
  card.classList.remove("settled", "fade");
  if (settings.diceMotion === "off" && !lowMotion()) return;
  card.classList.add("rolling");
  const done = (finish, ms) => {
    const settle = () => {
      clearTimeout(timer);
      card.removeEventListener("click", settle);
      card._settle = null;
      finish();
      card.classList.remove("rolling", "fade");
      card.classList.add("settled");
    };
    const timer = setTimeout(settle, ms);
    card.addEventListener("click", settle);
    card._settle = settle;
  };
  if (lowMotion()) {
    void card.offsetWidth;
    card.classList.add("fade");
    return done(() => {}, FADE_MS);
  }
  const cubes = dice.map((die) => die.firstElementChild);
  const land = () => cubes.forEach((cube, i) => {
    cube.style.transition = "none";
    cube.style.transform = rest(dice[i].dataset.v);
  });
  const stagger = STAGGER_MS * (dice.length - 1);
  if (settings.diceMotion === "tumble") {
    cubes.forEach((cube) => { cube.style.transition = "none"; });
    const flick = setInterval(() => cubes.forEach((cube) => { cube.style.transform = rest(1 + Math.floor(Math.random() * 6)); }), FLICK_MS);
    dice.forEach((die, i) => { die.style.animationDelay = `${i * STAGGER_MS}ms`; die.classList.add("tumbling"); });
    return done(() => { clearInterval(flick); dice.forEach((die) => die.classList.remove("tumbling")); land(); }, TUMBLE_MS + stagger);
  }
  dice.forEach((die, i) => {
    const cube = cubes[i];
    const [x, y] = TURN[die.dataset.v];
    const sx = 360 * (1 + Math.floor(Math.random() * 2));
    const sy = 360 * (1 + Math.floor(Math.random() * 2));
    cube.style.transition = "none";
    cube.style.transform = `rotateX(${x - sx}deg) rotateY(${y - sy}deg)`;
    void cube.offsetWidth;
    cube.style.transition = `transform ${SPIN_MS}ms cubic-bezier(.15,.8,.25,1.05) ${i * STAGGER_MS}ms`;
    cube.style.transform = rest(die.dataset.v);
  });
  done(land, SPIN_MS + stagger);
}

const PREVIEW_FACTIONS = ["red", "blue", "yellow", "green", "purple", "white", "black", "brown"];
let previews = 0;

/// Settings preview: random faces, for looks only; game rolls come from the server.
export function initDicePreview(root) {
  const box = root.querySelector(".dice-preview");
  const show = () => {
    const faces = [0, 0].map(() => 1 + Math.floor(Math.random() * 6));
    box.innerHTML = trayHTML(faces, faces[0] + faces[1], PREVIEW_FACTIONS[previews++ % PREVIEW_FACTIONS.length]);
    roll(box);
  };
  const sub = root.querySelector(".submenu.dice");
  sub.querySelector("[data-preview-roll]").addEventListener("click", () => { show(); playSound("dice"); });
  for (const pick of sub.querySelectorAll("select[data-setting]")) pick.addEventListener("change", show);
  sub.addEventListener("toggle", () => { if (sub.open) show(); });
}
