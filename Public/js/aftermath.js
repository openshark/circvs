import { esc } from "./lobby.js";
import { who } from "./names.js";
import { foulPlay } from "./events.js";

const money = (n) => `${n.toLocaleString()} s`;
const signed = (n) => n > 0 ? `+${money(n)}` : n < 0 ? `−${money(-n)}` : "±0";
const named = (f) => `<span class="faction-${f}"><span class="swatch"></span>${esc(who(f))}</span>`;
const plural = (n, one, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;
const WHEN = { pre: "Before", lap1: "Lap 1", lap2: "Lap 2" };
const FATE = { finished: "", retired: "retired", driverKilled: "driver killed", flipped: "flipped", wrecked: "wrecked", running: "still running" };
const BENCH = {
  driverKilled: "buy a driver (21.5)", carLost: "buy a car (21.6)", horseKilled: "buy a horse (21.4)",
};

export function moneyHTML(s, you, label = named) {
  if (!s?.bets.length) return "";
  const field = [...s.field].sort((a, b) => (b.faction === s.winner) - (a.faction === s.winner) || (a.odds ?? 1e9) - (b.odds ?? 1e9))
    .map((l) => `<tr class="${l.faction === s.winner ? "won" : ""}"><td>${label(l.faction)}${l.faction === s.winner ? " · won" : ""}</td>
    <td class="num">${l.odds ? `${l.odds}-1` : "—"}</td><td class="num">${l.staked ? money(l.staked) : ""}</td></tr>`).join("");
  const winOdds = s.field.find((l) => l.faction === s.winner)?.odds;
  const bet = (b) => {
    const result = b.paid ? `→ <b>${money(b.paid)}</b>${b.paid < b.owed ? ` <span class="hint">cut from ${money(b.owed)} (26.4.1)</span>` : ""}`
      : b.owed ? `<span class="hint">→ cut from ${money(b.owed)} (26.4.1)</span>` : "";
    return `<div>${b.timing === "pre" ? "" : `<span class="hint">${WHEN[b.timing]}:</span> `}${money(b.stake)} on ${label(b.faction)}${b.odds ? ` <span class="hint">at ${b.odds}-1</span>` : ""} ${result}</div>`;
  };
  const row = (name, bets, staked, won, after, cls = "") => `<tr class="${cls}"><td>${name}</td><td>${bets}</td>
    <td class="num">${signed(won - staked)}</td><td class="num">${after == null ? "" : money(after)}</td></tr>`;
  const people = s.purses.filter((p) => p.before != null && p.staked);
  const bots = s.purses.filter((p) => p.before == null);
  const botBets = s.bets.filter((b) => bots.some((p) => p.bettor === b.bettor));
  const stakes = new Set(botBets.map((b) => b.stake));
  const rows = people.map((p) => row(esc(p.name), s.bets.filter((b) => b.bettor === p.bettor).map(bet).join("") + (p.side ? `<div><span class="hint">Side bets:</span> ${signed(p.side)}</div>` : "") + (p.plotted ? `<div><span class="hint">Skullduggery and security:</span> −${money(p.plotted)}</div>` : ""), p.staked + (p.plotted ?? 0), p.won + (p.side ?? 0), p.after, p.bettor === you ? "you" : ""));
  if (bots.length) {
    const sum = (k) => bots.reduce((n, p) => n + p[k], 0);
    const what = stakes.size === 1 ? `${money([...stakes][0])} each on their own chariots` : botBets.map(bet).join("");
    rows.push(row(`Bots <span class="hint">(${bots.length})</span>`, `<span class="hint">${what}</span>${botBets.filter((b) => b.paid).map(bet).join("")}`, sum("staked"), sum("won"), null));
  }
  const headline = s.winner
    ? `${label(s.winner)} won${winOdds ? ` at ${winOdds}-1: ${money(winOdds * 100)} per 100 staked, stake not returned (26.4)` : ", with nothing staked on it"}.`
    : "Nobody finished, so no bet pays.";
  return `<section class="recap money" aria-label="The book">
    <h3>The book</h3>
    <p class="headline">${headline}<br><span class="hint">Pool ${money(s.pool)}${s.moneyChangers ? ` · ${money(s.moneyChangers)} left to the money-changers (26.4.2)` : ""}</span></p>
    <div class="table-scroll"><table class="season-table"><thead><tr><th>Chariot</th><th class="num">Odds</th><th class="num">Staked</th></tr></thead><tbody>${field}</tbody></table></div>
    <div class="table-scroll"><table class="season-table bettors"><thead><tr><th>Bettor</th><th>Bets</th><th class="num">Net</th><th class="num">Purse</th></tr></thead><tbody>${rows.join("")}</tbody></table></div>
    ${sideHTML(s.sideBets, label)}
    ${foulHTML(s)}
  </section>`;
}

function foulHTML(s) {
  if (!s.foulPlay?.length) return "";
  const name = Object.fromEntries(s.purses.map((p) => [p.bettor, p.name]));
  return `<h4>Skullduggery <span class="hint">(24)</span></h4><ul class="foul-results">${s.foulPlay.map((f) => `<li>${esc(name[f.by] ?? "A player")}: ${foulPlay(f)}</li>`).join("")}</ul>`;
}

function sideHTML(list, label) {
  if (!list?.length) return "";
  const what = (b) => b.proposition === "wins" ? `${label(b.selections[0])} wins` : `${label(b.selections[0])} ahead of ${label(b.selections[1])}`;
  const items = list.map((b) => `<li>${esc(b.proposer)} v ${esc(b.taker)}: ${what(b)} <span class="hint">(${money(b.stake)} against ${money(b.against)})</span> →
    ${b.winner ? `<b>${esc(b.winner)}</b> wins ${money(b.amount)}` : `void, neither finished`}</li>`).join("");
  return `<h4>Side bets <span class="hint">(26.1)</span></h4><ul class="side-results">${items}</ul>`;
}

function injuries(c) {
  const out = [];
  if (c.driverKilled) out.push("driver killed");
  else if (c.driverHits) out.push(`driver took ${plural(c.driverHits, "hit")}`);
  if (!c.driverKilled && (c.armWound || c.eyeWound)) out.push([c.armWound && "arm wound", c.eyeWound && "eye wound"].filter(Boolean).join(", "));
  c.horses.forEach((h, i) => {
    if (h.dead) out.push(`horse ${i + 1} dead`);
    else if (h.hurt) out.push(`horse ${i + 1} hurt ${h.hurt}`);
  });
  out.push(c.carLost ? "car lost (22.3)" : "car repaired (22.3)");
  return out.join(" · ");
}

function status(c) {
  const buy = c.bench.filter((b) => BENCH[b]).map((b) => BENCH[b]);
  if (buy.length) return `<b>Out until you ${buy.join(", ")}</b>`;
  if (c.bench.includes("injured")) return `Injured: ${plural(c.racesToRecover, "race")} to recover; races only if no fitter chariot is left (22.4)`;
  return "Fit to race";
}

function condition(c) {
  if (c.driverKilled) return "";
  const horses = c.horses.map((h) => h.dead ? `<span class="hp-dead">${h.speed}</span>` : h.damage ? `${h.speed}<span class="hint">−${h.damage}</span>` : `${h.speed}`).join(" ");
  return `Driver ${c.driverHitBoxes - c.driverHitsTaken}/${c.driverHitBoxes} · horses ${horses}`;
}

export function carryOverHTML(list, you, label = named) {
  if (!list?.length) return "";
  const rows = list.map((c) => {
    const xp = c.experience ? `+${c.experience} XP${c.gapBonus ? ` <span class="hint">(${c.gapBonus} gap bonus)</span>` : ""}` : "No XP";
    const totals = c.driverExperience == null ? "" : ` · now driver ${c.driverExperience}, team ${c.teamExperience}`;
    const heal = c.healed ? ` · ${plural(c.healed, "point")} healed after the race (22.2)` : "";
    return `<li class="${c.owner === you ? "you" : ""}">
      <p>${label(c.faction)}${FATE[c.fate] ? ` · ${FATE[c.fate]}` : ""} · ${status(c)}</p>
      <p class="hint">${injuries(c)}${heal}</p>
      <p>${condition(c)}${condition(c) ? " · " : ""}${xp}${totals}</p></li>`;
  }).join("");
  return `<section class="recap carry-over" aria-label="Back to the stables"><h3>Back to the stables</h3><ul class="carry">${rows}</ul></section>`;
}
