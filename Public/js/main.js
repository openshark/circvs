import { api, SOCKETS_FULL, socketRetry, socketsFull } from "./api.js";
import { drawTrack, hand, seatFans, setMood, setStartPhase } from "./track.js";
import { drawChariots, drawWrecks, drawCombat, markClash, drawHistory, drawLapMarkers, renderRoster, ordinal, nextTags, speedBreakdown } from "./chariots.js";
import { MovePlotter } from "./plotter.js";
import { FootPlotter } from "./footplotter.js";
import { resultCard, attackLine, loadTables, allCharts, withCdm, withHealth, lastAttack } from "./events.js";
import { moveFacts, moveCard } from "./movecard.js";
import { raceLog } from "./racelog.js";
import { playDice, initDicePreview, markPlayed } from "./dice.js";
import { canJoin, renderHome, renderLobby, renderSetup, esc } from "./lobby.js";
import { openDefaults, renderUserMenu } from "./account.js";
import { raceLogo, setRaceLogos } from "./logos.js";
import { speedDetail } from "./speedtip.js";
import { setTeams, teamName, teamTheme, themeOf } from "./botcard.js";
import { loadThemes } from "./themes.js";
import { replaySteps, replay, openAttack, PLACED } from "./rewind.js";
import { renderSeasons, renderSeason } from "./season.js";
import { initSettings, settings } from "./settings.js";
import { site, ms } from "./site.js";
import { zoomable, phone } from "./zoom.js";
import { playEvents, playSound } from "./sound.js";
import { initTabs } from "./tabs.js";
import { initCoach, ahead } from "./coach.js";
import { announce } from "./alerts.js";
import { setPresence, initAway } from "./presence.js";
import { initMulligan, UNCOUNTED, UNCOUNTED_WATCHING } from "./mulligan.js";
import { raceInfo } from "./raceinfo.js";
import { setConditions, skyBadge, conditionsSection, setCornerSpeeds, weatherBanner, drawSkyBoard, skyStrip } from "./conditions.js";
import { report, reportContext } from "./report.js";
import { problemContext } from "./problem.js";
import { setChariotNames, who } from "./names.js";
import { revealBuilds, winnerScene, once } from "./scenes.js";
import { endPosition, mfShort, resultsHTML } from "./results.js";
import { chickenTime, playShowdown } from "./showdown.js";
import { recapHTML } from "./recap.js";
import { moneyHTML, carryOverHTML } from "./aftermath.js";
import { renderBook, openFieldBets, toteBoard, tickTote } from "./betting.js";

const settingsMenu = document.getElementById("settings");
initSettings(settingsMenu);
document.addEventListener("click", (e) => { if (settingsMenu.open && !settingsMenu.contains(e.target)) settingsMenu.open = false; });
initDicePreview(settingsMenu);
const defaultsButton = settingsMenu.querySelector("[data-race-defaults]");
defaultsButton.addEventListener("click", (e) => {
  // Else the click also counts as one outside the player menu, and shuts it.
  e.stopPropagation();
  settingsMenu.open = false;
  openDefaults();
});

const header = document.querySelector("body > header");
const menuButton = document.getElementById("menu-button");
const openMenu = (open) => {
  header.classList.toggle("open", open);
  menuButton.setAttribute("aria-expanded", String(open));
};
menuButton.addEventListener("click", () => openMenu(!header.classList.contains("open")));
document.addEventListener("click", (e) => {
  if (menuButton.contains(e.target)) return;
  if (!e.target.closest("#tools") || e.target.closest("#tools > :is(button, a)")) openMenu(false);
});

const status = document.getElementById("status");
const board = document.getElementById("board");
const panel = document.getElementById("panel");
const roster = document.getElementById("roster");
const rewindBar = document.getElementById("rewind");
const replayBar = document.getElementById("replay");
const zoom = zoomable(board, document.querySelector("#board-wrap .zoom"));
initTabs(document.querySelector("main"), panel);
new MutationObserver(() => playDice(panel)).observe(panel, { childList: true, subtree: true });

let track;
let plotter;
let seen = null;
let card = "";
let cards = 0;
/// This turn's result cards, oldest first.
let stack = [];
/// Kept across batches: a reply or refetch can bring a defence without its attack.
let declaredAttack = null;
const acked = new Set();
/// Set while looking back: the full log, its steps and the one on the board.
let rewind = null;
let latest = null;
/// The view the board last showed in full: where playback starts from.
let drawn = null;
/// Mulligans this browser has caught up with; nil until the race first loads.
let mulligans = null;
/// The weather as last shown, for the banner when it changes.
/// Set while other chariots' moves play back; Skip or Esc ends it.
let playback = null;
/// The chariots as the board shows them now, so a mulligan offered during a replay doesn't give it away.
let onBoard = null;
/// Set while a chicken interlude has the screen; a refresh that comes in meanwhile waits for it, as for playback.
let interlude = false;
/// The head-on ram whose announcement this browser has shown.
let announcedShowdown = null;
let me = null;
let room = null;
let names = {};
/// Hot-seat races have no code, so scenes key off this instead.
let demoRace = 0;
/// Issue 48: a finished race played back from its link, nobody joining.
let replayMode = false;
let autoplay = null;
let replaySpeed = 1;
let openingOnResults = false;

initCoach({ panel, zoom, state: () => ({ room, me, track, latest, plotter, busy: playback != null, looking: rewind != null, replaying: replayMode }) });

const online = () => room != null;
const ownerOf = (view, f) => view.chariots.find((c) => c.faction === f)?.owner;
const mine = (view, f) => !online() || ownerOf(view, f) === me.id;
const watching = () => online() && !room.members.some((m) => m.id === me.id);
const nameOf = (view, f) => names[ownerOf(view, f)] ?? ownerOf(view, f);

