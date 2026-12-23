/// It's chicken time: the comic interlude for a head-on ram on the Figure 8. A short announcement when the two
/// drivers are asked, then about ten seconds of nonsense once both picks are in.
import { car, team } from "./counters.js";
import { settings, saveSetting, lowMotion } from "./settings.js";
import { who } from "./names.js";
import { playSound } from "./sound.js";

const FRESH = { horses: [7, 5, 4, 6].map((speed) => ({ speed, damage: 0 })) };

/// Milliseconds: the title, the charge up to the picks, and the outcome after it.
const TITLE = 2300, CHARGE = 3000, PICKS = 1200, PASS = 800, OUTCOME = 3000;
const STILL = 6000;

const PICK = { stay: "Stays the course", left: "Swerves left!", right: "Swerves right!" };
const pickWords = { stay: "stays the course", left: "swerves left", right: "swerves right" };

/// What became of it: the shout, the line under it and who is the chicken.
export function verdict({ _0: attacker, pick, defender, answer, crash }) {
  if (crash) {
    return { shout: "KA-BAWK!", chickens: [], text: pick === "stay" ? "Nobody blinked. Both teams and both cars are hurt." : "Both swerved into the same gap. Both teams and both cars are hurt." };
  }
  if (pick !== "stay" && answer !== "stay") {
    return { shout: "TWO CHICKENS!", chickens: [attacker, defender], text: "Both swerved clear. No damage, except to their pride." };
  }
  const chicken = pick === "stay" ? defender : attacker, brave = pick === "stay" ? attacker : defender;
  return { shout: "BAWK BAWK!", chickens: [chicken], text: `${who(chicken)} is the chicken, and strains the team. ${who(brave)} drives on unhurt.` };
}

const DEG = Math.PI / 180;

/// A chicken facing right, about 2 wide and 2 tall, feet at y = 1. `faction` ties a scarf round its neck.
const chicken = (faction = "") => `<g class="chicken ${faction && `faction-${faction}`}">
  <g class="legs" stroke="#e08a1e" stroke-width=".09" fill="none" stroke-linecap="round"><path class="leg" d="M-.1 .5V.95h.22M-.1 .95l-.12.05"/><path class="leg" d="M.2 .5V.95h.22M.2 .95l-.12.05"/></g>
  <path d="M-.75-.1C-1.25-.35-1.2-.85-1-.95-.95-.7-.8-.7-.75-.95-.6-.75-.5-.55-.45-.3Z" fill="#e9e2d2" stroke="#1b1a18" stroke-width=".06"/>
  <path d="M.35-.95C.75-1.3 1.05-.95.9-.55 .85-.2 1 .1.7.4 .3.8-.5.75-.75.3-.95-.1-.7-.4-.4-.35-.05-.3.2-.5.35-.95Z" fill="#fffdf6" stroke="#1b1a18" stroke-width=".07"/>
  <path d="M-.5 0C-.3-.2.2-.2.3.05.2.4-.3.5-.5.25-.35.25-.35.15-.5 0Z" fill="#eee6d4" stroke="#1b1a18" stroke-width=".05" class="wing"/>
  <path d="M.35-1.05C.25-1.3.45-1.4.52-1.25.55-1.5.75-1.45.75-1.25.88-1.38 1-1.25.88-1.02Z" fill="#d9322b" stroke="#1b1a18" stroke-width=".05"/>
  <path d="M.9-.88L1.3-.74.9-.62Z" fill="#f2a01e" stroke="#1b1a18" stroke-width=".05"/>
  <path d="M.88-.6C1-.5.98-.3.88-.3.78-.3.78-.5.84-.6Z" fill="#d9322b" stroke="#1b1a18" stroke-width=".04"/>
  <circle cx=".68" cy="-.86" r=".13" fill="#fff" stroke="#1b1a18" stroke-width=".04"/><circle cx=".72" cy="-.85" r=".06" fill="#1b1a18"/>
  ${faction ? `<path d="M.22-.52C.45-.35.75-.33.93-.45L.9-.26C.7-.15.4-.18.12-.36Z" fill="var(--faction)" stroke="#1b1a18" stroke-width=".04"/>` : ""}</g>`;

