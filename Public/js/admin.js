import { api } from "./api.js";
import { openAccount, renderUserMenu } from "./account.js";
import { initAdminSettings } from "./adminsettings.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const $ = (id) => document.getElementById(id);
const rows = $("race-rows"), error = $("error");
const STALE_MIN = 30;

export const since = (iso) => {
  const min = Math.round((Date.now() - Date.parse(iso)) / 60000);
  return min < 1 ? "just now" : min < 60 ? `${min} min ago` : min < 2880 ? `${Math.round(min / 60)} h ago` : `${Math.round(min / 1440)} days ago`;
};

function show(err) {
  error.hidden = !err;
  error.textContent = err?.message ?? "";
}

// MARK: Tabs

const tabs = [...document.querySelectorAll("[role=tab]")];
const openers = {};

function select(tab, { focus = false } = {}) {
  for (const t of tabs) {
    const on = t === tab;
    t.setAttribute("aria-selected", String(on));
    t.tabIndex = on ? 0 : -1;
    $(t.getAttribute("aria-controls")).hidden = !on;
  }
  if (focus) tab.focus();
  history.replaceState(null, "", `#${tab.id.slice(4)}`);
  openers[tab.id]?.();
}

for (const [i, tab] of tabs.entries()) {
  tab.addEventListener("click", () => select(tab));
  tab.addEventListener("keydown", (e) => {
    const to = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: tabs.length - 1 }[e.key];
    if (to == null) return;
    e.preventDefault();
    select(tabs.at(to % tabs.length), { focus: true });
  });
}

// MARK: Races and errors

function drawErrors({ since: start, total, errors }) {
  $("error-count").textContent = total || "";
  $("errors-summary").textContent = total
    ? `${total} since the server started ${since(start)}. The same one again only raises its count.` : `None since the server started ${since(start)}.`;
  const open = new Set([...document.querySelectorAll("#errors details[open]")].map((d) => d.dataset.key));
  $("errors").innerHTML = errors.map((e) => {
    const [title, ...rest] = e.text.split("\n");
    const line = `<b>${e.count}×</b> ${esc(title)} <span class="hint">${since(e.last)}</span>`;
    return `<li>${rest.length ? `<details data-key="${e.first}"${open.has(e.first) ? " open" : ""}><summary>${line}</summary><pre>${esc(rest.join("\n"))}</pre></details>` : line}</li>`;
  }).join("");
}

async function draw() {
  try {
    const [races, problems] = await Promise.all([api.admin.races(), api.admin.errors()]);
    show(null);
    drawErrors(problems);
    rows.innerHTML = races.map(({ summary: r, waitingOn, version, updated }) => {
      const stale = r.status !== "finished" && Date.now() - Date.parse(updated) > STALE_MIN * 60000;
      return `<tr class="${stale ? "stale" : ""}"><td><a href="/r/${r.code}">${r.code}</a></td><td>${r.status}</td>
        <td>${esc(r.track)}</td><td>${r.players.map(esc).join(", ")}</td><td>${r.turn ?? ""}</td><td>${esc(waitingOn)}</td>
        <td title="version ${version}">${since(updated)}</td>
        <td>${r.status === "setup" || r.status === "racing" ? `<button type="button" data-${r.paused ? "resume" : "pause"}="${r.code}">${r.paused ? "Resume" : "Pause"}</button> ` : ""}<button type="button" class="danger" data-stop="${r.code}">End</button></td></tr>`;
    }).join("") || `<tr><td colspan="8" class="hint">No races.</td></tr>`;
  } catch (err) { show(err); }
}

rows.addEventListener("click", (e) => {
  const toggle = e.target.closest("[data-pause], [data-resume]");
  if (toggle) {
    const [action, code] = toggle.dataset.pause ? ["pause", toggle.dataset.pause] : ["resume", toggle.dataset.resume];
    return api.admin.race(code, action).then(draw).catch(show);
  }
  const code = e.target.closest("[data-stop]")?.dataset.stop;
  if (code && confirm(`End race ${code} for everyone in it? It can't be resumed.`)) api.admin.race(code, "stop").then(draw).catch(show);
});

// MARK: Users

const search = $("user-search");
let asked = 0;

async function drawUsers() {
  const ask = ++asked;
  try {
    const { users, total } = await api.admin.users(search.value.trim());
    if (ask !== asked) return;
    show(null);
    $("user-rows").innerHTML = users.map((u) => `<tr><td>${esc(u.name)}${u.you ? ' <span class="hint">(you)</span>' : ""}</td>
      <td>${u.logins.join(", ")}</td><td>${esc(u.emailDomain ?? "–")}</td>
      <td>${u.admin === "domain" ? `admin (${esc(u.emailDomain)})` : u.role}</td>
      <td>${u.admin === "domain" || u.you ? "" : `<button type="button" data-role="${u.role === "admin" ? "regular" : "admin"}" data-id="${u.id}" data-name="${esc(u.name)}">${u.role === "admin" ? "Make regular" : "Make admin"}</button>`}</td></tr>`).join("")
      || `<tr><td colspan="5" class="hint">No one by that name.</td></tr>`;
    $("user-total").textContent = total > users.length ? `Showing ${users.length} of ${total}. Search to find the rest.` : `${total} player${total === 1 ? "" : "s"}`;
  } catch (err) { show(err); }
}

let typing;
search.addEventListener("input", () => { clearTimeout(typing); typing = setTimeout(drawUsers, 250); });
$("user-rows").addEventListener("click", (e) => {
  const b = e.target.closest("[data-role]");
  if (!b) return;
  const { role, id, name } = b.dataset;
  if (!confirm(role === "admin" ? `Make ${name} an admin? They can then open this page, change every setting and make other admins.` : `Make ${name} a regular player?`)) return;
  api.admin.setRole(id, role).then(drawUsers).catch(show);
});

// MARK: Start

async function start() {
  const me = await api.me();
  renderUserMenu(document.querySelector("body > header"), me, { onError: show });
  if (!me.admin) {
    const signedIn = me.google || me.apple || me.passkeys > 0;
    $("refused-why").textContent = signedIn ? `${me.name} is a regular player. Ask an admin to change your role, or sign in with an admin's account.`
      : "Sign in with an admin's account from your player menu.";
    $("refused").hidden = false;
    // Not on this click: the menu closes on any click outside it.
    $("open-account").addEventListener("click", () => setTimeout(openAccount));
    return;
  }
  $("admin").hidden = false;
  openers["tab-settings"] = initAdminSettings($("panel-settings"), { onError: show });
  openers["tab-users"] = drawUsers;
  select(tabs.find((t) => t.id === `tab-${location.hash.slice(1)}`) ?? tabs[0]);
  draw();
  setInterval(draw, 15000);
}
start().catch(show);