function waiting(view, f, doing) {
  panel.innerHTML = top(view) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span><span class="cap">${who(f)}</span> ${doing}</h2>
    <p class="hint">Waiting for ${nameOf(view, f)}.</p></div>`;
}

/// Result card for events since the last view, and the mover's race log.
function top(view, f = view.stage.faction) {
  const c = f && view.chariots.find((x) => x.faction === f);
  return `<div class="live-info">${card}</div>${c ? raceLog(c, view.phase, view.turn, view.written?.[f]) : ""}`;
}

function takeNewEvents(view) {
  const start = view.eventCount - view.events.length;
  const from = seen == null ? view.events.length : Math.max(seen - start, 0);
  const fresh = view.events.slice(from);
  if (!replayMode) {
    const [f, who] = skyFocus(view);
    weatherBanner(board.closest("#board-wrap"), room?.code ?? `demo${track?.id}`, view.conditions, f, who);
  }
  seen = view.eventCount;
  const attack = lastAttack(view.events.slice(0, from)) ?? declaredAttack;
  declaredAttack = view.phase?.pendingAttack ?? view.wreckRam ?? lastAttack(view.events) ?? declaredAttack;
  const dice = view.dice.slice(from);
  // The cards before this batch, for the end-of-turn pause: a new turn clears them.
  const prior = stack;
  // A refetch with nothing new keeps the stack; online, every action is seen twice.
  if (fresh.length) {
    if (fresh.some((e) => e.turnStarted)) stack = [];
    stack.push({ id: ++cards, events: fresh, dice, attack });
  }
  card = renderStack();
  return { events: fresh, dice, id: cards, prior, attack };
}

function turnCards(list) {
  const shown = list.filter((s) => resultCard(s.events, s.id, s.dice));
  const newest = shown.at(-1)?.id;
  return shown.map((s) => resultCard(s.events, s.id, s.dice, { stacked: s.id !== newest, acked: true, attack: s.attack })).reverse().join("");
}

/// ttt: a runaway team doesn't get the whole pause between moves, and one runaway straight after
/// another plays with next to no wait.
const RUNAWAY_PAUSE_MS = ms("runawayPause");
const RUNAWAY_CHAIN_MS = ms("runawayChain");
/// ttt: the first time a team runs off, its rules stay up long enough to read.
const RUNAWAY_FIRST_MS = ms("runawayFirst");
const ROLL_EXTRA_MS = ms("rollExtra");
const RAN_KEY = "circvs.ranOff";
const ranOff = new Set();

/// True once per runaway team and race, also after a page refresh.
function firstRun(faction) {
  const key = `${room?.code}:${faction}`;
  let kept = [];
  try { kept = JSON.parse(sessionStorage.getItem(RAN_KEY)) ?? []; } catch { /* nothing kept */ }
  if (ranOff.has(key) || kept.includes(key)) return false;
  ranOff.add(key);
  try { sessionStorage.setItem(RAN_KEY, JSON.stringify([...kept, key])); } catch { /* private browsing: kept until a refresh */ }
  return true;
}

const placedBy = (events) => events.map((e) => Object.entries(e)[0]).find(([k]) => PLACED.includes(k))?.[1]._0;

/// Frames for other people's moves in `fresh`: one per mover, or one per step and roll.
function playbackFrames(before, view, { events, dice }) {
  if (settings.playback === "instant" || !before || !events.length) return [];
  const base = view.eventCount - events.length;
  const rolled = (i) => dice[i]?.length > 0;
  const pause = Number(settings.moveDelay) * 1000;
  const auto = (i) => (view.auto ?? []).some(([a, b]) => base + i >= a && base + i < b);
  const frames = [];
  const roundPause = (room?.rules?.roundPause ?? 0) * 1000;
  const moved = (i) => events.slice(0, i).some((e) => e.phaseEnded);
  // Racing alone, the finished turn stays up until the player goes on.
  const ownPace = !!room?.solo && !room.playOut && !watching();
  const endOfTurn = (to) => { if (roundPause) frames.push({ round: true, from: to, to, cardFrom: to, turn, hold: ownPace ? Infinity : roundPause }); };
  let from = 0, turn = before.turn;
  // Runs before this batch, plus chariots that flipped in it: their team runs on from their next move.
  const runaway = (f, at) => before.chariots.find((c) => c.faction === f)?.status === "runaway"
    || events.slice(0, at).some((x) => x.flipped?._0 === f);
  events.forEach((e, i) => {
    if (e.turnStarted && moved(i)) endOfTurn(i);
    if (e.turnStarted) turn = e.turnStarted.turn;
    if (!e.phaseEnded && i < events.length - 1) return;
    const to = i + 1, segment = events.slice(from, to);
    const f = e.phaseEnded?._0 ?? placedBy(segment);
    const rolls = segment.some((_, j) => rolled(from + j));
    // A timed-out or away player's own moves play too: they never saw them happen.
    if (f && (!mine(view, f) || auto(i)) && (placedBy(segment) || rolls)) {
      const first = frames.length;
      const runs = runaway(f, from);
      if (settings.playback === "steps") {
        let cardFrom = from;
        for (let j = from; j < to; j++) {
          const moved = PLACED.includes(Object.keys(events[j])[0]);
          const attack = !!events[j].attacked;
          if (rolled(j) || attack) cardFrom = j;
          if (moved || rolled(j) || attack) frames.push({ from, to: j + 1, cardFrom, card: `pb${base + cardFrom}`, faction: f, turn, hold: ms(rolled(j) ? "stepRoll" : attack ? "stepAttack" : "stepMove") });
        }
        if (frames.length > first) {
          const last = frames.at(-1);
          last.chained = last.hold;
          last.hold += runs ? Math.min(pause, RUNAWAY_PAUSE_MS) : pause;
        }
      } else {
        // Highlights stop on each attack, once it is settled, with both chariots marked.
        // An attack declared before this batch (the defender's answer came in it) counts from the start.
        const waiting = from === 0 && before.phase?.pendingAttack && !before.phase.pendingAttack.fromWreck;
        for (let j = waiting ? -1 : from; j < to; j++) {
          if (j >= 0 && (!events[j].attacked || events[j].attacked._0.fromWreck)) continue;
          const settled = events.findIndex((x, k) => k > j && (x.moved || x.phaseEnded || x.attacked || x.turnStarted));
          const end = settled < 0 || settled > to ? to : settled;
          const at = Math.max(j, 0);
          if (end > at && end < to) frames.push({ from, to: end, cardFrom: at, card: `pb${base + at}`, faction: f, turn,
            hold: Math.max(ms("attackHold"), pause) + (dice.slice(at, end).some((d) => d?.length) ? ROLL_EXTRA_MS : 0) });
        }
        frames.push({ from, to, cardFrom: from, card: `pb${base + from}`, faction: f, turn,
          hold: runs ? Math.min(pause, RUNAWAY_PAUSE_MS) + (rolls && pause ? ROLL_EXTRA_MS / 2 : 0) : pause + (rolls && pause ? ROLL_EXTRA_MS : 0),
          chained: RUNAWAY_CHAIN_MS });
      }
      if (runs) frames.slice(first).forEach((fr) => { fr.runaway = true; });
    }
    from = to;
  });
  // A runaway's last frame followed straight away by another runaway's: barely a pause between them.
  frames.forEach((fr, k) => { if (fr.runaway && frames[k + 1]?.runaway && fr.chained != null) fr.hold = Math.min(fr.hold, fr.chained); });
  // The draw comes once every Turn Speed is in, so a batch that ends a turn ends on the orders stage.
  if (view.stage.kind === "orders" && moved(events.length) && !waitsForNext(view)) endOfTurn(events.length);
  return frames;
}

/// The table rows after the first `to` events: snapshots past `since` in order over `base`, placed where `at` says.
function chariotsAt(view, to, base, at, since = -1) {
  const snaps = (view.snapshots ?? []).filter((s) => s.at > since && s.at <= to);
  const snap = snaps[0];
  const rows = new Map(snaps.flatMap((s) => s.rows).map((r) => [r.faction, r]));
  const chariots = base.map((c) => ({ ...c, ...rows.get(c.faction), team: at[c.faction].team }));
  const finished = (f) => chariots.find((c) => c.faction === f)?.status === "finished";
  return { chariots, standings: view.standings.filter(finished), exact: snap?.at === 0 || base !== view.chariots };
}

/// `moved`: the game turn's movers so far, in draw order, each with the Turn Speed revealed when its counter came up.
function rosterAt({ chariots, standings }, active, moved) {
  const ranks = raceRanks({ chariots, standings });
  setMood(moodOf(chariots, ranks));
  const order = moved.map((m) => m.faction);
  renderRoster(roster, chariots.map((c) => ({ ...c, ownerName: names[c.owner] ?? c.owner, active: c.faction === active,
    lane: track.squares[c.team].lane, chariot: c.stats, place: standings.indexOf(c.faction) + 1 || null,
    drawn: order.indexOf(c.faction) + 1 || null, written: moved.find((m) => m.faction === c.faction)?.speed, rank: ranks.get(c.faction) })));
}

/// Draw order and Turn Speeds as of a past moment: `before` (a view from that turn, if any) plus the speeds declared since.
function movedSoFar(declared, before) {
  const moved = (before?.order ?? []).map((f) => ({ faction: f, speed: before.written?.[f] }));
  for (const d of declared) if (!moved.some((m) => m.faction === d.faction)) moved.push({ faction: d.faction, speed: d.speed });
  return moved;
}

function drawFrame(before, view, { events, dice, prior, id, attack: earlier }, fr) {
  const lineUp = Object.fromEntries(before.chariots.map((c) => [c.faction, { team: c.team, car: c.car, cornersEntered: c.cornersEntered }]));
  // Trails cover the whole game turn, as the live board's do: carry the earlier ones unless a new turn began.
  const turnAt = events.slice(0, fr.to).findLastIndex((e) => e.turnStarted);
  const { at, trails: fresh, clashes: newClashes, markers } = replay(lineUp, events, turnAt + 1, fr.to, entersCorner, before.markers);
  const carried = turnAt < 0 ? before.trails ?? [] : [];
  const trails = [...carried.filter((t) => !fresh.some((x) => x.faction === t.faction)),
    ...fresh.map((t) => {
      const old = carried.find((x) => x.faction === t.faction)?.squares ?? [];
      return { faction: t.faction, squares: old.at(-1) === t.squares[0] ? [...old, ...t.squares.slice(1)] : t.squares };
    })];
  const clashes = [...(turnAt < 0 ? before.clashes ?? [] : []), ...newClashes];
  // A chariot that flipped in this batch takes its team's load (dragged driver, empty car) from the replay.
  const loose = (c) => c.status === "racing" && at[c.faction].status === "runaway"
    ? { dragging: at[c.faction].dragging, emptyCar: at[c.faction].emptyCar } : {};
  const chariots = before.chariots.map((c) => ({ ...c, ...loose(c), team: at[c.faction].team, car: at[c.faction].car,
    status: c.status === "racing" ? at[c.faction].status : c.status,
    finishRemaining: at[c.faction].finishRemaining ?? c.finishRemaining, active: c.faction === fr.faction }));
  onBoard = chariots;
  const attack = fr.round ? null : openAttack(events, fr.to, before.phase?.pendingAttack);
  markClash(chariots, attack);
  if (markers) drawLapMarkers(board, track, markers);
  drawChariots(board, track, chariots);
  const start = view.eventCount - events.length;
  const declared = (view.declared ?? []).filter((d) => d.turn === fr.turn && d.at < start + fr.to);
  drawHistory(board, track, trails, clashes, declared);
  drawCombat(board, track, attack, chariots);
  zoomToAttack(chariots, attack);
  // The draw and Turn Speeds start afresh each game turn; the latest view's belong to a later moment.
  const table = chariotsAt(view, start + fr.to, before.chariots, at, start);
  for (const c of table.chariots) c.cornersEntered = at[c.faction].cornersEntered;
  rosterAt(table, fr.faction,
    movedSoFar(declared, before.turn === fr.turn ? before : null));
  if (fr.round) {
    const ended = { id: `${id}-${fr.to}`, events: events.slice(turnAt + 1, fr.to), dice: dice.slice(turnAt + 1, fr.to), attack: lastAttack(events.slice(0, turnAt + 1)) ?? earlier };
    panel.innerHTML = `<div class="live-info">${turnCards(turnAt < 0 ? [...prior, ended] : [ended])}</div><div class="controls"><h2>End of turn ${fr.turn}</h2>
    ${fr.hold === Infinity ? `<p class="hint">Take your time. Turn ${fr.turn + 1} starts when you're ready.</p><p><button type="button" class="primary" data-next-turn>Next turn</button></p>`
      : `<p class="hint" role="timer">Turn ${fr.turn + 1} starts in <b data-round-left>${roundLeft(fr.hold)}</b>.</p><p><button type="button" class="primary" data-next-turn title="Don't wait for the countdown: go to turn ${fr.turn + 1} now, on your screen only">Skip the wait</button></p>`}</div>`;
    return;
  }
  const shown = resultCard(events.slice(fr.cardFrom, fr.to), fr.card, dice.slice(fr.cardFrom, fr.to), { acked: true, attack: lastAttack(events.slice(0, fr.cardFrom)) ?? earlier });
  panel.innerHTML = `<div class="live-info">${shown}</div><div class="controls"><h2 class="faction-${fr.faction}"><span class="swatch"></span><span class="cap">${who(fr.faction)}</span> moves</h2>
    <p class="hint">Turn ${fr.turn} · ${esc(nameOf(view, fr.faction))}</p>
    ${fr.runaway ? runawayRules(view, runawayLoad(view, events, fr)) : ""}
</div>`;
}

/// Your own decision with under this long on the clock cuts playback short.
const URGENT_MS = ms("urgentSkip");

/// The end-of-turn pause counts down where it says when the next turn starts.
const roundLeft = (ms) => { const s = Math.max(1, Math.ceil(ms / 1000)); return `${s} second${s === 1 ? "" : "s"}`; };
function drawRoundLeft() {
  const el = panel.querySelector("[data-round-left]");
  if (!el || !playback) return;
  if (playback.frozenLeft != null) el.textContent = roundLeft(playback.frozenLeft);
  else if (playback.endsAt) el.textContent = roundLeft(playback.endsAt - Date.now());
}

/// ttt (2026-12-22): a player who is away doesn't sit through the end-of-turn pause. With every driver away nobody
/// does: the server's pace leaves it out, and a watcher would fall behind.
function skipsWait() {
  if (!online() || replayMode) return false;
  if (room.members.find((m) => m.id === me?.id)?.away) return true;
  const driving = new Set(room.race?.chariots.filter((c) => c.status === "racing").map((c) => c.owner));
  const people = room.members.filter((m) => !m.bot && driving.has(m.id));
  return people.length > 0 && people.every((m) => m.away);
}

/// Holds a frame for ms of unpaused time: a race pause (issue 105) freezes the replay and the end-of-turn countdown.
async function holdFrame(run, ms, round) {
  let left = ms;
  run.next = false;
  while (left > 0 && !run.next && !run.skip && !rewind && !(round && skipsWait())) {
    if (room?.pause) {
      run.frozenLeft = left;
      await new Promise((resolve) => { run.wake = resolve; });
      run.frozenLeft = null;
      continue;
    }
    const start = Date.now();
    run.endsAt = start + left;
    await new Promise((resolve) => { run.wake = resolve; if (left !== Infinity) setTimeout(resolve, left); });
    left -= Date.now() - start;
  }
}

/// A pause or resume arrived: a frame on hold rechecks whether to wait or run on.
function wakePlayback() {
  if (playback && !playback.skip) playback.wake?.();
}

/// The interlude for each head-on ram settled in `events`. Other people's are left out when their turns are Instant.
async function playShowdowns(view, events) {
  for (const p of events.map((e) => e.showdown).filter(Boolean)) {
    if (settings.playback === "instant" && !mine(view, p._0) && !mine(view, p.defender)) continue;
    const looks = Object.fromEntries(view.chariots.map((c) => [c.faction, c.stats]));
    const announced = announcedShowdown === `${p._0}>${p.defender}`;
    announcedShowdown = null;
    interlude = true;
    try { await playShowdown(p, looks, { announced }); } finally { interlude = false; }
  }
}

async function play(frames, draw, before) {
  const run = playback = { skip: false, next: false, wake: null, endsAt: null, frozenLeft: null };
  rewindBar.classList.add("playing");
  for (const fr of frames) {
    if (run.skip || rewind) break;
    if (timerEnds != null && timerEnds - Date.now() < URGENT_MS && waitingOnMe(latest)[0]) break;
    if (fr.round && skipsWait()) continue;
    await before(fr);
    if (run.skip || rewind) break;
    if (fr.runaway && firstRun(fr.faction)) fr.hold = RUNAWAY_FIRST_MS;
    run.endsAt = Date.now() + fr.hold;
    draw(fr);
    await holdFrame(run, fr.hold, fr.round);
  }
  playback = null;
  rewindBar.classList.remove("playing");
  return run.skip;
}

function nextFrame() {
  if (!playback) return;
  playback.next = true;
  playback.wake?.();
}

function skipPlayback() {
  if (!playback) return false;
  playback.skip = true;
  playback.wake?.();
  return true;
}

/// Newest card with something to show stays open; older ones collapse.
function renderStack() {
  const shown = stack.filter((s) => resultCard(s.events, s.id, s.dice));
  const newest = shown.at(-1)?.id;
  return shown.map((s) => resultCard(s.events, s.id, s.dice, { stacked: s.id !== newest, acked: acked.has(s.id), attack: s.attack }))
    .reverse().join("");
}

panel.addEventListener("click", (e) => {
  if (e.target.closest?.("[data-next-turn]")) return nextFrame();
  const id = e.target.closest?.("[data-ack]")?.dataset.ack;
  if (!id) return;
  acked.add(Number(id));
  card = renderStack();
  panel.querySelector(".live-info").innerHTML = card;
});

/// Settings > Zoom in on attacks: the board closes in on both chariots while an attack is settled, and goes back to
/// the whole track after. A view the player zoomed themselves is kept, as everywhere else.
let attackZoom = null;
function zoomToAttack(chariots, attack) {
  const key = attack && `${attack.attacker}>${attack.defender}`;
  if (key === attackZoom) return;
  const was = attackZoom;
  attackZoom = settings.zoomAttacks ? key : null;
  if (!settings.zoomAttacks) return;
  if (!attack) {
    if (was) zoom.fit();
    return;
  }
  const ids = [attack.defender, attack.attacker].map((f) => chariots.find((c) => c.faction === f))
    .filter((c) => c?.status === "racing").flatMap((c) => [c.team, c.car]);
  if (ids.length) zoom.frame(ids, 3);
}

function show(view) {
  onBoard = view.chariots;
  const attack = view.phase?.pendingAttack ?? view.wreckRam;
  const active = view.showdown?.waiting[0] ?? attack?.defender ?? view.stage.faction;
  for (const c of view.chariots) {
    c.ownerName = names[c.owner] ?? c.owner;
    c.active = c.faction === active;
    c.clash = c.faction === attack?.defender ? "defender" : c.faction === attack?.attacker && !attack.fromWreck ? "attacker" : null;
    c.written = view.written?.[c.faction];
    c.place = view.standings.indexOf(c.faction) + 1 || null;
  }
  // 3.8: the gray boxes matter only in the first turn; a chariot left in one after that is on the dashed outline.
  const inStart = view.turn === 1 && view.chariots.some((c) => track.squares[c.team].isStart || track.squares[c.car].isStart);
  setStartPhase(board, inStart);
  drawLapMarkers(board, track, view.markers);
  showConditions(view);
  const [f, who] = skyFocus(view);
  drawSkyBoard(board, track, view, f, who);
  skyStrip(board.closest("#board-wrap"), view.conditions, f, who);
  drawChariots(board, track, view.chariots);
  drawWrecks(board, track, view.wrecks, view.footDrivers, view.chariots);
  drawHistory(board, track, view.trails, view.clashes, (view.declared ?? []).filter((d) => d.turn === view.turn));
  drawCombat(board, track, view.phase?.pendingAttack, view.chariots);
  zoomToAttack(view.chariots, attack);
  const ranks = raceRanks(view);
  setMood(moodOf(view.chariots, ranks));
  renderRoster(roster, view.chariots.map((c) => ({
    ...c, lane: track.squares[c.team].lane, chariot: c.stats, place: view.standings.indexOf(c.faction) + 1 || null,
    drawn: view.order.indexOf(c.faction) + 1 || null, rank: ranks.get(c.faction),
  })));
}

/// Whose strain and skid the weather shows: your chariot, or the mover's when watching.
function skyFocus(view) {
  const own = watching() ? null : view.chariots.find((c) => c.status === "racing" && mine(view, c.faction));
  if (own) return [own.faction, online() ? "You" : nameOf(view, own.faction)];
  const f = view.stage.faction;
  return f ? [f, nameOf(view, f)] : [null, ""];
}

/// Weather on the board: mud lowers the corner labels, and the track takes a wet or muddy tint.
function showConditions(view) {
  const c = view.conditions;
  setConditions(c);
  setCornerSpeeds(board, c?.cornerSpeedDrop ?? 0);
  const wrap = board.closest("#board-wrap") ?? board.parentElement;
  for (const k of ["rain", "mud"]) wrap.classList.toggle(`sky-${k}`, c?.weather === k);
}

let resyncing = false;

/// A rejected action means this screen is stale (another tab, a lost response): reload the real state.
async function fail(err) {
  report(err);
  status.textContent = err.message;
  if (err.message.endsWith("was ended by a server update")) {
    panel.innerHTML = `<div class="controls wide"><h2>This race was ended by a server update</h2>
      <p class="hint">An update to the game couldn't carry this race over, so it was ended. Nobody is held in it: you can join or start another race.</p>
      <p><a href="/lobby">Back to the lobby</a></p></div>`;
    return;
  }
  if (err.message.startsWith("No race with code")) {
    panel.innerHTML = `<div class="controls wide"><h2>This race no longer exists</h2>
      <p class="hint">The link may be mistyped, or the race was lost when the server restarted.</p>
      <p><a href="/lobby">Back to the lobby</a></p></div>`;
    return;
  }
  // Asking for more would only prolong a 429.
  if (resyncing || !track || err.status === 429) return;
  resyncing = true;
  try {
    if (online()) await loadRoom();
    else if (location.pathname === "/demo") await refresh();
  } catch { /* keep the original message */ } finally {
    resyncing = false;
    status.textContent = err.message;
  }
}

/// Speeds stay secret on the server until the turn resolves, so the client remembers what it sent.
let lockedIn = { turn: 0, speeds: {} };

/// Public conditions to weigh while writing a Turn Speed: the standing start and the weather.
function ordersNotes(view) {
  const notes = [];
  if (view.turn === 1) notes.push(view.optionals?.includes("firstTurnAcceleration")
    ? "Turn 1, first-turn acceleration: 2 dice less your driver modifier come off this Turn Speed as the move starts."
    : "Turn 1, standing start: 1 die comes off this Turn Speed as the move starts.");
  const c = view.conditions;
  if (c?.weather === "unrolled") notes.push("Weather is rolled once every speed is in: a 1 brings rain. Race info shows what it does.");
  if (c?.teamSpeedDrop) notes.push(`${c.weather === "mud" ? "Mud" : "Rain"}: team speed −${c.teamSpeedDrop}, already taken off the most you can write.${
    c.cornerSpeedDrop ? ` Corners are ${c.cornerSpeedDrop} slower; the board shows the lowered safe speeds.` : ""}`);
  if (c?.stopCheckTurn === view.turn) notes.push("The rain may stop as this turn's order is drawn (a 1).");
  return notes.length ? `<ul class="conditions-notes">${notes.map((n) => `<li>${n}</li>`).join("")}</ul>` : "";
}

/// Everyone who could write a Turn Speed is away: the server starts the turn by itself in a moment.
const resting = (view) => online() && !replayMode && view.awaitingOrders.length > 0
  && view.awaitingOrders.every((f) => { const m = room.members.find((x) => x.id === ownerOf(view, f)); return m?.away || m?.bot; });

/// One player against bots, their chariot out: the server holds each new turn until they go on. Returns that player.
function waitsForNext(view) {
  if (!room?.solo || room.playOut || replayMode || view.stage.kind !== "orders") return null;
  if (view.wreckRam || view.cutLoose || view.footMoves?.length) return null;
  const player = room.members.find((m) => !m.bot);
  return player && !player.away && !view.chariots.some((c) => c.owner === player.id && c.status === "racing") ? player : null;
}

function renderNextTurn(view, player) {
  if (player.id !== me.id) {
    panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}</h2>
      <p class="hint">${esc(player.name)}'s chariot is out. Waiting for them to go on.</p></div>`;
    return;
  }
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}</h2>
    <p>Your chariot is out, so the race waits for you. Look around for as long as you like.</p>
    <div class="actions"><button type="button" class="primary" data-go-on="turn">Next turn</button>
      <button type="button" data-go-on="finish" title="Play every turn left without stopping">Play to the finish</button></div></div>`;
  const buttons = panel.querySelectorAll("[data-go-on]");
  buttons.forEach((b) => b.addEventListener("click", () => {
    buttons.forEach((x) => { x.disabled = true; });
    api.nextTurn(view.turn, b.dataset.goOn === "finish").then(() => loadRoom()).catch(fail);
  }));
}

function renderOrders(view) {
  const alone = waitsForNext(view);
  if (alone) return renderNextTurn(view, alone);
  if (resting(view)) {
    panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}</h2>
      <p class="hint">Everyone is away, so their stand-ins drive. This turn starts by itself in a moment.</p></div>`;
    return;
  }
  const due = view.chariots.filter((c) => c.status === "racing" && mine(view, c.faction) && view.awaitingOrders.includes(c.faction));
  if (!due.length) {
    const others = [...new Set(view.awaitingOrders.map((f) => nameOf(view, f)))];
    const speeds = lockedIn.turn === view.turn ? lockedIn.speeds : {};
    const locked = watching() ? [] : view.chariots.filter((c) => c.status === "racing" && mine(view, c.faction));
    panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}: Speed locked in</h2>
      ${locked.map((c) => `<p class="speed locked faction-${c.faction}"><span class="swatch"></span><span class="name">${who(c.faction)}</span>
        ${speeds[c.faction] != null ? `<b class="locked-speed">${speeds[c.faction]}</b>` : ""}<span class="lock-tag">🔒 Locked in for turn ${view.turn}</span></p>`).join("")}
      <p class="hint">Waiting for ${others.join(", ")}.</p></div>`;
    return;
  }
  const writeS = view.optionals?.includes("voluntaryStraining");
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Turn ${view.turn}: Lock in Speed</h2>
    <p class="hint">${online() ? "Secret until everyone has locked theirs in" : "Hot seat: each faction's speed"}: 0 up to team speed plus driver modifier. <a href="/rules#turn" target="_blank" rel="noopener">How a turn works</a></p>
    ${ordersNotes(view)}
    <form id="orders">${due.map((c) => {
      const breakdown = speedBreakdown(c.stats);
      const { max } = breakdown;
      const tags = nextTags(c.next).map((t) => `<span class="next-tag ${t.cls}" title="${t.title}">${t.text}</span>`).join(" ");
      const s = writeS ? `<label class="strain-s" title="Tick for an S: strain at the start of this move. Without it, no voluntary strain this turn">
        <input type="checkbox" data-strain="${c.faction}"> Strain (S)</label>` : "";
      return `<label class="speed faction-${c.faction}"><span class="swatch"></span><span class="name" title="${who(c.faction)}">${who(c.faction)}</span>
        <input type="number" name="${c.faction}" min="0" max="${max}" value="${max}">${speedDetail(`orders ${c.faction}`, `/ ${max}`, breakdown, "max")}${s}<span class="tags">${tags}</span></label>`;
    }).join("")}<button type="submit">Lock in Speed</button></form></div>`;
  panel.querySelector("form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const speeds = Object.fromEntries([...new FormData(e.target)].map(([k, v]) => [k, Number(v)]));
    const strain = [...e.target.querySelectorAll("[data-strain]:checked")].map((b) => b.dataset.strain);
    try {
      const next = await api.orders(speeds, strain);
      lockedIn = { turn: view.turn, speeds: { ...(lockedIn.turn === view.turn ? lockedIn.speeds : {}), ...speeds } };
      await refresh(next);
    } catch (err) { fail(err); }
  });
}