const chariot = (f, look) => `<g class="chariot faction-${f}"><g transform="translate(-1 0)">${car(f, { type: look?.car?.type ?? "normal" })}</g><g>${team(FRESH)}</g></g>`;

const star = (R, r, n, fill) => `<path d="M${Array.from({ length: n * 2 }, (_, i) => {
  const k = (i % 2 ? r : R) * (0.85 + 0.03 * ((i * 7919) % 10)), q = (i * Math.PI) / n;
  return `${(k * Math.cos(q)).toFixed(2)} ${(k * Math.sin(q)).toFixed(2)}`;
}).join("L")}Z" fill="${fill}"/>`;

const feather = (i) => `<path class="feather" d="M-.4 0C-.2-.2.2-.2.45 0 .2.16-.2.16-.4 0ZM-.6.02L.3 0" fill="${i % 5 ? "#fffdf6" : "#f6d7a0"}" stroke="#4a4234" stroke-width=".035"/>`;

/// The board's squares close up, turned so the two legs come in from the top corners at their true right angle.
const squares = () => {
  let out = "";
  for (let i = -14; i < 14; i++) for (let j = -14; j < 14; j++) out += `<rect x="${i * 2.2}" y="${j * 2.2}" width="2.2" height="2.2" fill="${(i + j) & 1 ? "#caa468" : "#d8b77d"}"/>`;
  return `<g transform="translate(12 6.4) rotate(45)" stroke="#8b6c3c" stroke-width=".05">${out}</g>`;
};

const rays = () => Array.from({ length: 18 }, (_, i) => {
  const a = i * 20 * DEG, b = (i * 20 + 10) * DEG;
  return `<path d="M0 0L${(70 * Math.cos(a)).toFixed(2)} ${(70 * Math.sin(a)).toFixed(2)}L${(70 * Math.cos(b)).toFixed(2)} ${(70 * Math.sin(b)).toFixed(2)}Z"/>`;
}).join("");

/// "It's chicken time", with the chicken itself running past underneath.
const titleArt = () => `<g class="title"><rect x="-20" y="-50" width="64" height="114" fill="#d9322b"/><g transform="translate(12 6.75)"><g class="rays" fill="#f2a01e">${rays()}</g></g>
  <g class="t-its"><text x="12" y="2.9" class="comic" font-size="2.1">IT’S</text></g>
  <g class="t-chicken"><text x="12" y="8.2" class="comic huge" font-size="6" textLength="22" lengthAdjust="spacingAndGlyphs">CHICKEN</text></g>
  <g class="t-time"><text x="12" y="11.3" class="comic" font-size="2.5">TIME!</text></g><g class="runner">${chicken()}</g></g>`;

const short = (f) => { const t = who(f); return t.length > 16 && !t.includes("&") ? `${t.slice(0, 15)}…` : t; };

const caption = (f, pick, x, anchor) => `<g class="faction-${f}"><text x="${x}" y="10.6" class="name" text-anchor="${anchor}" font-size=".85">${short(f)}</text>
  <g class="pick"><text x="${x}" y="11.75" class="call" text-anchor="${anchor}" font-size="1.05">${PICK[pick].toUpperCase()}</text></g></g>`;

/// Where each chariot goes. The attacker comes from the top left, the defender from the top right; `at` is the crash.
function routes(pick, answer) {
  // Turning towards each other they meet above the crossing, turning away below it: the same spot either way.
  const at = pick === "left" ? [12, 4.6] : pick === "right" ? [12, 8.6] : [12, 6.6];
  const heading = { stay: [45, 135], left: [0, 90], right: [90, 180] };
  const back = (h, d, k) => [at[0] - d * Math.cos(h * DEG) + (h === 90 ? (k ? 1 : -1) : 0), at[1] - d * Math.sin(h * DEG)];
  const from = [[2.4, -3], [21.6, -3]], wait = [[8.1, 3.4], [15.9, 3.4]];
  return [pick, answer].map((p, k) => {
    const h = heading[p][k], start = k ? 135 : 45;
    const out = p === "stay" ? [wait[k][0] + (k ? -13 : 13), wait[k][1] + 13] : [wait[k][0] + 17 * Math.cos(h * DEG), wait[k][1] + 1.2 + 17 * Math.sin(h * DEG)];
    return { from: from[k], wait: wait[k], start, h, hit: back(h, p === "stay" ? 1.9 : 2, k), out };
  });
}

