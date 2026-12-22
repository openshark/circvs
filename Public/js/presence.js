import { BOTS, PRESET_BOTS } from "./bots.js";
import { settings } from "./settings.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

let members = {};
let rules = {};
let over = false;

/// Who drives for a player who isn't there: a bot type, or a stand-in such as "book".
const driverOf = (m) => (m.left ? m.bot : m.awayPick ?? (rules.byTheBook ? "book" : m.onTimeout ?? "book"));

/// "Away · Steady", "Left · Coasting"; null for a player who is there, and for a bot.
export function presence(m, driving = true) {
  const state = m.left ? (m.abandoned ? "Abandoned" : "Left") : m.away && !over ? "Away" : null;
  if (!state) return null;
  const driver = BOTS[driverOf(m)]?.[0];
  return driving && driver ? `${state} · ${driver}` : state;
}

/// A stand-in drives the player's own car, so the car a bot would build is left out.
const driving = (kind) => BOTS[kind][1].replace(/^\w+ car, (\w)/, (_, c) => c.toUpperCase());

const WHY = {
  said: "Said they're away",
  away: "Marked away after two timeouts in a row",
  abandoned: "Stopped answering, so taken to have left",
  left: "Left the race, or their chariots were handed over",
};

function tagText(slot) {
  const m = members[slot.dataset.presence];
  const text = m && presence(m, slot.dataset.driving === "true");
  if (!text) return "";
  const why = WHY[m.left ? (m.abandoned ? "abandoned" : "left") : m.awayPick ? "said" : "away"];
  return `<span class="presence-tag ${m.left ? "left" : "away"}" title="${esc(why)}">${esc(text)}</span>`;
}

const fill = (slot) => {
  const html = tagText(slot);
  if (slot.dataset.html !== html) slot.innerHTML = slot.dataset.html = html;
};

/// Someone can go away while the table isn't being redrawn, so its tags are filled on their own.
export function setPresence(room) {
  members = Object.fromEntries(room.members.map((m) => [m.id, m]));
  rules = room.rules;
  over = room.race?.stage?.kind === "over";
  fillPresence(document);
}

export const presenceSlot = (owner, driving) => `<span class="presence" data-presence="${esc(owner)}" data-driving="${driving}"></span>`;

export const fillPresence = (root) => root.querySelectorAll("[data-presence]").forEach(fill);

/// A double tap mustn't press the button that takes the place of the one tapped.
const SETTLE_MS = 600;

/// "Step away…" and its driver picker at the foot of the right-hand pane, on the right; "I'm back" at its top, on the left.
export function initAway({ panel, onAway, onBack }) {
  const box = document.createElement("div");
  box.className = "away-box";
  box.setAttribute("aria-live", "off");
  // Race shortcuts listen on the document: arrow keys here pick a driver, not a square.
  box.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && box.querySelector("form")) shut();
    e.stopPropagation();
  });
  let shown = null;
  let drawn = "";
  let focused = null;
  let placed = null;
  let changed = 0;
  box.addEventListener("focusin", (e) => { focused = e.target; });
  document.addEventListener("focusin", (e) => { if (!box.contains(e.target)) focused = null; });
  document.addEventListener("pointerdown", (e) => { if (!box.contains(e.target)) focused = null; });

  /// Every redraw of the pane drops the box; it goes back as it was, half-made choice included.
  function attach() {
    const host = shown && panel.querySelector(":scope > .controls:not(.book), :scope > .controls.book");
    if (!host) return box.remove();
    const spot = box.classList.contains("on") ? "prepend" : "append";
    if (box.parentElement === host && placed === spot) return;
    placed = spot;
    host[spot](box);
    if (focused && box.contains(focused) && document.activeElement !== focused) focused.focus({ preventScroll: true });
  }
  new MutationObserver(attach).observe(panel, { childList: true });

  function draw(html) {
    if (drawn === html) return;
    drawn = html;
    box.innerHTML = html;
    changed = performance.now();
  }
  const settling = () => performance.now() - changed < SETTLE_MS;

  const button = `<button type="button" data-away-open title="Choose who drives for you while you're gone">Step away…</button>`;
  function shut() {
    draw(button);
    box.querySelector("button").focus({ preventScroll: true });
  }

  const alone = () => (shown.alone ? "Nobody else is driving, so the race will run on to the finish at once." : "");

  function open() {
    const choice = rules.byTheBook
      ? `<p class="hint">By the book, no bot can drive for you: your chariots will miss every countdown. They'll repeat the last Turn Speed, go straight ahead and not attack.</p>`
      : `<fieldset><legend>Who should drive for you?</legend>
        <div class="drivers">${["book", ...PRESET_BOTS].map((k) => `<label><input type="radio" name="driver" value="${k}"${k === settings.onTimeout ? " checked" : ""}> ${BOTS[k][0]}</label>`).join("")}</div>
        <p class="hint driver-what"></p></fieldset>`;
    draw(`<form aria-labelledby="away-ask"><p class="ask" id="away-ask">Step away from this race?</p>
      <p>You're still driving until you confirm.</p>
      ${choice}
      <p class="hint">For this race only, until you press I'm back.</p>
      <p class="alone"></p>
      <div class="go"><button type="submit" class="primary"></button> <button type="button" data-away-shut>Keep driving</button></div></form>`);
    describe();
    box.querySelector("input:checked, button[type=submit]").focus({ preventScroll: true });
    box.scrollIntoView({ block: "nearest" });
  }

  function confirmText(pick) {
    if (shown.alone) return "Step away and finish the race";
    if (rules.byTheBook) return "Step away, miss every countdown";
    return pick === "book" ? "Step away, go by the book" : `Step away, ${BOTS[pick][0]} drives`;
  }

  function describe() {
    if (!box.querySelector("form")) return;
    const pick = box.querySelector("input:checked")?.value;
    if (pick) box.querySelector(".driver-what").textContent = driving(pick);
    box.querySelector(".alone").textContent = alone();
    box.querySelector("[type=submit]").textContent = confirmText(pick);
  }

  box.addEventListener("change", describe);
  box.addEventListener("submit", (e) => {
    e.preventDefault();
    if (settling()) return;
    const go = box.querySelector("[type=submit]");
    go.disabled = true;
    onAway(box.querySelector("input:checked")?.value ?? "book").finally(() => { go.disabled = false; });
  });
  box.addEventListener("click", (e) => {
    if (settling()) return;
    if (e.target.closest("[data-away-open]")) open();
    else if (e.target.closest("[data-away-shut]")) shut();
    else if (e.target.closest("[data-away-back]")) onBack();
  });

  /// `room` null hides the box.
  return function show(room, me) {
    const mine = room?.members.find((m) => m.id === me?.id && !m.bot);
    const race = room?.phase === "racing" && room.race?.stage?.kind !== "over" ? room.race : null;
    if (!mine || !race) {
      shown = null;
      draw("");
      return attach();
    }
    const here = new Set(room.members.filter((m) => !m.bot && !m.left && !m.away && m.id !== me.id).map((m) => m.id));
    shown = { alone: !race.chariots.some((c) => c.status === "racing" && here.has(c.owner)) };
    box.classList.toggle("on", !!mine.away);
    if (mine.away) {
      draw(`<p><b>You're away.</b> ${rules.byTheBook || driverOf(mine) === "book" ? "Your chariots go by the book" : `${BOTS[driverOf(mine)][0]} drives for you`} until you're back.</p>
        <button type="button" class="primary" data-away-back>I'm back</button>`);
    } else if (!box.querySelector("form")) draw(button);
    describe();
    attach();
  };
}
