import { api } from "./api.js";
import { esc } from "./lobby.js";
import { who } from "./names.js";
import { build, dialog } from "./scenes.js";

const WINDOW = { pre: "Bets before the race", lap1: "Bets after lap one", lap2: "Bets after lap two" };
const money = (n) => `${n.toLocaleString()} s`;
let summaryOpen = false;

/// Rule 26 betting for a season race. Stakes go on the field's cards (`openFieldBets`); the side panel
/// says where things stand and reopens the field.
export function renderBook(panel, room, view, names, { onOpenField }) {
  const book = room.book;
  const open = book.window && book.bettor && !book.placed;
  const yours = Object.entries(book.yours.reduce((m, b) => ({ ...m, [b.selections[0]]: (m[b.selections[0]] ?? 0) + b.stake }), {}))
    .map(([f, n]) => `${esc(who(f))} ${money(n)}${book.odds?.win?.[f] ? ` at ${book.odds.win[f]}-1` : ""}`).join(" · ");
  const waiting = book.waitingFor.map((id) => id === room.you ? "you" : esc(book.names[id] ?? names[id] ?? id)).join(", ");
  const starting = !book.window && book.odds && view.turn === 1 && view.stage.kind === "orders";
  const next = book.window === "pre"
    ? open ? `Put your stakes on the chariots' cards and press <b>Place bets</b>. You have ${money(book.purse)}.`
      : `${book.placed ? "Your bets are in. " : ""}${waiting ? `Waiting for ${waiting}. ` : ""}Then every bet is revealed and the odds are fixed (26.2).`
    : book.window ? open ? `Up to your pre-race stake on each chariot, at the same odds (26.3). Open until the end of this game turn; you have ${money(book.purse)}.`
      : "Your bets for this lap are in."
    : "";
  const html = `<div class="controls book"><h2>${book.window ? WINDOW[book.window] : "Bets"}</h2>
    ${book.window === "pre" ? steps(open ? 0 : 1) : ""}
    ${next ? `<p class="bet-next">${next}</p>` : ""}
    ${yours ? `<p>Yours: ${yours}</p>` : ""}
    <p><button type="button" data-open-field${open ? ` class="primary"` : ""}>${open ? "Bet on the field" : "Show the field"}</button></p></div>`;
  if (book.window === "pre") panel.innerHTML = html;
  else panel.insertAdjacentHTML("afterbegin", `<details class="book-summary"${summaryOpen || open ? " open" : ""}><summary>Bets${open ? ` · ${WINDOW[book.window].toLowerCase()} open` : ""}</summary>${html}</details>`);
  if (starting) {
    const banner = `<div class="bet-banner">${steps(3)}<p class="bet-next"><b>Odds fixed.</b> The race starts now: choose your Turn Speed.${yours ? ` <span class="hint">Yours: ${yours}</span>` : ""}</p></div>`;
    const orders = panel.querySelector(".controls:not(.book)");
    if (orders) orders.insertAdjacentHTML("afterbegin", banner); else panel.insertAdjacentHTML("afterbegin", banner);
  }
  panel.querySelector(".book-summary")?.addEventListener("toggle", (e) => { summaryOpen = e.target.open; });
  panel.querySelector("[data-open-field]")?.addEventListener("click", onOpenField);
}

const STEPS = ["Place bets", "Bets revealed", "Odds fixed", "Turn Speeds"];
const steps = (at) => `<ol class="bet-steps">${STEPS.map((s, i) => `<li class="${i < at ? "done" : i === at ? "now" : ""}"${i === at ? ` aria-current="step"` : ""}>${s}</li>`).join("")}</ol>`;

