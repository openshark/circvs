import { api } from "./api.js";
import { esc, since } from "./adminformat.js";

const $ = (id) => document.getElementById(id);
const day = (iso) => (iso ? new Date(iso).toLocaleDateString(undefined, { dateStyle: "medium" }) : "–");

/// The Users tab. Returns what draws it.
export function initAdminUsers({ onError }) {
  const search = $("user-search"), kind = $("user-kind"), rows = $("user-rows");
  let page = 1, asked = 0, typing;

  async function draw() {
    const ask = ++asked;
    try {
      const [found, actions] = await Promise.all([api.admin.users({ name: search.value.trim(), kind: kind.value, page }), api.admin.actions()]);
      if (ask !== asked) return;
      onError(null);
      if (page > found.pages) { page = found.pages; return draw(); }
      rows.innerHTML = found.users.map((u) => `<tr><td>${esc(u.name)}${u.you ? ' <span class="hint">(you)</span>' : ""}</td>
        <td>${u.logins.join(", ") || "Guest"}</td><td>${esc(u.emailDomain ?? "–")}</td><td>${u.role}</td><td>${day(u.created)}</td>
        <td><button type="button" data-id="${u.id}" aria-label="Manage ${esc(u.name)}">Manage</button></td></tr>`).join("")
        || `<tr><td colspan="6" class="hint">No one found.</td></tr>`;
      $("user-total").textContent = `${found.total} player${found.total === 1 ? "" : "s"}${found.pages > 1 ? `, page ${found.page} of ${found.pages}` : ""}`;
      $("user-prev").hidden = $("user-next").hidden = found.pages < 2;
      $("user-prev").disabled = page <= 1;
      $("user-next").disabled = page >= found.pages;
      $("admin-actions").innerHTML = actions.map((a) => `<li title="${esc(a.did)}">${esc(a.admin)} ${esc(a.did.replace(/ \([0-9A-F-]{36}\)/g, ""))} <span class="hint">${since(a.at)}</span></li>`).join("")
        || `<li class="hint">None since the server started.</li>`;
    } catch (err) { onError(err); }
  }

  const restart = () => { page = 1; draw(); };
  search.addEventListener("input", () => { clearTimeout(typing); typing = setTimeout(restart, 250); });
  kind.addEventListener("change", restart);
  $("user-prev").addEventListener("click", () => { page -= 1; draw(); });
  $("user-next").addEventListener("click", () => { page += 1; draw(); });
  rows.addEventListener("click", async (e) => {
    const id = e.target.closest("[data-id]")?.dataset.id;
    if (!id) return;
    try { manage(await api.admin.user(id), draw); } catch (err) { onError(err); }
  });
  return draw;
}

