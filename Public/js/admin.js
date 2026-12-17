const KEY = "circvs.adminToken";
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const rows = document.getElementById("races");
const error = document.getElementById("error");
const STALE_MIN = 30;

const since = (iso) => {
  const min = Math.round((Date.now() - Date.parse(iso)) / 60000);
  return min < 1 ? "just now" : min < 60 ? `${min} min ago` : min < 2880 ? `${Math.round(min / 60)} h ago` : `${Math.round(min / 1440)} days ago`;
};

async function call(method, url) {
  const res = await fetch(url, { method, headers: { "X-Admin-Token": sessionStorage.getItem(KEY) ?? "" } });
  if (!res.ok) throw new Error((await res.json().catch(() => ({}))).reason ?? `HTTP ${res.status}`);
  return res.status === 204 ? null : res.json();
}

function show(err) {
  error.hidden = !err;
  error.textContent = err ? `${err.message}${err.message === "Not Found" ? " (is ADMIN_TOKEN set on the server?)" : ""}` : "";
}

function drawErrors({ since: start, total, errors }) {
  document.getElementById("errors-summary").textContent = total
    ? `${total} since the server started ${since(start)}. The same one again only raises its count.` : `None since the server started ${since(start)}.`;
  const open = new Set([...document.querySelectorAll("#errors details[open]")].map((d) => d.dataset.key));
  document.getElementById("errors").innerHTML = errors.map((e) => {
    const [title, ...rest] = e.text.split("\n");
    const line = `<b>${e.count}×</b> ${esc(title)} <span class="hint">${since(e.last)}</span>`;
    return `<li>${rest.length ? `<details data-key="${e.first}"${open.has(e.first) ? " open" : ""}><summary>${line}</summary><pre>${esc(rest.join("\n"))}</pre></details>` : line}</li>`;
  }).join("");
}

async function draw() {
  if (!sessionStorage.getItem(KEY)) return;
  try {
    const [races, problems] = await Promise.all([call("GET", "/api/admin/races"), call("GET", "/api/admin/errors")]);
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

document.getElementById("token").addEventListener("submit", (e) => {
  e.preventDefault();
  sessionStorage.setItem(KEY, String(new FormData(e.target).get("token")));
  e.target.reset();
  draw();
});
rows.addEventListener("click", (e) => {
  const toggle = e.target.closest("[data-pause], [data-resume]");
  if (toggle) {
    const [action, code] = toggle.dataset.pause ? ["pause", toggle.dataset.pause] : ["resume", toggle.dataset.resume];
    return call("POST", `/api/admin/races/${code}/${action}`).then(draw).catch(show);
  }
  const code = e.target.closest("[data-stop]")?.dataset.stop;
  if (code && confirm(`End race ${code} for everyone in it? It can't be resumed.`)) call("POST", `/api/admin/races/${code}/stop`).then(draw).catch(show);
});
draw();
setInterval(draw, 15000);