/// "The field" with a stake box on every card while a window is open, and the odds once they're fixed.
export function openFieldBets(room, view, names, laneOf, { onError, onChange }) {
  const book = room.book;
  const open = book.window && book.bettor && !book.placed;
  const own = new Set(view.chariots.filter((c) => c.owner === room.you).map((c) => c.faction));
  const on = (f, timing) => book.yours.filter((b) => b.selections[0] === f && (!timing || b.timing === timing)).reduce((n, b) => n + b.stake, 0);
  const cards = [...view.chariots].sort((a, b) => laneOf(a) - laneOf(b)).map((c) => {
    const odds = book.odds?.win?.[c.faction];
    const cap = book.window === "pre" ? null : on(c.faction, "pre");
    const box = open && (cap === null || cap > 0)
      ? `<label class="stake">Stake <input type="number" name="${c.faction}" min="0" step="100"${cap ? ` max="${cap}"` : ""} value="${book.window === "pre" && own.has(c.faction) ? 100 : 0}"></label>` : "";
    const line = [odds ? `<span class="odds">${odds}-1</span>` : book.odds ? `<span class="odds">—</span>` : "", on(c.faction) ? `yours ${money(on(c.faction))}` : ""].filter(Boolean).join(" · ");
    return build({ ...c, ownerName: names[c.owner] ?? c.owner }, laneOf(c), `<footer class="bet">${line ? `<p>${line}</p>` : ""}${box}</footer>`);
  }).join("");
  const rule = book.window === "pre"
    ? (book.bettorOnly ? "Bet on any chariot, in 100s (26.5)." : "In 100s, on each of your chariots; bets on the others can't exceed those (26.1). Secret until every racer has bet.")
    : book.window ? "Up to your pre-race bet on each chariot, at the same odds (26.3)." : "";
  const { el, close } = dialog("reveal field-bets", "The field", `<form id="field-bets"><h2>The field</h2>
    <p class="hint">Every chariot as prepared, by starting lane.${book.odds ? " Odds are fixed (26.2)." : ""} ${open ? `You have ${money(book.purse)} to bet. ${rule}` : ""}</p>
    <div class="builds">${cards}</div>
    <p class="scene-close">${open ? `<button type="submit">Place bets</button>` : ""}<button type="button" data-close-scene>${open ? "Later" : "Close"}</button></p></form>`);
  el.querySelector("form").addEventListener("submit", (e) => {
    e.preventDefault();
    const bets = [...new FormData(e.target)].map(([f, v]) => ({ market: "win", selections: [f], stake: Number(v) })).filter((b) => b.stake > 0);
    api.bet(bets).then(() => { close(); onChange(); }).catch(onError);
  });
}

const clock = (ms) => {
  const s = Math.max(Math.ceil(ms / 1000), 0);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
};

/// The tote: a trackside board of the win pool. Per-chariot money stays dark until the reveal (26.2).
export function toteBoard(room, view, names, laneOf, timerEnds) {
  const book = room?.book;
  if (!book || !view) return `<p class="hint">No betting on this race.</p>`;
  const on = {};
  for (const b of book.bets) on[b.selections[0]] = (on[b.selections[0]] ?? 0) + b.stake;
  const revealed = !!book.odds;
  const over = view.stage.kind === "over";
  const rows = view.chariots.map((c) => ({ c, lane: laneOf(c) })).sort((a, b) => a.lane - b.lane).map(({ c, lane }) => {
    const odds = book.odds?.win?.[c.faction];
    const lead = over && book.winner === c.faction;
    return `<tr class="faction-${c.faction}${lead ? " won" : ""}"><td class="num prog">${lane}</td>
      <td><span class="swatch"></span> ${esc(who(c.faction))}${names[c.owner] && names[c.owner] !== who(c.faction) ? `<span class="owner">${esc(names[c.owner])}</span>` : ""}</td>
      <td class="num odds">${revealed ? (odds ? `${odds}-1` : "—") : "--"}</td>
      <td class="num">${revealed ? (on[c.faction] ?? 0).toLocaleString() : "·····"}</td></tr>`;
  }).join("");
  const pool = revealed ? book.pool : book.sealedPool;
  const status = over ? "Official"
    : book.window === "pre" ? `Betting open · ${book.betsIn} in · closes in <span class="tote-clock" data-ends="${timerEnds ?? ""}">${timerEnds ? clock(timerEnds - Date.now()) : "—"}</span>`
    : book.window ? `${book.window === "lap1" ? "Lap 1" : "Lap 2"} window open · odds fixed (26.3)`
    : "Odds fixed · betting closed";
  const winnerOdds = book.winner ? book.odds?.win?.[book.winner] : null;
  const result = !over ? "" : book.winner
    ? `<div class="tote-result">Winner ${esc(who(book.winner))} · ${winnerOdds ? `pays ${winnerOdds}-1 · ${(winnerOdds * 100).toLocaleString()} per 100` : "no bets on it"} · paid out ${(book.paid ?? 0).toLocaleString()} s</div>`
    : `<div class="tote-result">No finisher · all bets lost</div>`;
  return `<div class="tote"><div class="tote-head"><span>Race ${esc(room.code)}</span><span>Win</span></div>
    <div class="tote-status${book.window ? " open" : ""}">${status}</div>
    <table class="tote-rows"><thead><tr><th class="num">#</th><th>Chariot</th><th class="num">Odds</th><th class="num">Win pool</th></tr></thead><tbody>${rows}</tbody></table>
    <div class="tote-total"><span>Total pool</span><b>${pool.toLocaleString()}</b></div>${result}</div>
    <p class="hint">Odds are the pool over the money on each chariot, rounded down (26.2). Only the winner pays (26.4).</p>`;
}

/// Keeps the tote's closing clock running between refreshes.
export function tickTote() {
  const el = document.querySelector(".tote-clock[data-ends]");
  if (el?.dataset.ends) el.textContent = clock(Number(el.dataset.ends) - Date.now());
}
