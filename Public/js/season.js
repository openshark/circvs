import { api, inviteInLink } from "./api.js";
import { openAccount } from "./account.js";
import { esc } from "./lobby.js";
import { botName, themeTag } from "./botcard.js";
import { renderStableBuilder } from "./stablebuilder.js";
import { logo, renderLogoPicker } from "./logos.js";

const LANES = 8;
const STATUS = { forming: "Forming", running: "Under way", finished: "Over" };
const RACE = { live: "on now", finished: "finished", void: "void" };

export const claimed = (me) => me.google || me.apple || me.passkeys > 0;
export const signInPrompt = (what) => `<p class="sign-in-prompt">Sign in to ${what}, so a cleared browser doesn't lose your season.
  <button type="button" data-open-account>Sign in</button></p>`;
export function wireSignIn(panel) {
  panel.querySelector("[data-open-account]")?.addEventListener("click", (e) => {
    e.stopPropagation();
    openAccount();
  });
}

const NEEDS = { build: "Build yours", bets: "Place bets", orders: "Your Turn Speed", move: "Your move" };
const progress = (s) => s.status === "forming" ? `forming · ${s.entrants} ${s.entrants === 1 ? "stable" : "stables"}` : `race ${Math.min(s.racesRun + (s.live ? 1 : 0), s.racesPlanned)} of ${s.racesPlanned}`;

/// The home page's Seasons card: seasons you're in, seasons open to join, and a way to start one.
/// `races` is the lobby's list of your races, so a season race waiting on you gets the same badge as on Your races.
export function renderSeasonsPanel(el, me, seasons, races) {
  const need = new Map(races.filter((r) => r.need).map((r) => [r.code, r.need]));
  const yours = seasons.filter((s) => s.joined && s.status !== "finished");
  const open = seasons.filter((s) => !s.joined && s.status === "forming");
  const signedIn = claimed(me);
  el.innerHTML = `${yours.length ? `<h3>Your seasons</h3><ul class="races yours">${yours.map((s) => {
      const waiting = s.live && need.get(s.live);
      return `<li><span><strong>${esc(s.name)}</strong>${s.isPrivate ? " · private" : ""} · ${progress(s)}${s.hosting ? " · you host" : ""}${s.live ? " · race on" : ""}${waiting ? `<span class="pill need">${NEEDS[waiting]}</span>` : ""}</span>
        <span>${s.live ? `<a class="button${waiting ? " go" : ""}" href="/r/${s.live}" target="circvs-${s.live}">Race</a> ` : ""}<a class="button" href="/s/${s.id}">Continue</a></span></li>`;
    }).join("")}</ul>` : ""}
    <h3>Open to join</h3><ul class="races">${open.map((s) => `<li>
      <span><strong>${esc(s.name)}</strong> · ${esc(s.hostName)} · ${s.entrants} ${s.entrants === 1 ? "stable" : "stables"} · ${s.racesPlanned} ${s.racesPlanned === 1 ? "race" : "races"}</span>
      <a class="button" href="/s/${s.id}">${signedIn ? "Join" : "View"}</a></li>`).join("") || `<li class="hint">None right now.</li>`}</ul>
    ${signedIn ? `<p class="home-links"><a class="button" href="/seasons#start">Start a season</a> <a class="button" href="/seasons">All seasons</a></p>`
      : `${signInPrompt("start or join a season")}<p class="home-links"><a class="button" href="/seasons">All seasons</a></p>`}`;
  wireSignIn(el);
}

