import { api } from "./api.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

const TEAMS = {
  byTheBook: ["By the book", "every lane filled; a roll-off decides who gets extra teams (3.3, 3.4)"],
  oneEach: ["One team each", "one chariot per player; other lanes stay empty"],
  equal: ["Equal teams", "the same number per player; spare lanes stay empty"],
};

const ago = (iso) => {
  const min = Math.round((Date.now() - Date.parse(iso)) / 60000);
  return min < 1 ? "just now" : min < 60 ? `${min} min ago` : `${Math.round(min / 60)} h ago`;
};

export function renderHome(panel, me, { onError }) {
  panel.innerHTML = `<div class="controls wide home"><h2>Races</h2>
    <div id="yours"></div>
    <form id="create"><label>Players <select name="seats">${[2, 3, 4, 5, 6, 7, 8].map((n) =>
      `<option ${n === 2 ? "selected" : ""}>${n}</option>`).join("")}</select></label>
      <label>Teams <select name="teams">${Object.entries(TEAMS).map(([k, [name, what]]) =>
        `<option value="${k}" title="${what}">${name}</option>`).join("")}</select></label>
      <label title="Players may take back steps that only moved their own chariot"><input type="checkbox" name="undo" checked> Allow undo</label>
      <button type="submit">Host a race</button></form>
    <h3>Open races</h3><ul id="open" class="races"></ul>
    <h3>Running races</h3><ul id="running" class="races"></ul>
    <h3>Recent races</h3><ul id="recent" class="races"></ul>
    <form id="join"><label>Race code <input name="code" maxlength="6" autocomplete="off" placeholder="ABC123"></label>
      <button type="submit">Go</button></form>
    ${nameForm(me)}
    <p class="hint">Or <a href="/demo">try the hot-seat demo</a>, every faction on one screen.</p></div>`;
  panel.querySelector("#create").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const form = new FormData(e.target);
      const room = await api.createRoom(Number(form.get("seats")), form.get("undo") === "on", form.get("teams"));
      location.href = `/r/${room.code}`;
    } catch (err) { onError(err); }
  });
  panel.querySelector("#join").addEventListener("submit", (e) => {
    e.preventDefault();
    const code = String(new FormData(e.target).get("code")).trim().toUpperCase();
    if (code) location.href = `/r/${code}`;
  });
  wireName(panel, onError);

  const draw = async () => {
    const lobby = await api.lobby();
    const yours = lobby.yours;
    panel.querySelector("#yours").innerHTML = yours
      ? `<p>You're in race ${yours}. <a href="/r/${yours}">Return to it</a> <button type="button" id="stop-race" class="danger">End it</button></p>` : "";
    panel.querySelector("#stop-race")?.addEventListener("click", () => {
      if (confirm(`End race ${yours} for everyone in it? It stops where it is and can't be resumed.`)) {
        api.stopRace(yours).then(draw).catch(onError);
      }
    });
    panel.querySelector("#create").hidden = Boolean(yours);
    panel.querySelector("#open").innerHTML = lobby.open.map((r) => `<li>
      <span><strong>${esc(r.host)}</strong> · ${r.players.length} of ${r.seats} players · ${esc(r.track)}${r.rules?.teams && r.rules.teams !== "byTheBook" ? ` · ${TEAMS[r.rules.teams][0].toLowerCase()}` : ""}${r.rules?.undo === false ? " · no undo" : ""} · ${ago(r.created)}</span>
      ${r.code === yours ? `<a href="/r/${r.code}">Return</a>`
        : yours || r.players.length >= r.seats ? "" : `<a class="button" href="/r/${r.code}">Join</a>`}</li>`).join("")
      || `<li class="hint">None yet.</li>`;
    panel.querySelector("#running").innerHTML = lobby.running.map((r) => `<li>
      <span>${r.players.map(esc).join(", ")} · ${r.turn ? `turn ${r.turn}` : "preparing chariots"}</span>
      ${r.code === yours ? `<a href="/r/${r.code}">Return</a>` : ""}</li>`).join("")
      || `<li class="hint">None right now.</li>`;
    panel.querySelector("#recent").innerHTML = lobby.recent.map((r) => `<li>
      <span>${r.players.map(esc).join(", ")} · ${r.status === "finished"
        ? `won by <strong>${esc(r.winner ?? "nobody")}</strong>` : r.turn ? `ended on turn ${r.turn}` : "ended before the start"}${r.turn && r.status === "finished" ? `, ${r.turn} turns` : ""}</span>
      <span class="hint">${r.ended ? ago(r.ended) : ""}</span></li>`).join("")
      || `<li class="hint">None yet.</li>`;
  };
  const listen = () => {
    const ws = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/api/lobby/live`);
    ws.onmessage = () => draw().catch(onError);
    ws.onclose = () => setTimeout(listen, 2000);
  };
  draw().catch(onError);
  listen();
}

function nameForm(me) {
  return `<form id="name"><label>Your name <input name="name" maxlength="24" value="${esc(me.name)}"></label>
    <button type="submit">Save</button></form>`;
}

function wireName(panel, onError, after) {
  panel.querySelector("#name")?.addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await api.rename(String(new FormData(e.target).get("name")));
      await after?.();
    } catch (err) { onError(err); }
  });
}

export function renderLobby(panel, room, me, { onError, onChange }) {
  const link = `${location.origin}/r/${room.code}`;
  const joined = room.members.some((m) => m.id === me.id);
  const isHost = room.host === me.id;
  panel.innerHTML = `<div class="controls wide"><h2>Race ${room.code}</h2>
    <p class="hint">Share this link: <a href="${link}">${link}</a> <button type="button" id="copy">Copy</button></p>
    <ol class="members">${room.members.map((m) =>
      `<li>${esc(m.name)}${m.id === room.host ? " (host)" : ""}${m.id === me.id ? " · you" : ""}</li>`).join("")}</ol>
    <p class="hint">${room.members.length} of ${room.seats} players. Teams: ${TEAMS[room.rules.teams][0]}, ${TEAMS[room.rules.teams][1]}. Undo is ${room.rules.undo ? "allowed" : "off"}.</p>
    ${joined ? nameForm(me) : `<button type="button" id="join">Join this race</button>`}
    ${isHost ? `<button type="button" id="start" ${room.members.length >= 2 ? "" : "disabled"}>Start the race</button>
      <button type="button" id="cancel">Cancel the race</button>`
      : joined ? `<p class="hint">Waiting for the host to start.</p><button type="button" id="leave">Leave</button>` : ""}</div>`;
  panel.querySelector("#copy").addEventListener("click", () => navigator.clipboard?.writeText(link));
  panel.querySelector("#join")?.addEventListener("click", () => api.join().then(onChange).catch(onError));
  panel.querySelector("#start")?.addEventListener("click", () => api.start().then(onChange).catch(onError));
  const toLobby = () => { location.href = "/lobby"; };
  panel.querySelector("#leave")?.addEventListener("click", () => api.leave().then(toLobby).catch(onError));
  panel.querySelector("#cancel")?.addEventListener("click", () => {
    if (confirm("Cancel this race for everyone in it?")) api.cancel().then(toLobby).catch(onError);
  });
  wireName(panel, onError, async () => { await api.join(); await onChange(); });
}

const CAR_COST = { light: 0, normal: 1, heavy: 2 };

/// 3.6: each of your factions spends four preparation points, secretly.
export function renderSetup(panel, room, me, names, { onError, onChange }) {
  const setup = room.setup;
  const mine = setup.entrants.filter((e) => e.owner === me.id);
  const pending = mine.filter((e) => !e.submitted);
  const select = (name, values, labels) => `<select name="${name}">${values.map((v, i) =>
    `<option value="${v}" ${i === 1 ? "selected" : ""}>${labels[i]}</option>`).join("")}</select>`;
  const forms = pending.map((e) => `<form class="prep faction-${e.faction}" data-faction="${e.faction}">
      <h3><span class="swatch"></span>Lane ${e.lane}</h3>
      <label>Driver ${select("driver", [0, 1, 2], ["+0", "+1", "+2"])}</label>
      <label>Car ${select("car", ["light", "normal", "heavy"], ["Light (0)", "Normal (1)", "Heavy (2)"])}</label>
      <label>Team speed ${select("teamSpeed", [0, 1, 2], ["0", "1", "2"])}</label>
      <label>Endurance ${select("endurance", [0, 1, 2], ["0", "1", "2"])}</label>
      <span class="points"></span> <button type="submit">Submit</button></form>`).join("");
  const others = setup.entrants.filter((e) => e.owner !== me.id);
  panel.innerHTML = `<div class="controls wide"><h2>Prepare your chariots</h2>
    <p class="hint">Spend exactly 4 points on each chariot (3.6). Others see your choices only once everyone has submitted.</p>
    <div class="setup-forms">${forms}</div>${forms ? "" : `<p>Your chariots are ready. Waiting for ${[...new Set(others.filter((e) => !e.submitted).map((e) => names[e.owner]))].join(", ")}.</p>`}
    <ul class="hint">${mine.filter((e) => e.submitted).map((e) => {
      const p = setup.yours[e.faction];
      return `<li class="faction-${e.faction}"><span class="swatch"></span>Lane ${e.lane}: driver +${p.driver}, ${p.car}, speed ${p.teamSpeed}, endurance ${p.endurance}</li>`;
    }).join("")}</ul></div>`;
  for (const form of panel.querySelectorAll("form.prep")) {
    const read = () => {
      const d = Object.fromEntries(new FormData(form));
      return { driver: Number(d.driver), car: d.car, teamSpeed: Number(d.teamSpeed), endurance: Number(d.endurance) };
    };
    const update = () => {
      const p = read();
      const spent = p.driver + CAR_COST[p.car] + p.teamSpeed + p.endurance;
      form.querySelector(".points").textContent = `${spent} of 4 points`;
      form.querySelector("button").disabled = spent !== 4;
    };
    form.addEventListener("change", update);
    update();
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      api.prepare(form.dataset.faction, read()).then(onChange).catch(onError);
    });
  }
}