function renderAwaitingStart(view) {
  const f = view.stage.faction;
  const c = view.chariots.find((x) => x.faction === f);
  if (c.status === "runaway") return renderRunawayStart(view, c);
  if (!mine(view, f)) return waiting(view, f, "to move");
  const n = c.next;
  const dead = c.stats.team.horses.some((h) => h.damage >= h.speed);
  const writeS = view.optionals?.includes("voluntaryStraining");
  const writtenS = view.strainWritten?.includes(f);
  const notes = [
    view.turn === 1 && "standing start: a die comes off the Turn Speed",
    dead && "a dead horse must be cut free first: one die per live horse, less CDM, comes off the Turn Speed",
    n.speedLoss && `−${n.speedLoss} speed from combat`,
    n.forcedBoost && `+${n.forcedBoost} MF forced by a lash`,
  ].filter(Boolean);
  panel.innerHTML = top(view) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span><span class="cap">${who(f)}</span> to move</h2>
    <p class="hint">Turn ${view.turn} · drawn ${ordinal(view.order.length)} of ${view.chariots.filter((x) => ["racing", "runaway"].includes(x.status)).length}</p>
    ${notes.map((x) => `<p class="hint">${x}</p>`).join("")}
    <p class="written">Turn Speed locked in: <strong>${view.written[f] ?? "?"}${writtenS ? "S" : ""}</strong>${n.forcedBoost ? ` + ${n.forcedBoost} forced` : ""}${n.speedLoss ? `, −${n.speedLoss} from combat` : ""}</p>
    ${n.optionalBoost ? `<label class="hint"><input type="checkbox" id="boost"> Optional: take +${n.optionalBoost} MF (held-off lash)</label>` : ""}
    ${writeS ? `<p class="hint">${writtenS ? "The S was locked in: the team strains as the move starts." : "No S was locked in: no voluntary strain this turn."}</p>
    <button id="go" type="button">Move</button></div>`
    : `<button id="go" type="button">Move</button>
    <button id="whip" type="button" ${view.canStrain && !dead ? "" : "disabled"}>Whip and move</button></div>`}`;
  const begin = (strain) => api.begin(strain, panel.querySelector("#boost")?.checked ?? false).then(refresh).catch(fail);
  panel.querySelector("#go").addEventListener("click", () => begin(false));
  panel.querySelector("#whip")?.addEventListener("click", () => begin(true));
}

/// The driverless team rules (15, 16) that bear on this chariot, for players.
function runawayRules(view, { dragging, emptyCar }) {
  const bolts = track.squares.some((s) => s.coincident != null);
  const hits = view.conditions?.weather === "mud" ? "a third of a die" : "half a die";
  const rules = [
    "Runs at full team speed, with no driver modifier.",
    "Goes straight on. Only a chariot or wreck directly ahead makes it swerve: outside first, then inside.",
    bolts && "Rolls a die as it enters the crossing: on a 1 or 6 it bolts onto the other leg.",
    "With no way round, it runs over a wreck but stops behind a chariot.",
    "Can't brake. Attacked, it defends at modifier 0: hold or evade.",
    dragging ? `The dragged driver takes ${hits} of hits each time it moves, and dies if dragged over a wreck. Alive, he can still finish.`
      : "With no driver, it takes no lap markers and leaves the track at the finish.",
    emptyCar && "The empty car can flip in corners, and is wrecked on any wreck it runs over.",
  ].filter(Boolean);
  return `<p class="hint">No driver in control: it moves by itself.</p>
    <ul class="hint runaway-rules">${rules.map((r) => `<li>${r}</li>`).join("")}</ul>
    <p class="hint"><a href="/rules/advanced#runaways" target="_blank" rel="noopener">Driverless team rules</a></p>`;
}

/// What a runaway pulls as the move in `fr` begins. Roster snapshots leave it out, so it is read back from the
/// latest view: neither a driver nor a car comes back once lost.
function runawayLoad(view, events, fr) {
  const f = fr.faction, c = view.chariots.find((x) => x.faction === f);
  const go = events.findIndex((e, i) => i >= fr.from && placedBy([e]) === f);
  const later = events.slice(go < 0 ? fr.from : go);
  const lost = (test) => later.some((e) => { const [kind, p] = Object.entries(e)[0]; return p?._0 === f && test(kind, p); });
  return {
    dragging: c.dragging || lost((kind, p) => kind === "driverKilled" || kind === "onFoot" || kind === "cutLoose" && p.freed),
    emptyCar: c.emptyCar || lost((kind) => kind === "carWrecked"),
  };
}

/// The server moves a runaway by itself, so its start only waits while the race is paused.
function renderRunawayStart(view, c) {
  panel.innerHTML = top(view) + `<div class="controls"><h2 class="faction-${c.faction}"><span class="swatch"></span><span class="cap">${who(c.faction)}</span> runaway team</h2>
    <p class="hint">Turn ${view.turn} · drawn ${ordinal(view.order.length)} of ${view.chariots.filter((x) => ["racing", "runaway"].includes(x.status)).length}</p>
    ${runawayRules(view, c)}</div>`;
}

/// By the book (6.7.4, 12.4), the defender picks the horse a ram from ahead hits. The fittest is preselected.
function horsePick(d) {
  const horses = d.stats.team.horses.map((h, i) => ({ i, left: Math.max(h.speed - h.damage, 0) }));
  const best = horses.filter((h) => h.left > 0).sort((x, y) => y.left - x.left)[0]?.i;
  return `<fieldset class="horse-pick"><legend>Pick the horse that takes the ram</legend>${horses.map((h) =>
    `<label><input type="radio" name="horse" value="${h.i}"${h.i === best ? " checked" : ""}${h.left ? "" : " disabled"}>
      Horse ${h.i + 1} <span class="hint">${h.left ? `${h.left} speed left` : "dead"}</span></label>`).join("")}</fieldset>`;
}

function renderDefence(view, a) {
  if (!mine(view, a.defender)) return waiting(view, a.defender, "defends");
  const d = view.chariots.find((x) => x.faction === a.defender);
  const pick = a.fromAhead
    ? room?.rules?.byTheBook ? horsePick(d) : `<p class="hint">A ram from ahead hits one of your horses at random.</p>`
    : a.approach === "rear" && a.kind === "ram"
      ? `<label class="hint">Damage goes to <select id="rear"><option value="leftWheel">left wheel (${d.stats.car.leftWheelDamage} so far)</option>
        <option value="rightWheel">right wheel (${d.stats.car.rightWheelDamage} so far)</option><option value="driver">driver</option></select></label>` : "";
  const help = {
    hold: "take the attack",
    brake: "back one square, −2 endurance",
    evade: "lane change away, paid from the next move",
  };
  // On neutral ground both ways cost the same, so the driver picks one.
  const ways = view.evadeOptions?.length > 1 ? view.evadeOptions.map((side) => [side, hand(track, track.squares[d.team].next, side)]) : [];
  ways.sort((x, y) => x[1].localeCompare(y[1]));
  const button = (o, label, side = "") => `<button type="button" data-defence="${o}" data-side="${side}" title="${side ? "1 MF, paid from the next move" : help[o]}">${label}</button>`;
  panel.innerHTML = top(view, a.defender) + `<div class="controls"><h2 class="faction-${a.defender}"><span class="swatch"></span><span class="cap">${who(a.defender)}</span> defends</h2>
    <p>${attackLine(a)}.</p>
    <p class="hint">${a.fromWreck ? "Brake or evade needs 2 dice + CDM at least equal to the wreck's 2 dice, which have no driver modifier. Staying on the wreck means jumping it at the start of your move."
      : `Brake or evade needs 2 dice + CDM at least equal to the attacker's.${a.approach === "rear" ? " From behind: no braking, and evading rolls at −2." : ""}`} <a href="/rules/combat" target="_blank" rel="noopener">Combat rules</a></p>
    ${pick}
    <div class="actions">${view.defenceOptions.flatMap((o) => (o === "evade" && ways.length
      ? ways.map(([side, way]) => button(o, `Evade ${way}`, side)) : [button(o, o[0].toUpperCase() + o.slice(1))])).join("")}</div></div>`;
  panel.querySelectorAll("[data-defence]").forEach((b) => b.addEventListener("click", () => {
    const horse = panel.querySelector("input[name=horse]:checked");
    api.defend(b.dataset.defence, horse ? Number(horse.value) : undefined, panel.querySelector("#rear")?.value, b.dataset.side || undefined).then(refresh).catch(fail);
  }));
}

/// A head-on ram on the Figure 8: both drivers pick in secret, and nobody sees either pick until both are in.
function renderShowdown(view, ask) {
  const f = ask.waiting.find((x) => mine(view, x)), ours = [ask.attacker, ask.defender].filter((x) => mine(view, x));
  const title = `<h2 class="chicken-title">It’s chicken time!</h2>`;
  if (!f) {
    const held = ours.some((x) => !ask.canSwerve.includes(x));
    panel.innerHTML = top(view) + `<div class="controls">${title}
      <p>${who(ask.attacker)} and ${who(ask.defender)} are heading straight at each other.</p>
      <p class="hint">${ours.length && !watching() ? held ? "A dead horse holds your team in line, so it stays the course. " : "Your pick is in. " : ""}Waiting for ${[...new Set(ask.waiting.map((x) => nameOf(view, x)))].join(" and ")}.</p></div>`;
    return;
  }
  const rival = f === ask.attacker ? ask.defender : ask.attacker;
  const button = (pick, label) => `<button type="button" data-swerve="${pick}">${label}</button>`;
  panel.innerHTML = top(view, f) + `<div class="controls">${title}
    <h3 class="faction-${f}"><span class="swatch"></span><span class="cap">${who(f)}</span> against ${who(rival)}</h3>
    <p class="hint">${ours.length > 1 ? `Only ${who(f)}'s driver should look now.` : "Your pick is secret until both are in."}${ask.canSwerve.includes(rival) ? "" : ` A dead horse holds ${who(rival)}'s team in line: it can only stay.`}</p>
    <div class="actions swerves">${button("left", "← Swerve left")}${button("stay", "Stay the course")}${button("right", "Swerve right →")}</div>
    <ul class="hint">
      <li><b>One stays, one swerves:</b> the chicken strains the team for ${ask.points} points and loses ${ask.points} endurance. The other is unhurt.</li>
      <li><b>Both stay:</b> a head-on crash. Each takes a horse injury and wheel damage, both rolled at +2.</li>
      <li><b>Both swerve:</b> a miss if both go left or both go right. One left and one right is the same spot, so they crash.</li>
    </ul>
    <p class="hint"><a href="/rules/figure8#chicken" target="_blank" rel="noopener">Rules for chicken</a></p></div>`;
  panel.querySelectorAll("[data-swerve]").forEach((b) => b.addEventListener("click", () => {
    panel.querySelectorAll("[data-swerve]").forEach((x) => { x.disabled = true; });
    api.swerve(f, b.dataset.swerve).then(refresh).catch(fail);
  }));
}

/// 16.2: the dragged driver's one chance to cut free, or to hang on hoping his team carries him over the line.
function renderCutLoose(view, ask) {
  const f = ask.faction;
  if (!mine(view, f)) return waiting(view, f, "decides: cut free or hang on");
  const hits = view.conditions?.weather === "mud" ? "a third of a die" : "half a die";
  const odds = ask.chance >= 1 ? "certain" : ask.chance <= 0 ? "no chance" : `${Math.round(ask.chance * 100)}%`;
  panel.innerHTML = top(view, f) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span><span class="cap">${who(f)}</span>'s driver is dragged</h2>
    <p>Cutting free needs <b>${ask.need} or less</b> on 2 dice (${odds}): his ${ask.hitsLeft} hits left, plus his driver modifier.</p>
    <ul class="hint">
      <li><b>Cut free:</b> freed, he's dragged as far as the roll, then he's on foot and you send him for cover from next turn. Failing, he stays dragged.</li>
      <li><b>Hang on:</b> this is his only chance to cut free. Dragged, he takes ${hits} of hits each time his team moves and dies if dragged over a wreck. Alive when his team crosses the line, he still places.</li>
    </ul>
    <p class="hint"><a href="/rules/advanced#runaways" target="_blank" rel="noopener">Dragged driver rules</a></p>
    <div class="actions"><button type="button" data-cut="true">Cut free</button><button type="button" data-cut="false">Hang on</button></div></div>`;
  panel.querySelectorAll("[data-cut]").forEach((b) => b.addEventListener("click", () => {
    api.cutLoose(f, b.dataset.cut === "true").then(refresh).catch(fail);
  }));
}

