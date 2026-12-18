import { api } from "./api.js";
import { esc } from "./lobby.js";
import { who } from "./names.js";
import { build, dialog } from "./scenes.js";

const WINDOW = { pre: "Bets before the race", lap1: "Bets after lap one", lap2: "Bets after lap two" };
const money = (n) => `${n.toLocaleString()} s`;
let summaryOpen = false;

/// Sends a betting form and keeps the answer in the form itself: the dialog covers the status line, so a
/// refused bet would otherwise look like nothing happened.
function submitIn(form, send, { onError, onDone }) {
  const button = form.querySelector("button[type=submit]");
  const problem = form.querySelector("[data-problem]");
  const label = button.textContent;
  button.disabled = true;
  button.textContent = "Sending…";
  problem.hidden = true;
  send().then(onDone).catch((err) => {
    button.disabled = false;
    button.textContent = label;
    problem.textContent = err?.message || "That didn't go through. Try again.";
    problem.hidden = false;
    problem.scrollIntoView({ block: "nearest" });
    onError(err);
  });
}
const problemLine = `<p class="problem" role="alert" data-problem hidden></p>`;

/// Rule 26 betting for a season race. Stakes go on the field's cards (`openFieldBets`); the side panel
/// says where things stand and reopens the field.
export function renderBook(panel, room, view, names, { onOpenField, onError, onChange }) {
  const book = room.book;
  const label = chariotLabel(view, names);
  const open = book.window && book.bettor && !book.placed;
  const yours = Object.entries(book.yours.reduce((m, b) => ({ ...m, [b.selections[0]]: (m[b.selections[0]] ?? 0) + b.stake }), {}))
    .map(([f, n]) => `${esc(who(f))} ${money(n)}${book.odds?.win?.[f] ? ` at ${book.odds.win[f]}-1` : ""}`).join(" · ");
  const waiting = book.waitingFor.map((id) => id === room.you ? "you" : esc(book.names[id] ?? names[id] ?? id)).join(", ");
  const starting = !book.window && book.odds && view.turn === 1 && view.stage.kind === "orders";
  const next = book.window === "pre"
    ? open ? `Put your stakes on the chariots' cards and press <b>Place bets</b>. You have ${money(book.purse)}.`
      : `${book.placed ? "Your bets are in. " : ""}${waiting ? `Waiting for ${waiting}. ` : ""}Then every bet is revealed and the odds are fixed.`
    : book.window ? open ? `Up to your pre-race stake on each chariot, at the same odds. Open until the end of this game turn; you have ${money(book.purse)}.`
      : "Your bets for this lap are in."
    : "";
  const over = view.stage.kind === "over";
  const canSide = book.bettor && !over && Object.keys(book.names).some((id) => id !== room.you);
  const mine = (book.sideBets ?? []).filter((b) => b.from === room.you || b.taker === room.you);
  const sides = mine.filter((b) => b.state === "accepted" || b.state === "offered" || (b.state === "declined" && !over)).map((b) => sideLine(b, room.you, book.names, over, label)).join("");
  const sideCount = mine.filter((b) => b.state === "accepted" || b.state === "offered").length;
  const incoming = over ? [] : (book.sideBets ?? []).filter((b) => b.state === "offered" && b.from !== room.you && (b.to == null || b.to === room.you) && book.bettor);
  const live = !book.window || book.window !== "pre";
  const bribeReady = live && view.stage.kind !== "over" && book.plot?.bribeAmount && !book.plot.revealed;
  const html = `<div class="controls book"><h2>${book.window ? WINDOW[book.window] : "Bets"}</h2>
    ${book.window === "pre" ? steps(open ? 0 : 1) : ""}
    ${next ? `<p class="bet-next">${next}</p>` : ""}
    ${yours ? `<p>Yours: ${yours}</p>` : ""}
    ${sides ? `<div class="side-bets">${sides}</div>` : ""}
    ${plotLine(book.plot, label, live && view.stage.kind !== "over")}
    <p><button type="button" data-open-field${open ? ` class="primary"` : ""}>${open ? "Bet on the field" : "Show the field"}</button>
      ${canSide ? `<button type="button" data-side-offer>Side bet…</button>` : ""}</p></div>`;
  if (book.window === "pre") panel.innerHTML = html;
  else panel.insertAdjacentHTML("afterbegin", `<details class="book-summary"${summaryOpen || open ? " open" : ""}><summary>Bets${open ? ` · ${WINDOW[book.window].toLowerCase()} open` : ""}${sideCount ? ` · ${sideCount} side bet${sideCount === 1 ? "" : "s"}` : ""}${bribeReady ? " · bribe ready to reveal" : ""}</summary>${html}</details>`);
  if (starting) {
    const banner = `<div class="bet-banner">${steps(3)}<p class="bet-next"><b>Odds fixed.</b> The race starts now: lock in your speed.${yours ? ` <span class="hint">Yours: ${yours}</span>` : ""}</p></div>`;
    const orders = panel.querySelector(".controls:not(.book)");
    if (orders) orders.insertAdjacentHTML("afterbegin", banner); else panel.insertAdjacentHTML("afterbegin", banner);
  }
  if (incoming.length) {
    const host = panel.querySelector(".controls:not(.book)") ?? panel;
    host.insertAdjacentHTML("afterbegin", `<div class="bet-banner side-offers"><p class="bet-next"><b>Side bet offered</b></p>
      ${incoming.map((b) => `<div class="side-offer" data-side="${b.id}"><p>${esc(book.names[b.from] ?? "A player")}${b.to ? "" : ` <span class="hint">to anyone</span>`}: ${proposition(b, label)}.
        They risk ${money(b.stake)} against your ${money(b.against)}.</p>
        <p><button type="button" class="primary" data-side-action="accept"${b.against > book.purse ? ` disabled title="You have ${money(book.purse)}"` : ""}>Take it</button>
        ${b.to ? `<button type="button" data-side-action="decline">Decline</button>` : ""}</p></div>`).join("")}</div>`);
  }
  panel.querySelector(".book-summary")?.addEventListener("toggle", (e) => { summaryOpen = e.target.open; });
  panel.querySelector("[data-open-field]")?.addEventListener("click", onOpenField);
  panel.querySelector("[data-side-offer]")?.addEventListener("click", () => openSideBet(room, view, names, { onError, onChange }));
  panel.querySelectorAll("[data-side-action]").forEach((btn) => btn.addEventListener("click", () => {
    btn.disabled = true;
    api.sideBet(btn.closest("[data-side]").dataset.side, btn.dataset.sideAction).then(onChange).catch((e) => { btn.disabled = false; onError(e); });
  }));
  panel.querySelector("[data-reveal-bribe]")?.addEventListener("click", (e) => {
    e.target.disabled = true;
    api.revealBribe().then(onChange).catch((err) => { e.target.disabled = false; onError(err); });
  });
}