const pose = ([x, y], turn, size = 2.5) => `translate(${x.toFixed(2)}px, ${y.toFixed(2)}px) rotate(${turn}deg) scale(${size})`;

function fightArt(p, looks) {
  const { shout, chickens, text } = verdict(p);
  const at = p.crash && p.pick === "left" ? 4.6 : p.crash && p.pick === "right" ? 8.6 : 6.6;
  const parade = chickens.map((f, i) => `<g class="walk" data-x="${chickens.length > 1 ? 7.5 + i * 9 : 12}">${chicken(f)}</g>`).join("");
  return `<g class="fight">${squares()}
    <g stroke-width=".35" stroke-dasharray=".5 .3" fill="none" opacity=".85"><path class="faction-${p._0} trail" d="M4-1.4L10 4.6"/><path class="faction-${p.defender} trail" d="M20-1.4L14 4.6"/></g>
    <g class="bystander">${chicken()}</g>
    <g class="racer">${chariot(p._0, looks[p._0])}</g><g class="racer">${chariot(p.defender, looks[p.defender])}</g>
    ${p.crash ? `<g transform="translate(12 ${at})"><g class="boom">${star(3.4, 1.7, 13, "#c8423b")}${star(2.5, 1.2, 12, "#f2a23a")}${star(1.5, 0.7, 10, "#fff4c8")}</g></g>` : ""}
    <g transform="translate(12 ${at})">${Array.from({ length: p.crash ? 34 : 16 }, (_, i) => `<g class="fly">${feather(i)}</g>`).join("")}</g>
    <rect x="-20" y="-50" width="64" height="114" fill="url(#sd-fade)"/>
    <text x="12" y="1.35" class="comic small" font-size="1.25">IT’S CHICKEN TIME</text>
    ${caption(p._0, p.pick, 0.5, "start")}${caption(p.defender, p.answer, 23.5, "end")}
    <g class="shout"><text x="12" y="4.3" class="comic" font-size="${Math.min(3, 34 / shout.length).toFixed(2)}">${shout}</text></g>${parade}</g>
    <title>${who(p._0)} ${pickWords[p.pick]}, ${who(p.defender)} ${pickWords[p.answer]}. ${text}</title>`;
}

const FADE = `<defs><linearGradient id="sd-fade" gradientUnits="userSpaceOnUse" x1="0" y1="-20" x2="0" y2="32"><stop offset=".38" stop-color="#0e0f12" stop-opacity=".75"/><stop offset=".46" stop-color="#0e0f12" stop-opacity="0"/>
  <stop offset=".54" stop-color="#0e0f12" stop-opacity="0"/><stop offset=".6" stop-color="#0e0f12" stop-opacity=".85"/></linearGradient></defs>`;

const move = (el, frames, delay, duration, more = {}) => el?.animate(frames, { delay, duration, fill: "both", easing: "ease-out", ...more });
const slam = (el, delay, turn = 0) => {
  if (!el) return;
  el.style.transformBox = "fill-box";
  el.style.transformOrigin = "center";
  move(el, [{ transform: `scale(5) rotate(${turn - 25}deg)`, opacity: 0 }, { transform: `scale(.85) rotate(${turn}deg)`, opacity: 1, offset: 0.7 }, { transform: `scale(1) rotate(${turn}deg)`, opacity: 1 }], delay, 380);
};
const strut = (el, delay) => {
  el.querySelectorAll(".leg").forEach((leg, i) => {
    leg.style.transformBox = "fill-box";
    leg.style.transformOrigin = "top";
    move(leg, [{ transform: `rotate(${i ? 40 : -40}deg)` }, { transform: `rotate(${i ? -40 : 40}deg)` }], delay, 110, { iterations: 90, direction: "alternate", easing: "linear" });
  });
  const wing = el.querySelector(".wing");
  wing.style.transformBox = "fill-box";
  wing.style.transformOrigin = "left";
  move(wing, [{ transform: "rotate(10deg)" }, { transform: "rotate(-55deg)" }], delay, 90, { iterations: 110, direction: "alternate", easing: "linear" });
};