/// 17.6: every driver on foot moves at once, after the turn; this player has none to send.
function renderFootWaiting(view) {
  const owners = [...new Set(view.footMoves.map((a) => nameOf(view, a.faction)))];
  panel.innerHTML = top(view, null) + `<div class="controls"><h2>Drivers on foot</h2>
    <p class="hint">${view.footMoves.map((a) => who(a.faction)).join(", ")}: on foot, about to run. Waiting for ${owners.join(", ")}.</p></div>`;
}

/// Fewest MFs still needed to finish on a clear track, from the table sent with it.
const mfToFinish = (c) => track.finishMFs[c.cornersEntered]?.[c.team] ?? 0;

/// Finishers by place, then the running by the fewest MFs they still need, then those out of it.
/// Equal counts are a tie; inner lane first, so rows don't jump with each turn's draw.
function finishingOrder(view) {
  const finishers = view.standings.map((f) => view.chariots.find((c) => c.faction === f));
  const lane = (c) => track.squares[c.team].lane;
  const rest = view.chariots.filter((c) => c.status !== "finished")
    .sort((a, b) => (a.status !== "racing") - (b.status !== "racing") || mfToFinish(a) - mfToFinish(b) || lane(a) - lane(b));
  return [...finishers, ...rest];
}

const raceRanks = (view) => new Map(finishingOrder(view).map((c, i) => [c.faction, i]));

