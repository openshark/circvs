import { raceLogo } from "./logos.js";
import { teamName, teamTheme } from "./botcard.js";
import * as figures from "./counters.js";
import * as chits from "./chits.js";
import { settings, lowMotion } from "./settings.js";
import { who } from "./names.js";
import { site } from "./site.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const signed = (n) => `${n >= 0 ? "+" : ""}${n}`;
const art = () => (settings.counterStyle === "chits" ? chits : figures);
const KEY = "circvs.scenes";

/// Car and team side by side facing right, one board square each.
const figure = (c) => `<g class="chariot faction-${c.faction}">
  <g>${art().car(c.faction, { type: c.stats.car.type })}</g><g transform="translate(1 0)">${art().team({ horses: c.stats.team.horses.map((h) => ({ speed: h.speed, damage: 0 })) })}</g></g>`;

export const mini = (c, cls = "") => `<svg class="scene-figure ${cls}" viewBox="-0.6 -0.55 2.2 1.1" aria-hidden="true">${figure(c)}</svg>`;

/// Once per race per browser; a race with no code (hot seat) keeps it for this page only.
const played = new Set();
export function once(key) {
  let stored = [];
  try { stored = JSON.parse(localStorage.getItem(KEY) ?? "[]"); } catch { stored = []; }
  if (played.has(key) || stored.includes(key)) return false;
  played.add(key);
  if (!key.startsWith("demo")) localStorage.setItem(KEY, JSON.stringify([...stored, key].slice(-50)));
  return true;
}

/// A full-screen card that closes on a click, a key, or after `seconds`.
function overlay(cls, label, html, seconds) {
  document.querySelector(".scene")?.remove();
  const el = document.createElement("div");
  el.className = `scene ${cls}${lowMotion() ? " still" : ""}`;
  el.setAttribute("role", "dialog");
  el.setAttribute("aria-modal", "true");
  el.setAttribute("aria-label", label);
  el.tabIndex = -1;
  el.innerHTML = `<div class="scene-card">${html}<p class="scene-close"><button type="button" data-close-scene>Continue</button>
    <span class="hint">Click or press any key · closes in <span class="left">${seconds}</span>s</span></p></div>`;
  document.body.append(el);
  el.focus();
  let left = seconds;
  const tick = setInterval(() => {
    left -= 1;
    el.querySelector(".left").textContent = left;
    if (left <= 0) close();
  }, 1000);
  function close() {
    clearInterval(tick);
    document.removeEventListener("keydown", key, true);
    el.remove();
  }
  function key(e) {
    if (document.querySelector("dialog[open]")) return;
    e.preventDefault();
    e.stopPropagation();
    close();
  }
  document.addEventListener("keydown", key, true);
  el.addEventListener("click", close);
}

export function build(c, lane, footer = "") {
  const { driver, car, team } = c.stats;
  const speed = team.horses.reduce((t, h) => t + h.speed, 0);
  const arms = driver.arms ? [driver.arms.dust && "dust", driver.arms.knife && "knife", driver.arms.spear && "spear"].filter(Boolean) : [];
  const blades = [car.leftBlades && `${car.leftBlades} blades left`, car.rightBlades && `${car.rightBlades} blades right`].filter(Boolean);
  const extras = [driver.longWhip && "long whip", ...arms, ...blades].filter(Boolean);
  const owner = c.stats.name || c.ownerName !== who(c.faction) ? `<span class="owner">${esc(c.ownerName ?? "")}</span>` : "";
  return `<article class="build faction-${c.faction}">
    <header><span class="swatch"></span><strong>${raceLogo(c.owner)}${teamName(c.owner, who(c.faction))}</strong>${owner}<span class="lane">Lane ${lane}</span>${teamTheme(c.owner)}</header>
    ${mini(c)}
    <dl>
      <dt>Driver</dt><dd>${signed(driver.modifier)} · ${driver.hits} hits</dd>
      <dt>Car</dt><dd class="cap">${car.type}</dd>
      <dt>Horses</dt><dd>${team.horses.map((h) => h.speed).join(" ")} <span class="hint">= ${speed}</span></dd>
      <dt>Endurance</dt><dd>${team.startingEndurance}</dd>
      ${extras.length ? `<dt>Extras</dt><dd>${extras.join(", ")}</dd>` : ""}
    </dl>${footer}</article>`;
}

