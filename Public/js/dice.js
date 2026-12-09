const PIPS = {
  1: [[50, 50]],
  2: [[28, 28], [72, 72]],
  3: [[27, 27], [50, 50], [73, 73]],
  4: [[28, 28], [72, 28], [28, 72], [72, 72]],
  5: [[27, 27], [73, 27], [50, 50], [27, 73], [73, 73]],
  6: [[28, 25], [72, 25], [28, 50], [72, 50], [28, 75], [72, 75]],
};

// Opposite faces sum to 7; the cube turns so the rolled face ends up in front.
const TURN = { 1: [0, 0], 6: [0, 180], 3: [0, -90], 4: [0, 90], 2: [-90, 0], 5: [90, 0] };
const SPIN_MS = 560;
const STAGGER_MS = 45;
const FADE_MS = 120;

const face = (v) => `<svg class="face f${v}" viewBox="0 0 100 100" aria-hidden="true">
  <rect x="4" y="4" width="92" height="92" rx="20" class="bone" />
  <path d="M14 22 q30 -10 70 -4" class="gloss" />
  ${PIPS[v].map(([x, y]) => `<circle cx="${x}" cy="${y}" r="8.5" class="pip" />`).join("")}</svg>`;

const ALL_FACES = [1, 2, 3, 4, 5, 6].map(face).join("");
const rest = (v) => `rotateX(${TURN[v][0]}deg) rotateY(${TURN[v][1]}deg)`;

export function dieHTML(v) {
  return `<span class="die" data-v="${v}" role="img" aria-label="${v}"><span class="cube" style="transform:${rest(v)}">${ALL_FACES}</span></span>`;
}

/// Dice for a roll with its total. Events that carry only a total get an even split,
/// so the faces shown are exact only for single-die rolls or events with `dice`.
export function trayHTML(total, count, faces) {
  faces ??= count === 1 ? [total] : evenSplit(total, count);
  return `<span class="tray">${faces.map(dieHTML).join("")}<b class="total">${total}</b></span>`;
}

function evenSplit(total, count) {
  const base = Math.floor(total / count);
  return Array.from({ length: count }, (_, i) => base + (i < total - base * count ? 1 : 0));
}

const reduced = matchMedia("(prefers-reduced-motion: reduce)");
const played = new Set();

/// Rolls the dice of each result card the first time it appears; re-renders show it settled.
export function playDice(root) {
  for (const card of root.querySelectorAll(".result-card[data-card]")) {
    const id = card.dataset.card;
    if (played.has(id)) continue;
    played.add(id);
    roll(card);
  }
}

function roll(card) {
  const dice = [...card.querySelectorAll(".die")];
  if (!dice.length) return;
  card.classList.add("rolling");
  if (reduced.matches) {
    card.classList.add("fade");
    setTimeout(() => card.classList.remove("rolling", "fade"), FADE_MS);
    return;
  }
  dice.forEach((die, i) => {
    const cube = die.firstElementChild;
    const [x, y] = TURN[die.dataset.v];
    const sx = 360 * (1 + Math.floor(Math.random() * 2));
    const sy = 360 * (1 + Math.floor(Math.random() * 2));
    cube.style.transition = "none";
    cube.style.transform = `rotateX(${x - sx}deg) rotateY(${y - sy}deg)`;
    void cube.offsetWidth;
    cube.style.transition = `transform ${SPIN_MS}ms cubic-bezier(.15,.8,.25,1.05) ${i * STAGGER_MS}ms`;
    cube.style.transform = rest(die.dataset.v);
  });
  const settle = () => {
    clearTimeout(timer);
    for (const die of dice) {
      const cube = die.firstElementChild;
      cube.style.transition = "none";
      cube.style.transform = rest(die.dataset.v);
    }
    card.classList.remove("rolling");
    card.classList.add("settled");
  };
  const timer = setTimeout(settle, SPIN_MS + STAGGER_MS * (dice.length - 1));
  card.addEventListener("click", settle, { once: true });
}