/// The leader's fans cheer; those of the last chariot still racing, and of any that went out, slump. Nobody does before the
/// first corner, where the order is mostly the starting lanes. A leader who went out leads nothing.
function moodOf(chariots, ranks) {
  if (!chariots.some((c) => c.cornersEntered)) return {};
  const inIt = chariots.filter((c) => c.status === "racing" || c.status === "finished").sort((a, b) => ranks.get(a.faction) - ranks.get(b.faction));
  const last = inIt.length > 1 && inIt.at(-1).status === "racing" ? [inIt.at(-1)] : [];
  return { first: inIt[0]?.faction, glum: [...last, ...chariots.filter((c) => !inIt.includes(c))].map((c) => c.faction) };
}

/// The place to print: chariots needing the same MFs share one, where `raceRanks` gives each its own row.
function placeOf(view, f) {
  const c = view.chariots.find((x) => x.faction === f);
  if (c.status !== "racing") return raceRanks(view).get(f) + 1;
  return view.standings.length + view.chariots.filter((x) => x.status === "racing" && mfToFinish(x) < mfToFinish(c)).length + 1;
}

const chariotLabel = (view) => (f) => {
  const c = view.chariots.find((x) => x.faction === f);
  return `<span class="faction-${f}"><span class="swatch"></span>${esc(c?.stats?.name ?? who(f))}${c && UUID.test(c.owner) ? ` · ${esc(c.ownerName ?? names[c.owner] ?? "")}` : ""}</span>`;
};
const UUID = /^[0-9a-f-]{36}$/i;

function renderOver(view) {
  const rows = finishingOrder(view).map((c, i) => {
    const note = c.status === "finished" ? `${c.finishRemaining} MF left` : c.status === "flipped" ? "flipped" : c.status === "runaway" ? "flipped, team running" : mfShort(view.recap, c.faction) ?? "did not finish";
    return `<li class="faction-${c.faction} ${c.status}"><span class="place">${ordinal(endPosition(view, c.faction) ?? i + 1)}</span>
      <span class="swatch" title="${c.faction}"></span>${raceLogo(c.owner)}<span class="name">${c.stats?.name ? `${esc(c.stats.name)} · ` : ""}${teamName(c.owner, esc(c.ownerName))}${teamTheme(c.owner)}</span><span class="note">${note}</span></li>`;
  }).join("");
  panel.innerHTML = `<div class="live-info">${card}</div><div class="controls"><h2>Race over</h2>
    ${room?.mulligans ? `<p class="uncounted">${ownerIsMe() ? UNCOUNTED : UNCOUNTED_WATCHING}</p>` : ""}
    <ol class="standings">${rows}</ol>
    <p class="hint">Finishers by MFs left at the line, then draw order; the running by the fewest MFs they still needed, ties inner lane first. <a href="/rules#finish" target="_blank" rel="noopener">The finish</a></p>
    ${recapHTML(view.recap, view.standings[0], { replay: online() })}
    ${moneyHTML(room?.book?.settlement, me?.id, chariotLabel(view))}
    ${carryOverHTML(room?.carryOver, me?.id, chariotLabel(view))}
    ${online() ? `<p class="replay-links"><button type="button" class="primary" data-results-open>Full results</button> ${replayControls()}</p>${replayMode ? `<a class="button" href="/lobby">Lobby</a>` : rematchControls()}` : ""}</div>`;
  panel.querySelector("#rematch")?.addEventListener("click", () =>
    api.rematch().then((next) => { location.href = `/r/${next.code}`; }).catch(fail));
}

/// Only a race with one player can have a mulligan.
const ownerIsMe = () => room.members.some((m) => m.id === me?.id && !m.bot);

const replayURL = () => `${location.origin}/r/${room.code}/replay`;

function replayControls() {
  const watch = replayMode ? `<button type="button" data-replay-again>Play again</button>` : `<a class="button" href="/r/${room.code}/replay">Watch the replay</a>`;
  return `${watch} <button type="button" data-share>Copy replay link</button>`;
}

async function share(button) {
  try {
    await navigator.clipboard.writeText(replayURL());
    button.textContent = "Link copied";
  } catch {
    prompt("Copy the replay link", replayURL());
  }
}

function rematchControls() {
  const back = `<a class="button" href="/lobby">Back to lobby</a>`;
  if (room.rematch) return `<p class="hint">${room.host === me.id ? "You" : esc(names[room.host] ?? "The host")} started a rematch.</p>
    <a class="button" href="/r/${room.rematch}">Go to the rematch</a> ${back}`;
  if (room.host !== me.id) return back;
  return `<button type="button" id="rematch" title="Same track, seats and rules; everyone here joins the new race">Rematch</button> ${back}`;
}

function raceState(view) {
  if (view.stage.kind === "over") return "race over";
  if (view.finalTurn) return "final turn";
  if (view.markers.dolphins === 0 && view.markers.eggs === 1) return "last stretch";
  return `${6 - view.markers.eggs - view.markers.dolphins} of 6 half laps led`;
}

/// What the race waits on from this player, and a key that changes with each new ask.
function waitingOnMe(view) {
  if (online() && room.members.find((m) => m.id === me.id)?.away) return [null];
  if (view.showdown) return view.showdown.waiting.some((f) => mine(view, f)) ? ["chicken showdown", `s${view.eventCount}`] : [null];
  const defender = (view.phase?.pendingAttack ?? view.wreckRam)?.defender;
  if (defender) return mine(view, defender) ? ["defence", `d${view.eventCount}`] : [null];
  if (view.cutLoose) return mine(view, view.cutLoose.faction) ? ["dragged driver", `c${view.eventCount}`] : [null];
  if (view.footMoves?.length) return view.footMoves.some((a) => mine(view, a.faction)) ? ["driver on foot", `f${view.turn}`] : [null];
  if (view.stage.kind === "orders") {
    return view.awaitingOrders.some((f) => mine(view, f)) ? ["Turn Speeds", `o${view.turn}`] : [null];
  }
  const f = view.stage.faction;
  if (f && (view.stage.kind === "awaitingStart" || view.stage.kind === "moving") && mine(view, f)) return ["move", `m${view.turn}${f}`];
  return [null];
}

async function useTrack(id) {
  if (!id || track?.id === id) return;
  track = await api.track(id);
  drawTrack(board, track);
  zoom.reset();
}

/// Squares are a few pixels wide on a phone's whole-track view: too small to tap, or to see who is attacking.
function closeIn(view) {
  const chariot = (faction) => view.chariots.find((c) => c.faction === faction);
  const attacked = view.wreckRam ?? view.phase?.pendingAttack;
  if (attacked) {
    if (mine(view, attacked.defender) || view.showdown && mine(view, attacked.attacker)) zoom.frame([attacked.defender, view.stage.faction].map(chariot).filter(Boolean).flatMap((c) => [c.team, c.car]));
  } else if (view.footMoves?.some((a) => mine(view, a.faction))) {
    zoom.frame([view.footMoves.find((a) => mine(view, a.faction)).square], 3);
  } else if (view.stage.kind === "moving" && mine(view, view.stage.faction)) {
    const mover = chariot(view.stage.faction);
    zoom.frame([...ahead(track, mover.team, view.phase.remaining), mover.car]);
  }
}

const teamsIn = (view) => view.chariots.map((c) => ({ faction: c.faction, theme: themeOf(c.owner)?.id }));

async function refresh(view, instant = false) {
  view ??= await api.race();
  // An action's reply holds only the events it made. Attacking mid-plot commits the path first and keeps only the
  // attack's reply, so the path's events are missing: playback would replay the attack from where the move began.
  if (online() && seen != null && view.eventCount - view.events.length > seen) view = (await api.room(seen)).race ?? view;
  setChariotNames(view.chariots, names);
  await useTrack(view.trackID);
  seatFans(teamsIn(view));
  latest = view;
  if (online()) announce(...waitingOnMe(view));
  rewindBar.hidden = !online() || replayMode;
  const undoBox = document.querySelector('[data-setting="allowUndo"]');
  undoBox.disabled = room?.rules?.undo === false;
  undoBox.parentElement.title = undoBox.disabled ? "Undo is off for this race" : "";
  // The reachability map goes with undo, and neither is allowed by the book (11.4).
  const reachBox = document.querySelector('[data-setting="showReach"]');
  reachBox.disabled = room?.rules?.undo === false || !!room?.rules?.byTheBook;
  reachBox.parentElement.title = reachBox.disabled ? "The reachability map is off for this race" : "Shade every square your move can reach; click one for the cheapest route there. R toggles it.";
  if (rewind) {
    rewindBar.classList.add("behind");
    return;
  }
  if (playback || interlude) return;
  plotter?.stop();
  plotter = null;
  const fresh = takeNewEvents(view);
  const frames = instant ? [] : playbackFrames(drawn, view, fresh);
  let heard = 0;
  const hear = (to) => {
    playEvents(fresh.events.slice(heard, to), fresh.dice.slice(heard, to));
    heard = to;
  };
  let staged = 0;
  const stage = async (to) => {
    const next = fresh.events.slice(staged, to);
    staged = Math.max(staged, to);
    await playShowdowns(view, next);
  };
  if (frames.length) {
    const before = drawn;
    const skipped = await play(frames, (fr) => {
      drawFrame(before, view, fresh, fr);
      hear(fr.to);
    }, (fr) => stage(fr.to));
    markPlayed(fresh.id);
    if (rewind) return;
    if (!skipped) hear(fresh.events.length);
    if (latest !== view) {
      drawn = view;
      return refresh(latest, skipped);
    }
  } else if (!instant) {
    if (drawn) await stage(fresh.events.length);
    hear(fresh.events.length);
  }
  if (view.showdown && drawn && !instant && !rewind) {
    const { attacker, defender } = view.showdown, key = `${attacker}>${defender}`;
    if (announcedShowdown !== key) {
      announcedShowdown = key;
      interlude = true;
      try { await chickenTime(); } finally { interlude = false; }
    }
  } else if (!view.showdown) announcedShowdown = null;
  if (rewind) return;
  if (latest !== view) {
    drawn = view;
    return refresh(latest);
  }
  drawn = view;
  if (!chartsPanel.hidden) showCharts(true);
  if (!tote.el.hidden) tote.show(true);
  // The tote comes up by itself once: for a watcher when betting opens, or when the season page sent you here for it.
  if (room?.book && toteShown !== room.code && ((room.book.window === "pre" && !room.book.bettor) || new URLSearchParams(location.search).has("tote"))) {
    toteShown = room.code;
    tote.show(true);
  }
  if (!info.el.hidden) info.show(true);
  show(view);
  // Phones drop the race and track: there is no room, and Race info has them.
  const span = (className, textContent) => Object.assign(document.createElement("span"), { className, textContent });
  const state = raceState(view);
  status.replaceChildren(replayMode ? "Replay · " : watching() ? "Watching · " : "",
    span("roomy", `${room ? `Race ${room.code} · ` : ""}${track.name} · `), `turn ${view.turn}`,
    span("roomy", ` · ${state}${room?.mulligans ? " · doesn't count" : ""}`), span("tight", ` · ${state}`.replace(/(\d) of (\d) half laps led$/, "$1/$2 half laps")));
  // The weather leads the status line, so a narrow screen clips the rest, not it; it opens Conditions in Race info.
  const sky = skyBadge(view.conditions);
  if (sky) status.prepend(sky);
  if (view.stage.kind === "over") renderOver(view);
  else if (view.wreckRam) renderDefence(view, view.wreckRam);
  else if (view.cutLoose) renderCutLoose(view, view.cutLoose);
  else if (view.footMoves?.length) {
    const ask = view.footMoves.find((a) => mine(view, a.faction));
    if (!ask) renderFootWaiting(view);
    else plotter = new FootPlotter({ board, panel, track, view, ask, top, onCommitted: refresh, onError: fail, mulligan });
  }
  else if (view.stage.kind === "orders") renderOrders(view);
  else if (view.stage.kind === "awaitingStart") renderAwaitingStart(view);
  else if (view.showdown) renderShowdown(view, view.showdown);
  else if (view.phase.pendingAttack) renderDefence(view, view.phase.pendingAttack);
  else if (!mine(view, view.stage.faction)) waiting(view, view.stage.faction, "moving");
  else {
    // An undone "Move so far" comes back less its last step.
    const steps = replot ?? view.undone?.slice(0, -1);
    replot = null;
    plotter = new MovePlotter({ board, panel, track, view, show, top, onCommitted: refresh, onError: fail, strict: !!room?.rules?.byTheBook,
      reachable: !room?.rules?.byTheBook && room?.rules?.undo !== false, mulligan, replot: steps });
  }
  if (phone.matches) closeIn(view);
  if (room?.book && !replayMode) {
    const field = () => {
      tote.show(false);
      openFieldBets(room, view, names, startLane, { onError: fail, onChange: () => loadRoom().catch(fail) });
    };
    renderBook(panel, room, view, names, { onOpenField: field, onError: fail, onChange: () => loadRoom().catch(fail) });
    // The field comes up as the betting form once per window, until bets are placed or it's closed.
    const due = room.book.window && room.book.bettor && !room.book.placed;
    if (due && fieldShown !== `${room.code}:${room.book.window}`) {
      fieldShown = `${room.code}:${room.book.window}`;
      field();
    }
  }
  const key = room?.code ?? `demo${demoRace}`;
  if (view.stage.kind === "over") {
    // Opening a finished race on its results skips the scene: the podium is right there.
    if (!openingOnResults) winnerScene(view, key, view.standings.map((f) => view.chariots.find((c) => c.faction === f)));
    // The results page comes up once, under the winner scene; the board is a click away.
    if (online() && !replayMode && (once(`${key}:results`) || resultsOpen())) showResults(true).catch(fail);
  }
  else if (view.turn === 1 && view.stage.kind === "orders" && !room?.book && !room?.rules?.firstRace) revealBuilds(view, key, (c) => track.squares[c.team].lane);
}