/// /seasons: open seasons, and a form to start one.
export async function renderSeasons(panel, me, { onError }) {
  document.body.classList.add("home-page");
  panel.innerHTML = `<div class="home"><div class="home-grid">
    <section class="home-card"><h2>Seasons</h2>
      <p class="hint">A season is up to ten races run by the same stables. Each player gets five chariots and 10,000 sesterces; injuries carry from race to race. <a href="/rules/seasons">How seasons work</a></p>
      <ul id="seasons" class="races"><li class="hint">…</li></ul></section>
    <section class="home-card"><h2>Start a season</h2>
      ${claimed(me) ? `<form id="new-season"><label>Name <input name="name" maxlength="40" placeholder="Ludi Romani"></label>
        <label>Races <input name="races" type="number" min="1" max="10" value="10"></label>
        <label class="check" title="Left out of season lists, and its races out of the lobby. Players join only with the invite link; anyone with a race link can watch"><input type="checkbox" name="isPrivate"> Private season (invite only)</label>
        <label>Bot rivals <select name="bots"><option value="${LANES - 1}">Fill the empty lanes</option>${[1, 2, 3, 4, 5, 6].map((n) => `<option>${n}</option>`).join("")}<option value="0">None</option></select></label>
        <p class="hint">Each has its own stable and purse, and can win the season. They join with the first race. Pick fewer to leave lanes for second chariots.</p>
        <button type="submit">Start a season</button></form>` : signInPrompt("create or join a season")}
      <p class="home-links"><a class="button" href="/lobby">Lobby</a></p></section>
  </div></div>`;
  wireSignIn(panel);
  if (location.hash === "#start") panel.querySelector("#new-season input[name=name]")?.focus();
  panel.querySelector("#new-season")?.addEventListener("submit", (e) => {
    e.preventDefault();
    const f = new FormData(e.target);
    api.createSeason(String(f.get("name")), Number(f.get("races")), Number(f.get("bots")), f.get("isPrivate") === "on").then((s) => { location.href = `/s/${s.id}?build`; }).catch(onError);
  });
  const seasons = await api.seasons();
  panel.querySelector("#seasons").innerHTML = seasons.map((s) => `<li>
    <span><strong>${esc(s.name)}</strong>${s.isPrivate ? " · private" : ""} · ${esc(s.hostName)} · ${s.entrants} ${s.entrants === 1 ? "stable" : "stables"} · ${s.racesPlanned} races · ${STATUS[s.status]}</span>
    <a class="button" href="/s/${s.id}">Open</a></li>`).join("") || `<li class="hint">None yet.</li>`;
}

/// Shows `waiting(when)` until any player may start the season's race, then `ready()`. Only `el` is redrawn, so forms elsewhere keep what's typed.
export function renderHostWait(el, seconds, waiting, ready) {
  if (seconds <= 0) return ready();
  const at = new Date(Date.now() + seconds * 1000);
  const time = at.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
  const when = at.toDateString() === new Date().toDateString() ? time : `${at.toLocaleDateString([], { weekday: "long" })} at ${time}`;
  el.innerHTML = `<p class="hint">${waiting(when)}</p>`;
  setTimeout(() => { if (el.isConnected) ready(); }, seconds * 1000 + 500);
}

