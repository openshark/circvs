/// Tells a player in another tab that the race is waiting on them.
import { settings } from "./settings.js";

const BASE = document.title;
let last = null;

/// `need`: what the race waits on from this player ("move", "defence", "Turn Speeds"), or null.
export function announce(need, key) {
  document.title = need ? `● Your ${need} · ${BASE}` : BASE;
  if (!need || key === last) {
    if (!need) last = null;
    return;
  }
  last = key;
  if (!settings.turnAlerts || !document.hidden || !("Notification" in window) || Notification.permission !== "granted") return;
  const race = location.pathname.match(/^\/r\/([A-Za-z0-9]+)/)?.[1]?.toUpperCase();
  // One notification per race, so several races' tabs don't replace each other's.
  const note = new Notification("circvs", { body: race ? `Your ${need} in race ${race}.` : `Your ${need}.`, tag: `circvs-turn${race ? `-${race}` : ""}` });
  note.onclick = () => { window.focus(); note.close(); };
}

export function askPermission() {
  if ("Notification" in window && Notification.permission === "default") Notification.requestPermission();
}
