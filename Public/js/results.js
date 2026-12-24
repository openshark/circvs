/// The results page: the whole race on one screen once it is over. Podium, the full field, how the order
/// changed turn by turn, the moments worth seeing again, honours, and for a season race the book and the stables.
import { esc } from "./lobby.js";
import { who } from "./names.js";
import { raceLogo, logo } from "./logos.js";
import { botName, teamName, teamTheme, themeTag } from "./botcard.js";
import { ordinal } from "./chariots.js";
import { mini } from "./scenes.js";
import { CAUSE, KIND, effectsLine, headline } from "./recap.js";
import { moneyHTML, carryOverHTML } from "./aftermath.js";

const plural = (n, one, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;
const money = (n) => `${n.toLocaleString()} s`;
const signed = (n) => n > 0 ? `+${money(n)}` : n < 0 ? `−${money(-n)}` : "±0";
const UUID = /^[0-9a-f-]{36}$/i;
const RULESET = { standard: "Standard Game", advanced: "Advanced Game" };

/// "7 MF short of the line" for a chariot running at the end.
export function mfShort(recap, f) {
  const u = recap?.unfinished?.find((x) => x.faction === f);
  return u ? `${u.mfToFinish} MF short of the line` : null;
}

/// Position at the end of a chariot still running; ties share one. Null for any other.
export function endPosition(view, f) {
  const all = view.recap?.unfinished ?? [], u = all.find((x) => x.faction === f);
  return u ? view.standings.length + all.filter((x) => x.mfToFinish < u.mfToFinish).length + 1 : null;
}

/// `ordered`: every chariot, finishers by place, then the running by MFs still needed, then the rest.
export function resultsHTML({ room, view, ordered, names, me, track, season, live }) {
  const recap = view.recap ?? { leaders: [], wrecks: [], hits: [], order: [], tallies: [], leadChanges: 0 };
  const chariot = (f) => view.chariots.find((c) => c.faction === f);
  const owner = (c) => c && UUID.test(c.owner) ? names[c.owner] ?? c.ownerName ?? "" : "";
  const name = (f) => `<span class="faction-${f}"><span class="swatch"></span>${who(f)}</span>`;
  const ctx = { room, view, recap, ordered, chariot, owner, name, me, season, settlement: room.book?.settlement };
  const winner = view.standings[0];
  return `<div class="results-page">
    ${heroHTML(ctx, track, live)}
    ${podiumHTML(ctx)}
    <div class="results-grid">
      <div class="results-col">
        <section class="results-card field" aria-label="Final order"><h2>Final order</h2>${fieldHTML(ctx)}</section>
        <section class="results-card chart" aria-label="Running order"><h2>Running order, turn by turn</h2>${bumpChart(ctx)}
          <p class="hint">${plural(recap.leadChanges, "lead change")} · ${plural(recap.wrecks.length, "wreck")} · ${plural(view.turn, "turn")}</p></section>
      </div>
      <div class="results-col">
        <section class="results-card honours" aria-label="Honours"><h2>Honours</h2>${honoursHTML(ctx)}</section>
        <section class="results-card moments-card" aria-label="Key moments"><h2>Key moments</h2>${momentsHTML(ctx)}</section>
        ${season ? seasonHTML(ctx) : ""}
      </div>
      ${ctx.settlement ? `<section class="results-card book-card wide" aria-label="The book"><h2>The book</h2>${moneyHighlights(ctx)}${moneyHTML(ctx.settlement, me?.id, labelFor(ctx))}</section>` : ""}
      ${room.carryOver?.length ? `<section class="results-card wide" aria-label="Back to the stables">${carryOverHTML(room.carryOver, me?.id, labelFor(ctx))}</section>` : ""}
    </div>
    ${winner ? "" : `<p class="hint">Nobody finished: no winner, and no place points.</p>`}
  </div>`;
}

const labelFor = ({ chariot, owner }) => (f) => {
  const c = chariot(f);
  const o = owner(c);
  return `<span class="faction-${f}"><span class="swatch"></span>${who(f)}${o ? ` · ${esc(o)}` : ""}</span>`;
};

function heroHTML({ room, view, recap, season }, track, live) {
  const race = season?.schedule?.find((r) => r.code === room.code);
  const title = season ? `${esc(season.name)}${race ? ` · Race ${race.number} of ${season.racesPlanned}` : ""}` : `Race ${esc(room.code)}`;
  const rules = room.rules ?? {};
  const meta = [esc(track.name), RULESET[rules.ruleset] ?? "Standard Game", rules.byTheBook && "by the book", plural(view.chariots.length, "chariot"), plural(view.turn, "turn")]
    .filter(Boolean).join(" · ");
  const back = live ? `<button type="button" data-results-close>Back to the board</button>` : "";
  const watch = live ? `<a class="button" href="/r/${room.code}/replay?watch">Watch the replay</a>`
    : `<button type="button" class="primary" data-results-watch>▶ Watch the race</button>`;
  const next = room.rematch ? `<a class="button" href="/r/${room.rematch}">Go to the rematch</a>`
    : room.host === room.you && !rules.season ? `<button type="button" data-rematch title="Same track, seats and rules; everyone here joins the new race">Rematch</button>` : "";
  const home = rules.season ? `<a class="button" href="/s/${rules.season}">Season</a>` : `<a class="button" href="/lobby">Lobby</a>`;
  return `<header class="results-hero">
    <div><p class="kicker">${title} · Results</p>
      <h1>${headline(recap, view.standings[0]).replace(/<br>.*$/s, "").replace(/\.$/, "")}</h1>
      <p class="hint">${meta}</p>
      ${room.mulligans ? `<p class="uncounted">This race does not count: a mulligan was taken. It's left out of history and the leaderboard.</p>` : ""}</div>
    <p class="results-actions">${watch} ${back} ${next} ${home} <button type="button" data-results-share>Copy results link</button></p>
  </header>`;
}

function podiumHTML({ view, chariot, owner, settlement }) {
  const top = view.standings.slice(0, 3).map(chariot);
  if (!top.length) return "";
  const odds = (f) => settlement?.field?.find((l) => l.faction === f)?.odds;
  const step = (c, place) => {
    if (!c) return "";
    const o = owner(c);
    const price = odds(c.faction);
    return `<li class="place-${place} faction-${c.faction}">
      ${mini(c, place === 1 ? "large" : "")}
      <span class="medal">${ordinal(place)}</span>
      <strong class="who">${raceLogo(c.owner)}${teamName(c.owner, who(c.faction))}</strong>${teamTheme(c.owner)}
      ${o && o !== c.stats?.name ? `<span class="owner">${esc(o)}</span>` : ""}
      <span class="hint">${plural(c.finishRemaining ?? 0, "MF")} left at the line${price ? ` · ${price}-1` : ""}</span>
    </li>`;
  };
  // Second, first, third: the winner stands in the middle.
  return `<ol class="results-podium" aria-label="Podium">${step(top[1], 2)}${step(top[0], 1)}${step(top[2], 3)}</ol>`;
}

function fate(c, recap, name) {
  if (c.status === "finished") return `${plural(c.finishRemaining ?? 0, "MF")} left`;
  const wreck = [...recap.wrecks].reverse().find((w) => w.faction === c.faction);
  if (wreck) {
    const how = CAUSE[wreck.cause] ?? wreck.cause;
    return `${c.status === "runaway" ? "Car wrecked" : "Out"} on turn ${wreck.turn}: ${how}${wreck.by ? `, hit by ${name(wreck.by)}` : ""}${c.status === "runaway" ? "; the team ran on" : ""}`;
  }
  if (c.status !== "racing") return "Did not finish";
  const short = mfShort(recap, c.faction);
  return `Running at the end${short ? `<span class="hint">${short}</span>` : ""}`;
}

function fieldHTML({ view, recap, ordered, owner, name, me, settlement }) {
  const tally = (f) => recap.tallies?.find((t) => t.faction === f);
  const net = (c) => {
    const p = settlement?.purses?.find((x) => x.bettor === c.owner);
    return p ? p.won + (p.side ?? 0) - p.staked - (p.plotted ?? 0) : null;
  };
  const showMoney = settlement?.purses?.length > 0;
  const rows = ordered.map((c, i) => {
    const t = tally(c.faction) ?? {};
    const placed = c.status === "finished";
    const at = endPosition(view, c.faction);
    const place = placed ? ordinal(view.standings.indexOf(c.faction) + 1)
      : at ? `<span class="unplaced" title="Order at the end, not a placing: it didn't finish">${ordinal(at)}</span>` : "—";
    const o = owner(c);
    const n = showMoney ? net(c) : null;
    return `<tr class="${placed ? "finished" : "out"}${c.owner === me?.id ? " you" : ""}">
      <td class="place">${place}</td>
      <td class="chariot-cell"><span class="who">${raceLogo(c.owner)}${teamName(c.owner, name(c.faction))}</span>${o ? `<span class="hint">${esc(o)}</span>` : ""}${teamTheme(c.owner)}</td>
      <td class="result">${fate(c, recap, name)}</td>
      <td class="num" title="Attacks that hurt a rival, of attacks made">${t.attacks ? `${t.landed} / ${t.attacks}` : "—"}</td>
      <td class="num" title="Harm done to rivals, and taken from them">${t.dealt ?? 0} / ${t.taken ?? 0}</td>
      <td class="num">${t.mfs ?? "—"}</td>
      ${showMoney ? `<td class="num">${n == null ? "" : signed(n)}</td>` : ""}
    </tr>`;
  }).join("");
  return `<div class="table-scroll"><table class="season-table results-field">
    <thead><tr><th>#</th><th>Chariot</th><th>Result</th><th class="num" title="Attacks that hurt a rival, of attacks made">Hits</th>
    <th class="num" title="Harm done to rivals / taken from them: a flip 100, a killed driver 80, a killed horse 40, a critical 25, each wound 10…">Harm</th>
    <th class="num" title="Movement factors used over the race">MFs</th>${showMoney ? `<th class="num" title="The owner's net on bets, side bets and skullduggery">Purse</th>` : ""}</tr></thead>
    <tbody>${rows}</tbody></table></div>
    <p class="hint">Finishers by MFs left at the line, then draw order. Chariots still running follow, by the fewest MFs they needed to finish on a clear track. Equal counts tie, inner lane listed first; that order is not a placing.</p>`;
}

/// Place after each turn, from 0; null once out of the race.
function placesOf(recap, f) {
  return (recap.order ?? []).map((o) => { const i = o.running.indexOf(f); return i < 0 ? null : i; });
}

function honoursHTML({ view, recap, chariot, name, settlement }) {
  const out = [];
  const t = recap.tallies ?? [];
  const best = (key) => t.reduce((a, b) => (b[key] > (a?.[key] ?? 0) ? b : a), null);
  const finishPlace = (f) => view.standings.indexOf(f);
  const winner = view.standings[0];
  if (winner) {
    const led = recap.leaders.filter((l) => l.leader === winner).length;
    out.push(["🏆", "Victor", `${name(winner)} won${recap.margin ? ` by ${plural(recap.margin, "MF")}` : recap.margin === 0 ? " on the draw" : ""}, in front for ${plural(led, "turn")}.`]);
  }
  const counts = {};
  for (const l of recap.leaders) counts[l.leader] = (counts[l.leader] ?? 0) + 1;
  const front = Object.entries(counts).sort((a, b) => b[1] - a[1])[0];
  if (front && front[0] !== winner && front[1] > 1) out.push(["🚩", "Front runner", `${name(front[0])} led ${plural(front[1], "turn")}${finishPlace(front[0]) >= 0 ? ` and finished ${ordinal(finishPlace(front[0]) + 1)}` : ", but didn't finish"}.`]);
  // The biggest climb: worst place after turn 1 against where it finished.
  const climbs = view.standings.map((f, place) => {
    const seen = placesOf(recap, f).filter((p) => p != null);
    const worst = Math.max(...seen, place);
    return { f, from: worst, to: place, gain: worst - place };
  }).sort((a, b) => b.gain - a.gain);
  if (climbs[0]?.gain >= 2) out.push(["📈", "Charge of the race", `${name(climbs[0].f)} came from ${ordinal(climbs[0].from + 1)} to finish ${ordinal(climbs[0].to + 1)}.`]);
  const hitter = best("dealt");
  if (hitter?.dealt > 0) out.push(["⚔️", "Hardest hitter", `${name(hitter.faction)}: ${plural(hitter.landed, "hit")} landed of ${plural(hitter.attacks, "attack")}.`]);
  const punished = best("taken");
  if (punished?.taken > 0 && punished.faction !== hitter?.faction) {
    const c = chariot(punished.faction);
    out.push(["🩹", "Took the most punishment", `${name(punished.faction)}${c?.status === "finished" ? `, and still finished ${ordinal(finishPlace(punished.faction) + 1)}` : ""}.`]);
  }
  if (recap.fastest) out.push(["💨", "Fastest move", `${name(recap.fastest.faction)}: ${recap.fastest.mfs} MF on turn ${recap.fastest.turn}.`]);
  const first = recap.wrecks[0];
  if (first) out.push(["💥", "First to fall", `${name(first.faction)} ${CAUSE[first.cause] ?? first.cause} on turn ${first.turn}${first.by ? `, hit by ${name(first.by)}` : ""}.`]);
  if (settlement?.winner) {
    const odds = settlement.field.find((l) => l.faction === settlement.winner)?.odds;
    if (odds >= 5) out.push(["🎲", "Upset", `${name(settlement.winner)} won at ${odds}-1.`]);
  }
  if (!out.length) return `<p class="hint">A quiet race.</p>`;
  return `<ul class="honour-list">${out.map(([icon, title, text]) => `<li><span class="icon" aria-hidden="true">${icon}</span><div><b>${title}</b><p>${text.replace(/\.$/, "")}</p></div></li>`).join("")}</ul>`;
}

/// One line per chariot, its place after every turn; a cross where it went out.
function bumpChart({ view, recap }) {
  const order = recap.order ?? [];
  if (order.length < 2) return `<p class="hint">Too short a race to chart.</p>`;
  const n = view.chariots.length;
  const col = 44, row = 26, left = 14, right = 150, top = 14;
  const x = (i) => left + i * col;
  const y = (p) => top + p * row;
  const width = x(order.length - 1) + right, height = y(n - 1) + top + 18;
  const factions = view.chariots.map((c) => c.faction);
  const lines = factions.map((f) => {
    const places = placesOf(recap, f);
    const pts = places.map((p, i) => p == null ? null : [x(i), y(p)]).filter(Boolean);
    if (!pts.length) return "";
    const lastI = places.findLastIndex((p) => p != null);
    const outAt = lastI < places.length - 1 ? pts.at(-1) : null;
    const path = pts.map(([a, b]) => `${a},${b}`).join(" ");
    const end = outAt
      ? `<path class="cross" d="M${outAt[0] - 5},${outAt[1] - 5}l10,10m0,-10l-10,10"/>`
      : `<circle cx="${pts.at(-1)[0]}" cy="${pts.at(-1)[1]}" r="5"/><text x="${pts.at(-1)[0] + 12}" y="${pts.at(-1)[1] + 4}">${who(f)}</text>`;
    return `<g class="bump faction-${f}"><title>${who(f)}</title><polyline class="halo" points="${path}"/><polyline points="${path}"/>${end}</g>`;
  }).join("");
  const ticks = order.map((o, i) => (i === 0 || (i + 1) % 5 === 0 || i === order.length - 1)
    ? `<text class="tick" x="${x(i)}" y="${height - 4}">T${o.turn}</text>` : "").join("");
  const rows = Array.from({ length: n }, (_, p) => `<line class="row" x1="${left}" x2="${x(order.length - 1)}" y1="${y(p)}" y2="${y(p)}"/>`).join("");
  return `<div class="bump-scroll"><svg class="bump-chart" viewBox="0 0 ${width} ${height}" style="min-width:${Math.min(width, 640)}px" role="img"
    aria-label="Each chariot's place after every turn">${rows}${ticks}${lines}</svg></div>`;
}

function momentsHTML({ recap, name }) {
  const items = [];
  recap.leaders.forEach((l, i) => {
    if (i > 0 && recap.leaders[i - 1].leader !== l.leader) items.push({ turn: l.turn, at: Infinity, icon: "🚩", text: `${name(l.leader)} takes the lead`, watch: `data-watch-turn="${l.turn}"` });
  });
  for (const h of recap.hits) items.push({ turn: h.turn, at: h.at, icon: "⚔️", text: `${name(h.attacker)} ${KIND[h.kind] ?? h.kind} ${name(h.defender)}: ${effectsLine(h)}`, watch: `data-watch="${h.at}"` });
  for (const w of recap.wrecks) items.push({ turn: w.turn, at: w.at, icon: "💥", text: `${name(w.faction)} ${CAUSE[w.cause] ?? w.cause}${w.by ? `, hit by ${name(w.by)}` : ""}`, watch: `data-watch="${w.at}"` });
  if (recap.fastest) items.push({ turn: recap.fastest.turn, at: recap.fastest.at, icon: "💨", text: `${name(recap.fastest.faction)} moves ${recap.fastest.mfs} MF, the fastest move of the race`, watch: `data-watch="${recap.fastest.at}"` });
  if (!items.length) return `<p class="hint">No hits, wrecks or lead changes.</p>`;
  items.sort((a, b) => a.turn - b.turn || a.at - b.at);
  return `<ol class="moments timeline">${items.map((m) => `<li><span class="turn">T${m.turn}</span><span class="icon" aria-hidden="true">${m.icon}</span>
    <span>${m.text}</span><button type="button" class="link" ${m.watch} title="Watch this on the board">Watch</button></li>`).join("")}</ol>`;
}

function moneyHighlights({ settlement, name }) {
  const people = settlement.purses.filter((p) => p.before != null);
  const net = (p) => p.won + (p.side ?? 0) - p.staked - (p.plotted ?? 0);
  const sorted = [...people].sort((a, b) => net(b) - net(a));
  const big = settlement.bets.filter((b) => b.paid).sort((a, b) => b.paid - a.paid)[0];
  const tiles = [
    sorted[0] && net(sorted[0]) > 0 && ["Big winner", `${esc(sorted[0].name)} <span class="up">${signed(net(sorted[0]))}</span>`],
    sorted.at(-1) && net(sorted.at(-1)) < 0 && ["Hardest hit purse", `${esc(sorted.at(-1).name)} <span class="down">${signed(net(sorted.at(-1)))}</span>`],
    big && ["Best ticket", `${esc(big.name)}: ${money(big.stake)} on ${name(big.faction)} paid ${money(big.paid)}`],
    settlement.moneyChangers > 0 && ["To the money-changers", money(settlement.moneyChangers)],
  ].filter(Boolean);
  return `<div class="money-tiles">${tiles.map(([k, v]) => `<div class="tile"><span class="hint">${k}</span><b>${v}</b></div>`).join("")}</div>`;
}

function seasonHTML({ season, room, me }) {
  const rows = season.standings.slice(0, 8).map((r, i) => `<tr${r.player === me?.id ? ` class="you"` : ""}><td>${i + 1}</td>
    <td>${logo(r.player, { season: season.id })}${r.bot ? botName(esc(r.name), r) : esc(r.name)}${themeTag(r.theme)}${r.bankrupt ? ` <span class="hint">disqualified</span>` : ""}</td>
    <td class="num">${r.coins.toLocaleString()}</td><td class="num">${r.points}</td><td class="num">${r.wins}</td></tr>`).join("");
  const latest = season.schedule.at(-1)?.code === room.code;
  return `<section class="results-card" aria-label="Season standings"><h2>Season standings${latest ? "" : " now"}</h2>
    <div class="table-scroll"><table class="season-table"><thead><tr><th>#</th><th>Stable</th><th class="num">Sesterces</th><th class="num">Points</th><th class="num">Wins</th></tr></thead>
    <tbody>${rows}</tbody></table></div>
    <p class="hint">${season.racesRun} of ${season.racesPlanned} races run. The richest player wins. <a href="/s/${season.id}">Full season</a></p></section>`;
}