/// /s/<id>: entrants, standings and the schedule; each race is started from here.
export async function renderSeason(panel, id, me, { onError }) {
  document.body.classList.add("home-page");
  const s = await api.season(id);
  const isHost = s.host === me.id;
  // A private season takes new players only through its invite link.
  const invited = !s.isPrivate || !!inviteInLink();
  const inviteLink = s.invite ? `${location.origin}/s/${s.id}?invite=${encodeURIComponent(s.invite)}` : null;
  const removable = (r) => isHost && s.status === "forming" && r.player !== me.id && !r.bot;
  const heirs = isHost && s.status !== "finished" ? s.standings.filter((r) => r.player !== me.id && !r.bankrupt && !r.bot) : [];
  const rows = s.standings.map((r, i) => `<tr${r.player === me.id ? ` class="you"` : ""}>
    <td>${i + 1}</td><td class="with-logo">${logo(r.player, { season: id, size: "md" })}${r.bot ? botName(esc(r.name), r) : esc(r.name)}${r.theme?.title === r.stable ? "" : themeTag(r.theme)}${removable(r) ? ` <button type="button" class="remove-entrant" data-id="${r.player}" title="Take ${esc(r.name)} out of the season" aria-label="Remove ${esc(r.name)}">×</button>` : ""}<div class="hint">${r.bankrupt ? "Disqualified (defaulted on a loan)" : r.bettor ? "Bettor" : `${esc(r.stable)} · ${r.ready} of 5 can race`}</div></td>
    <td class="num" data-label="Sesterces">${r.coins.toLocaleString()}</td><td class="num" data-label="Points">${r.points}</td><td class="num" data-label="Wins">${r.wins}</td><td class="num" data-label="Placed">${r.placed}</td><td class="num" data-label="Starts">${r.starts}</td></tr>`).join("");
  const joining = s.status === "forming" ? Math.min(s.bots, LANES - s.standings.filter((r) => !r.bettor).length) : 0;
  const races = Array.from({ length: Math.max(s.racesPlanned, s.schedule.length) }, (_, i) => s.schedule[i]);
  panel.innerHTML = `<div class="home"><div class="home-grid season">
    <section class="home-card"><h2>${esc(s.name)}</h2>
      <p class="hint">Hosted by ${esc(s.hostName)} · ${s.isPrivate ? "Private · " : ""}${STATUS[s.status]} · ${s.racesRun} of ${s.racesPlanned} races run</p>
      ${inviteLink && s.status !== "finished" ? `<p class="hint"><b>Private season.</b> It isn't listed, and its races aren't in the lobby. Send this invite link to the players you want: <a href="${esc(inviteLink)}">${esc(inviteLink)}</a> <button type="button" id="copy-invite">Copy</button>${isHost ? ` <button type="button" id="reset-invite" title="The old link stops working; players already in stay">New link</button>` : ""}</p>`
        : s.isPrivate && !s.joined && !invited ? `<p class="hint"><b>Private season.</b> Only players with its invite link can join. You can watch its races from here.</p>` : ""}
      ${s.live ? `<p>Race ${s.schedule.length} is on: <a class="button" href="/r/${s.live}">${s.joined ? "Go to it" : "Watch"}</a> <a class="button" href="/r/${s.live}?tote">Tote</a>${isHost || me.admin ? ` <button type="button" class="danger" id="end-race" title="End this race for everyone in it">End</button>` : ""}</p>` : ""}
      ${!s.joined && invited && s.status === "forming" && !claimed(me) ? signInPrompt("join this season") : ""}
      ${!s.joined && invited && s.status === "forming" && claimed(me) ? `<button type="button" id="join-season">Join with a stable</button> <button type="button" id="join-bettor" title="No chariots: a 10,000 s purse to bet with">Join as a bettor</button>` : ""}
      ${joining > 0 ? `<p class="hint">${joining === 1 ? "A bot joins" : `${joining} bots join`} with the first race, ${joining === 1 ? "with its own stable and purse" : "each with a stable and purse"}.</p>` : ""}
      <div id="next-race"></div>
      ${heirs.length ? `<form id="hand-over" class="hand-over"><label>Hand the season to <select name="to">${heirs.map((r) => `<option value="${r.player}">${esc(r.name)}</option>`).join("")}</select></label>
        <button type="submit">Hand over</button></form>` : ""}
      <h3>Standings</h3>
      <div class="table-scroll"><table class="season-table season-standings"><thead><tr><th>#</th><th>Stable</th><th class="num">Sesterces</th><th class="num" title="14, 8, 4 and 1 for first to fourth">Points</th><th class="num">Wins</th><th class="num" title="Second to fourth">Placed</th><th class="num">Starts</th></tr></thead>
      <tbody>${rows}</tbody></table></div>
      <p class="hint">The richest player wins. Ties go to points (14, 8, 4 and 1 for first to fourth), then wins. <a href="/rules/seasons" target="_blank" rel="noopener">Season rules</a></p></section>
    <section class="home-card"><h2>Schedule</h2><ol class="races schedule">${races.map((r, i) => r
      ? `<li><span>Race ${r.number} · ${RACE[r.status]}${r.winner ? ` · won by <strong>${esc(r.winner)}</strong>` : ""}</span>
        <a class="button" href="/r/${r.code}${r.status === "finished" ? "/results" : ""}">${r.status === "live" ? "Open" : r.status === "finished" ? "Results" : r.code}</a></li>`
      : `<li class="hint">Race ${i + 1}</li>`).join("")}</ol>
      <p class="home-links"><a class="button" href="/seasons">All seasons</a> <a class="button" href="/lobby">Lobby</a></p></section>
  </div></div>`;
  if (new URLSearchParams(location.search).has("build")) {
    buildNext = true;
    history.replaceState(null, "", location.pathname);
  }
  if (s.joined) {
    const card = document.createElement("section");
    const bettor = s.standings.find((r) => r.player === me.id)?.bettor;
    card.className = "home-card stable-card";
    panel.querySelector(".home-grid").append(card);
    await renderStable(card, id, me, { bettor, onError, onChange: () => renderSeason(panel, id, me, { onError }) });
    const loans = document.createElement("section");
    loans.className = "home-card loans-card";
    panel.querySelector(".home-grid").append(loans);
    await renderLoans(loans, s, me, { onError, onChange: () => renderSeason(panel, id, me, { onError }) });
  }
  wireSignIn(panel);
  panel.querySelector("#join-season")?.addEventListener("click", () => api.joinSeason(id).then(() => { buildNext = true; return renderSeason(panel, id, me, { onError }); }).catch(onError));
  panel.querySelector("#join-bettor")?.addEventListener("click", () => api.joinSeason(id, true).then(() => renderSeason(panel, id, me, { onError })).catch(onError));
  panel.querySelector("#copy-invite")?.addEventListener("click", () => navigator.clipboard?.writeText(inviteLink));
  panel.querySelector("#reset-invite")?.addEventListener("click", () => {
    if (confirm("Make a new invite link? The old one stops working, and anyone who hasn't joined yet needs the new one.")) {
      api.resetSeasonInvite(id).then(() => renderSeason(panel, id, me, { onError })).catch(onError);
    }
  });
  for (const b of panel.querySelectorAll(".remove-entrant")) {
    b.addEventListener("click", () => {
      const name = s.standings.find((r) => r.player === b.dataset.id)?.name ?? "this player";
      const again = s.isPrivate ? " They can join again with the invite link unless you make a new one." : " They can join again while the season is forming.";
      if (confirm(`Take ${name} out of the season? Their stable and purse go too.${again}`)) {
        api.removeSeasonEntrant(id, b.dataset.id).then(() => renderSeason(panel, id, me, { onError })).catch(onError);
      }
    });
  }
  panel.querySelector("#end-race")?.addEventListener("click", () => {
    if (!confirm(`End race ${s.schedule.length} for everyone in it? It stops where it is and won't count for the season.`)) return;
    api.stopRace(s.live).then(() => renderSeason(panel, id, me, { onError })).catch(onError);
  });
  panel.querySelector("#hand-over")?.addEventListener("submit", (e) => {
    e.preventDefault();
    const to = e.target.to;
    if (!confirm(`Hand ${s.name} over to ${to.selectedOptions[0].text}? They'll host it from now on, and only they can hand it back.`)) return;
    api.handOverSeason(id, to.value).then(() => renderSeason(panel, id, me, { onError })).catch(onError);
  });
  const next = panel.querySelector("#next-race"), number = s.schedule.length + 1;
  const offerStart = (why = "") => {
    next.innerHTML = `${why}<button type="button">Start race ${number}</button>`;
    next.querySelector("button").addEventListener("click", () => api.nextSeasonRace(id).then((room) => { location.href = `/r/${room.code}`; }).catch(onError));
  };
  if (s.othersStartIn != null && isHost) offerStart();
  else if (s.othersStartIn != null && s.joined && !s.standings.find((r) => r.player === me.id)?.bankrupt) {
    renderHostWait(next, s.othersStartIn,
      (when) => `Waiting for ${esc(s.hostName)} to start race ${number}. From ${when}, anyone in the season can.`,
      () => offerStart(`<p class="hint">${esc(s.hostName)} hasn't started race ${number}, so anyone in the season can.</p>`));
  }
}

