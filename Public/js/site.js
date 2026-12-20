/// Timings an admin can change (GET /api/settings). The fallbacks are for a page that can't reach the server;
/// a test keeps them equal to `Setting.all` in Sources/App/SiteSettings.swift.
const FALLBACK = {
  "turnTimer": 20, "turnTimerMax": 600, "bookTimer": 5, "roundPause": 10, "roundPauseMax": 60,
  "playback": "highlights", "moveDelay": 2,
  "holdLimit": 60, "betTimerTurns": 3, "betTimerMin": 60, "abandonAfter": 5, "pauseLength": 10, "pausesPerPlayer": 2, "hostGrace": 10, "firstRaceGrace": 24,
  "runawayFirst": 5, "runawayPause": 0.6, "runawayChain": 0.15, "attackHold": 1.5, "rollExtra": 0.8,
  "stepRoll": 1.3, "stepAttack": 0.9, "stepMove": 0.25, "urgentSkip": 10,
  "revealCard": 15, "winnerCard": 8, "weatherBanner": 10, "tickSeconds": 5
};

async function load() {
  try {
    const res = await fetch("/api/settings", { signal: AbortSignal.timeout(4000) });
    return res.ok ? await res.json() : {};
  } catch { return {}; }
}

/// As of when the page loaded.
export const site = { ...FALLBACK, ...await load() };

export const ms = (key) => site[key] * 1000;

/// A select's numeric options: `names` up to `most`, plus `extra` values that must be there. Off (0) always stays.
export function timeOptions(names, most, extra = []) {
  const values = [...new Set([...Object.keys(names).map(Number), most, ...extra])].filter((n) => n <= most).sort((a, b) => a - b);
  return values.map((n) => [n, names[n] ?? `${n} s`]);
}

/// Picks `value`, adding it if the list lacks it: an empty select would read as 0, which is Off.
export function pickTime(select, value, names = {}) {
  const wanted = String(value);
  if (![...select.options].some((o) => o.value === wanted)) {
    const after = [...select.options].find((o) => Number(o.value) > Number(value));
    select.add(new Option(names[value] ?? `${value} s`, wanted), after ?? null);
  }
  select.value = wanted;
}