function animateTitle(svg, at) {
  const $ = (s) => svg.querySelector(s);
  move($(".rays"), [{ transform: "rotate(0deg)" }, { transform: "rotate(70deg)" }], at, TITLE + 400, { easing: "linear" });
  slam($(".t-its"), at + 50, -8);
  slam($(".t-chicken"), at + 350, -3);
  slam($(".t-time"), at + 900, 4);
  strut($(".runner"), at);
  const hop = (k) => `translate(${-3 + 30 * k}px, ${10.8 - Math.abs(Math.sin(k * 22)) * 1.1}px) scale(1.7) rotate(${Math.sin(k * 30) * 12}deg)`;
  move($(".runner"), Array.from({ length: 31 }, (_, i) => ({ transform: hop(i / 30) })), at + 500, TITLE - 500, { easing: "linear" });
}

function animateFight(svg, at, p) {
  const $ = (s) => svg.querySelector(s);
  const ways = routes(p.pick, p.answer);
  const picks = at + CHARGE, pass = picks + PICKS, end = pass + PASS;
  move($(".fight"), [{ opacity: 0 }, { opacity: 1 }], at, 200);
  svg.querySelectorAll(".racer").forEach((el, k) => {
    const w = ways[k], bump = (i) => [w.wait[0] + Math.sin(i * 2.3) * 0.12, w.wait[1] + Math.cos(i * 3.1) * 0.12];
    const charge = Array.from({ length: 25 }, (_, i) => {
      const t = i / 24, along = t ** 1.4;
      return { transform: pose([w.from[0] + (w.wait[0] - w.from[0]) * along, w.from[1] + (w.wait[1] - w.from[1]) * along], w.start + Math.sin(i * 1.7) * 3) };
    });
    move(el, charge, at, CHARGE, { easing: "linear" });
    // Time stands still, trembling, while the picks go up.
    move(el, Array.from({ length: 13 }, (_, i) => ({ transform: pose(bump(i), w.start) })), picks, PICKS, { easing: "linear" });
    if (p.crash) {
      move(el, [{ transform: pose(w.wait, w.start) }, { transform: pose(w.hit, w.h) }], pass, 260, { easing: "ease-in" });
      const away = k ? 1 : -1;
      move(el, [{ transform: pose(w.hit, w.h) }, { transform: pose([w.hit[0] + away * 2, w.hit[1] - 1.4], w.h + away * 200), offset: 0.4 }, { transform: pose([w.hit[0] + away * 3.2, w.hit[1]], w.h + away * 380) }], pass + 260, 1100);
    } else {
      const mid = [(w.wait[0] + w.out[0]) / 2, (w.wait[1] + w.out[1]) / 2];
      move(el, [{ transform: pose(w.wait, w.start) }, { transform: pose(w.wait, w.h + (w.h - w.start) * 0.4), offset: 0.15 }, { transform: pose(mid, w.h), offset: 0.55 }, { transform: pose(w.out, w.h) }], pass, 1300, { easing: "ease-in" });
    }
  });
  const bird = $(".bystander");
  strut(bird, at);
  // A chicken crosses the road, notices, and thinks better of it.
  move(bird, [{ transform: "translate(3px, 8.6px) scale(1.2)" }, { transform: "translate(11.6px, 8.2px) scale(1.2)", offset: 0.6 }, { transform: "translate(11.6px, 8.2px) scale(-1.2, 1.2)", offset: 0.62 },
    { transform: "translate(11.6px, 8.2px) scale(-1.2, 1.2)", offset: 0.75 }, { transform: "translate(11.6px, 8.2px) scale(1.2)", offset: 0.77 }, { transform: "translate(11.8px, 8.2px) scale(1.2, 1.4)" }], at, CHARGE + PICKS * 0.5, { easing: "linear" });
  move(bird, [{ transform: "translate(11.8px, 8.2px) scale(1.2, 1.4)", opacity: 1 }, { opacity: 1, offset: 0.8 }, { transform: "translate(12.4px, -4px) scale(1.6) rotate(-500deg)", opacity: 0 }], picks + PICKS * 0.5, 900, { easing: "ease-in" });
  svg.querySelectorAll(".pick").forEach((el, k) => slam(el, picks + k * 350));
  move($(".boom"), [{ transform: "scale(0)", opacity: 1 }, { transform: "scale(1.5) rotate(20deg)", opacity: 1, offset: 0.25 }, { transform: "scale(1.1) rotate(10deg)", opacity: 1, offset: 0.6 }, { transform: "scale(.7)", opacity: 0 }], pass + 240, 1700);
  if (p.crash) move(svg, Array.from({ length: 14 }, (_, i) => ({ transform: `translate(${(i % 2 ? 1 : -1) * (13 - i) * 0.9}px, ${(i % 3 - 1) * (13 - i) * 0.8}px)` })), pass + 260, 600, { easing: "linear", fill: "none" });
  svg.querySelectorAll(".fly").forEach((el, i) => {
    const q = i * 2.399, d = 3 + ((i * 37) % 11) * 0.55, x = d * Math.cos(q) * 1.5, y = d * Math.sin(q) * 0.8;
    move(el, [{ transform: "scale(0)", opacity: 0 }, { transform: `translate(${x}px, ${y - 1}px) rotate(${i * 80}deg)`, opacity: 1, offset: 0.18 },
      { transform: `translate(${x + 0.8}px, ${y + 0.6}px) rotate(${i * 80 + 60}deg)`, opacity: 1, offset: 0.55 }, { transform: `translate(${x - 0.5}px, ${y + 3.4}px) rotate(${i * 80 - 40}deg)`, opacity: 1 }], pass + (p.crash ? 260 : 500), OUTCOME + PASS, { easing: "linear" });
  });
  // The stage shows above y = 0 on any window taller than 16:9, so a bird offstage must be invisible too.
  svg.querySelectorAll(".walk").forEach((el, k) => {
    strut(el, end - 200);
    const x = Number(el.dataset.x);
    move(el, [{ transform: `translate(${x}px, -4px) scale(2.6)`, opacity: 0 }, { transform: `translate(${x}px, 8.3px) scale(2.9, 2)`, opacity: 1, offset: 0.16 }, { transform: `translate(${x}px, 7.7px) scale(2.6)`, offset: 0.24 },
      ...Array.from({ length: 12 }, (_, i) => ({ transform: `translate(${x + Math.sin(i * 1.1 + k) * 1.1}px, ${7.7 - (i % 2) * 0.5}px) scale(2.6) rotate(${(i % 2 ? 1 : -1) * 9}deg)`, offset: 0.3 + i * 0.06 }))], end - 200, OUTCOME, { easing: "linear" });
  });
  slam($(".shout"), p.crash ? pass + 700 : end, -4);
}

