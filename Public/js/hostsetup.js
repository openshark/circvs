import { api } from "./api.js";
import { WALK_AWAY } from "./bots.js";
import { site, timeOptions, pickTime } from "./site.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const KEY = "circvs.presets";

export const TIMERS = { 0: "Off", 1800: "30 min", 600: "10 min", 300: "5 min", 120: "2 min", 45: "45 s", 30: "30 s", 20: "20 s", 15: "15 s", 10: "10 s", 5: "5 s" };
const DEFAULT_TIMER = site.turnTimer;
export const PAUSES = { 0: "Off", 5: "5 s", 10: "10 s", 20: "20 s", 30: "30 s", 60: "60 s" };
const DEFAULT_ROUND_PAUSE = site.roundPause;
const TIMER_OPTIONS = timeOptions(TIMERS, site.turnTimerMax, [site.turnTimer, site.bookTimer]);
const PAUSE_OPTIONS = timeOptions(PAUSES, site.roundPauseMax, [site.roundPause]);

export const TEAMS = {
  byTheBook: ["By the book", "every lane filled; a roll-off decides who gets extra teams"],
  oneEach: ["One team each", "one chariot per player; other lanes stay empty"],
  equal: ["Equal teams", "the same number per player; spare lanes stay empty"],
};

export const GAMES = {
  basic: ["Basic", "The core game. A chariot that flips is out; no wrecks or runaways."],
  advanced: ["Advanced", "Adds wrecks, runaways, dragged drivers and critical injuries."],
  all: ["Advanced + optional", "Advanced with the optional rules you tick: detailed chariots, weapons, weather and more."],
};

/// Rule 11 and the house options as the rulebook has them.
const BOOK = { teams: "byTheBook", undo: false, fillLanes: false, turnTimer: site.bookTimer, walkAway: "book" };

const FIELDS = [["Duel", 2], ["Club", 4], ["Full field", 8]];

// Presets live in this browser only until players have accounts.
const saved = () => { try { return JSON.parse(localStorage.getItem(KEY)) ?? []; } catch { return []; } };
const store = (list) => localStorage.setItem(KEY, JSON.stringify(list));

export const OPTIONALS = {
  horseCarcasses: ["Horse carcasses", "A dead horse cut free stays on the track, jumped like a wreck at −1"],
  criticalHorseHits: ["Critical horse hits", "A ram on the horses may add up to 3 more hits, or kill the horse on 12"],
  firstTurnAcceleration: ["First-turn acceleration", "Turn 1 loses 2 dice less the driver modifier instead of 1 die"],
  detailedSpec: ["Detailed chariots", "Buy each chariot off the 32-point Specification Chart, with whips and scythe blades, instead of the 4-point roll"],
  specialWeapons: ["Special weapons", "Dust, a throwing knife and a spear, bought with Detailed chariots; everyone can throw the small knife but then can't cut free"],
  weather: ["Weather", "Rolled before the start: rain slows teams, roughens corners and makes lane changes slide; long rain turns to mud. A banner opens a wet race, and a board on the spina shows it all race"],
  voluntaryStraining: ["Strain on the order", "Tick Strain (S) as you lock in the Turn Speed to strain that turn; no S, no voluntary strain"],
};

export const gameOf = (r) => r.ruleset !== "advanced" ? "basic"
  : (r.optionals ?? []).length ? "all" : "advanced";

/// What kind of race it is, in host setup's words: "Advanced + optional · Figure 8 · by the book".
/// Older races may lack a ruleset; they show the track alone.
export function raceKind(track, r) {
  const names = (r?.optionals ?? []).map((k) => OPTIONALS[k]?.[0]).filter(Boolean);
  const type = r?.ruleset ? GAMES[gameOf(r)][0] : null;
  return [type && names.length ? `<span title="${esc(names.join(", "))}">${type}</span>` : type,
    esc(track).replaceAll(" ", "&nbsp;"), r?.byTheBook ? "by the book" : null].filter(Boolean).join(" · ");
}

