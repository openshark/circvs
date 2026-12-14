import { api } from "./api.js";
import { esc } from "./lobby.js";

const STATUS = { forming: "Forming", running: "Under way", finished: "Over" };
const RACE = { live: "on now", finished: "finished", void: "void" };

const claimed = (me) => me.google || me.passkeys > 0;
const signInPrompt = (what) => `<p class="sign-in-prompt">Sign in to ${what}, so a cleared browser doesn't lose your season.
  <button type="button" data-open-account>Sign in</button></p>`;
function wireSignIn(panel) {
  panel.querySelector("[data-open-account]")?.addEventListener("click", (e) => {
    e.stopPropagation();
    const menu = document.querySelector("#user-menu");
    if (menu) { menu.open = true; menu.scrollIntoView({ block: "nearest" }); }
  });
}

/// /seasons: open seasons, and a form to start one.
export async function renderSeasons(panel, me, { onError }) {
  document.body.classList.add("home-page");
  panel.innerHTML = `<div class="home"><div class="home-grid">
    <section class="home-card"><h2>Seasons</h2>
      <p class="hint">A season is ten races run by the same stables. Each player gets five chariots and 10,000 sesterces; injuries carry from race to race.</p>
      <ul id="seasons" class="races"><li class="hint">…</li></ul></section>
    <section class="home-card"><h2>Start a season</h2>
      ${claimed(me) ? `<form id="new-season"><label>Name <input name="name" maxlength="40" placeholder="Ludi Romani"></label>
        <label>Races <input name="races" type="number" min="1" max="10" value="10"></label>
        <button type="submit">Start a season</button></form>` : signInPrompt("create or join a season")}
      <p class="home-links"><a class="button" href="/lobby">Lobby</a></p></section>
  </div></div>`;
  wireSignIn(panel);
  panel.querySelector("#new-season")?.addEventListener("submit", (e) => {
    e.preventDefault();
    const f = new FormData(e.target);
    api.createSeason(String(f.get("name")), Number(f.get("races"))).then((s) => { location.href = `/s/${s.id}`; }).catch(onError);
  });
  const seasons = await api.seasons();
  panel.querySelector("#seasons").innerHTML = seasons.map((s) => `<li>
    <span><strong>${esc(s.name)}</strong> · ${esc(s.hostName)} · ${s.entrants} ${s.entrants === 1 ? "stable" : "stables"} · ${s.racesPlanned} races · ${STATUS[s.status]}</span>
    <a class="button" href="/s/${s.id}">Open</a></li>`).join("") || `<li class="hint">None yet.</li>`;
}

/// /s/<id>: entrants, standings and the schedule; the host starts each race from here.
export async function renderSeason(panel, id, me, { onError }) {
  document.body.classList.add("home-page");
  const s = await api.season(id);
  const isHost = s.host === me.id;
  const rows = s.standings.map((r, i) => `<tr${r.player === me.id ? ` class="you"` : ""}>
    <td>${i + 1}</td><td>${esc(r.name)}<div class="hint">${r.bettor ? "Bettor" : `${esc(r.stable)} · ${r.ready} of 5 can race`}</div></td>
    <td class="num">${r.coins.toLocaleString()}</td><td class="num">${r.points}</td><td class="num">${r.wins}</td><td class="num">${r.placed}</td><td class="num">${r.starts}</td></tr>`).join("");
  const races = Array.from({ length: Math.max(s.racesPlanned, s.schedule.length) }, (_, i) => s.schedule[i]);
  panel.innerHTML = `<div class="home"><div class="home-grid season">
    <section class="home-card"><h2>${esc(s.name)}</h2>
      <p class="hint">Hosted by ${esc(s.hostName)} · ${STATUS[s.status]} · ${s.racesRun} of ${s.racesPlanned} races run</p>
      ${s.live ? `<p>Race ${s.schedule.length} is on: <a class="button" href="/r/${s.live}">${s.joined ? "Go to it" : "Watch"}</a> <a class="button" href="/r/${s.live}?tote">Tote</a></p>` : ""}
      ${!s.joined && s.status === "forming" && !claimed(me) ? signInPrompt("join this season") : ""}
      ${!s.joined && s.status === "forming" && claimed(me) ? `<button type="button" id="join-season">Join with a stable</button> <button type="button" id="join-bettor" title="No chariots: a 10,000 s purse to bet with (26.5)">Join as a bettor</button>` : ""}
      ${isHost && !s.live && s.status !== "finished" ? `<button type="button" id="next-race">Start race ${s.schedule.length + 1}</button>` : ""}
      <h3>Standings</h3>
      <div class="table-scroll"><table class="season-table"><thead><tr><th>#</th><th>Stable</th><th class="num">Sesterces</th><th class="num" title="14, 8, 4 and 1 for first to fourth (23.1)">Points</th><th class="num">Wins</th><th class="num" title="Second to fourth">Placed</th><th class="num">Starts</th></tr></thead>
      <tbody>${rows}</tbody></table></div>
      <p class="hint">The richest player wins (26.5). Ties go to points (14, 8, 4 and 1 for first to fourth), then wins.</p></section>
    <section class="home-card"><h2>Schedule</h2><ol class="races schedule">${races.map((r, i) => r
      ? `<li><span>Race ${r.number} · ${RACE[r.status]}${r.winner ? ` · won by <strong>${esc(r.winner)}</strong>` : ""}</span>
        <a class="button" href="/r/${r.code}${r.status === "finished" ? "/replay" : ""}">${r.status === "live" ? "Open" : r.status === "finished" ? "Replay" : r.code}</a></li>`
      : `<li class="hint">Race ${i + 1}</li>`).join("")}</ol>
      <p class="home-links"><a class="button" href="/seasons">All seasons</a> <a class="button" href="/lobby">Lobby</a></p></section>
  </div></div>`;
  if (s.joined) {
    const card = document.createElement("section");
    card.className = "home-card stable-card";
    panel.querySelector(".home-grid").append(card);
    await renderStable(card, id, { onError, onChange: () => renderSeason(panel, id, me, { onError }) });
  }
  wireSignIn(panel);
  panel.querySelector("#join-season")?.addEventListener("click", () => api.joinSeason(id).then(() => renderSeason(panel, id, me, { onError })).catch(onError));
  panel.querySelector("#join-bettor")?.addEventListener("click", () => api.joinSeason(id, true).then(() => renderSeason(panel, id, me, { onError })).catch(onError));
  panel.querySelector("#next-race")?.addEventListener("click", () => api.nextSeasonRace(id).then((room) => { location.href = `/r/${room.code}`; }).catch(onError));
}

