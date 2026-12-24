const MAX_WAIT = 5;

/// Why the server closed a live socket: too many open from this network. Worth a longer wait than a dropped line.
export const SOCKETS_FULL = 1013;
export const socketRetry = (e) => (e.code === SOCKETS_FULL ? 30000 : 2000);
export const socketsFull = () => Object.assign(new Error("Too many circvs pages are open on your network. Close some; this one will catch up by itself."), { status: 429 });

async function call(method, url, body, again = true) {
  const res = await fetch(url, {
    method,
    headers: body ? { "Content-Type": "application/json" } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  const wait = Number(res.headers.get("Retry-After"));
  if (res.status === 429 && method === "GET" && again && wait <= MAX_WAIT) {
    await new Promise((done) => setTimeout(done, wait * 1000));
    return call(method, url, body, false);
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(data.reason ?? `HTTP ${res.status}`), { status: res.status });
  return data;
}

export const inviteInLink = () => new URLSearchParams(location.search).get("invite");

/// Race actions go to the hot-seat demo or to an online room; both take the same requests.
let base = "/api/demo/race";

export const api = {
  useRoom: (code) => { base = `/api/rooms/${code}`; },
  track: (id) => call("GET", `/api/tracks/${id}`),
  version: () => call("GET", "/api/version"),
  tracks: () => call("GET", "/api/tracks"),
  me: () => call("GET", "/api/me"),
  rename: (name) => call("PATCH", "/api/me", { name }),
  setDefaultTheme: (theme) => call("PUT", "/api/me/theme", { theme }),
  setDefaultChariotName: (name) => call("PUT", "/api/me/chariot-name", { name }),
  /// The name goes first: the server may refuse it, and then neither changes.
  setDefaults: async (theme, name) => { await api.setDefaultChariotName(name); return api.setDefaultTheme(theme); },
  logo: (of) => call("GET", `/api/logo?${of}`),
  setLogo: (of, body) => call("PUT", `/api/logo?${of}`, body),
  clearLogo: (of) => call("DELETE", `/api/logo?${of}`),
  stats: () => call("GET", "/api/me/stats"),
  admin: {
    races: () => call("GET", "/api/admin/races"),
    errors: () => call("GET", "/api/admin/errors"),
    alerts: () => call("GET", "/api/admin/alerts"),
    testAlert: () => call("POST", "/api/admin/alerts/test", {}),
    race: (code, action) => call("POST", `/api/admin/races/${code}/${action}`),
    settings: () => call("GET", "/api/admin/settings"),
    changeSettings: (changes) => call("PUT", "/api/admin/settings", { changes }),
    actions: (query = {}) => call("GET", `/api/admin/actions?${new URLSearchParams(query)}`),
    users: (query) => call("GET", `/api/admin/users?${new URLSearchParams(query)}`),
    user: (id) => call("GET", `/api/admin/users/${id}`),
    setRole: (id, role) => call("PUT", `/api/admin/users/${id}/role`, { role }),
    renameUser: (id, name) => call("PUT", `/api/admin/users/${id}/name`, { name }),
    signOutUser: (id) => call("POST", `/api/admin/users/${id}/signout`, {}),
    makeRecoveryLink: (id, removePasskeys) => call("POST", `/api/admin/users/${id}/recovery`, { removePasskeys }),
    cancelRecoveryLink: (id) => call("DELETE", `/api/admin/users/${id}/recovery`),
    removeLogin: (id, login) => call("DELETE", `/api/admin/users/${id}/logins/${encodeURIComponent(login)}`),
    deleteUser: (id, name) => call("DELETE", `/api/admin/users/${id}`, { name }),
  },
  history: () => call("GET", "/api/me/history"),
  leaderboard: (build) => call("GET", `/api/leaderboard${build ? `?build=${encodeURIComponent(build)}` : ""}`),
  passkeyOptions: () => call("POST", "/api/passkeys/register", {}),
  addPasskey: (credential) => call("POST", "/api/passkeys/register/finish", credential),
  signInOptions: () => call("POST", "/api/passkeys/signin", {}),
  signIn: (credential) => call("POST", "/api/passkeys/signin/finish", credential),
  google: (credential) => call("POST", "/api/google", { credential }),
  deletePlayer: () => call("DELETE", "/api/me"),
  checkRecovery: (token) => call("POST", "/api/recover/check", { token }),
  recover: (token) => call("POST", "/api/recover", { token }),
  signOut: () => call("POST", "/api/signout", {}),
  createRoom: ({ seats, track, ruleset, undo, teams, optionals, walkAway, fillLanes, turnTimer, byTheBook, roundPause, quick, isPrivate }) => call("POST", "/api/rooms", { seats, track, ruleset, undo, teams, optionals, walkAway, fillLanes, turnTimer, byTheBook, roundPause, quick, isPrivate }),
  firstRace: () => call("POST", "/api/rooms", { firstRace: true }),
  room: (since) => call("GET", since == null ? base : `${base}?since=${since}`),
  lobby: () => call("GET", "/api/lobby"),
  // A private race's invite link carries its token as ?invite=.
  join: () => call("POST", `${base}/join`, { invite: inviteInLink() ?? undefined }),
  resetInvite: () => call("POST", `${base}/invite/reset`, {}),
  removePlayer: (player) => call("POST", `${base}/remove`, { player }),
  setTheme: (theme) => call("POST", `${base}/theme`, { theme }),
  leave: () => call("POST", `${base}/leave`, {}),
  cancel: () => call("POST", `${base}/cancel`, {}),
  addBot: (kind) => call("POST", `${base}/bots`, { kind }),
  removeBot: (id) => call("POST", `${base}/bots/remove`, { id }),
  handOver: (player) => call("POST", `${base}/handover`, { player }),
  onTimeout: (kind) => call("POST", `${base}/timeout`, { kind }),
  away: (kind) => call("POST", `${base}/away`, { kind }),
  back: () => call("POST", `${base}/back`, {}),
  ready: (key) => call("POST", `${base}/ready`, { key }),
  pause: () => call("POST", `${base}/pause`, {}),
  nextTurn: (turn, finish) => call("POST", `${base}/next`, { turn, finish }),
  mulligan: (step) => call("POST", `${base}/mulligan`, { step }),
  resume: () => call("POST", `${base}/resume`, {}),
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
  defend: (defence, horse, rearDamage, side) => call("POST", `${base}/defend`, { defence, horse, rearDamage, side }),
  swerve: (faction, pick) => call("POST", `${base}/swerve`, { faction, pick }),
  cutLoose: (faction, cut) => call("POST", `${base}/cutloose`, { faction, cut }),
  foot: (faction, path) => call("POST", `${base}/foot`, { faction, path }),
  footOptions: (faction, path) => call("POST", `${base}/foot/options`, { faction, path }),
  preview: (path) => call("POST", `${base}/preview`, { path }),
  route: (path, to) => call("POST", `${base}/route`, { path, to }),
  reach: (path) => call("POST", `${base}/reach`, { path }),
  commit: (path) => call("POST", `${base}/commit`, { path }),
  undoCommit: () => call("POST", `${base}/undo`, {}),
  enterStable: (entries) => call("POST", `${base}/entry`, { entries }),
  bet: (bets, plot) => call("POST", `${base}/bets`, plot ? { bets, plot } : { bets }),
  revealBribe: () => call("POST", `${base}/bribe`, {}),
  offerSideBet: (offer) => call("POST", `${base}/sidebets`, offer),
  sideBet: (id, action) => call("POST", `${base}/sidebets/${id}/${action}`, {}),
  stable: (season) => call("GET", `/api/stable${season ? `?season=${season}` : ""}`),
  rebuildStable: (season, name, builds, theme) => call("PUT", `/api/stable${season ? `?season=${season}` : ""}`, { name, builds, theme: theme ?? "none" }),
  train: (entry, target, horse) => call("POST", `/api/stable/entries/${entry}/train`, { target, horse }),
  arrangeHorses: (entry, order) => call("POST", `/api/stable/entries/${entry}/arrange`, { order }),
  sell: (entry) => call("POST", `/api/stable/entries/${entry}/sell`, {}),
  buy: (entry, item, extra = {}) => call("POST", `/api/stable/entries/${entry}/buy`, { item, ...extra }),
  seasons: () => call("GET", "/api/seasons"),
  season: (id) => call("GET", `/api/seasons/${id}`),
  seasonLedger: (id) => call("GET", `/api/seasons/${id}/ledger`),
  loans: (id) => call("GET", `/api/seasons/${id}/loans`),
  offerLoan: (id, offer) => call("POST", `/api/seasons/${id}/loans`, offer),
  loanAction: (id, loan, action) => call("POST", `/api/seasons/${id}/loans/${loan}/${action}`, {}),
  createSeason: (name, races, bots, isPrivate = false) => call("POST", "/api/seasons", { name, races, bots, isPrivate }),
  joinSeason: (id, bettor = false) => call("POST", `/api/seasons/${id}/join`, { bettor, invite: inviteInLink() ?? undefined }),
  resetSeasonInvite: (id) => call("POST", `/api/seasons/${id}/invite/reset`, {}),
  removeSeasonEntrant: (id, player) => call("POST", `/api/seasons/${id}/remove`, { player }),
  handOverSeason: (id, to) => call("POST", `/api/seasons/${id}/host`, { to }),
  nextSeasonRace: (id) => call("POST", `/api/seasons/${id}/next`, {}),
};