/// In a race that takes stable chariots: pick which of yours race, fittest first.
export async function renderStablePicker(el, room, me, { onError, onChange }) {
  const stable = await api.stable(room.rules.season).catch(() => null);
  if (!stable) { el.innerHTML = `<p class="hint">You have no stable yet, so you'll prepare a fresh chariot.</p>`; return; }
  // A second chariot needs a lane left once every stable has one (20.2.2).
  const max = room.members.length < room.seats ? room.rules.chariotsEach ?? 1 : 1;
  const picked = new Set(room.members.find((m) => m.id === me.id)?.stableEntries ?? []);
  const fit = (e) => !e.driverKilled && !e.carLost && !e.chariot.team.horses.some((h) => h.damage >= h.speed);
  const entries = [...stable.entries].sort((a, b) => fit(b) - fit(a) || a.injury - b.injury);
  el.innerHTML = `<form id="picks" class="stable-picks"><h3>Your chariots <span class="hint">(up to ${max})</span></h3>
    ${entries.map((e) => `<label><input type="checkbox" name="entry" value="${e.id}" ${picked.has(e.id) ? "checked" : ""} ${fit(e) ? "" : "disabled"}>
      ${esc(e.name)} · driver +${e.chariot.driver.currentModifier} · ${e.chariot.car.type} · speed ${e.chariot.team.horses.reduce((n, h) => n + h.speed - h.damage, 0)} · endurance ${e.chariot.team.startingEndurance}
      <span class="hint">${!fit(e) ? (e.driverKilled ? "driver killed" : e.carLost ? "car lost" : "horse lost") : e.injury ? `${e.injury} injury` : "fit"}</span></label>`).join("")}
    <button type="submit">Race these</button></form>`;
  el.querySelector("#picks").addEventListener("submit", (e) => {
    e.preventDefault();
    const ids = new FormData(e.target).getAll("entry").map(String);
    if (ids.length > max) return onError(new Error(`Up to ${max} chariots`));
    api.enterStable(ids).then(onChange).catch(onError);
  });
}