export function renderHostSetup(host, { onError }) {
  host.innerHTML = `<form id="create" class="host-setup">
    <section class="setup-block"><h3>Race type</h3>
      <div class="games" role="radiogroup" aria-label="Race type">${Object.entries(GAMES).map(([k, [name, what]]) =>
        `<label class="game"><input type="radio" name="game" value="${k}"><b>${name}</b><span>${what}</span></label>`).join("")}</div>
      <div class="optionals" role="group" aria-label="Optional rules"><p class="hint count"></p>
        ${Object.entries(OPTIONALS).map(([k, [name, what]]) => `<label title="${what}"><input type="checkbox" name="optional" value="${k}"> ${name}</label>`).join("")}
      </div>
      <label class="track">Race track <select name="track"><option value="oval">Oval</option></select></label>
      <p class="hint crossing-hint" hidden>Where the legs cross is neutral ground: a lane change there costs 1 MF, left or right. <a href="/rules/figure8" target="_blank" rel="noopener">About the Figure 8</a></p>
    </section>
    <section class="setup-block"><h3>Race options</h3>
    <label class="book-switch quick-switch"><input type="checkbox" name="quick" role="switch"><span class="switch" aria-hidden="true"></span>
      <span><b>Quick race</b><small>One team per player and bots in every other lane. No player count to set: start whenever you like. Alone against bots there's no turn timer.</small></span></label>
    <div class="players"><label class="seats">Players <select name="seats">${[2, 3, 4, 5, 6, 7, 8].map((n) => `<option>${n}</option>`).join("")}</select></label>
      <span class="chips">${FIELDS.map(([name, n]) => `<button type="button" class="chip" data-seats="${n}">${name} ${n}</button>`).join("")}</span></div>
    <label class="book-switch private-switch"><input type="checkbox" name="isPrivate" role="switch"><span class="switch" aria-hidden="true"></span>
      <span><b>Private race</b><small>Just you and your friends. Left out of the lobby; players join only with the invite link you share. Anyone with the race link can still watch.</small></span></label>
    <label class="book-switch by-book"><input type="checkbox" name="byTheBook" role="switch"><span class="switch" aria-hidden="true"></span>
      <span><b>By the book</b><small class="book-what"></small></span></label>
    </section>
    <details class="house setup-block"><summary>House options<span class="set hint"></span></summary><div class="row">
      <label class="lockable">Teams <select name="teams">${Object.entries(TEAMS).map(([k, [name, what]]) =>
        `<option value="${k}" title="${what}">${name}</option>`).join("")}</select></label>
      <label class="timer" title="Time to lock in a Turn Speed, start a move, take each step or defend; then the player's chosen behaviour decides. Off for a player alone against bots, except by the book">Turn timer <select name="turnTimer">
        ${TIMER_OPTIONS.map(([k, name]) => `<option value="${k}"${k === DEFAULT_TIMER ? " selected" : ""}>${name}</option>`).join("")}</select></label>
      <label title="Replays hold on the finished turn this long, counting down, to read the results before the next turn's Turn Speeds. Timers wait until it is over. Alone against bots, it lasts until you press Next turn">End-of-turn pause <select name="roundPause">
        ${PAUSE_OPTIONS.map(([k, name]) => `<option value="${k}"${k === DEFAULT_ROUND_PAUSE ? " selected" : ""}>${name}</option>`).join("")}</select></label>
      <label class="lockable fill-lanes" title="Each lane the teams leave empty gets a bot with its own team theme. Bots are dealt so every type races before any races twice, each with its own temper"><input type="checkbox" name="fillLanes" checked> Fill empty lanes with bots</label>
      <label class="lockable" title="Players may take back steps that only moved their own chariot, and see the reachability map of every square their move can reach. Alone against bots, undo can also take back what is final, one event at a time, with a mulligan: the race then doesn't count"><input type="checkbox" name="undo"> Allow undo and reachability map</label>
      <label class="lockable" title="For a player who leaves or stops answering. One who steps away on purpose picks their own driver">If a player leaves <select name="walkAway">${Object.entries(WALK_AWAY).map(([k, [name, what]]) =>
        `<option value="${k}" title="${what}"${k === "book" ? " hidden" : ""}>${name}</option>`).join("")}</select></label>
      <p class="hint teams-hint"></p>
      <p class="hint"><a href="/rules/controls#by-the-book" target="_blank" rel="noopener">By the book and casual, compared</a></p>
    </div></details>
    <div class="actions"><button type="submit">Host a race</button>
      <button type="button" class="save-preset">Save as preset</button></div>
    <fieldset class="presets" hidden><legend>My presets</legend><div class="preset-list"></div></fieldset></form>`;
  const form = host.querySelector("#create");
  const house = ["teams", "undo", "fillLanes", "walkAway"];
  // The host's own house options, put back when By the book is switched off.
  let own = null;
  // The host's own team share, put back when Quick race is switched off.
  let ownTeams = null;

  const houseValues = () => ({ teams: form.teams.value, undo: form.undo.checked, fillLanes: form.fillLanes.checked,
    turnTimer: Number(form.turnTimer.value), walkAway: form.walkAway.value, roundPause: Number(form.roundPause.value) });
  // A preset may hold a time from before the longest one was lowered.
  const setTimer = (seconds) => pickTime(form.turnTimer, Math.min(seconds, site.turnTimerMax), TIMERS);
  const setHouse = (h) => {
    form.teams.value = h.teams;
    form.undo.checked = h.undo;
    form.fillLanes.checked = !!h.fillLanes;
    setTimer(h.turnTimer ?? DEFAULT_TIMER);
    form.walkAway.value = h.walkAway ?? "bot";
    pickTime(form.roundPause, Math.min(h.roundPause ?? DEFAULT_ROUND_PAUSE, site.roundPauseMax), PAUSES);
  };
  const read = () => {
    const game = form.game.value;
    const h = houseValues();
    return { seats: Number(form.seats.value), track: form.track.value, ruleset: game === "basic" ? "standard" : "advanced",
      ...h, fillLanes: h.teams !== "byTheBook" && h.fillLanes, byTheBook: form.byTheBook.checked, quick: form.quick.checked, isPrivate: form.isPrivate.checked,
      optionals: game !== "all" ? [] : [...form.querySelectorAll("[name=optional]:checked")].map((b) => b.value) };
  };
  const setBook = (on) => {
    if (on && !own) { own = houseValues(); setHouse({ ...BOOK, roundPause: own.roundPause }); }
    if (!on && own) { setHouse(own); own = null; }
    form.byTheBook.checked = on;
  };
  const setQuick = (on) => {
    if (on && !ownTeams) ownTeams = { teams: form.teams.value, fillLanes: form.fillLanes.checked };
    if (!on && ownTeams) {
      if (own) Object.assign(own, ownTeams);
      const back = own ? BOOK : ownTeams;
      form.teams.value = back.teams;
      form.fillLanes.checked = back.fillLanes;
      ownTeams = null;
    }
    form.quick.checked = on;
  };
  const fill = (p) => {
    form.seats.value = String(p.seats);
    ownTeams = null;
    form.quick.checked = false;
    if ([...form.track.options].some((o) => o.value === p.track)) form.track.value = p.track;
    own = null;
    setHouse(p);
    setBook(!!p.byTheBook);
    if (p.byTheBook) setTimer(p.turnTimer ?? BOOK.turnTimer);
    setQuick(!!p.quick);
    form.isPrivate.checked = !!p.isPrivate;
    form.game.value = gameOf(p);
    for (const box of form.querySelectorAll("[name=optional]")) box.checked = (p.optionals ?? []).includes(box.value);
    sync();
  };
  const same = (a, b) => JSON.stringify(normal(a)) === JSON.stringify(normal(b));
  // Presets saved in 0.1.8 may still hold botThemes, a setting since removed.
  const normal = (p) => ({ ...(p.byTheBook ? { ...p, ...BOOK, turnTimer: p.turnTimer ?? BOOK.turnTimer } : p), name: undefined, optionals: [...(p.optionals ?? [])].sort(),
    walkAway: p.walkAway ?? "bot", turnTimer: p.turnTimer ?? DEFAULT_TIMER, roundPause: p.roundPause ?? DEFAULT_ROUND_PAUSE, fillLanes: !!p.fillLanes, byTheBook: !!p.byTheBook, isPrivate: !!p.isPrivate, botThemes: undefined,
    quick: !!p.quick, ...(p.quick ? { seats: undefined, teams: "oneEach", fillLanes: true } : {}) });
  const sync = () => {
    const quick = form.quick.checked;
    // Quick race fixes the share: one team each, bots in the rest.
    if (quick) { form.teams.value = "oneEach"; form.fillLanes.checked = true; }
    const now = read();
    for (const card of form.querySelectorAll(".game")) card.classList.toggle("on", card.querySelector("input").checked);
    form.querySelector(".optionals").hidden = form.game.value !== "all";
    form.querySelector(".optionals .count").textContent = now.optionals.length
      ? `Optional rules: ${now.optionals.length} of ${Object.keys(OPTIONALS).length} on`
      : "Optional rules: none on, so this is a plain Advanced race";
    const book = now.byTheBook;
    form.querySelector(".crossing-hint").hidden = now.track !== "figure8";
    form.querySelector(".by-book").classList.toggle("on", book);
    form.querySelector(".book-what").textContent = book
      ? `${TIMERS[now.turnTimer] ?? `${now.turnTimer} s`} to lock in a Turn Speed, start a move or take each step (the book says 5 s; pick the pace below); time out and the book decides. Steps are final. No plotting ahead. Other house options follow the book.`
      : "Exact rule timing and penalties. No undo, no reachability map, no plotting ahead.";
    form.turnTimer.querySelector('[value="0"]').hidden = book;
    for (const name of house) form[name].disabled = book || (quick && (name === "teams" || name === "fillLanes"));
    for (const label of form.querySelectorAll(".lockable")) label.classList.toggle("locked", book || (quick && label.querySelector("[name=teams],[name=fillLanes]") !== null));
    form.querySelector(".quick-switch").classList.toggle("on", quick);
    form.querySelector(".private-switch").classList.toggle("on", now.isPrivate);
    form.querySelector(".players").hidden = quick;
    const opt = form.walkAway.querySelector('[value="book"]');
    opt.hidden = !book;
    const bots = now.fillLanes ? "bots fill empty lanes" : "no bot fill-ins";
    const timer = now.turnTimer ? `${TIMERS[now.turnTimer] ?? `${now.turnTimer} s`} timer` : "no timer";
    form.querySelector(".house .set").textContent = (book ? ["by the book", bots, timer]
      : [TEAMS[now.teams][0].toLowerCase(), bots, timer, now.undo ? "undo" : "no undo"]).map((part) => part.replaceAll(" ", "\u00a0")).join(" · ");
    form.querySelector(".teams-hint").textContent = quick ? "Teams: quick race, one team each with bots in the other lanes."
      : `Teams: ${TEAMS[now.teams][1]}.`;
    form.querySelector(".fill-lanes").hidden = !quick && now.teams === "byTheBook";
    for (const c of form.querySelectorAll(".chip")) c.classList.toggle("on", Number(c.dataset.seats) === now.seats);
    for (const b of form.querySelectorAll(".preset-list .preset")) b.classList.toggle("on", same(JSON.parse(b.dataset.preset), now));
  };
  const drawPresets = () => {
    const mine = saved();
    form.querySelector(".presets").hidden = !mine.length;
    form.querySelector(".preset-list").innerHTML = mine
      .map((p) => `<span class="preset-item"><button type="button" class="preset" data-preset='${esc(JSON.stringify(p))}'
        title="${p.quick ? "Quick race" : `${p.seats} players`}${p.isPrivate ? " · private" : ""} · ${GAMES[gameOf(p)][0]}${p.byTheBook ? " · by the book" : ` · ${TEAMS[p.teams][0]} · undo ${p.undo ? "on" : "off"}`}">${esc(p.name)}</button><button type="button" class="drop" data-name="${esc(p.name)}" title="Delete this preset" aria-label="Delete preset ${esc(p.name)}">×</button></span>`)
      .join("");
    sync();
  };

  form.addEventListener("change", (e) => {
    if (e.target.name === "game" && e.target.value === "all") {
      const boxes = [...form.querySelectorAll("[name=optional]")];
      if (!boxes.some((box) => box.checked)) for (const box of boxes) box.checked = true;
    }
    if (e.target.name === "byTheBook") setBook(e.target.checked);
    if (e.target.name === "quick") setQuick(e.target.checked);
    sync();
  });
  form.querySelector(".chips").addEventListener("click", (e) => {
    const chip = e.target.closest(".chip");
    if (!chip) return;
    form.seats.value = chip.dataset.seats;
    sync();
  });
  form.querySelector(".preset-list").addEventListener("click", (e) => {
    const drop = e.target.closest(".drop");
    if (drop) { store(saved().filter((p) => p.name !== drop.dataset.name)); drawPresets(); return; }
    const pick = e.target.closest(".preset");
    if (pick) fill(JSON.parse(pick.dataset.preset));
  });
  form.querySelector(".save-preset").addEventListener("click", () => {
    const name = prompt("Name this preset")?.trim().slice(0, 24);
    if (!name) return;
    store([...saved().filter((p) => p.name !== name), { name, ...read() }]);
    drawPresets();
  });
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const room = await api.createRoom(read());
      location.href = `/r/${room.code}`;
    } catch (err) { onError(err); }
  });

  // A new host starts on a Quick race; a saved preset, if any, still wins.
  fill(saved()[0] ?? { seats: 2, track: "oval", ruleset: "standard", teams: "oneEach", fillLanes: true, undo: true, quick: true });
  drawPresets();
  api.tracks().then((tracks) => {
    const keep = form.track.value;
    form.track.innerHTML = tracks.map((t) => `<option value="${esc(t.id)}">${esc(t.name)}</option>`).join("");
    if (tracks.some((t) => t.id === keep)) form.track.value = keep;
    sync();
  }).catch(() => {});
  return form;
}
