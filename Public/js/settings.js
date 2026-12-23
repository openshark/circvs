import { site, pickTime } from "./site.js";

/// Display preferences, kept per browser.
const KEY = "circvs.settings";
const DEFAULTS = {
  expandCharts: true, showPaths: true, showClashes: true, allowUndo: true, showReach: true, showMarkers: false, turnHalo: true, zoomAttacks: true, turnAlerts: false,
  winnerScene: true, buildReveal: true, showdownScene: true,
  sound: false, volume: "60",
  diceStyle: "bone", arenaLook: "real", counterStyle: "figures", diceMotion: "cube", motion: "auto", onTimeout: "book", playback: site.playback, moveDelay: String(site.moveDelay),
};

/// Only what this player has changed, so a new default reaches everyone else.
let saved = {};
try { saved = JSON.parse(localStorage.getItem(KEY) ?? "{}"); } catch { saved = {}; }
export const settings = { ...DEFAULTS, ...saved };

const reduced = matchMedia("(prefers-reduced-motion: reduce)");
/// Low or High overrides the system preference; "auto" follows it.
export const lowMotion = () => settings.motion === "low" || (settings.motion === "auto" && reduced.matches);

const applyMotion = () => document.body.classList.toggle("motion-low", lowMotion());

const APPLY = {
  expandCharts: (on) => document.querySelectorAll(".result-card details.chart").forEach((d) => { d.open = on; }),
  showPaths: (on) => document.body.classList.toggle("hide-paths", !on),
  showClashes: (on) => document.body.classList.toggle("hide-clashes", !on),
  showMarkers: (on) => document.body.classList.toggle("show-markers", on),
  turnHalo: (on) => document.body.classList.toggle("hide-turn-halo", !on),
  turnAlerts: (on) => { if (on && "Notification" in window && Notification.permission === "default") Notification.requestPermission(); },
  diceStyle: (style) => {
    document.body.classList.remove("dice-bone", "dice-enamel", "dice-bronze");
    document.body.classList.add(`dice-${style}`);
  },
  arenaLook: (theme) => {
    document.body.classList.remove("arena-sand", "arena-evening", "arena-real");
    document.body.classList.add(`arena-${theme}`);
    document.dispatchEvent(new Event("arenatheme"));
  },
  counterStyle: () => document.dispatchEvent(new Event("counterstyle")),
  motion: applyMotion,
  sound: () => document.dispatchEvent(new Event("soundchange")),
  volume: () => document.dispatchEvent(new Event("soundchange")),
  onTimeout: () => document.dispatchEvent(new Event("ontimeout")),
  showReach: () => document.dispatchEvent(new Event("reachchange")),
};

const keep = (key, value) => {
  settings[key] = saved[key] = value;
  localStorage.setItem(KEY, JSON.stringify(saved));
};

/// For settings changed outside the menu, such as R for the reachability map.
export function saveSetting(key, value) {
  keep(key, value);
  for (const box of document.querySelectorAll(`[data-setting="${key}"]`)) box[box.type === "checkbox" ? "checked" : "value"] = value;
  APPLY[key]?.(value);
}

export function initSettings(root) {
  const auto = root.querySelector('[data-setting="motion"] option[value="auto"]');
  const labelAuto = () => { if (auto) auto.textContent = `System (${reduced.matches ? "Low" : "High"})`; };
  reduced.addEventListener("change", () => { applyMotion(); labelAuto(); });
  labelAuto();
  for (const box of root.querySelectorAll("[data-setting]")) {
    const key = box.dataset.setting;
    const prop = box.type === "checkbox" ? "checked" : "value";
    if (key === "moveDelay") pickTime(box, settings[key]);
    else box[prop] = settings[key];
    box.addEventListener("change", () => {
      keep(key, box[prop]);
      APPLY[key]?.(box[prop]);
    });
  }
  for (const [key, apply] of Object.entries(APPLY)) if (!["expandCharts", "turnAlerts", "onTimeout", "sound", "volume", "showReach"].includes(key)) apply(settings[key]);
}
