import { api } from "./api.js";
import { esc } from "./lobby.js";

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

export function renderAccount(el, me, { onError }) {
  const logins = [me.passkeys === 1 ? "a passkey" : me.passkeys > 1 ? `${me.passkeys} passkeys` : null, me.google ? "Google" : null].filter(Boolean);
  const claimed = logins.length > 0;
  const passkeys = Boolean(window.PublicKeyCredential);
  el.innerHTML = `<h3>Your record</h3><p class="stats hint">…</p>
    <p class="hint">${claimed
      ? `Signed in with ${logins.join(" and ")}. Use it to play as ${esc(me.name)} on another device.`
      : "You're playing as a guest in this browser. Add a login to keep this player if cookies are cleared, and to play on another device."}</p>
    <p class="account-actions">${me.googleClientID && !me.google ? `<span id="google-button"></span>` : ""}
      ${passkeys ? `<button type="button" data-act="add">${me.passkeys ? "Add another passkey" : "Add a passkey"}</button>
      <button type="button" data-act="signin">Sign in with a passkey</button>` : ""}
      ${claimed ? `<button type="button" data-act="signout">Sign out</button>` : ""}</p>
    ${me.googleClientID && me.google ? `<p class="hint">To use another Google account, sign out first.</p>` : ""}`;
  const slot = el.querySelector("#google-button");
  if (slot) {
    loadGoogle().then(() => {
      google.accounts.id.initialize({ client_id: me.googleClientID, callback: ({ credential }) =>
        api.google(credential).then(() => location.reload()).catch(onError) });
      google.accounts.id.renderButton(slot, { theme: "filled_black", size: "medium", text: "continue_with" });
    }).catch(onError);
  }
  api.stats().then((s) => {
    el.querySelector(".stats").textContent = s.races === 0 ? "No finished races yet."
      : [`${s.races} ${s.races === 1 ? "race" : "races"}`, `${s.wins} ${s.wins === 1 ? "win" : "wins"}`,
        s.averageFinish != null ? `average finish ${place(s.averageFinish)}` : null,
        s.favouriteFaction ? `favourite faction ${s.favouriteFaction}` : null].filter(Boolean).join(" · ");
  }).catch(onError);
  const run = (fn) => async () => {
    try { await fn(); location.reload(); } catch (err) {
      if (err.name === "NotAllowedError" || err.name === "AbortError") return;
      onError(err);
    }
  };
  el.querySelector('[data-act="add"]')?.addEventListener("click", run(addPasskey));
  el.querySelector('[data-act="signin"]')?.addEventListener("click", run(signIn));
  el.querySelector('[data-act="signout"]')?.addEventListener("click", run(async () => {
    if (!confirm("Sign out of this browser? You can sign back in later.")) throw Object.assign(new Error(), { name: "AbortError" });
    await api.signOut();
  }));
}

/// The header's player menu: name, record and logins, on every online page.
export function renderUserMenu(header, me, { onError }) {
  const menu = Object.assign(document.createElement("details"), { id: "user-menu" });
  menu.innerHTML = `<summary title="Your player">${esc(me.name)}</summary><div class="menu">
    <form class="rename"><label>Your name <input name="name" maxlength="24" value="${esc(me.name)}" autocomplete="off"></label>
      <button type="submit">Save</button></form>
    <div class="account"></div></div>`;
  header.append(menu);
  let drawn = false;
  menu.addEventListener("toggle", () => {
    if (!menu.open || drawn) return;
    drawn = true;
    renderAccount(menu.querySelector(".account"), me, { onError });
  });
  menu.querySelector(".rename").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await api.rename(String(new FormData(e.target).get("name")));
      location.reload();
    } catch (err) { onError(err); }
  });
  document.addEventListener("click", (e) => { if (menu.open && !menu.contains(e.target)) menu.open = false; });
}