const SPENDS = [500, 1000, 1500, 2000, 2500, 3000, 3500, 4000];

const money = (n) => `${n.toLocaleString()} s`;
const signed = (n) => n < 0 ? `−${(-n).toLocaleString()}` : `+${n.toLocaleString()}`;
const WHEN = { lap1: " after lap 1", lap2: " after lap 2" };
const ITEM = { car: "a car", driver: "a driver", horse: "a horse", team: "a new team of horses" };
const faction = (f) => `<span class="faction-${f}"><span class="swatch"></span>${f[0].toUpperCase()}${f.slice(1)}</span>`;

const sideWhat = (r) => !r.selections ? "" : ` with ${r.counterparty ? esc(r.counterparty) : "a player"}: ${r.backed ? "" : "against "}${faction(r.selections[0])}${r.proposition === "beats" ? ` ahead of ${faction(r.selections[1])}` : " to win"}`;

function ledgerRow(r) {
  const what = {
    starting: "Starting purse",
    bet: `Bet on ${r.faction ? faction(r.faction) : "a chariot"}${r.odds ? ` at ${r.odds}-1` : ""}${WHEN[r.timing] ?? ""}`,
    payout: `Won on ${r.faction ? faction(r.faction) : "a chariot"}${r.odds ? ` at ${r.odds}-1` : ""}`,
    sideBet: `Lost a side bet${sideWhat(r)}`,
    sideBetWon: `Won a side bet${sideWhat(r)}`,
    skullduggery: `Skullduggery${r.faction ? ` against ${faction(r.faction)}` : ""}`,
    security: "Security",
    loan: `${r.amount < 0 ? "Lent to" : "Borrowed from"} ${esc(r.counterparty ?? "a player")}`,
    repayment: `${r.amount < 0 ? "Repaid" : "Repaid by"} ${esc(r.counterparty ?? "a player")}`,
    purchase: `Bought ${ITEM[r.item] ?? r.item ?? "something"}${r.entry ? ` for ${esc(r.entry)}` : ""}`,
    sale: `Sold ${r.entry ? esc(r.entry) : "a chariot"}`,
  }[r.kind] ?? esc(r.kind);
  const race = r.race ? `<a href="/r/${r.race}/results">${r.raceNumber ? `R${r.raceNumber}` : r.race}</a>` : "";
  return `<tr><td>${race}</td><td>${what}</td><td class="num ${r.amount < 0 ? "out" : "in"}">${signed(r.amount)}</td><td class="num">${r.balance.toLocaleString()}</td></tr>`;
}

function ledgerHTML(l, open) {
  const totals = [`started ${money(l.starting)}`, l.staked && `bet ${money(l.staked)}`, l.won && `won ${money(l.won)}`, l.purchases && `spent ${money(l.purchases)}`, l.sales && `sold ${money(l.sales)}`, l.side && `side bets ${signed(l.side)}`, l.plotted && `plots ${money(l.plotted)}`, l.loans && `loans ${signed(l.loans)}`].filter(Boolean).join(" · ");
  return `<details class="ledger"${open ? " open" : ""}><summary>Ledger <span class="hint">${totals} · now <b>${money(l.balance)}</b></span></summary>
    <div class="table-scroll"><table class="season-table"><thead><tr><th>Race</th><th>What</th><th class="num">Sesterces</th><th class="num">Balance</th></tr></thead>
    <tbody>${l.rows.map(ledgerRow).join("")}</tbody></table></div></details>`;
}

let ledgerOpen = false;
let buildNext = false;

