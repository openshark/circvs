import { settings } from "./settings.js";

/// A double tap mustn't press the button that takes the place of the one tapped, or take back two events.
const SETTLE_MS = 600;

export const UNCOUNTED = "This race does not count: you took a mulligan.";
export const UNCOUNTED_WATCHING = "This race does not count: a mulligan was taken.";

/// What each decision is called on the button and in the question.
const DECISIONS = {
  speed: ["Turn Speed", "your locked-in Turn Speed"],
  start: ["start of move", "the start of your move"],
  move: ["move", "your last move"],
  attack: ["attack", "your attack"],
  weapon: ["weapon", "your weapon attack"],
  defence: ["defence", "your defence"],
  swerve: ["pick", "your pick at chicken"],
  cutLoose: ["choice", "your dragged driver's choice"],
  foot: ["run", "your driver's run"],
};

/// Undo past a final event, when racing alone. ttt (2026-12-31): a last-ditch save, not a prompt, so it's a quiet link at the foot of the pane,
/// there once plain undo has nothing left. It stays away while other chariots' moves play back. `isWrecked` says when it becomes a real button.
/// The first in a race asks, because the race stops counting; from then on the pane says so, and Backspace goes straight on past a final event.
export function initMulligan({ panel, onTake, onChange, isWrecked, isReplaying }) {
  const box = document.createElement("div");
  box.className = "mulligan-box";
  box.setAttribute("aria-live", "off");
  let offer = null, taken = 0, drawn = "", changed = 0, busy = false;
  // Race shortcuts listen on the document.
  box.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && asking()) shut();
    if (e.key !== "Backspace") e.stopPropagation();
  });

  const asking = () => !!box.querySelector(".ask");
  const label = () => (offer ? `Mulligan: undo ${DECISIONS[offer.decision][0]}` : null);
  const title = () => (offer ? `Takes back ${DECISIONS[offer.decision][1]} and what came of it, with new dice` : "");
  /// A plotter is up, and handles Backspace itself.
  const plotting = () => !!panel.querySelector("#undo:not([hidden]), #foot-undo");
  const canUndo = () => !!panel.querySelector(":is(#undo, #foot-undo):not([hidden], [disabled])");

  /// Every redraw of the pane drops the box.
  function attach() {
    if (!asking()) draw(closed());
    const host = drawn && panel.querySelector(":scope > .controls:not(.book)");
    if (!host) return box.remove();
    if (box.parentElement === host) return;
    // "Step away" stays last.
    const away = host.querySelector(":scope > .away-box:not(.on)");
    if (away) away.before(box); else host.append(box);
  }
  new MutationObserver(attach).observe(panel, { childList: true });

  function draw(html) {
    if (drawn === html) return;
    drawn = html;
    box.innerHTML = html;
  }

  const button = () => (offer && !canUndo() && (isWrecked() || !isReplaying()) ? `<button type="button"${isWrecked() ? "" : ` class="link"`} data-mulligan-open title="${title()}">${label()}</button>` : "");
  const closed = () => `${taken ? `<p class="uncounted">${UNCOUNTED}</p>` : ""}${button()}`;

  function shut() {
    changed = performance.now();
    draw(closed());
    attach();
    box.querySelector("button")?.focus({ preventScroll: true });
  }

  function ask() {
    changed = performance.now();
    draw(`<p class="ask">Take a mulligan?</p>
      <p>A plain undo stops here, because the next thing to take back is final. A mulligan takes back ${DECISIONS[offer.decision][1]} and what came of it. The dice will be new.</p>
      <p><b>This race will not count.</b> It stays out of your history and the leaderboard, however it ends.</p>
      <div class="go"><button type="button" class="primary" data-mulligan-take>Take the mulligan</button> <button type="button" data-mulligan-shut>Keep playing</button></div>`);
    attach();
    box.querySelector("[data-mulligan-take]").focus({ preventScroll: true });
    box.scrollIntoView({ block: "nearest" });
  }

  function take() {
    busy = true;
    box.querySelectorAll("button").forEach((b) => { b.disabled = true; });
    return onTake(offer.step).finally(() => {
      busy = false;
      changed = performance.now();
      // Shut even if it failed or the offer looks the same as before.
      drawn = null;
      draw(closed());
      attach();
    });
  }

  function press() {
    if (!offer || busy || asking() || performance.now() - changed < SETTLE_MS) return;
    return taken ? take() : ask();
  }

  /// Backspace with nothing left to undo: stops there until the race has stopped counting.
  const again = () => { if (taken) press(); };

  box.addEventListener("click", (e) => {
    if (e.target.closest("[data-mulligan-open]")) return press();
    if (performance.now() - changed < SETTLE_MS) return;
    if (e.target.closest("[data-mulligan-shut]")) return shut();
    if (e.target.closest("[data-mulligan-take]")) take();
  });
  // A plotter handles the key itself. Held down, it stops at a final event.
  document.addEventListener("keydown", (e) => {
    if (e.key !== "Backspace" || e.repeat || e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey) return;
    if (plotting() || !box.isConnected || !box.querySelector("[data-mulligan-open]") || e.target.closest?.("input, textarea, select, dialog, .scene")) return;
    e.preventDefault();
    again();
  });

  return {
    again,
    show(room) {
      const over = room.race?.stage?.kind === "over";
      const mine = room.solo && room.members.some((m) => m.id === room.you && !m.bot);
      const next = settings.allowUndo ? room.mulligan ?? null : null;
      const same = next?.step === offer?.step && next?.decision === offer?.decision;
      offer = next;
      taken = mine && !over ? room.mulligans ?? 0 : 0;
      onChange();
      // A refresh mustn't close a question about the same event.
      if (!asking() || !same) draw(closed());
      attach();
    },
  };
}