/// 10.1: corners count in race order, so backing out of one and re-entering it counts once.
function entersCorner(id, entered) {
  const corners = track.segments.filter((s) => s.kind === "corner").map((s) => s.id);
  return corners.length > 0 && track.squares[id].segment === corners[entered % corners.length];
}

/// The numbers for a finished move; null for a runaway's, or in a race logged before table snapshots.
function factsOf({ view, s, declared, table }) {
  const d = declared.findLast((x) => x.faction === s.faction && x.at >= s.from);
  if (!d || !table.exact) return null;
  const { at } = replay(view.lineUp, view.events, d.at, d.at, entersCorner);
  const start = chariotsAt(view, d.at, view.chariots, at);
  for (const c of start.chariots) c.cornersEntered = at[c.faction].cornersEntered;
  const row = (t) => t.chariots.find((c) => c.faction === s.faction);
  return moveFacts({ d, events: view.events.slice(d.at, s.to), before: row(start), after: row(table), track, dry: !view.conditions,
    places: [start, table].map((t) => placeOf(t, s.faction)) });
}

function showStep() {
  const { view, steps, i } = rewind;
  const s = steps[i];
  // Trails and clashes build up over the game turn, as on the live board; a new turn clears them.
  const turnFrom = steps.find((x) => x.turn === s.turn).from;
  const { at, trails, clashes, wrecks, drivers, markers } = replay(view.lineUp, view.events, turnFrom, s.to, entersCorner, { eggs: 3, dolphins: 3 });
  drawLapMarkers(board, track, markers);
  const chariots = view.chariots.map((c) => ({ ...c, ...at[c.faction], next: {}, active: c.faction === s.faction,
    ownerName: names[c.owner] ?? c.owner }));
  drawChariots(board, track, chariots);
  drawWrecks(board, track, wrecks, Object.values(drivers), chariots);
  const declared = (view.declared ?? []).filter((d) => d.turn === s.turn && (s.faction ? d.at < s.to : d.at <= s.to));
  drawHistory(board, track, trails, clashes, declared);
  drawCombat(board, track, null, chariots);
  const table = chariotsAt(view, s.to, view.chariots, at);
  for (const c of table.chariots) c.cornersEntered = at[c.faction].cornersEntered;
  rosterAt(table, s.faction, movedSoFar(declared));
  playEvents(view.events.slice(s.from, s.to), view.dice.slice(s.from, s.to));
  const cdm = (t, f) => t.chariots.find((c) => c.faction === f).stats.driver.currentModifier;
  const logged = view.events.slice(s.from, s.to).map((e, k) => e.cornerStrain && table.exact
    ? withCdm(e, [chariotsAt(view, s.from + k, view.chariots, at), table].map((t) => cdm(t, e.cornerStrain._0))) : e);
  if (table.exact) withHealth(logged, table.chariots);
  const facts = factsOf({ view, s, declared, table });
  const past = resultCard(logged, 100000 + i, view.dice.slice(s.from, s.to), { acked: true, attack: lastAttack(view.events.slice(0, s.from)) });
  panel.innerHTML = `<div class="live-info">${past}</div><div class="controls"><h2>${replayMode ? "Replay" : "Looking back"}: turn ${s.turn}, ${s.faction ? who(s.faction) : "move in progress"}</h2>
    ${facts ? moveCard(facts) : `<p class="hint">${table.exact ? "The board, table and results are as they were after this move."
      : "The board and results are as they were after this move. The table shows the chariots as they are now."}</p>`}</div>`;
  rewindBar.querySelector(".where").textContent = `${i + 1} / ${steps.length}`;
  drawReplayBar();
}

/// `{ at }` is an event index, `{ i }` a step index.
const target = (dir, steps) => dir?.at >= 0 ? steps.findIndex((s) => dir.at < s.to) : dir?.i >= 0 ? Math.min(dir.i, steps.length - 1)
  : dir?.turn >= 0 ? steps.findLastIndex((s) => s.turn === dir.turn) : -1;

async function step(dir) {
  if (dir === "live" && !rewind && skipPlayback()) return;
  if (dir === "live" || dir === "end") {
    // A replay's finish opens the results, unless ⏭ asked only for the final board.
    const wasAt = rewind != null;
    rewind = null;
    rewindBar.classList.remove("looking", "behind");
    rewindBar.querySelector(".where").textContent = "";
    if (replayMode) setAutoplay(false);
    if (wasAt || !replayMode) await refresh(latest ?? undefined, true);
    if (replayMode && dir === "live") await showResults(true);
    return drawReplayBar();
  }
  if (!rewind) {
    if (dir !== "start" && dir > 0) return;
    skipPlayback();
    const view = (await api.room(0)).race;
    if (!Object.keys(view.lineUp ?? {}).length) return fail(new Error("This race started before looking back was added."));
    const steps = replaySteps(view.events);
    const last = steps.at(-1)?.faction ? steps.length - 1 : steps.length - 2;
    if (last < 0) return;
    const at = target(dir, steps);
    rewind = { view, steps, i: at >= 0 ? Math.min(at, last) : dir === "start" ? 0 : last };
    rewindBar.classList.add("looking");
    return showStep();
  }
  const jump = target(dir, rewind.steps);
  const i = jump >= 0 ? jump : dir === "start" ? 0 : rewind.i + dir;
  if (i < 0) return;
  if (i >= rewind.steps.length || (i === rewind.steps.length - 1 && !rewind.steps[i].faction)) return step("live");
  rewind.i = i;
  // Forward onto a head-on ram, or straight to it from a "Watch" link, plays its interlude; a fast replay leaves it out.
  if ((dir === 1 || dir.at >= 0) && replaySpeed <= 2) {
    const s = rewind.steps[i];
    await playShowdowns(rewind.view, rewind.view.events.slice(s.from, s.to));
    if (!rewind) return;
  }
  showStep();
}

/// ⏪ ⏩ jump by game turn, to the end of a turn, with every move of that turn on the board: forward from the
/// middle of a turn goes to its end, back goes to the end of the turn before. Past the last turn is the finish.
function turnJump(delta) {
  const steps = rewind?.steps ?? timelineSteps;
  if (!steps.length) return;
  const i = rewind ? rewind.i : steps.length - 1;
  const turn = steps[i].turn;
  if (delta < 0) {
    const j = steps.findLastIndex((s) => s.turn < turn);
    return j < 0 ? step("start") : step({ i: j });
  }
  if (!rewind) return;
  const atEnd = steps[i + 1]?.turn !== turn;
  const j = steps.findLastIndex((s, k) => s.turn <= (atEnd ? turn + 1 : turn) && (s.faction || k < steps.length - 1));
  return j > i ? step({ i: j }) : step("end");
}

const turnEnds = (steps, i) => {
  const next = steps[i + 1];
  return !!steps[i] && (!next || next.turn !== steps[i].turn || (!next.faction && i + 1 === steps.length - 1));
};

function watchMoment(e) {
  const at = e.target.closest("[data-watch]")?.dataset.watch;
  const turn = e.target.closest("[data-watch-turn]")?.dataset.watchTurn;
  if (at == null && turn == null) return;
  if (resultsOpen()) showResults(false);
  if (replayMode) setAutoplay(false);
  document.getElementById("board-wrap").scrollIntoView({ behavior: "smooth", block: "start" });
  step(at != null ? { at: Number(at) } : { turn: Number(turn) }).catch(fail);
}
panel.addEventListener("click", watchMoment);

/// The results page: one screen for the whole race once it is over, over the board until closed.
const resultsView = document.getElementById("results");
let seasonCache = null;
const resultsOpen = () => !resultsView.hidden;
const racePath = () => `/r/${room.code}${replayMode ? "/replay" : ""}`;

async function showResults(open) {
  if (!open) {
    resultsView.hidden = true;
    document.body.classList.remove("results-open");
    if (location.pathname.endsWith("/results")) history.replaceState(null, "", racePath());
    return;
  }
  const view = latest;
  if (!room || view?.stage.kind !== "over") return;
  if (replayMode) setAutoplay(false);
  const id = room.rules?.season;
  if (id && seasonCache?.id !== id) seasonCache = await api.season(id).catch(() => null);
  const ordered = finishingOrder(view).map((c) => ({ ...c, ownerName: names[c.owner] ?? c.ownerName }));
  resultsView.innerHTML = resultsHTML({ room, view, ordered, names, me, track, season: id ? seasonCache : null, live: !replayMode });
  resultsView.hidden = false;
  document.body.classList.add("results-open");
  if (!location.pathname.endsWith("/results")) history.replaceState(null, "", `/r/${room.code}/results`);
  window.scrollTo({ top: 0 });
}