/// The season stable: injuries, recovery, experience to spend (23.4–23.6) and replacements to buy (21.4–21.6).
async function renderStable(el, season, me, { bettor, onError, onChange }) {
  const [stable, ledger] = await Promise.all([bettor ? null : api.stable(season).catch(() => null), api.seasonLedger(season).catch(() => null)]);
  const book = ledger ? ledgerHTML(ledger, ledgerOpen || bettor) : "";
  if (!stable) {
    el.innerHTML = ledger ? `<h2>Your purse</h2>${book}` : "";
    el.querySelector(".ledger")?.addEventListener("toggle", (e) => { ledgerOpen = e.target.open; });
    return;
  }
  const horses = (e) => e.chariot.team.horses.map((h) => h.damage >= h.speed ? `<span class="hp-dead" title="Dead">${h.speed}</span>` : h.damage ? `${h.speed - h.damage}<span class="hint">/${h.speed}</span>` : `${h.speed}`)
    .concat(Array(Math.max(4 - e.chariot.team.horses.length, 0)).fill(`<span class="hp-dead" title="Cut free">–</span>`)).join(" ");
  const lost = (e) => e.chariot.team.horses.filter((h) => h.damage >= h.speed).length + Math.max(4 - e.chariot.team.horses.length, 0);
  const status = (e) => e.driverKilled ? "driver killed" : e.carLost ? "car lost" : lost(e) ? (lost(e) === 1 ? "horse lost" : `${lost(e)} horses lost`)
    : e.recovery ? `injured · fit in ${e.recovery} race${e.recovery === 1 ? "" : "s"}` : "fit";
  const row = (e) => {
    const d = e.chariot.driver, team = e.chariot.team.horses;
    const dead = team.map((h, i) => [h, i]).filter(([h]) => h.damage >= h.speed).map(([, i]) => [i, `Horse ${i + 1}`]);
    // A horse cut free leaves no place: its replacement joins at the end, to be moved from there (21.4.2).
    if (team.length < 4) dead.push([team.length, "Horse cut free"]);
    const living = e.chariot.team.horses.map((h, i) => [h, i]).filter(([h]) => h.damage < h.speed);
    const shown = (h) => h.damage >= h.speed ? "dead" : h.damage ? `${h.speed - h.damage}/${h.speed}` : h.speed;
    const places = team.map((h, i) => `${i ? `<button type="button" data-swap="${i}" title="Swap these two" aria-label="Swap horse ${i} and horse ${i + 1}">⇄</button>` : ""}<b>${shown(h)}</b>`).join("");
    const actions = [
      e.chariot.team.newHorses && team.length > 1 ? `<div class="place-horses" role="group" aria-label="Place ${esc(e.name)}'s horses"><span class="hint">Place the horses until its next race</span>
        <span class="places"><span class="hint">inside</span>${places}<span class="hint">outside</span></span></div>` : "",
      e.driverExperience >= 25 && !e.driverKilled ? `<button type="button" data-train="driver">Driver +1 <span class="hint">25</span></button>` : "",
      e.teamExperience >= 10 ? `<select data-horse>${living.map(([h, i]) => `<option value="${i}">Horse ${i + 1} (${h.speed})</option>`).join("")}</select>
        <button type="button" data-train="horse">Horse +1 <span class="hint">10</span></button>
        <button type="button" data-train="endurance">Endurance +2 dice <span class="hint">10</span></button>` : "",
      e.carLost ? `<button type="button" data-buy="car">New ${e.chariot.car.type} car <span class="hint">500</span></button>` : "",
      e.driverKilled || d.hitsTaken > 0 ? `<select data-modifier><option value="0">+0 · 1,500</option><option value="1">+1 · 2,500</option><option value="2">+2 · 4,000</option></select>
        <button type="button" data-buy="driver">${e.driverKilled ? "Hire a driver" : "Replace the driver"}</button>` : "",
      dead.length ? `<select data-dead>${dead.map(([i, name]) => `<option value="${i}">${name}</option>`).join("")}</select>
        <select data-spend>${SPENDS.map((n) => `<option value="${n}">${n.toLocaleString()}</option>`).join("")}</select>
        <button type="button" data-buy="horse">Buy a horse</button>` : "",
      `<details class="new-team"><summary>New team…</summary><span class="hint">Four horses, each rolled on what you spend</span>
        ${[0, 1, 2, 3].map((i) => `<select data-team-spend aria-label="Horse ${i + 1}">${SPENDS.map((n) => `<option value="${n}"${n === 2000 ? " selected" : ""}>${n.toLocaleString()}</option>`).join("")}</select>`).join("")}
        <button type="button" data-buy="team">Buy <span class="hint" data-team-total>8,000</span></button></details>`,
      e.saleValue != null && stable.entries.length > 1 ? `<button type="button" data-sell>Sell <span class="hint">${e.saleValue.toLocaleString()}</span></button>` : "",
    ].join("");
    return `<tr data-entry="${e.id}"><td><strong>${esc(e.name)}</strong><div class="hint">${status(e)}</div></td>
      <td data-label="Driver">+${d.modifier} <span class="hint">${d.hits - d.hitsTaken}/${d.hits}</span></td><td data-label="Car">${e.chariot.car.type}</td>
      <td class="horses" data-label="Horses">${horses(e)}</td><td class="num" data-label="Endurance">${e.chariot.team.startingEndurance}</td>
      <td class="num" data-label="XP">${e.driverExperience}<span class="hint">/</span>${e.teamExperience}</td><td class="num" data-label="Races">${e.races}</td>
      <td>${actions ? `<div class="stable-actions">${actions}</div>` : ""}</td></tr>`;
  };
  const unraced = stable.rebuildable;
  const build = () => renderStableBuilder(el, season, stable, { chariotName: me.chariotName, onError, onDone: onChange, onCancel: onChange });
  if (unraced && buildNext) { buildNext = false; return build(); }
  el.innerHTML = `<h2>Your stable${unraced ? ` <button type="button" class="primary" data-build>Build your stable</button>` : ""}</h2><p class="hint">${esc(stable.name)}${stable.theme && stable.theme.title !== stable.name ? ` · ${esc(stable.theme.title)}` : ""} · ${stable.coins.toLocaleString()} sesterces. A point of injury heals after each race.</p>
    <details class="logo-menu"><summary>${logo(me.id, { season, size: "md" })}Stable logo</summary><div class="logo-picker"></div></details>
    <div class="table-scroll"><table class="season-table stable-table"><thead><tr><th>Chariot</th><th title="Driver Modifier, then hits left of hits">Driver</th><th>Car</th>
      <th title="Speed; injured horses show what's left">Horses</th><th class="num" title="Starting endurance">End.</th><th class="num" title="Driver / team experience">XP</th><th class="num">Races</th><th></th></tr></thead>
    <tbody>${stable.entries.map(row).join("")}</tbody></table></div>${book}`;
  el.querySelector(".ledger")?.addEventListener("toggle", (e) => { ledgerOpen = e.target.open; });
  el.querySelector("[data-build]")?.addEventListener("click", build);
  const picker = el.querySelector(".logo-picker");
  el.querySelector(".logo-menu").addEventListener("toggle", (e) => {
    if (e.target.open && !picker.children.length) renderLogoPicker(picker, me, { season, onError, onChange }).catch(onError);
  });
  el.querySelectorAll("tr[data-entry]").forEach((li) => {
    const entry = li.dataset.entry, again = onChange;
    li.querySelectorAll("[data-train]").forEach((b) => b.addEventListener("click", () =>
      api.train(entry, b.dataset.train, Number(li.querySelector("[data-horse]")?.value)).then(again).catch(onError)));
    // Only this card is redrawn, and the same button keeps the focus, so a horse can be moved several places in a row.
    li.querySelectorAll("[data-swap]").forEach((b) => b.addEventListener("click", () => {
      const i = Number(b.dataset.swap), order = [...li.querySelectorAll(".places b")].map((_, n) => n);
      [order[i - 1], order[i]] = [order[i], order[i - 1]];
      api.arrangeHorses(entry, order).then(() => renderStable(el, season, me, { bettor, onError, onChange }))
        .then(() => el.querySelector(`tr[data-entry="${entry}"] [data-swap="${i}"]`)?.focus()).catch(onError);
    }));
    li.querySelector(".new-team")?.addEventListener("change", (e) => {
      e.currentTarget.querySelector("[data-team-total]").textContent = [...e.currentTarget.querySelectorAll("[data-team-spend]")].reduce((n, s) => n + Number(s.value), 0).toLocaleString();
    });
    li.querySelector("[data-sell]")?.addEventListener("click", (b) => {
      const name = li.querySelector("strong").textContent, price = li.querySelector("[data-sell] .hint").textContent;
      if (!confirm(`Sell ${name} for ${price} sesterces? Its car, driver and horses all go, for good.`)) return;
      b.currentTarget.disabled = true;
      api.sell(entry).then(again).catch(onError);
    });
    li.querySelectorAll("[data-buy]").forEach((b) => b.addEventListener("click", () => {
      const item = b.dataset.buy;
      const extra = item === "driver" ? { modifier: Number(li.querySelector("[data-modifier]").value) }
        : item === "horse" ? { horse: Number(li.querySelector("[data-dead]").value), spend: Number(li.querySelector("[data-spend]").value) }
        : item === "team" ? { spends: [...li.querySelectorAll("[data-team-spend]")].map((s) => Number(s.value)) } : {};
      api.buy(entry, item, extra).then(again).catch(onError);
    }));
  });
}