/// Motion Low: the moment it was settled, in one picture.
function tableau(svg, p) {
  const ways = routes(p.pick, p.answer);
  svg.querySelectorAll(".racer").forEach((el, k) => {
    const w = ways[k], stays = [p.pick, p.answer][k] === "stay";
    el.style.transform = p.crash ? pose(w.hit, w.h) : stays ? pose(w.wait, w.start) : pose([w.wait[0] + (k ? 2.5 : -2.5), w.wait[1] + 1.4], w.h);
  });
  svg.querySelectorAll(".fly").forEach((el, i) => {
    const q = i * 2.399, d = 2.4 + ((i * 37) % 11) * 0.45;
    el.style.transform = `translate(${d * Math.cos(q) * 1.5}px, ${d * Math.sin(q) * 0.7}px) rotate(${i * 80}deg)`;
  });
  svg.querySelectorAll(".walk").forEach((el) => { el.style.transform = `translate(${el.dataset.x}px, 8px) scale(1.9)`; });
  svg.querySelector(".bystander").remove();
}

/// The whole-screen stage; resolves once it is over, skipped or not. `cues`: [ms, sound].
function stage(cls, label, art, text, ms, cues, animate) {
  document.querySelector(".scene")?.remove();
  const still = lowMotion();
  const el = document.createElement("div");
  el.className = `scene showdown ${cls}${still ? " still" : ""}`;
  el.setAttribute("role", "dialog");
  el.setAttribute("aria-modal", "true");
  el.setAttribute("aria-label", label);
  el.tabIndex = -1;
  el.innerHTML = `<svg viewBox="0 0 24 13.5" role="img">${FADE}${art}</svg>${text ? `<p class="verdict-line">${text}</p>` : ""}
    <p class="scene-close">${settings.sound ? "" : `<button type="button" data-sound>🔊 Sound on</button>`}<button type="button" data-close-scene>Skip</button></p>`;
  document.body.append(el);
  el.focus();
  animate(el.querySelector("svg"), still);
  if (!still && el.querySelector(".verdict-line")) move(el.querySelector(".verdict-line"), [{ opacity: 0 }, { opacity: 1 }], ms - OUTCOME, 300);
  const timers = cues.map(([at, name]) => setTimeout(() => playSound(name), at));
  return new Promise((resolve) => {
    const key = (e) => {
      if (document.querySelector("dialog[open]") || ["Shift", "Control", "Alt", "Meta", "Tab"].includes(e.key)) return;
      // Enter on a focused button is that button's click.
      if (e.target.closest?.("[data-sound]") && ["Enter", " "].includes(e.key)) return;
      e.preventDefault();
      e.stopPropagation();
      close();
    };
    const close = () => {
      timers.forEach(clearTimeout);
      document.removeEventListener("keydown", key, true);
      el.remove();
      resolve();
    };
    timers.push(setTimeout(close, ms));
    document.addEventListener("keydown", key, true);
    el.addEventListener("click", (e) => {
      if (!e.target.closest("[data-sound]")) return close();
      saveSetting("sound", true);
      e.target.remove();
      setTimeout(() => playSound("cackle"), 250);
    });
  });
}

