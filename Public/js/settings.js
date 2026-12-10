/// Display preferences, kept per browser.
const KEY = "circvs.settings";
const DEFAULTS = { expandCharts: true, showPaths: true, showClashes: true, allowUndo: true, showMarkers: false, turnAlerts: false };

let saved = {};
try { saved = JSON.parse(localStorage.getItem(KEY) ?? "{}"); } catch { saved = {}; }
export const settings = { ...DEFAULTS, ...saved };

const APPLY = {
  expandCharts: (on) => document.querySelectorAll(".result-card details.chart").forEach((d) => { d.open = on; }),
  showPaths: (on) => document.body.classList.toggle("hide-paths", !on),
  showClashes: (on) => document.body.classList.toggle("hide-clashes", !on),
  showMarkers: (on) => document.body.classList.toggle("show-markers", on),
  turnAlerts: (on) => { if (on && "Notification" in window && Notification.permission === "default") Notification.requestPermission(); },
};

export function initSettings(root) {
  for (const box of root.querySelectorAll("[data-setting]")) {
    const key = box.dataset.setting;
    box.checked = settings[key];
    box.addEventListener("change", () => {
      settings[key] = box.checked;
      localStorage.setItem(KEY, JSON.stringify(settings));
      APPLY[key]?.(box.checked);
    });
  }
  for (const [key, apply] of Object.entries(APPLY)) if (key !== "expandCharts" && key !== "turnAlerts") apply(settings[key]);
}