/// A card that stays up until its own Close (or Escape): for a form, unlike `overlay`.
export function dialog(cls, label, html) {
  document.querySelector(".scene")?.remove();
  const el = document.createElement("div");
  el.className = `scene ${cls}${lowMotion() ? " still" : ""}`;
  el.setAttribute("role", "dialog");
  el.setAttribute("aria-modal", "true");
  el.setAttribute("aria-label", label);
  el.tabIndex = -1;
  el.innerHTML = `<div class="scene-card">${html}</div>`;
  document.body.append(el);
  el.focus();
  const close = () => { document.removeEventListener("keydown", key, true); el.remove(); };
  function key(e) { if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); close(); } }
  document.addEventListener("keydown", key, true);
  el.addEventListener("click", (e) => { if (e.target.closest("[data-close-scene]")) close(); });
  return { el, close };
}

/// Every chariot's build side by side before the first Turn Speeds.
export function revealBuilds(view, race, laneOf) {
  if (!settings.buildReveal || !once(`${race}:reveal`)) return;
  const cards = [...view.chariots].sort((a, b) => laneOf(a) - laneOf(b)).map((c) => build(c, laneOf(c))).join("");
  overlay("reveal", "The chariots", `<h2>The field</h2><p class="hint">Every chariot as prepared, by starting lane.</p>
    <div class="builds">${cards}</div>`, site.revealCard);
}

function tieLine(first, second) {
  if (!second) return "";
  if (first.finishRemaining > second.finishRemaining) {
    return `Ahead of ${who(second.faction)} on MFs left at the line, ${first.finishRemaining} to ${second.finishRemaining}.`;
  }
  return `Level with ${who(second.faction)} on ${first.finishRemaining} MF left; drawn earlier in the final turn, so wins.`;
}

const flatStage = () => `
  <defs><linearGradient id="scene-sand" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c9a46a"/><stop offset="1" stop-color="#e8cf9c"/></linearGradient></defs>
  <rect width="24" height="8" fill="url(#scene-sand)"/>
  <rect y="0" width="24" height="1.3" class="tiers"/>
  <rect x="0" y="1.3" width="24" height="0.35" class="spina"/>
  <path d="M15 1.65 V8" class="finish-line"/>
  <g class="dust">${[0, 1, 2].map((i) => `<ellipse cx="${11 - i * 1.4}" cy="${4.1 + (i % 2) * 0.3}" rx="${1.2 - i * 0.2}" ry="0.35"/>`).join("")}</g>`;

const paintedStage = () => `
  <defs><radialGradient id="scene-dust"><stop offset="0" stop-color="#fff1d0"/><stop offset="1" stop-color="#fff1d0" stop-opacity="0"/></radialGradient></defs>
  <image href="/img/arena-finish.webp" width="24" height="8"/>
  <path d="M15 2.6 V8" class="chalk-edge"/><path d="M15 2.6 V8" class="chalk"/><circle cx="15" cy="2.45" r="0.32" class="post"/>
  <g class="haze">${[[11.2, 1.5, 0.7], [9.2, 1.9, 0.5], [6.8, 2.3, 0.3]].map(([x, r, o]) => `<circle cx="${x}" cy="4.4" r="${r}" fill="url(#scene-dust)" opacity="${o}"/>`).join("")}</g>`;

const arena = (c) => `<svg class="victory" viewBox="0 0 24 8" preserveAspectRatio="xMidYMid slice" role="img" aria-label="${esc(who(c.faction))} crosses the line">
  ${settings.arenaLook === "real" ? paintedStage() : flatStage()}
  <g transform="translate(13 ${settings.arenaLook === "real" ? 4.4 : 3.9}) scale(2.4)"><g class="drive">${figure(c)}</g></g>
</svg>`;

/// Issue 9: the winner large, 2nd and 3rd below; no finisher, no scene.
export function winnerScene(view, race, finishers) {
  if (!finishers.length || !settings.winnerScene || !once(`${race}:winner`)) return;
  const [first, ...rest] = finishers;
  const podium = rest.slice(0, 2).map((c, i) => `<li class="faction-${c.faction}"><span class="place">${i + 2}${i ? "rd" : "nd"}</span>
    ${mini(c, "small")}<span class="swatch"></span>${raceLogo(c.owner)}${who(c.faction)}<span class="hint">${c.finishRemaining} MF left</span></li>`).join("");
  overlay("winner", "Winner", `<div class="stage faction-${first.faction}">${arena(first)}
    <div class="laurel"><span class="swatch"></span><h2>${raceLogo(first.owner)}${who(first.faction)} wins</h2>
    <p>${first.stats?.name || who(first.faction) !== esc(first.ownerName ?? "") ? `${esc(first.ownerName ?? "")} · ` : ""}${first.finishRemaining} MF left at the line</p></div></div>
    ${tieLine(first, rest[0]) ? `<p class="tie">${tieLine(first, rest[0])}</p>` : ""}
    ${podium ? `<ol class="podium">${podium}</ol>` : ""}`, site.winnerCard);
}