/// In a race that takes stable chariots: pick which of yours race, fittest first.
export async function renderStablePicker(el, room, me, { onError, onChange }) {
  const stable = await api.stable(room.rules.season).catch(() => null);
  if (!stable) { el.innerHTML = `<p class="hint">You have no stable yet, so you'll prepare a fresh chariot.</p>`; return; }
  const max = room.rules.chariotsEach ?? 1;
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

/// The season stable: injuries, recovery, experience to spend (23.4–23.6) and replacements to buy (21.4–21.6).
async function renderStable(el, season, { onError, onChange }) {
  const stable = await api.stable(season).catch(() => null);
  if (!stable) { el.innerHTML = ""; return; }
  const horses = (e) => e.chariot.team.horses.map((h) => h.damage >= h.speed ? "✝" : h.damage ? `${h.speed - h.damage}/${h.speed}` : `${h.speed}`).join(" · ");
  const status = (e) => e.driverKilled ? "driver killed" : e.carLost ? "car lost" : e.chariot.team.horses.some((h) => h.damage >= h.speed) ? "horse lost"
    : e.recovery ? `injured · fit in ${e.recovery} race${e.recovery === 1 ? "" : "s"}` : "fit";
  const row = (e) => {
    const d = e.chariot.driver, dead = e.chariot.team.horses.map((h, i) => [h, i]).filter(([h]) => h.damage >= h.speed);
    const living = e.chariot.team.horses.map((h, i) => [h, i]).filter(([h]) => h.damage < h.speed);
    const train = [
      e.driverExperience >= 25 && !e.driverKilled ? `<button type="button" data-train="driver">Driver +1 <span class="hint">25</span></button>` : "",
      e.teamExperience >= 10 ? `<select data-horse>${living.map(([h, i]) => `<option value="${i}">Horse ${i + 1} (${h.speed})</option>`).join("")}</select>
        <button type="button" data-train="horse">Horse +1 <span class="hint">10</span></button>
        <button type="button" data-train="endurance">Endurance +2 dice <span class="hint">10</span></button>` : "",
    ].join("");
    const buy = [
      e.carLost ? `<button type="button" data-buy="car">New ${e.chariot.car.type} car <span class="hint">500</span></button>` : "",
      e.driverKilled || d.hitsTaken > 0 ? `<select data-modifier><option value="0">+0 · 1,500</option><option value="1">+1 · 2,500</option><option value="2">+2 · 4,000</option></select>
        <button type="button" data-buy="driver">${e.driverKilled ? "Hire a driver" : "Replace the driver"}</button>` : "",
      dead.length ? `<select data-dead>${dead.map(([, i]) => `<option value="${i}">Horse ${i + 1}</option>`).join("")}</select>
        <select data-spend>${SPENDS.map((n) => `<option value="${n}">${n.toLocaleString()}</option>`).join("")}</select>
        <button type="button" data-buy="horse">Buy a horse</button>` : "",
    ].join("");
    return `<li data-entry="${e.id}"><div><strong>${esc(e.name)}</strong> <span class="hint">${status(e)} · ${e.races} race${e.races === 1 ? "" : "s"}</span></div>
      <div class="hint">Driver +${d.modifier} · ${d.hits - d.hitsTaken}/${d.hits} hits · ${e.chariot.car.type} car · horses ${horses(e)} · endurance ${e.chariot.team.startingEndurance}</div>
      <div class="hint">Experience: driver ${e.driverExperience}, team ${e.teamExperience}</div>
      ${train ? `<div class="stable-actions">${train}</div>` : ""}${buy ? `<div class="stable-actions">${buy}</div>` : ""}</li>`;
  };
  el.innerHTML = `<h2>Your stable</h2><p class="hint">${esc(stable.name)} · ${stable.coins.toLocaleString()} sesterces. A point of injury heals after each race (22.2).</p>
    <ul class="races stable-list">${stable.entries.map(row).join("")}</ul>`;
  el.querySelectorAll("li[data-entry]").forEach((li) => {
    const entry = li.dataset.entry, again = onChange;
    li.querySelectorAll("[data-train]").forEach((b) => b.addEventListener("click", () =>
      api.train(entry, b.dataset.train, Number(li.querySelector("[data-horse]")?.value)).then(again).catch(onError)));
    li.querySelectorAll("[data-buy]").forEach((b) => b.addEventListener("click", () => {
      const item = b.dataset.buy;
      const extra = item === "driver" ? { modifier: Number(li.querySelector("[data-modifier]").value) }
        : item === "horse" ? { horse: Number(li.querySelector("[data-dead]").value), spend: Number(li.querySelector("[data-spend]").value) } : {};
      api.buy(entry, item, extra).then(again).catch(onError);
    }));
  });
}
