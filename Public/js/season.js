import { api } from "./api.js";
import { esc } from "./lobby.js";

const STATUS = { forming: "Forming", running: "Under way", finished: "Over" };
const RACE = { live: "on now", finished: "finished", void: "void" };

/// /seasons: open seasons, and a form to start one.
export async function renderSeasons(panel, { onError }) {
  document.body.classList.add("home-page");
  panel.innerHTML = `<div class="home"><div class="home-grid">
    <section class="home-card"><h2>Seasons</h2>
      <p class="hint">A season is ten races run by the same stables. Each player gets five chariots and 10,000 sesterces; injuries carry from race to race.</p>
      <ul id="seasons" class="races"><li class="hint">…</li></ul></section>
    <section class="home-card"><h2>Start a season</h2>
      <form id="new-season"><label>Name <input name="name" maxlength="40" placeholder="Ludi Romani"></label>
        <label>Races <input name="races" type="number" min="1" max="10" value="10"></label>
        <button type="submit">Start a season</button></form>
      <p class="home-links"><a class="button" href="/lobby">Lobby</a></p></section>
  </div></div>`;
  panel.querySelector("#new-season").addEventListener("submit", (e) => {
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
    <td>${i + 1}</td><td>${esc(r.name)}<div class="hint">${esc(r.stable)} · ${r.ready} of 5 fit</div></td>
    <td class="num">${r.coins.toLocaleString()}</td><td class="num">${r.points}</td><td class="num">${r.wins}</td><td class="num">${r.placed}</td><td class="num">${r.starts}</td></tr>`).join("");
  const races = Array.from({ length: Math.max(s.racesPlanned, s.schedule.length) }, (_, i) => s.schedule[i]);
  panel.innerHTML = `<div class="home"><div class="home-grid season">
    <section class="home-card"><h2>${esc(s.name)}</h2>
      <p class="hint">Hosted by ${esc(s.hostName)} · ${STATUS[s.status]} · ${s.racesRun} of ${s.racesPlanned} races run</p>
      ${s.live ? `<p>Race ${s.schedule.length} is on: <a class="button" href="/r/${s.live}">${s.joined ? "Go to it" : "Watch"}</a></p>` : ""}
      ${!s.joined && s.status === "forming" ? `<button type="button" id="join-season">Join with my stable</button>` : ""}
      ${isHost && !s.live && s.status !== "finished" ? `<button type="button" id="next-race">Start race ${s.schedule.length + 1}</button>` : ""}
      <h3>Standings</h3>
      <div class="table-scroll"><table class="season-table"><thead><tr><th>#</th><th>Stable</th><th class="num">Sesterces</th><th class="num" title="14, 8, 4 and 1 for first to fourth (23.1)">Points</th><th class="num">Wins</th><th class="num" title="Second to fourth">Placed</th><th class="num">Starts</th></tr></thead>
      <tbody>${rows}</tbody></table></div>
      <p class="hint">Ranked by sesterces, then points. Until betting arrives sesterces don't move, so points decide.</p></section>
    <section class="home-card"><h2>Schedule</h2><ol class="races schedule">${races.map((r, i) => r
      ? `<li><span>Race ${r.number} · ${RACE[r.status]}${r.winner ? ` · won by <strong>${esc(r.winner)}</strong>` : ""}</span>
        <a class="button" href="/r/${r.code}${r.status === "finished" ? "/replay" : ""}">${r.status === "live" ? "Open" : r.status === "finished" ? "Replay" : r.code}</a></li>`
      : `<li class="hint">Race ${i + 1}</li>`).join("")}</ol>
      <p class="home-links"><a class="button" href="/seasons">All seasons</a> <a class="button" href="/lobby">Lobby</a></p></section>
  </div></div>`;
  panel.querySelector("#join-season")?.addEventListener("click", () => api.joinSeason(id).then(() => renderSeason(panel, id, me, { onError })).catch(onError));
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