/// The announcement as the two drivers are asked for their picks. Motion Low leaves it to the panel.
export async function chickenTime() {
  if (!settings.showdownScene || lowMotion()) return;
  await stage("opening", "It's chicken time!", titleArt(), "", TITLE, [[0, "cackle"]], (svg) => animateTitle(svg, 0));
}

/// Both picks are in. `announced`: this browser has just shown the title. `looks`: each faction's stats.
export async function playShowdown(p, looks, { announced = false } = {}) {
  if (!settings.showdownScene) return;
  const { text, shout } = verdict(p);
  const label = `It's chicken time: ${shout}`;
  if (lowMotion()) return stage("fight-only", label, fightArt(p, looks), text, STILL, [[0, p.crash ? "crash" : "cluck"]], (svg) => tableau(svg, p));
  const at = announced ? 0 : TITLE, picks = at + CHARGE, pass = picks + PICKS, end = pass + PASS;
  const cues = [[at, "hooves"], [at + 900, "cluck"], [at + 1500, "hooves"], [at + 2300, "cluck"], [picks, "ram"], [picks + 350, "ram"], [picks + 600, "squawk"],
    ...(p.crash ? [[pass + 260, "crash"], [end + 300, "gasp"], [end + 900, "cackle"]] : [[pass, "skid"], [end, "cackle"], [end + 900, "cheer"]])];
  if (!announced) cues.unshift([0, "cackle"]);
  await stage("", label, fightArt(p, looks) + (announced ? "" : titleArt()), text, end + OUTCOME, cues, (svg) => {
    if (!announced) {
      animateTitle(svg, 0);
      move(svg.querySelector(".title"), [{ transform: "none", opacity: 1 }, { transform: "translate(0px, -70px)", opacity: 1, offset: 0.99 }, { opacity: 0 }], TITLE, 260, { easing: "ease-in" });
    }
    animateFight(svg, at, p);
  });
}
