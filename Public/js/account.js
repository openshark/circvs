import { loadThemes, themePicker, wireThemePicker } from "./themes.js";
import { api } from "./api.js";
import { esc } from "./lobby.js";
import { logo, renderLogoPicker } from "./logos.js";
import { knownIssues, otherWays, reportLink } from "./problem.js";

const bytes = (b64url) => Uint8Array.from(atob(b64url.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const b64url = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

async function addPasskey() {
  const o = await api.passkeyOptions();
  const cred = await navigator.credentials.create({ publicKey: {
    ...o, challenge: bytes(o.challenge), user: { ...o.user, id: bytes(o.user.id) } } });
  return api.addPasskey({ id: cred.id, rawId: b64url(cred.rawId), type: cred.type, response: {
    clientDataJSON: b64url(cred.response.clientDataJSON), attestationObject: b64url(cred.response.attestationObject) } });
}

async function signIn() {
  const o = await api.signInOptions();
  const cred = await navigator.credentials.get({ publicKey: { ...o, challenge: bytes(o.challenge) } });
  const r = cred.response;
  return api.signIn({ id: cred.id, rawId: b64url(cred.rawId), type: cred.type, authenticatorAttachment: cred.authenticatorAttachment ?? undefined,
    response: { clientDataJSON: b64url(r.clientDataJSON), authenticatorData: b64url(r.authenticatorData),
      signature: b64url(r.signature), userHandle: r.userHandle ? b64url(r.userHandle) : undefined } });
}

const place = (n) => n.toFixed(1).replace(/\.0$/, "");

function loadGoogle() {
  return window.google?.accounts ? Promise.resolve() : new Promise((resolve, reject) => {
    const script = Object.assign(document.createElement("script"), { src: "https://accounts.google.com/gsi/client", async: true });
    script.onload = resolve;
    script.onerror = () => reject(new Error("Couldn't load Google sign-in"));
    document.head.append(script);
  });
}

/// Apple's sign-in leaves the page, so a problem comes back in the address.
const APPLE_PROBLEMS = {
  expired: "That Apple sign-in ran out or was started in another browser. Try again.",
  "in-race": "Finish or leave your race on this device before signing in with Apple.",
  "other-account": "This player already has a different Apple account.",
  failed: "Apple sign-in didn't work. Try again.",
};

function takeProblem() {
  const url = new URL(location.href), code = url.searchParams.get("signin");
  if (!code) return null;
  url.searchParams.delete("signin");
  history.replaceState(null, "", url);
  return APPLE_PROBLEMS[code] ?? APPLE_PROBLEMS.failed;
}

const APPLE_LOGO = `<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"/></svg>`;

const listed = (names) => names.length < 3 ? names.join(" and ") : `${names.slice(0, -1).join(", ")} and ${names.at(-1)}`;

/// Logins to add, and what is there already.
export function renderLogins(el, me, { onError }) {
  const logins = [me.google ? "Google" : null, me.apple ? "Apple" : null, me.passkeys === 1 ? "a passkey" : me.passkeys > 1 ? `${me.passkeys} passkeys` : null].filter(Boolean);
  const claimed = logins.length > 0;
  const passkeys = Boolean(window.PublicKeyCredential);
  const offerGoogle = me.googleClientID && !me.google;
  const offerApple = me.appleSignIn && !me.apple;
  const external = [me.google ? "Google" : null, me.apple ? "Apple" : null].filter(Boolean);
  el.innerHTML = `<h3>${claimed ? "Logins" : "Keep this player"}</h3>
    <p class="hint">${claimed
      ? `Use ${logins.length > 2 ? "any of them" : logins.length > 1 ? "either" : "it"} to play as ${esc(me.name)} on another device.`
      : "Add a login so a cleared browser or another device still plays as you."}</p>
    <div class="stack">${offerGoogle ? `<span id="google-button"></span>` : ""}
      ${offerApple ? `<a class="apple-button" href="/api/apple/start?from=${encodeURIComponent(location.pathname + location.search)}">${APPLE_LOGO}Sign in with Apple</a>` : ""}
      ${passkeys ? `<button type="button" data-act="add">${me.passkeys ? "Add another passkey" : "Add a passkey"}</button>` : ""}</div>
`;
  const slot = el.querySelector("#google-button");
  if (slot) {
    loadGoogle().then(() => {
      window.google.accounts.id.initialize({ client_id: me.googleClientID, callback: ({ credential }) =>
        api.google(credential).then(() => location.reload()).catch(onError) });
      window.google.accounts.id.renderButton(slot, { theme: "filled_black", size: "large", text: "continue_with", width: 256 });
    }).catch(onError);
  }
  el.querySelector('[data-act="add"]')?.addEventListener("click", runner(onError)(addPasskey));
  return { claimed, passkeys, external, status: claimed ? `Signed in with ${listed(logins)}` : "Guest in this browser" };
}

const runner = (onError) => (fn) => async () => {
  try { await fn(); location.reload(); } catch (err) {
    if (err.name === "NotAllowedError" || err.name === "AbortError") return;
    onError(err);
  }
};

export function renderAccount(el, me, { onError }) {
  const { claimed, passkeys, external, status } = renderLogins(el.querySelector(".logins"), me, { onError });
  el.querySelector(".status").textContent = status;
  el.querySelector(".foot").innerHTML = claimed ? `<button type="button" class="link" data-act="signout">Sign out</button>
    ${external.length ? `<span class="hint">to switch ${external.join(" or ")} accounts</span>` : ""}`
    : passkeys ? `<span class="hint">Played here before?</span> <button type="button" class="link" data-act="signin">Sign in with a passkey</button>
      <span class="hint">Lost it? <a href="/colophon#code">Get in touch</a> for a recovery link.</span>` : "";
  // A visitor who has only looked has no player yet: the server answers for them with the all-zero ID.
  el.querySelector(".delete").innerHTML = /[1-9a-f]/i.test(me.id)
    ? `<button type="button" class="link" data-act="delete">${claimed ? "Delete my account" : "Delete this player"}</button>` : "";
  api.stats().then((s) => {
    const tile = (label, value) => `<div><dt>${label}</dt><dd>${value}</dd></div>`;
    el.querySelector(".record").innerHTML = `<h3>Record</h3>` + (s.races === 0 ? `<p class="hint">No finished races${s.uncounted ? " that count" : ""} yet.</p>`
      : `<dl class="tiles">${tile(s.races === 1 ? "Race" : "Races", s.races)}${tile(s.wins === 1 ? "Win" : "Wins", s.wins)}
        ${s.averageFinish != null ? tile("Avg finish", place(s.averageFinish)) : ""}
        ${s.favouriteTheme ? tile("Top theme", `<img class="logo" src="/api/logos/${encodeURIComponent(`theme:${s.favouriteTheme.id}`)}" alt="${esc(s.favouriteTheme.title)}" title="${esc(s.favouriteTheme.title)}">`) : ""}</dl>`);
  }).catch(onError);
  const run = runner(onError);
  el.querySelector('[data-act="signin"]')?.addEventListener("click", run(signIn));
  el.querySelector('[data-act="signout"]')?.addEventListener("click", run(async () => {
    if (!confirm("Sign out of this browser? You can sign back in later.")) throw Object.assign(new Error(), { name: "AbortError" });
    await api.signOut();
  }));
  el.querySelector('[data-act="delete"]')?.addEventListener("click", run(async () => {
    if (!confirm(`Delete ${me.name}? This can't be undone.\n\nYour name, logo, logins and stables are removed, and you leave any season still running. Finished races stay for the other players, without your name.`)) {
      throw Object.assign(new Error(), { name: "AbortError" });
    }
    await api.deletePlayer();
  }));
}

/// On narrow screens the player menu sits inside the header's collapsed Menu.
export function openAccount() {
  const menu = document.querySelector("#user-menu"), outer = document.querySelector("#menu-button");
  if (!menu) return;
  if (outer?.offsetParent && outer.getAttribute("aria-expanded") !== "true") outer.click();
  menu.open = true;
  menu.scrollIntoView({ block: "nearest" });
}

export function openDefaults() {
  openAccount();
  const defaults = document.querySelector("#user-menu .defaults-menu");
  if (!defaults) return;
  defaults.open = true;
  defaults.scrollIntoView({ block: "nearest" });
}

/// The header's player menu: name, record and logins, on every online page.
export function renderUserMenu(header, me, { onError }) {
  const menu = Object.assign(document.createElement("details"), { id: "user-menu" });
  const problem = takeProblem();
  menu.innerHTML = `<summary title="Your player">${logo(me.id)}${esc(me.name)}</summary><div class="menu">
    ${problem ? `<p class="problem" role="alert">${problem}</p>` : ""}
    <section class="who">${logo(me.id, { size: "lg" })}
      <div class="id"><strong>${esc(me.name)}</strong><span class="status hint"></span></div>
      <button type="button" class="link" data-act="rename">Rename</button></section>
    <form class="rename" hidden><input name="name" maxlength="24" value="${esc(me.name)}" autocomplete="off" aria-label="Your name">
      <button type="submit">Save</button></form>
    <section class="record"><h3>Record</h3></section>
    <section><details class="logo-menu"><summary><h3>Team logo</h3></summary>
      <p class="hint">Other players see it beside your name.</p><div class="logo-picker"></div></details></section>
    <section><details class="logo-menu defaults-menu"><summary><h3>Race defaults</h3></summary>
      <p class="hint">Your new races and stables start with these. You can change them in each one.</p>
      <form class="defaults"><div class="theme-slot"></div>
        <label>Chariot name <input name="chariotName" maxlength="24" value="${esc(me.chariotName ?? "")}" placeholder="None" autocomplete="off"></label>
        <p class="hint">For your first chariot. Any others are named from your theme.</p>
        <button type="submit">Save</button></form></details></section>
    <section class="logins"></section>
    <footer class="foot"></footer>
    <nav class="site-links">${me.admin ? `<a href="/admin">Admin</a> ` : ""}<a href="/about" target="_blank" rel="noopener">About</a> <a href="/rules" target="_blank" rel="noopener">Rules</a> <a href="/news" target="_blank" rel="noopener">News</a> <a href="/history" target="_blank" rel="noopener">Race history</a> <a href="/leaderboard" target="_blank" rel="noopener">Leaderboard</a> <a href="/privacy" target="_blank" rel="noopener">Privacy</a> <a href="/tos" target="_blank" rel="noopener">Terms</a> ${knownIssues}
      <span>${reportLink()} or ${otherWays}</span></nav>
    <p class="delete"></p></div>`;
  (header.querySelector("#tools") ?? header).append(menu);
  let drawn = false;
  menu.addEventListener("toggle", () => {
    if (!menu.open || drawn) return;
    drawn = true;
    renderAccount(menu.querySelector(".menu"), me, { onError });
  });
  if (problem) openAccount();
  const picker = menu.querySelector(".logo-picker");
  const pickLogo = () => renderLogoPicker(picker, me, { onError, onChange: () => location.reload() }).catch(onError);
  menu.querySelector(".logo-menu").addEventListener("toggle", (e) => { if (e.target.open && !picker.children.length) pickLogo(); });
  const themeSlot = menu.querySelector(".theme-slot");
  let theme = me.theme?.id ?? null;
  const drawTheme = () => {
    themeSlot.innerHTML = themePicker(theme);
    wireThemePicker(themeSlot, (id) => { theme = id; drawTheme(); });
  };
  menu.querySelector(".defaults-menu").addEventListener("toggle", async (e) => {
    if (!e.target.open || themeSlot.children.length) return;
    await loadThemes();
    drawTheme();
    e.target.scrollIntoView({ block: "nearest" });
  });
  menu.querySelector("form.defaults").addEventListener("submit", (e) => {
    e.preventDefault();
    api.setDefaults(theme, e.target.elements.chariotName.value).then(() => location.reload()).catch(onError);
  });
  const form = menu.querySelector(".rename");
  menu.querySelector('[data-act="rename"]').addEventListener("click", () => {
    form.hidden = !form.hidden;
    if (!form.hidden) form.elements.name.select();
  });
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await api.rename(String(new FormData(e.target).get("name")));
      location.reload();
    } catch (err) { onError(err); }
  });
  document.addEventListener("click", (e) => { if (menu.open && !menu.contains(e.target)) menu.open = false; });
}
