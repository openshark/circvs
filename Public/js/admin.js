import { api } from "./api.js";
import { openAccount, renderUserMenu } from "./account.js";
import { initAdminSettings } from "./adminsettings.js";
import { initAdminUsers } from "./adminusers.js";
import { initAdminLog } from "./adminlog.js";
import { esc, since } from "./adminformat.js";

const $ = (id) => document.getElementById(id);
const rows = $("race-rows"), error = $("error");
const STALE_MIN = 30;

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

const CHANNELS = { ntfy: "ntfy", discord: "Discord", slack: "Slack" };

async function drawAlerts() {
  const { channel, email } = await api.admin.alerts();
  $("alerts-status").textContent = channel
    ? `Server errors and restarts are sent to ${CHANNELS[channel] ?? channel}${email ? " and email" : ""}, at most one error alert every 10 minutes. Errors from players' browsers are not sent.`
    : "Alerts are off: set ALERT_URL on the server to get server errors and restarts sent to you.";
  $("alerts-test").hidden = !channel;
}

$("alerts-test").addEventListener("click", async (e) => {
  const button = e.currentTarget;
  button.disabled = true;
  try {
    await api.admin.testAlert();
    show(null);
    button.textContent = "Test alert sent";
  } catch (err) { show(err); } finally { button.disabled = false; }
});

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
  openers["tab-users"] = initAdminUsers({ onError: show });
  openers["tab-log"] = initAdminLog({ onError: show });
  // From a player's card: the Log tab, for that player.
  document.addEventListener("admin-log", () => select($("tab-log")));
  select(tabs.find((t) => t.id === `tab-${location.hash.slice(1)}`) ?? tabs[0]);
  draw();
  drawAlerts().catch(show);
  setInterval(draw, 15000);
}
start().catch(show);
