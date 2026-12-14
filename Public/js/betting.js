import { api } from "./api.js";
import { esc } from "./lobby.js";
import { who } from "./names.js";

const WINDOW = { pre: "Bets before the race", lap1: "Bets after lap one", lap2: "Bets after lap two" };
const money = (n) => `${n.toLocaleString()} s`;
let summaryOpen = false;

/// Rule 26 betting for a season race. Before the race it takes the whole panel, beside the field;
/// later a summary of the odds and your bets, with a form while a lap window is open.
export function renderBook(panel, room, view, names, { onError, onChange }) {
  const book = room.book;
  const odds = (f) => book.odds?.win?.[f];
  const mine = (f) => book.yours.filter((b) => b.selections[0] === f).reduce((n, b) => n + b.stake, 0);
  const beforeOn = (f) => book.yours.filter((b) => b.timing === "pre" && b.selections[0] === f).reduce((n, b) => n + b.stake, 0);
  const own = new Set(view.chariots.filter((c) => c.owner === room.you).map((c) => c.faction));
  const open = book.window && book.bettor && !book.placed;
  const field = view.chariots.map((c) => {
    const s = c.stats, speed = s.team.horses.reduce((n, h) => n + h.speed - h.damage, 0);
    const cap = book.window === "pre" ? "" : ` max="${beforeOn(c.faction)}"`;
    const input = open && (book.window === "pre" || beforeOn(c.faction) > 0)
      ? `<input type="number" name="${c.faction}" min="0" step="100" value="${book.window === "pre" && own.has(c.faction) ? 100 : 0}"${cap}>` : "";
    return `<tr class="faction-${c.faction}"><td><span class="swatch"></span> ${esc(who(c.faction))}${own.has(c.faction) ? " · yours" : ""}
      <div class="hint">driver ${s.driver.modifier >= 0 ? "+" : ""}${s.driver.modifier} · ${s.car.type} · speed ${speed} · endurance ${s.team.startingEndurance}</div></td>
      <td class="num">${odds(c.faction) ? `${odds(c.faction)}-1` : "—"}</td><td class="num">${mine(c.faction) ? money(mine(c.faction)) : ""}</td><td>${input}</td></tr>`;
  }).join("");
  const waiting = book.waitingFor.map((id) => esc(book.names[id] ?? names[id] ?? id)).join(", ");
  const rule = book.window === "pre"
    ? (book.bettorOnly ? "Bet on any chariot, in 100s (26.5)." : "Bet in 100s on each of your chariots; bets on others can't exceed those (26.1). Secret until everyone has bet.")
    : "Up to your pre-race bet on each chariot, at the same odds (26.3).";
  const html = `<div class="controls book"><h2>${book.window ? WINDOW[book.window] : "Bets"}</h2>
    <p class="hint">${book.odds ? `Pool ${money(book.pool)}. Odds are the pool over the bets on each chariot, rounded down; only the winner pays (26.4).` : "Odds are set once every racer's bets are in."}
      ${book.bettor ? ` You have ${money(book.purse)} to bet.` : ""}</p>
    <form id="bets"><div class="table-scroll"><table class="season-table"><thead><tr><th>Chariot</th><th class="num">Odds</th><th class="num">Yours</th><th>${open ? "Stake" : ""}</th></tr></thead>
      <tbody>${field}</tbody></table></div>
      ${open ? `<p class="hint">${rule}</p><button type="submit">Place bets</button>` : ""}
      ${book.window === "pre" && book.placed ? `<p class="hint">Yours are in. ${waiting ? `Waiting for ${waiting}.` : ""}</p>` : ""}
      ${book.window === "pre" && !book.bettor ? `<p class="hint">Waiting for ${waiting} to bet.</p>` : ""}</form></div>`;
  if (book.window === "pre") panel.innerHTML = html;
  else panel.insertAdjacentHTML("afterbegin", `<details class="book-summary"${summaryOpen || (book.window && open) ? " open" : ""}><summary>Bets${book.window && open ? ` · ${WINDOW[book.window].toLowerCase()} open` : ""}</summary>${html}</details>`);
  panel.querySelector(".book-summary")?.addEventListener("toggle", (e) => { summaryOpen = e.target.open; });
  panel.querySelector("#bets")?.addEventListener("submit", (e) => {
    e.preventDefault();
    const bets = [...new FormData(e.target)].map(([f, v]) => ({ market: "win", selections: [f], stake: Number(v) })).filter((b) => b.stake > 0);
    api.bet(bets).then(onChange).catch(onError);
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
