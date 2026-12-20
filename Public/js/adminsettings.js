import { api } from "./api.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

const SCOPES = {
  race: ["Each race", "The host picks in host setup; these set where it starts and how far it goes. Races already made keep theirs."],
  player: ["Each player", "Where Settings starts. A player who has chosen keeps their choice."],
  server: ["Every race, kept by the server", "A change counts at once, in races under way too."],
  browser: ["Every race, shown in the browser", "A page already open picks up a change when it is reloaded."],
};
const UNITS = { seconds: "s", minutes: "min", hours: "h", times: "×", pauses: "pauses", choice: "" };

const when = (iso) => new Date(iso).toLocaleString([], { dateStyle: "medium", timeStyle: "short" });
const named = (s, value) => s.choices.find((c) => c.value === value)?.label ?? `${value} ${UNITS[s.unit]}`;

function row(s) {
  const id = `set-${s.key}`;
  const field = s.choices.length
    ? `<select id="${id}" aria-describedby="${id}-help">${s.choices.map((c) => `<option value="${c.value}"${c.value === s.value ? " selected" : ""}>${esc(c.label)}</option>`).join("")}</select>`
    : `<input id="${id}" type="number" inputmode="decimal" min="${s.min}" max="${s.max}" step="${s.whole ? 1 : "any"}" value="${s.value}" aria-describedby="${id}-help"> ${UNITS[s.unit]}
      <span class="hint">${s.min}–${s.max}</span>`;
  const changed = s.value !== s.standard;
  return `<div class="setting" data-key="${s.key}"><label for="${id}">${esc(s.label)}<span class="help" id="${id}-help">${esc(s.help)}</span></label>
    <div class="value">${field}</div>
    <div class="state">Default ${esc(named(s, s.standard))}${s.changedAt ? `<br>Changed by ${esc(s.changedBy ?? "someone")}, ${when(s.changedAt)}` : ""}
      ${changed || s.changedAt ? `<br><button type="button" data-reset>Reset to default</button>` : ""}</div></div>`;
}

/// Returns what to run when the tab opens.
export function initAdminSettings(root, { onError }) {
  let settings = [];
  const field = (key) => root.querySelector(`#set-${key}`);
  /// null: not a number.
  const typed = (s) => {
    const raw = field(s.key).value;
    return s.choices.length ? raw : raw.trim() === "" ? null : Number(raw);
  };
  const dirty = () => settings.filter((s) => field(s.key) && typed(s) !== s.value);

  const mark = () => {
    const changed = dirty();
    for (const s of settings) field(s.key)?.closest(".setting").classList.toggle("dirty", changed.includes(s));
    const bar = root.querySelector(".save-bar");
    bar.hidden = !changed.length;
    bar.querySelector("span").textContent = `${changed.length} unsaved change${changed.length === 1 ? "" : "s"}`;
  };

  const draw = () => {
    root.innerHTML = [...new Set(settings.map((s) => s.section))].map((section) => `<h2>${esc(section)}</h2>${Object.entries(SCOPES).map(([scope, [title, what]]) => {
      const mine = settings.filter((s) => s.section === section && s.scope === scope);
      return mine.length ? `<h3>${title}</h3><p class="hint">${what}</p>${mine.map(row).join("")}` : "";
    }).join("")}`).join("") + `<div class="save-bar" hidden><span role="status"></span>
      <button type="button" data-save>Save</button><button type="button" data-discard>Discard</button><b class="error" role="alert"></b></div>`;
    mark();
  };

  /// `typing`: unsaved edits to put back, by key.
  const send = async (changes, typing = {}) => {
    try {
      settings = await api.admin.changeSettings(changes);
      onError(null);
      draw();
      for (const [key, value] of Object.entries(typing)) field(key).value = value;
      mark();
    } catch (err) {
      const bar = root.querySelector(".save-bar");
      bar.hidden = false;
      bar.querySelector(".error").textContent = err.message;
    }
  };

  root.addEventListener("input", () => { root.querySelector(".save-bar .error").textContent = ""; mark(); });
  root.addEventListener("keydown", (e) => { if (e.key === "Enter" && e.target.matches("input")) root.querySelector("[data-save]").click(); });
  root.addEventListener("click", (e) => {
    const key = e.target.closest("[data-reset]")?.closest(".setting").dataset.key;
    if (key) return send({ [key]: null }, Object.fromEntries(dirty().filter((s) => s.key !== key).map((s) => [s.key, field(s.key).value])));
    if (e.target.closest("[data-discard]")) return draw();
    if (!e.target.closest("[data-save]")) return;
    const changed = dirty(), blank = changed.find((s) => typed(s) === null);
    if (blank) { root.querySelector(".save-bar .error").textContent = `${blank.label} needs a number`; return; }
    if (changed.length) send(Object.fromEntries(changed.map((s) => [s.key, typed(s)])));
  });
  addEventListener("beforeunload", (e) => { if (settings.length && dirty().length) e.preventDefault(); });

  return async () => {
    if (settings.length && dirty().length) return;
    try {
      settings = await api.admin.settings();
      draw();
    } catch (err) { onError(err); }
  };
}