resultsView.addEventListener("click", (e) => {
  watchMoment(e);
  if (e.target.closest("[data-results-close]")) showResults(false);
  if (e.target.closest("[data-results-watch]")) {
    showResults(false);
    step("start").then(() => setAutoplay(true)).catch(fail);
  }
  const copy = e.target.closest("[data-results-share]");
  if (copy) {
    const url = `${location.origin}/r/${room.code}/results`;
    navigator.clipboard.writeText(url).then(() => { copy.textContent = "Link copied"; }).catch(() => prompt("Copy the results link", url));
  }
  if (e.target.closest("[data-rematch]")) api.rematch().then((next) => { location.href = `/r/${next.code}`; }).catch(fail);
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && resultsOpen() && !document.querySelector(".scene")) showResults(false);
});

rewindBar.addEventListener("click", (e) => {
  const dir = e.target.closest("[data-step]")?.dataset.step;
  if (dir) step(["live", "start"].includes(dir) ? dir : Number(dir)).catch(fail);
});

/// Move steps on the timeline; marks for big hits, wrecks and lead changes.
let timelineSteps = [];
function drawReplayBar() {
  if (!replayMode) return;
  const n = Math.max(timelineSteps.length - 1, 1);
  const i = rewind ? rewind.i : n;
  const pct = `${(i / n) * 100}%`;
  replayBar.querySelector(".done").style.width = pct;
  replayBar.querySelector(".thumb").style.left = pct;
  replayBar.querySelector(".timeline").setAttribute("aria-valuenow", i + 1);
  const s = rewind?.steps[rewind.i];
  const where = replayBar.querySelector(".where");
  const ends = !!s && turnEnds(rewind.steps, rewind.i);
  where.textContent = s ? `Turn ${s.turn} / ${latest.turn}${ends ? " · end" : ""}` : "Finish";
  where.classList.toggle("turn-end", ends);
  where.title = ends ? `End of turn ${s.turn}: every move of the turn is on the board` : "";
}

function drawReplayMarks(recap) {
  const steps = timelineSteps;
  const n = Math.max(steps.length - 1, 1);
  const pos = (at) => `${(Math.max(steps.findIndex((s) => at < s.to), 0) / n) * 100}%`;
  const turnStart = (turn) => `${(Math.max(steps.findIndex((s) => s.turn === turn), 0) / n) * 100}%`;
  const leads = (recap?.leaders ?? []).filter((l, i, all) => i && all[i - 1].leader !== l.leader)
    .map((l) => `<i class="lead" style="left:${turnStart(l.turn + 1)}" title="Turn ${l.turn}: ${who(l.leader)} takes the lead"></i>`);
  const hits = (recap?.hits ?? []).map((h) => `<i class="hit" style="left:${pos(h.at)}" title="Turn ${h.turn}: ${who(h.attacker)} hits ${who(h.defender)}"></i>`);
  const wrecks = (recap?.wrecks ?? []).map((w) => `<i class="wreck" style="left:${pos(w.at)}" title="Turn ${w.turn}: ${who(w.faction)} wrecks"></i>`);
  replayBar.querySelector(".marks").innerHTML = [...leads, ...hits, ...wrecks].join("");
  const timeline = replayBar.querySelector(".timeline");
  timeline.setAttribute("aria-valuemin", 1);
  timeline.setAttribute("aria-valuemax", steps.length);
}

function setAutoplay(on) {
  clearTimeout(autoplay);
  autoplay = null;
  replayBar.querySelector(".play").textContent = on ? "Pause" : "Play";
  if (!on) return;
  // The end of each game turn holds a little longer, for a look at the whole turn: about 2 s more at 1×.
  const hold = rewind && turnEnds(rewind.steps, rewind.i) ? 2000 / Math.sqrt(replaySpeed) : 0;
  autoplay = setTimeout(async () => {
    if (!rewind) return setAutoplay(false);
    await step(1).catch(fail);
    if (rewind && autoplay) setAutoplay(true);
  }, 1600 / replaySpeed + hold);
}

async function startReplay(code) {
  api.useRoom(code);
  room = await api.room();
  names = Object.fromEntries(room.members.map((m) => [m.id, m.name]));
  setRaceLogos(room);
  setTeams(room.members);
  await useTrack(room.trackID);
  seatFans(room.race ? teamsIn(room.race) : []);
  if (room.race?.stage?.kind !== "over") {
    status.textContent = `Race ${room.code}`;
    panel.innerHTML = `<div class="controls"><h2>Not finished yet</h2><p class="hint">A replay opens once the race is over.</p>
      <a class="button" href="/r/${room.code}">Watch it live</a></div>`;
    return;
  }
  replayMode = true;
  setChariotNames(room.race.chariots, names);
  latest = room.race;
  seen = room.race.eventCount;
  rewindBar.hidden = true;
  replayBar.hidden = false;
  status.textContent = `Replay · Race ${room.code} · ${track.name}`;
  timelineSteps = replaySteps((await api.room(0)).race.events);
  drawReplayMarks(room.race.recap);
  const query = new URLSearchParams(location.search);
  // A finished race opens on its results; Watch the race plays it from the start (?watch goes straight there).
  if (query.has("watch")) {
    await step("start");
    setAutoplay(!query.has("paused"));
  } else {
    openingOnResults = true;
    await refresh(latest, true).finally(() => { openingOnResults = false; });
    await showResults(true);
  }
}

replayBar.addEventListener("click", (e) => {
  if (resultsOpen() && e.target.closest("[data-step], [data-turn], .play, .timeline")) showResults(false);
  const dir = e.target.closest("[data-step]")?.dataset.step;
  if (dir) {
    if (dir !== "start") setAutoplay(false);
    return step(["start", "end"].includes(dir) ? dir : Number(dir)).catch(fail);
  }
  const turn = e.target.closest("[data-turn]")?.dataset.turn;
  if (turn) {
    setAutoplay(false);
    return turnJump(Number(turn))?.catch(fail);
  }
  if (e.target.closest(".play")) {
    if (autoplay) return setAutoplay(false);
    return (rewind ? Promise.resolve() : step("start")).then(() => setAutoplay(true)).catch(fail);
  }
  if (e.target.closest(".share")) return share(e.target.closest(".share"));
  if (e.target.closest(".results")) return showResults(true).catch(fail);
  const timeline = e.target.closest(".timeline");
  if (timeline) {
    const box = timeline.getBoundingClientRect();
    const i = Math.round(Math.min(Math.max((e.clientX - box.left) / box.width, 0), 1) * (timelineSteps.length - 1));
    step({ i }).catch(fail);
  }
});
replayBar.querySelector(".speed").addEventListener("change", (e) => {
  replaySpeed = Number(e.target.value);
  if (autoplay) setAutoplay(true);
});
panel.addEventListener("click", (e) => {
  if (e.target.closest("[data-results-open]")) showResults(true).catch(fail);
  if (e.target.closest("[data-share]")) share(e.target.closest("[data-share]"));
  if (e.target.closest("[data-replay-again]")) step("start").then(() => setAutoplay(true)).catch(fail);
});
document.addEventListener("keydown", (e) => {
  if (!replayMode || e.target.closest("input, select, textarea") || document.querySelector(".scene") || resultsOpen()) return;
  if (e.key === " ") { e.preventDefault(); replayBar.querySelector(".play").click(); }
  else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
    e.preventDefault();
    setAutoplay(false);
    const delta = e.key === "ArrowLeft" ? -1 : 1;
    (e.shiftKey ? turnJump(delta) : step(delta))?.catch(fail);
  } else if (e.key === "Home" || e.key === "End") {
    e.preventDefault();
    if (e.key === "End") setAutoplay(false);
    step(e.key === "Home" ? "start" : "end").catch(fail);
  }
});

/// Side drawers share the right edge, so opening one closes the other.
const drawers = [];

function drawer(id, buttonId, fill) {
  const el = document.getElementById(id);
  const button = document.getElementById(buttonId);
  const d = {
    el, button,
    show(open) {
      if (open) for (const other of drawers) if (other !== d) other.show(false);
      el.hidden = !open;
      button.setAttribute("aria-expanded", String(open));
      if (open && track) el.querySelector(".body").innerHTML = fill();
    },
  };
  button.addEventListener("click", () => d.show(el.hidden));
  el.querySelector("[data-close]").addEventListener("click", () => d.show(false));
  drawers.push(d);
  return d;
}

const charts = drawer("charts", "charts-button", () => allCharts(track));
function showChart(id) {
  charts.show(true);
  const chart = document.getElementById(id);
  if (!chart) return;
  chart.classList.add("linked");
  chart.scrollIntoView();
  chart.querySelector("summary").focus({ preventScroll: true });
}
document.addEventListener("click", (e) => {
  const link = e.target.closest('a[href^="/lobby#chart-"]');
  if (!link || e.metaKey || e.ctrlKey || e.shiftKey) return;
  e.preventDefault();
  showChart(link.hash.slice(1));
});
const info = drawer("race-info", "info-button", () => conditionsSection(drawn ?? latest, (f) => who(f),
  (c) => !online() || c.owner === me?.id) + raceInfo(track, room, names, me));
document.addEventListener("click", (e) => {
  if (!e.target.closest("[data-conditions]")) return;
  info.show(true);
  info.el.querySelector("#conditions")?.scrollIntoView({ block: "start" });
});
info.el.addEventListener("click", async (e) => {
  const hand = e.target.closest("[data-hand-over]");
  if (hand) {
    const who = names[hand.dataset.handOver] ?? "this player";
    if (!confirm(`Hand ${who}'s chariots over? ${hand.title[0].toUpperCase()}${hand.title.slice(1)}. They can take back any still racing.`)) return;
    await api.handOver(hand.dataset.handOver).then(() => { info.show(false); return loadRoom(); }).catch(fail);
  }
  if (e.target.closest("[data-leave-race]")) {
    if (!confirm("Leave this race? You can rejoin from the race link to take your chariots back.")) return;
    await api.leave().then(() => { location.href = "/lobby"; }).catch(fail);
  }
});
const tote = drawer("tote", "tote-button", () => toteBoard(room, latest, names, startLane, timerEnds));
/// Program numbers are the starting lanes.
const startLane = (c) => track.squares[latest?.lineUp?.[c.faction]?.team ?? c.team]?.lane ?? 0;
let toteShown = null;
let fieldShown = null;
setInterval(tickTote, 500);
const showCharts = charts.show;
const chartsPanel = charts.el;
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && skipPlayback()) return;
  if (e.key === "Escape") for (const d of drawers) if (!d.el.hidden) d.show(false);
});

reportContext(() => ({ race: room?.code, version: room?.version }));
problemContext(() => ({ race: room?.code ?? (latest ? "Hot-seat demo" : undefined), turn: latest?.turn }));

const handlers = { onError: fail, onChange: () => loadRoom(), onDefaults: async (theme, name) => showPlayer(await api.setDefaults(theme, name)) };

