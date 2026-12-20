import { api } from "./api.js";
import { esc, since } from "./adminformat.js";

const $ = (id) => document.getElementById(id);
const when = (iso) => new Date(iso).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" });

/// The Log tab: what admins did, from the database. Returns what draws it.
export function initAdminLog({ onError }) {
  const rows = $("log-rows"), group = $("log-group"), more = $("log-more"), only = $("log-player");
  let player = null, next = null, asked = 0;

  function line(a) {
    const race = a.race ? ` <a href="/r/${esc(a.race)}">${esc(a.race)}</a>` : "";
    const did = a.race ? esc(a.did.replace(new RegExp(` ${a.race}$`), "")) + race : esc(a.did);
    return `<tr><td title="${esc(when(a.at))}">${when(a.at)} <span class="hint">${since(a.at)}</span></td>
      <td title="${esc(a.byID)}">${esc(a.by)}</td><td${a.targetID ? ` title="Player ${esc(a.targetID)}"` : ""}>${did}</td></tr>`;
  }

  async function draw({ older = false } = {}) {
    const ask = ++asked, query = {};
    if (group.value) query.group = group.value;
    if (player) query.player = player.id;
    if (older && next) query.before = next;
    try {
      const page = await api.admin.actions(query);
      if (ask !== asked) return;
      onError(null);
      const html = page.actions.map(line).join("");
      if (older) rows.insertAdjacentHTML("beforeend", html);
      else rows.innerHTML = html || `<tr><td colspan="3" class="hint">Nothing yet.</td></tr>`;
      next = page.next;
      more.hidden = !next;
    } catch (err) { onError(err); }
  }

  function showPlayer() {
    only.hidden = !player;
    only.innerHTML = player ? `Only actions by or on <b>${esc(player.name)}</b>. <button type="button" class="link" id="log-all">Show everyone</button>` : "";
  }

  group.addEventListener("change", () => draw());
  more.addEventListener("click", () => draw({ older: true }));
  only.addEventListener("click", (e) => {
    if (!e.target.closest("#log-all")) return;
    player = null;
    showPlayer();
    draw();
  });
  document.addEventListener("admin-log", (e) => {
    player = e.detail;
    showPlayer();
  });
  return () => draw();
}