function manage(details, onChange) {
  const dialog = document.createElement("dialog");
  dialog.className = "user-card admin";
  dialog.setAttribute("aria-labelledby", "user-card-name");
  let busy = false, madeLink = null;

  function draw() {
    const { user: u, logins, devices, lastSignIn, races, seasons, stables, recovery } = details;
    const guest = !logins.length;
    const facts = [
      ["Role", u.role],
      ["Joined", day(u.created)],
      ["Signed in", devices ? `on ${devices} device${devices === 1 ? "" : "s"}, last ${since(lastSignIn)}` : "nowhere"],
      ["Races", races.map((code) => `<a href="/r/${code}">${code}</a>`).join(", ") || "none now"],
      ["Seasons", seasons.map(esc).join(", ") || "none now"],
      ["Stables", stables],
    ];
    dialog.innerHTML = `<header><h2 id="user-card-name">${esc(u.name)}${u.you ? ' <span class="hint">(you)</span>' : ""}</h2>
        <button type="button" data-do="close">Close</button></header>
      <p class="error" role="alert" hidden></p>
      <dl>${facts.map(([name, value]) => `<div><dt>${name}</dt><dd>${value}</dd></div>`).join("")}</dl>
      <h3>Logins</h3>
      ${guest ? `<p class="hint">None: a guest, known only by their browser's cookie.</p>` : `<ul class="logins">${logins.map((l) => `<li><span>${l.kind}${l.emailDomain ? ` (${esc(l.emailDomain)})` : ""}
        <span class="hint">added ${day(l.added)}${l.lastUsed ? `, used ${since(l.lastUsed)}` : ""}</span></span>
        ${logins.length > 1 ? `<button type="button" data-do="login" data-login="${esc(l.id)}" data-kind="${l.kind}">Remove</button>` : ""}</li>`).join("")}</ul>`}
      <h3>Name</h3>
      <form data-form="rename"><input name="name" value="${esc(u.name)}" maxlength="24" required autocomplete="off" aria-label="New name"> <button type="submit">Rename</button></form>
      <p class="hint">Finished races keep the old name.</p>
      <h3>Access</h3>
      <p class="actions">${guest || u.you ? "" : `<button type="button" data-do="role">${u.role === "admin" ? "Make regular" : "Make admin"}</button>`}
        ${guest ? "" : `<button type="button" data-do="signout"${devices ? "" : " disabled"}>Sign out everywhere</button>`}</p>
      ${guest ? `<p class="hint">A guest can't be an admin, and signing one out would lose the player for good.</p>` : ""}
      ${guest || u.you ? "" : `<h3>Recovery link</h3>
      <p class="hint">For a player who lost their login. It signs one browser in as ${esc(u.name)}, once. Make sure it's really them, then send it to them privately; circvs doesn't send it.</p>
      ${madeLink ? `<div class="made"><input readonly value="${esc(madeLink)}" aria-label="Recovery link"> <button type="button" data-do="copy">Copy</button></div>
        <p class="hint" role="status">Copy it now: it isn't shown again.</p>` : ""}
      ${recovery ? `<p>${madeLink ? "It" : "A link is open and"} works until ${new Date(recovery.expires).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" })}${recovery.removePasskeys ? ", and removes their old passkeys" : ""}.
        <button type="button" data-do="cancel-link">Cancel link</button></p>` : ""}
      <form data-form="recovery"><label class="check"><input type="checkbox" name="passkeys"> Remove their old passkeys once they add a new login</label>
        <button type="submit">${recovery ? "Make a new link" : "Make a recovery link"}</button></form>
      ${recovery ? `<p class="hint">A new link cancels this one.</p>` : ""}`}
      ${u.you ? "" : `<h3>Delete</h3>
      <p class="hint">Removes their name, logins, logo and stables for good, and takes them out of seasons still running. Races they finished stay, as “Deleted player”.</p>
      <form data-form="delete"><label>Type <b>${esc(u.name)}</b> to confirm <input name="name" required autocomplete="off"></label>
        <button type="submit" class="danger" disabled>Delete player</button></form>`}`;
  }

  async function act(change) {
    if (busy) return;
    busy = true;
    const error = dialog.querySelector(".error");
    error.hidden = true;
    try {
      const after = await change();
      onChange();
      if (!after?.user) return dialog.close();
      details = after;
      draw();
    } catch (err) {
      error.textContent = err.message;
      error.hidden = false;
      error.scrollIntoView({ block: "nearest" });
    } finally { busy = false; }
  }

  dialog.addEventListener("click", (e) => {
    const button = e.target.closest("[data-do]"), { user: u } = details;
    if (e.target === dialog || button?.dataset.do === "close") return dialog.close();
    if (button?.dataset.do === "role") {
      const role = u.role === "admin" ? "regular" : "admin";
      if (confirm(role === "admin" ? `Make ${u.name} an admin? They can then open this page, change every setting, and manage or delete players.` : `Make ${u.name} a regular player?`)) act(() => api.admin.setRole(u.id, role));
    } else if (button?.dataset.do === "signout") {
      if (confirm(u.you ? "Sign yourself out on every device, this one too?" : `Sign ${u.name} out on every device? Their account and everything in it stays.`)) {
        act(async () => {
          const after = await api.admin.signOutUser(u.id);
          if (u.you) location.reload();
          return after;
        });
      }
    } else if (button?.dataset.do === "copy") {
      const field = button.parentElement.querySelector("input");
      field.select();
      navigator.clipboard?.writeText(field.value).then(() => { button.textContent = "Copied"; }, () => {});
    } else if (button?.dataset.do === "cancel-link") {
      act(async () => {
        const after = await api.admin.cancelRecoveryLink(u.id);
        madeLink = null;
        return after;
      });
    } else if (button?.dataset.do === "login") {
      const { login, kind } = button.dataset;
      if (confirm(`Remove this ${kind} login from ${u.name}? They can't sign in with it again. Devices already signed in stay signed in.`)) act(() => api.admin.removeLogin(u.id, login));
    }
  });
  dialog.addEventListener("input", (e) => {
    const form = e.target.closest("[data-form=delete]");
    if (form) form.querySelector("button").disabled = form.elements.name.value.trim() !== details.user.name;
  });
  dialog.addEventListener("submit", (e) => {
    e.preventDefault();
    const { form } = e.target.dataset, name = e.target.elements.name?.value, { id } = details.user;
    if (form === "recovery") {
      const passkeys = e.target.elements.passkeys.checked;
      return act(async () => {
        const made = await api.admin.makeRecoveryLink(id, passkeys);
        madeLink = `${location.origin}/recover#${made.token}`;
        return made.details;
      });
    }
    if (form === "rename") act(() => api.admin.renameUser(id, name));
    else act(() => api.admin.deleteUser(id, name));
  });
  dialog.addEventListener("close", () => dialog.remove());
  draw();
  document.body.append(dialog);
  dialog.showModal();
}