/// Rule 11 countdown for whoever the race waits on, and the way back for a player marked away.
const turnTimer = document.getElementById("turn-timer");
const awayBanner = document.getElementById("away-banner");
const pauseBanner = document.getElementById("pause-banner");
const pauseButton = document.getElementById("pause-race");
let timerEnds = null;
const clockTime = (iso) => new Date(iso).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
/// Issue 105: the server holds the pause; the timer shows the seconds it froze with.
function drawPause() {
  const p = room?.pause;
  if (!!p !== document.body.classList.contains("paused")) wakePlayback();
  document.body.classList.toggle("paused", !!p);
  pauseBanner.hidden = !p;
  if (p) {
    pauseBanner.querySelector("p").innerHTML = `<b>Paused</b> by ${esc(p.name)} at ${clockTime(p.at)}${p.until ? `, resumes by itself at ${clockTime(p.until)}` : ""}. Nothing can be played until it resumes.`;
    pauseBanner.querySelector(".resume").hidden = !(me && (me.id === p.by || me.id === room.host));
  }
  pauseButton.hidden = !!p || room?.pausesLeft == null || room.pausesLeft <= 0;
  if (room?.solo) {
    pauseButton.textContent = "Pause";
    pauseButton.ariaLabel = null;
    pauseButton.title = "Stop the race for as long as you like. There's no limit when you race alone.";
    return;
  }
  const pauses = room?.pausesLeft ?? 0;
  pauseButton.innerHTML = `Pause <span class="count">${pauses}</span>`;
  pauseButton.ariaLabel = `Pause, ${pauses} left`;
  pauseButton.title = `Freeze the timers for everyone. You have ${pauses} left.`;
}
setInterval(() => drawTimer(), 250);
/// Loads still drawing (and replaying): the server holds a decision's timer until this browser has shown it.
let rendering = 0;
let readyFor = null;
function sayReady() {
  const key = room?.timerKey;
  if (!key || !me || rendering || playback || document.querySelector(".scene") || readyFor === key || !room.timerHeld?.includes(me.id)) return;
  readyFor = key;
  api.ready(key).catch(() => { readyFor = null; });
}
function drawTimer() {
  drawRoundLeft();
  sayReady();
  drawCountdown();
  const over = room?.race?.stage?.kind === "over";
  const mine = over ? null : room?.members.find((m) => m.id === me?.id);
  const frozen = room?.pause ? room.pause.timerLeft : undefined;
  const left = frozen !== undefined ? (frozen == null ? null : Math.ceil(frozen))
    : timerEnds == null ? null : Math.max(0, Math.ceil((timerEnds - Date.now()) / 1000));
  turnTimer.hidden = left == null;
  turnTimer.querySelector(".left").textContent = left == null ? "" : `${frozen !== undefined ? "⏸" : "⏱"} ${left}s`;
  turnTimer.classList.toggle("urgent", left != null && left <= 10);
  // A player who said they're away has "I'm back" at the top of the pane.
  awayBanner.hidden = (!mine?.away || !!mine.awayPick) && !mine?.left;
  // Redrawn every second: an unchanged alert must not be read out again.
  if (awayBanner.hidden || awayBanner.dataset.left === String(!!mine.left)) return;
  awayBanner.dataset.left = String(!!mine.left);
  awayBanner.querySelector("p").innerHTML = mine.left
    ? "<b>Your chariots are being driven for you.</b> You left, or they were handed over."
    : "<b>You're marked away.</b> Your decisions are made for you as soon as each one comes up.";
  awayBanner.querySelector(".back").textContent = mine.left ? "Take them back" : "I'm back";
}
let ticked = null;
function tick(left) {
  const second = Math.ceil(left);
  if (second === ticked) return;
  ticked = second;
  if (second >= 1 && second <= site.tickSeconds && !room?.pause) playSound("tick");
}
/// The same countdown beside the decision's buttons, when this browser has one to make.
function drawCountdown() {
  // The bets summary sits above the decision during the race; the countdown belongs to the decision.
  const controls = panel.querySelector(".controls:not(.book-summary .controls)");
  // Side-bet offers sit at the top of the decision but aren't it.
  const decides = controls?.querySelector("button:not([disabled]):not([hidden]):not([data-side-action]):not(.away-box *), form#orders");
  const left = room?.pause ? room.pause.timerLeft ?? null : timerEnds == null ? null : Math.max(0, (timerEnds - Date.now()) / 1000);
  let bar = controls?.querySelector(".countdown");
  // Only a decision of this player's, or the Turn Speeds everyone writes at once; not another mover's clock.
  const ours = !playback && !rewind && latest && (latest.stage.kind === "orders" || waitingOnMe(latest)[0]);
  if (left == null || !decides || !ours || watching()) { bar?.remove(); return; }
  tick(left);
  if (!bar) {
    bar = document.createElement("div");
    bar.className = "countdown";
    bar.setAttribute("role", "timer");
    bar.innerHTML = `<b></b><span class="bar"><i></i></span>`;
    const anchor = controls.querySelector(".actions:not(.attacks)") ?? controls.querySelector("form#orders button[type=submit], button:not([disabled]):not([hidden]):not([data-side-action]):not(.away-box *)");
    anchor.before(bar);
  }
  const total = room?.rules?.turnTimer ?? left;
  bar.querySelector("b").textContent = `${Math.ceil(left)}s`;
  bar.querySelector("i").style.width = `${Math.min(100, (left / Math.max(total, 1)) * 100)}%`;
  bar.classList.toggle("urgent", left <= Math.min(10, total / 3));
}
awayBanner.querySelector(".back").addEventListener("click", () => {
  const left = room?.members.find((m) => m.id === me?.id)?.left;
  (left ? api.join() : api.back()).then(() => loadRoom()).catch(fail);
});
pauseButton.addEventListener("click", () => api.pause().then(() => loadRoom()).catch(fail));
pauseBanner.querySelector(".resume").addEventListener("click", () => api.resume().then(() => loadRoom()).catch(fail));
/// The player's chariots are out, and not all by finishing.
function isWrecked() {
  const own = onBoard?.filter((c) => c.owner === me?.id) ?? [];
  return own.every((c) => c.status !== "racing") && own.some((c) => c.status !== "finished");
}
/// The steps of the move just taken back, for the next plotter.
let replot = null;
const mulligan = initMulligan({
  panel,
  onTake: async (step) => {
    try {
      replot = (await api.mulligan(step)).undone ?? null;
      await loadRoom();
      // The socket may have brought the race back, and a new plotter, before the reply.
      if (replot) plotter?.replot?.(replot);
    } catch (err) {
      fail(err);
    } finally {
      replot = null;
    }
  },
  onChange: () => plotter?.syncUndo?.(),
  isWrecked,
  isReplaying: () => playback != null && !panel.querySelector("[data-next-turn]"),
});
/// A mulligan took the race back: what this browser replayed and remembered since is gone, so it starts over from there.
function startOver() {
  skipPlayback();
  plotter?.stop();
  plotter = null;
  rewind = null;
  rewindBar.classList.remove("looking", "behind");
  rewindBar.querySelector(".where").textContent = "";
  seen = null;
  drawn = null;
  onBoard = null;
  declaredAttack = null;
  announcedShowdown = null;
  stack = [];
  card = "";
  lockedIn = { turn: 0, speeds: {} };
}
const showAway = initAway({
  panel,
  onAway: (kind) => api.away(kind).then(() => loadRoom()).catch(fail),
  onBack: () => api.back().then(() => loadRoom()).catch(fail),
});
const syncOnTimeout = () => {
  const mine = room?.members.find((m) => m.id === me?.id && !m.bot);
  if (mine && room.phase !== "lobby" && (mine.onTimeout ?? "book") !== settings.onTimeout) api.onTimeout(settings.onTimeout).catch(() => {});
};
document.addEventListener("ontimeout", syncOnTimeout);

async function loadRoom() {
  rendering += 1;
  try {
    await drawRoom();
  } finally {
    rendering -= 1;
  }
  sayReady();
}

async function drawRoom() {
  const fresh = await api.room(seen ?? undefined);
  const taken = fresh.mulligans ?? 0;
  // An answer from before the mulligan, overtaken on the way.
  if (mulligans != null && taken < mulligans) return;
  if (mulligans != null && taken > mulligans) startOver();
  mulligans = taken;
  room = fresh;
  // A first-time visitor only gets a player of their own on joining.
  if (me && fresh.you !== me.id) showPlayer(await api.me());
  // A pause restarts the hold for the same decision, so this browser must report again.
  if (!fresh.timerHeld?.includes(me?.id)) readyFor = null;
  timerEnds = fresh.timerLeft == null || fresh.pause ? null : Date.now() + fresh.timerLeft * 1000;
  setPresence(fresh);
  mulligan.show(fresh);
  showAway(fresh, me, !!fresh.race && waitsForNext(fresh.race));
  if (skipsWait()) wakePlayback();
  drawPause();
  drawTimer();
  syncOnTimeout();
  await useTrack(fresh.trackID);
  if (fresh.phase !== "racing") {
    seatFans();
    await loadThemes();
  }
  names = Object.fromEntries(fresh.members.map((m) => [m.id, m.name]));
  setRaceLogos(fresh);
  setTeams(fresh.members);
  info.button.hidden = false;
  tote.button.hidden = !fresh.book;
  if (fresh.phase !== "racing") status.textContent = `${watching() ? "Watching · " : ""}Race ${fresh.code} · ${fresh.phase}`;
  if (fresh.phase === "lobby") return renderLobby(panel, fresh, me, handlers);
  document.body.classList.toggle("setup-phase", fresh.phase === "setup");
  if (fresh.phase === "setup") return renderSetup(panel, fresh, me, names, handlers);
  // Every preview bumps the room version (it restarts the turn timer), so this runs while plotting. Keep the plot
  // while the server still has this chariot moving, including once the last MF is plotted and the preview is done.
  if (plotter && mine(fresh.race, plotter.faction) && fresh.race.stage.kind === "moving"
      && fresh.race.stage.faction === plotter.faction && !fresh.race.phase?.pendingAttack) return;
  await refresh(fresh.race);
}

function showPlayer(player) {
  me = player;
  document.getElementById("user-menu")?.remove();
  renderUserMenu(header, me, handlers);
  defaultsButton.hidden = false;
}

function listen(code) {
  const ws = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/api/rooms/${code}/live`);
  let last = -1;
  ws.onmessage = (e) => {
    const version = Number(e.data);
    if (version > last) { last = version; loadRoom().catch(fail); }
  };
  ws.onclose = (e) => {
    if (e.code === SOCKETS_FULL) fail(socketsFull());
    setTimeout(() => listen(code), socketRetry(e));
  };
}

try {
  [track] = await Promise.all([api.track("oval"), loadTables()]);
  drawTrack(board, track);
  zoom.reset();
  const newRace = document.getElementById("new-race");
  const path = location.pathname;
  if (path !== "/demo" && !path.startsWith("/r/")) seatFans();
  const code = path.match(/^\/r\/([A-Za-z0-9]+)/)?.[1]?.toUpperCase();
  if (path === "/demo") {
    newRace.addEventListener("click", () => {
      seen = null;
      declaredAttack = null;
      demoRace += 1;
      api.newRace().then(refresh).catch(fail);
    });
    info.button.hidden = false;
    await refresh(await api.race().catch((err) => { if (err.status !== 404) throw err; return api.newRace(); }));
  } else {
    const elsewhere = code || path === "/seasons" || path.startsWith("/s/");
    newRace.textContent = elsewhere ? "Lobby" : "Hot-seat demo";
    newRace.addEventListener("click", () => { location.href = elsewhere ? "/lobby" : "/demo"; });
    showPlayer(await api.me());
    // Coming back to the site returns a player to their race when they have just one; /lobby shows the lobby regardless.
    if (path === "/" && me.races?.length === 1) {
      location.replace(`/r/${me.races[0]}`);
    } else if (code && /^\/r\/[A-Za-z0-9]+\/(replay|results)\/?$/.test(path)) {
      await startReplay(code);
    } else if (code) {
      api.useRoom(code);
      room = await api.room();
      let refused = null;
      if (room.phase === "lobby" && canJoin(room) && !room.members.some((m) => m.id === me.id)) {
        await api.join().catch((err) => { if (err.status === 429) refused = err; });
      }
      listen(code);
      await loadRoom();
      if (refused) fail(refused);
    } else if (path === "/seasons") {
      status.textContent = "Seasons";
      await renderSeasons(panel, me, handlers);
    } else if (path.startsWith("/s/")) {
      status.textContent = "Season";
      await renderSeason(panel, path.split("/")[2], me, handlers);
    } else {
      status.textContent = "Chariot racing, online";
      renderHome(panel, me, handlers);
    }
  }
} catch (err) {
  fail(err);
}
if (location.hash === "#charts") showCharts(true);
if (location.hash.startsWith("#chart-")) showChart(location.hash.slice(1));

document.addEventListener("counterstyle", () => { if (latest && !rewind) refresh(latest); });
