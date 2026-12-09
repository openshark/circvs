import { api } from "./api.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

export function renderHome(panel, me, { onError }) {
  panel.innerHTML = `<div class="controls wide home"><h2>Race online</h2>
    <form id="create"><label>Players <select name="seats">${[2, 3, 4, 5, 6, 7, 8].map((n) =>
      `<option ${n === 2 ? "selected" : ""}>${n}</option>`).join("")}</select></label>
      <button type="submit">Create a race</button></form>
    <form id="join"><label>Race code <input name="code" maxlength="6" autocomplete="off" placeholder="ABC123"></label>
      <button type="submit">Join</button></form>
    ${nameForm(me)}
    <p class="hint">Or <a href="/demo">try the hot-seat demo</a>, every faction on one screen.</p></div>`;
  panel.querySelector("#create").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const room = await api.createRoom(Number(new FormData(e.target).get("seats")));
      location.href = `/r/${room.code}`;
    } catch (err) { onError(err); }
  });
  panel.querySelector("#join").addEventListener("submit", (e) => {
    e.preventDefault();
    const code = String(new FormData(e.target).get("code")).trim().toUpperCase();
    if (code) location.href = `/r/${code}`;
  });
  wireName(panel, onError);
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
    <p class="hint">${room.members.length} of ${room.seats} players. The eight factions are shared out when the race starts (3.3, 3.4).</p>
    ${joined ? nameForm(me) : `<button type="button" id="join">Join this race</button>`}
    ${isHost ? `<button type="button" id="start" ${room.members.length >= 2 ? "" : "disabled"}>Start the race</button>`
      : joined ? `<p class="hint">Waiting for the host to start.</p>` : ""}</div>`;
  panel.querySelector("#copy").addEventListener("click", () => navigator.clipboard?.writeText(link));
  panel.querySelector("#join")?.addEventListener("click", () => api.join().then(onChange).catch(onError));
  panel.querySelector("#start")?.addEventListener("click", () => api.start().then(onChange).catch(onError));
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
