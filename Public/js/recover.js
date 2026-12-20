import { api } from "./api.js";
import { renderLogins } from "./account.js";
import { esc } from "./lobby.js";

const box = document.getElementById("recover");
const claimed = (me) => me.google || me.apple || me.passkeys > 0;
const contact = `<a href="/colophon#code">Get in touch</a>`;

function showError(err) {
  const line = box.querySelector(".error") ?? box.appendChild(Object.assign(document.createElement("p"), { className: "error" }));
  line.setAttribute("role", "alert");
  line.textContent = err.message;
}

const explain = (why) => { box.innerHTML = `<h2>This link doesn't work</h2><p>${esc(why)}</p><p>${contact} if you need a new one.</p>`; };

function addLogin(me) {
  box.innerHTML = `<h2>You're signed in as ${esc(me.name)}</h2>
    <p><b>Add a passkey now</b>, or another login, so you can get back in next time. Your recovery link is used up.</p>
    <div class="logins"></div><p><a class="button" href="/lobby">Go to the lobby</a></p>`;
  renderLogins(box.querySelector(".logins"), me, { onError: showError });
}

async function start() {
  const token = location.hash.slice(1), me = await api.me();
  if (!token) return claimed(me) ? addLogin(me) : explain("The address is missing its last part. Open the whole link you were sent.");
  let player;
  try { player = await api.checkRecovery(token); } catch (err) {
    if (err.status === 410) return explain(err.message);
    throw err;
  }
  const other = claimed(me) && me.id !== player.id;
  box.innerHTML = `<h2>Sign in as ${esc(player.name)}</h2>
    <p>This recovery link works once. Use it in the browser you play in.</p>
    ${other ? `<p>This browser is signed in as ${esc(me.name)} now. It will switch to ${esc(player.name)}.</p>` : ""}
    <p><button type="button" class="primary">Sign in as ${esc(player.name)}</button></p>`;
  const button = box.querySelector("button");
  button.addEventListener("click", async () => {
    button.disabled = true;
    try {
      const signedIn = await api.recover(token);
      history.replaceState(null, "", "/recover");
      addLogin(signedIn);
    } catch (err) {
      if (err.status === 410) return explain(err.message);
      button.disabled = false;
      showError(err);
    }
  });
}

addEventListener("hashchange", () => location.reload());
start().catch(showError);
