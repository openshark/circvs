async function call(method, url, body) {
  const res = await fetch(url, {
    method,
    headers: body ? { "Content-Type": "application/json" } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(data.reason ?? `HTTP ${res.status}`), { status: res.status });
  return data;
}

/// Race actions go to the hot-seat demo or to an online room; both take the same requests.
let base = "/api/demo/race";

export const api = {
  useRoom: (code) => { base = `/api/rooms/${code}`; },
  track: (id) => call("GET", `/api/tracks/${id}`),
  tracks: () => call("GET", "/api/tracks"),
  me: () => call("GET", "/api/me"),
  rename: (name) => call("PATCH", "/api/me", { name }),
  stats: () => call("GET", "/api/me/stats"),
  passkeyOptions: () => call("POST", "/api/passkeys/register", {}),
  addPasskey: (credential) => call("POST", "/api/passkeys/register/finish", credential),
  signInOptions: () => call("POST", "/api/passkeys/signin", {}),
  signIn: (credential) => call("POST", "/api/passkeys/signin/finish", credential),
  google: (credential) => call("POST", "/api/google", { credential }),
  signOut: () => call("POST", "/api/signout", {}),
  createRoom: ({ seats, track, ruleset, undo, teams, optionals, walkAway, fillLanes, turnTimer, byTheBook, roundPause }) => call("POST", "/api/rooms", { seats, track, ruleset, undo, teams, optionals, walkAway, fillLanes, turnTimer, byTheBook, roundPause }),
  room: (since) => call("GET", since == null ? base : `${base}?since=${since}`),
  lobby: () => call("GET", "/api/lobby"),
  join: () => call("POST", `${base}/join`, {}),
  leave: () => call("POST", `${base}/leave`, {}),
  cancel: () => call("POST", `${base}/cancel`, {}),
  addBot: (kind) => call("POST", `${base}/bots`, { kind }),
  removeBot: (id) => call("POST", `${base}/bots/remove`, { id }),
  handOver: (player) => call("POST", `${base}/handover`, { player }),
  onTimeout: (kind) => call("POST", `${base}/timeout`, { kind }),
  back: () => call("POST", `${base}/back`, {}),
  stopRace: (code) => call("POST", `/api/rooms/${code}/stop`, {}),
  start: () => call("POST", `${base}/start`, {}),
  rematch: () => call("POST", `${base}/rematch`, {}),
  prepare: (faction, preparation) => call("POST", `${base}/prepare`, { faction, preparation }),
  race: () => call("GET", base),
  newRace: () => call("POST", `${base}${location.search.includes("track=") ? `?track=${new URLSearchParams(location.search).get("track")}` : ""}`),
  orders: (speeds, strain = []) => call("POST", `${base}/orders`, { speeds, strain }),
  begin: (strain, boost = false) => call("POST", `${base}/begin`, { strain, boost }),
  weapon: (weapon, defender, target) => call("POST", `${base}/weapon`, { weapon, defender, target }),
  attack: (defender, kind, target, approach) => call("POST", `${base}/attack`, { defender, kind, target, approach }),
  defend: (defence, horse, rearDamage) => call("POST", `${base}/defend`, { defence, horse, rearDamage }),
  preview: (path) => call("POST", `${base}/preview`, { path }),
  route: (path, to) => call("POST", `${base}/route`, { path, to }),
  commit: (path) => call("POST", `${base}/commit`, { path }),
  undoCommit: () => call("POST", `${base}/undo`, {}),
  enterStable: (entries) => call("POST", `${base}/entry`, { entries }),
  bet: (bets, plot) => call("POST", `${base}/bets`, plot ? { bets, plot } : { bets }),
  revealBribe: () => call("POST", `${base}/bribe`, {}),
  offerSideBet: (offer) => call("POST", `${base}/sidebets`, offer),
  sideBet: (id, action) => call("POST", `${base}/sidebets/${id}/${action}`, {}),
  stable: (season) => call("GET", `/api/stable${season ? `?season=${season}` : ""}`),
  rebuildStable: (season, name, builds) => call("PUT", `/api/stable${season ? `?season=${season}` : ""}`, { name, builds }),
  train: (entry, target, horse) => call("POST", `/api/stable/entries/${entry}/train`, { target, horse }),
  buy: (entry, item, extra = {}) => call("POST", `/api/stable/entries/${entry}/buy`, { item, ...extra }),
  seasons: () => call("GET", "/api/seasons"),
  season: (id) => call("GET", `/api/seasons/${id}`),
  seasonLedger: (id) => call("GET", `/api/seasons/${id}/ledger`),
  createSeason: (name, races) => call("POST", "/api/seasons", { name, races }),
  joinSeason: (id, bettor = false) => call("POST", `/api/seasons/${id}/join`, { bettor }),
  nextSeasonRace: (id) => call("POST", `/api/seasons/${id}/next`, {}),
};