const proposition = (b, label) => b.proposition === "wins"
  ? `<b>${label(b.selections[0])}</b> wins` : `<b>${label(b.selections[0])}</b> finishes ahead of <b>${label(b.selections[1])}</b>`;
function sideLine(b, you, names, over, label) {
  const backed = b.from === you;
  const other = backed ? (b.taker ? names[b.taker] : b.to ? names[b.to] : "anyone") : names[b.from];
  if (b.state === "declined") return `<p class="hint">${esc(other ?? "They")} declined your side bet: ${proposition(b, label)}.</p>`;
  const risk = backed ? b.stake : b.against, win = backed ? b.against : b.stake;
  const state = b.state === "offered"
    ? ` <span class="hint">waiting for ${esc(other ?? "?")}</span> ${over ? "" : `<button type="button" data-side-action="withdraw">Withdraw</button>`}` : "";
  return `<p data-side="${b.id}">Side bet${b.state === "accepted" ? ` with ${esc(other ?? "?")}` : ""}: ${proposition(b, label)}${backed ? "" : " <span class=\"hint\">(you bet against)</span>"} ·
    risk ${money(risk)} to win ${money(win)}${state}</p>`;
}

/// 26.1: terms are the players' own; the money is held until the finish.
function openSideBet(room, view, names, { onError, onChange }) {
  const book = room.book;
  const players = Object.entries(book.names).filter(([id]) => id !== room.you);
  const chariots = view.chariots.map((c) => `<option value="${c.faction}">${esc(who(c.faction))}${names[c.owner] && names[c.owner] !== who(c.faction) ? ` (${esc(names[c.owner])})` : ""}</option>`).join("");
  const { el, close } = dialog("reveal side-bet", "Side bet", `<form id="side-bet" novalidate><h2>Side bet</h2>
    <p class="hint">A bet between players on terms you set. Your stake is held until the finish; an offer nobody takes lapses then, and a taken one can't be withdrawn. You have ${money(book.purse)}.</p>
    <div class="side-form">
      <label>With <select name="to"><option value="">Anyone</option>${players.map(([id, n]) => `<option value="${id}">${esc(n)}</option>`).join("")}</select></label>
      <label>Bet <select name="a">${chariots}</select></label>
      <label><select name="proposition"><option value="wins">wins the race</option><option value="beats">finishes ahead of</option></select></label>
      <label class="side-b" hidden><select name="b">${chariots}</select></label>
      <label>You risk <input type="number" name="stake" min="100" step="100" value="500"></label>
      <label>They risk <input type="number" name="against" min="100" step="100" value="500"></label>
    </div>
    ${problemLine}
    <p class="scene-close"><button type="submit" class="primary">Offer</button><button type="button" data-close-scene>Cancel</button></p></form>`);
  const form = el.querySelector("form");
  const sync = () => {
    form.querySelector(".side-b").hidden = form.proposition.value !== "beats";
    if (form.b.value === form.a.value) form.b.value = [...form.b.options].find((o) => o.value !== form.a.value)?.value ?? "";
  };
  form.a.value = view.chariots.find((c) => c.owner === room.you)?.faction ?? form.a.value;
  form.addEventListener("change", sync);
  sync();
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const beats = form.proposition.value === "beats";
    submitIn(form, () => api.offerSideBet({
      to: form.to.value || null, proposition: form.proposition.value,
      selections: beats ? [form.a.value, form.b.value] : [form.a.value],
      stake: Number(form.stake.value), against: Number(form.against.value),
    }), { onError, onDone: () => { close(); onChange(); } });
  });
}