const LOAN_STATE = { offered: "offered", active: "outstanding", repaid: "repaid", defaulted: "defaulted", declined: "declined", withdrawn: "withdrawn" };

/// 21.2: loans between the season's players, on terms they agree; due when a race finishes.
async function renderLoans(el, s, me, { onError, onChange }) {
  const loans = await api.loans(s.id).catch(() => []);
  const others = s.standings.filter((r) => r.player !== me.id && !r.bankrupt && !r.bot);
  const mine = s.standings.find((r) => r.player === me.id);
  const open = s.status !== "finished" && !mine?.bankrupt && others.length && !s.live;
  const first = s.schedule.length + 1;
  const shown = loans.filter((l) => !["declined", "withdrawn"].includes(l.state));
  if (!shown.length && !open) { el.remove(); return; }
  const line = (l) => {
    const lending = l.lender === me.id, other = lending ? l.borrowerName : l.lenderName;
    const mineToAnswer = l.state === "offered" && l.proposedBy !== me.id;
    const actions = s.live ? "" : [
      mineToAnswer ? `<button type="button" data-loan-action="accept">Accept</button><button type="button" data-loan-action="decline">Decline</button>` : "",
      l.state === "offered" && l.proposedBy === me.id ? `<button type="button" data-loan-action="withdraw">Withdraw</button>` : "",
      l.state === "active" && !lending ? `<button type="button" data-loan-action="repay">Repay now</button>` : "",
    ].join("");
    const paid = l.state === "defaulted" ? ` · ${money(l.paid)} paid` : "";
    return `<li data-loan="${l.id}">${lending ? "Lend" : "Borrow"} ${money(l.principal)} ${lending ? "to" : "from"} <b>${esc(other)}</b>,
      ${money(l.repay)} back after race ${l.dueAfter} <span class="hint">· ${mineToAnswer ? "waiting for you" : LOAN_STATE[l.state]}${paid}</span> ${actions}</li>`;
  };
  el.innerHTML = `<h2>Loans</h2>
    ${shown.length ? `<ul class="loans">${shown.map(line).join("")}</ul>` : ""}
    ${open ? `<form id="loan-offer" class="loan-form">
      <label><select name="lend"><option value="true">Lend</option><option value="false">Borrow</option></select>
        <input type="number" name="principal" min="100" step="100" value="2000" aria-label="Sesterces"></label>
      <label><span data-dir>to</span> <select name="with">${others.map((r) => `<option value="${r.player}">${esc(r.name)}</option>`).join("")}</select></label>
      <label>back <input type="number" name="repay" min="100" step="100" value="2500"></label>
      <label>after race <select name="dueAfter">${Array.from({ length: Math.max(s.racesPlanned - first + 1, 0) }, (_, i) => `<option>${first + i}</option>`).join("")}</select></label>
      <button type="submit">Offer</button></form>
      <p class="hint">Due when that race finishes. A borrower who can't pay hands over everything and is bankrupt: out of the season. <a href="/rules/seasons#loans" target="_blank" rel="noopener">Loans</a></p>` : ""}`;
  const form = el.querySelector("#loan-offer");
  form?.addEventListener("change", () => { form.querySelector("[data-dir]").textContent = form.lend.value === "true" ? "to" : "from"; });
  form?.addEventListener("submit", (e) => {
    e.preventDefault();
    api.offerLoan(s.id, { with: form.with.value, lend: form.lend.value === "true", principal: Number(form.principal.value),
      repay: Number(form.repay.value), dueAfter: Number(form.dueAfter.value) }).then(onChange).catch(onError);
  });
  el.querySelectorAll("[data-loan-action]").forEach((b) => b.addEventListener("click", () => {
    b.disabled = true;
    api.loanAction(s.id, b.closest("[data-loan]").dataset.loan, b.dataset.loanAction).then(onChange).catch((err) => { b.disabled = false; onError(err); });
  }));
}
