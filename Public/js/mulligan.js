/// A double tap mustn't press the button that takes the place of the one tapped, or go back two turns.
const SETTLE_MS = 600;

export const UNCOUNTED = "This race does not count: you took a mulligan.";
export const UNCOUNTED_WATCHING = "This race does not count: a mulligan was taken.";

/// "Mulligan" at the foot of the right-hand pane when racing alone. The first one in a race asks, because the race
/// stops counting; from then on the pane says so.
export function initMulligan({ panel, onTake }) {
  const box = document.createElement("div");
  box.className = "mulligan-box";
  box.setAttribute("aria-live", "off");
  // Race shortcuts listen on the document.
  box.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && box.querySelector(".ask")) shut();
    e.stopPropagation();
  });
  let turn = null, taken = 0, drawn = "", changed = 0;

  /// Every redraw of the pane drops the box.
  function attach() {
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
    changed = performance.now();
  }

  const button = () => (turn == null ? "" : `<button type="button" data-mulligan-open title="Go back to the start of turn ${turn}, with new dice">Mulligan: back to turn ${turn}</button>`);
  const closed = () => `${taken ? `<p class="uncounted">${UNCOUNTED}</p>` : ""}${button()}`;

  function shut() {
    draw(closed());
    box.querySelector("button")?.focus({ preventScroll: true });
  }

  function ask() {
    draw(`<p class="ask">Take a mulligan?</p>
      <p>You go back to the start of turn ${turn}. Everything since is gone, the dice are new and the bots choose again.</p>
      <p><b>This race will not count.</b> It stays out of your history and the leaderboard, however it ends.</p>
      <div class="go"><button type="button" class="primary" data-mulligan-take>Take the mulligan</button> <button type="button" data-mulligan-shut>Keep playing</button></div>`);
    box.querySelector("[data-mulligan-take]").focus({ preventScroll: true });
    box.scrollIntoView({ block: "nearest" });
  }

  function take() {
    box.querySelectorAll("button").forEach((b) => { b.disabled = true; });
    onTake(turn).finally(() => {
      // Shut even if it failed or the offer looks the same as before.
      drawn = null;
      draw(closed());
      attach();
    });
  }

  box.addEventListener("click", (e) => {
    if (performance.now() - changed < SETTLE_MS) return;
    if (e.target.closest("[data-mulligan-open]")) return taken ? take() : ask();
    if (e.target.closest("[data-mulligan-shut]")) return shut();
    if (e.target.closest("[data-mulligan-take]")) take();
  });

  return function show(room) {
    const next = room.mulligan ?? null, over = room.race?.stage?.kind === "over";
    const mine = room.solo && room.members.some((m) => m.id === room.you && !m.bot);
    const asking = box.querySelector(".ask") && next === turn;
    turn = next;
    taken = mine && !over ? room.mulligans ?? 0 : 0;
    // A refresh mustn't close a question about the same turn.
    if (!asking) draw(closed());
    attach();
  };
}