/// Stables often share chariot names, so the owner tells them apart.
const chariotLabel = (view, names) => (f) => {
  const owner = names[view.chariots.find((c) => c.faction === f)?.owner];
  return `${esc(who(f))}${owner && owner !== who(f) ? ` <span class="hint">(${esc(owner)})</span>` : ""}`;
};

const STEPS = ["Place bets", "Bets revealed", "Odds fixed", "Lock in Speed"];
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
    ? (book.bettorOnly ? "Bet on any chariot, in 100s." : "In 100s, on each of your chariots; bets on the others can't exceed those. Secret until every racer has bet.")
    : book.window ? "Up to your pre-race bet on each chariot, at the same odds." : "";
  const { el, close } = dialog("reveal field-bets", "The field", `<form id="field-bets" novalidate><h2>The field</h2>
    <p class="hint">Every chariot as prepared, by starting lane.${book.odds ? " Odds are fixed." : ""} ${open ? `You have ${money(book.purse)} to bet. ${rule} <a href="/rules/seasons#betting" target="_blank" rel="noopener">How betting works</a>` : ""}</p>
    <div class="builds">${cards}</div>
    ${open && book.window === "pre" ? plotHTML(room, view, names, own) : ""}
    ${problemLine}
    <p class="scene-close">${open ? `<button type="submit">Place bets</button>` : ""}<button type="button" data-close-scene>${open ? "Later" : "Close"}</button></p></form>`);
  el.querySelector("form").addEventListener("submit", (e) => {
    e.preventDefault();
    const factions = new Set(view.chariots.map((c) => c.faction));
    const bets = [...new FormData(e.target)].filter(([f]) => factions.has(f))
      .map(([f, v]) => ({ market: "win", selections: [f], stake: Number(v) })).filter((b) => b.stake > 0);
    if (!bets.length) {
      const problem = e.target.querySelector("[data-problem]");
      problem.textContent = "Put a stake on at least one chariot first.";
      problem.hidden = false;
      return;
    }
    submitIn(e.target, () => api.bet(bets, readPlot(e.target)), { onError, onDone: () => { close(); onChange(); } });
  });
  const form = el.querySelector("form");
  const total = () => {
    const out = el.querySelector("[data-plot-total]");
    const p = readPlot(form);
    if (out) out.textContent = p ? `${money(cost(p))} spent whatever happens` : "Nothing planned";
  };
  form.addEventListener("input", total);
  form.addEventListener("change", total);
  total();
}

const n = (form, name) => Number(form.elements[name]?.value || 0);
const cost = (p) => (p.bribeAmount ?? 0) + (p.drug ?? 0) + (p.sabotage ?? 0) + p.security.bribery + p.security.drugs + p.security.sabotage;

/// 24, 25: one rival, up to three devices, and security for your own chariots; written with the bets.
function plotHTML(room, view, names, own) {
  const label = chariotLabel(view, names);
  const rivals = view.chariots.filter((c) => !own.has(c.faction)).map((c) => `<option value="${c.faction}">${label(c.faction).replace(/<[^>]+>/g, "")}</option>`).join("");
  const num = (name, min) => `<input type="number" name="${name}" min="0" step="100" value="0"${min ? ` placeholder="${min}+"` : ""}>`;
  return `<details class="plot"><summary>Skullduggery and security <span class="hint">secret · optional</span></summary>
    <p class="hint">Everything here is spent whatever happens. Drugs and sabotage are revealed before the first move; a bribe works only when you reveal it during the race. <a href="/rules/seasons#skullduggery" target="_blank" rel="noopener">Skullduggery rules</a></p>
    <fieldset><legend>Security for your chariots</legend>
      <label>Bribery ${num("secBribery")}</label><label>Drugs ${num("secDrugs")}</label><label>Sabotage ${num("secSabotage")}</label></fieldset>
    <fieldset><legend>Against one rival</legend>
      <label>Target <select name="target"><option value="">None</option>${rivals}</select></label>
      <label>Bribe <select name="bribe"><option value="">—</option>${own.size ? `<option value="noAttack">not to attack you</option>` : ""}<option value="slow">to slow down</option></select> ${num("bribeAmount", 500)}</label>
      <label>Drugs ${num("drug", 500)} <select name="drugHorses"><option value="0,1,2,3">spread</option>${[1, 2, 3, 4].map((h) => `<option value="${h - 1}">horse ${h}</option>`).join("")}</select></label>
      <label>Sabotage ${num("sabotage", 1000)} <select name="sabotageLeft"><option value="true">left wheel</option><option value="false">right wheel</option></select></label>
    </fieldset>
    <p class="hint" data-plot-total></p></details>`;
}

function readPlot(form) {
  if (!form.elements.target) return null;
  const p = {
    target: form.target.value || null,
    bribe: n(form, "bribeAmount") ? form.bribe.value || null : null,
    bribeAmount: n(form, "bribeAmount") || null,
    drug: n(form, "drug") || null,
    drugHorses: form.drugHorses.value.split(",").map(Number),
    sabotage: n(form, "sabotage") || null,
    sabotageLeft: form.sabotageLeft.value === "true",
    security: { bribery: n(form, "secBribery"), drugs: n(form, "secDrugs"), sabotage: n(form, "secSabotage") },
  };
  return cost(p) > 0 ? p : null;
}

const DEVICE = { noAttack: "not to attack you", slow: "to slow down" };

/// Your plans for this race, and the bribe you can still reveal (24.3.2).
function plotLine(plot, label, live) {
  if (!plot) return "";
  const s = plot.security ?? {};
  const parts = [
    plot.bribeAmount && `bribe ${label(plot.target)} ${DEVICE[plot.bribe]}, ${money(plot.bribeAmount)}${plot.revealed ? " (revealed)" : ""}`,
    plot.drug && `drugs ${money(plot.drug)}`,
    plot.sabotage && `sabotage ${money(plot.sabotage)}`,
    (s.bribery || s.drugs || s.sabotage) && `security ${[s.bribery && `bribery ${money(s.bribery)}`, s.drugs && `drugs ${money(s.drugs)}`, s.sabotage && `sabotage ${money(s.sabotage)}`].filter(Boolean).join(", ")}`,
  ].filter(Boolean);
  const reveal = live && plot.bribeAmount && !plot.revealed ? ` <button type="button" class="primary" data-reveal-bribe>Reveal bribe</button>` : "";
  return `<p class="plot-line"><span class="hint">Your plans:</span> ${parts.join(" · ")}${reveal}</p>`;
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
    : book.window ? `${book.window === "lap1" ? "Lap 1" : "Lap 2"} window open · odds fixed`
    : "Odds fixed · betting closed";
  const winnerOdds = book.winner ? book.odds?.win?.[book.winner] : null;
  const result = !over ? "" : book.winner
    ? `<div class="tote-result">Winner ${esc(who(book.winner))} · ${winnerOdds ? `pays ${winnerOdds}-1 · ${(winnerOdds * 100).toLocaleString()} per 100` : "no bets on it"} · paid out ${(book.paid ?? 0).toLocaleString()} s</div>`
    : `<div class="tote-result">No finisher · all bets lost</div>`;
  return `<div class="tote"><div class="tote-head"><span>Race ${esc(room.code)}</span><span>Win</span></div>
    <div class="tote-status${book.window ? " open" : ""}">${status}</div>
    <table class="tote-rows"><thead><tr><th class="num">#</th><th>Chariot</th><th class="num">Odds</th><th class="num">Win pool</th></tr></thead><tbody>${rows}</tbody></table>
    <div class="tote-total"><span>Total pool</span><b>${pool.toLocaleString()}</b></div>${result}</div>
    <p class="hint">Odds are the pool over the money on each chariot, rounded down. Only the winner pays.</p>`;
}

/// Keeps the tote's closing clock running between refreshes.
export function tickTote() {
  const el = document.querySelector(".tote-clock[data-ends]");
  if (el?.dataset.ends) el.textContent = clock(Number(el.dataset.ends) - Date.now());
}
