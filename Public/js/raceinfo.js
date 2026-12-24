import { raceLogo } from "./logos.js";
import { teamName, teamTheme } from "./botcard.js";
import { TEAMS, OPTIONALS, TIMERS, PAUSES } from "./hostsetup.js";
import { esc } from "./lobby.js";
import { WALK_AWAY } from "./bots.js";
import { presence } from "./presence.js";
import { knownIssues, otherWays, reportLink } from "./problem.js";

const row = (name, value, what) => `<tr><th scope="row">${name}</th><td><strong>${value}</strong>${what ? `<span class="what">${what}</span>` : ""}</td></tr>`;

/// The oval has no crossing.
function crossing(track) {
  return !track.squares.some((s) => s.coincident != null) ? "" : row("The crossing", "Neutral ground", "no inside or outside on the squares both legs share: a lane change costs 1 MF either way, a ban on moving inside doesn't apply, and a chariot that can evade either way picks which");
}

const cited = ([, what = ""] = []) => what;

/// Rules in force for this race; room is null in the hot-seat demo.
export function raceInfo(track, room, names, me) {
  const rules = room?.rules ?? { teams: "byTheBook" };
  const [teams] = TEAMS[rules.teams] ?? [rules.teams];
  const host = room && (names[room.host] ?? room.host);
  return `<table class="info">
    ${room ? row("Race", room.code, `hosted by ${esc(host)} · ${field(room)}`) : row("Race", "Hot-seat demo")}
    ${room?.rules.isPrivate ? row("Entry", "Private", rules.season ? "a private season's race: left out of the lobby, raced by the season's players; anyone with the race link can watch" : "left out of the lobby; players join with the invite link, and anyone with the race link can watch") : ""}
    ${row("Track", esc(track.name))}
    ${crossing(track)}
    ${rules.ruleset === "advanced" ? row("Ruleset", "Advanced Game", "the Standard Game, plus wrecks, critical injuries, runaway teams, dragged drivers and drivers on foot")
      : row("Ruleset", "Standard Game", "the core rules: moving, corners, endurance, combat and the finish")}
    ${(rules.optionals ?? []).length ? row("Optional rules", rules.optionals.map((k) => OPTIONALS[k]?.[0] ?? k).join(", "),
      rules.optionals.map((k) => cited(OPTIONALS[k])).filter(Boolean).join("; ")) : ""}
    ${rules.byTheBook ? row("Play", "By the book", "countdowns (the turn timer below; the book says 5 s) with the book's penalties, no limit on defences; steps are final and moves can't be plotted ahead") : ""}
    ${row("Teams", teams, cited(TEAMS[rules.teams]))}
    ${room && rules.fillLanes ? row("Empty lanes", "Filled with bots", "each lane the teams left empty gets a bot with its own theme; every type races before any type races twice, and bots of one type get different tempers") : ""}
    ${room ? row("Turn timer", room.solo ? "Off" : rules.turnTimer ? (TIMERS[rules.turnTimer] ?? `${rules.turnTimer} s`) : "Off", room.solo ? "one player against bots: nothing is timed, pauses have no limit, and once your chariot is out each turn waits for you" : rules.turnTimer
      ? rules.byTheBook ? "for each Turn Speed, start and step; a missed Turn Speed repeats the last one, a missed move runs straight ahead with no attacks. Two in a row marks the player away; so does stepping away on purpose"
        : "for each Turn Speed, start, step and defence, starting once replays are over; then the player's chosen behaviour decides (Settings). Two in a row marks the player away, and their decisions are made at once. A player can also step away and pick who drives for this race" : "") : ""}
    ${room ? row("End-of-turn pause", rules.roundPause && room.solo ? "Until you go on" : rules.roundPause ? (PAUSES[rules.roundPause] ?? `${rules.roundPause} s`) : "Off",
      rules.roundPause && room.solo ? "replays hold on each finished turn until you press Next turn" : rules.roundPause ? "replays hold on each finished turn before the next, counting down; no one's timer runs until their replay and this pause are over" : "") : ""}
    ${room ? row("If a player leaves", (WALK_AWAY[rules.walkAway ?? "bot"] ?? WALK_AWAY.bot)[0], cited(WALK_AWAY[rules.walkAway ?? "bot"] ?? WALK_AWAY.bot)) : ""}
    ${room ? row("Undo and reachability map", rules.undo ? "Allowed" : "Off", rules.undo
      ? "the mover may take back steps that rolled no dice, until their move ends, and sees every square the move can reach"
      : "every step is final, and there is no reachability map") : ""}
    ${room?.mulligans ? row("Mulligans", room.mulligans, "this race does not count: it stays out of history and the leaderboard")
      : room?.solo && rules.undo && !rules.season && !rules.stableEntries ? row("Mulligans", "Allowed", "undo past a final event, one at a time, with new dice; the race then stops counting") : ""}
  </table>
  ${room ? players(room, me) : ""}
  <h3>Not in play</h3>
  <ul class="off">
    ${rules.ruleset === "advanced" ? `<li>Advanced Game rules not built yet: enlarged field</li>`
      : `<li>Advanced Game: turn timers, wrecks, injuries, runaways</li>`}
    ${(rules.optionals ?? []).length ? "" : "<li>Optional rules</li>"}
    <li>Wreckus Maximus</li>
  </ul>
  ${room ? `<p class="hint">The host fixed these when creating the race; they cannot change mid-race. Your own Settings menu only changes how this browser shows the race.</p>` : ""}
  <p class="hint">Something wrong? ${reportLink()} on GitHub: the race code, turn and version are filled in for you. No GitHub account? There are ${otherWays}. ${knownIssues} lists what we already know about.</p>`;
}

const count = (n, what) => `${n} ${what}${n === 1 ? "" : "s"}`;

/// Seats while the race is being set up; once it runs, players and bots, since bots that fill empty lanes take no seat.
export function field(room) {
  const n = room.members.length;
  if (room.phase === "lobby") return room.rules?.quick ? `${n} in, room for ${room.seats - n} more` : `${n} of ${room.seats} players`;
  const bots = room.members.filter((m) => m.bot && !m.left).length;
  return bots ? `${count(n - bots, "player")} and ${count(bots, "bot")}` : count(n, "player");
}

function players(room, me) {
  const isHost = room.host === me?.id;
  const inCharge = isHost || me?.admin;
  const walkAway = (WALK_AWAY[room.rules.walkAway ?? "bot"] ?? WALK_AWAY.bot)[1];
  const inRace = room.members.some((m) => m.id === me?.id && !m.left);
  const live = room.phase !== "lobby";
  const line = (m) => {
    const what = [m.id === room.host && "host", presence(m)].filter(Boolean).join(" · ");
    // By the book, and in a season race unless an admin does it, only an absent player's chariots change hands.
    const hand = live && inCharge && !m.bot && !m.awayPick && m.id !== me.id && (m.away || (!room.rules.byTheBook && (!room.rules.season || me?.admin)))
      ? ` <button type="button" data-hand-over="${esc(m.id)}" title="${esc(m.away ? walkAway : WALK_AWAY.bot[1])}">Hand over</button>` : "";
    return `<li>${raceLogo(m.id)}${teamName(m.id, esc(m.name))}${teamTheme(m.id)}${what ? ` <span class="hint">${esc(what)}</span>` : ""}${m.id === me?.id ? " · you" : ""}${hand}</li>`;
  };
  return `<h3>Players</h3><ul class="players">${room.members.map(line).join("")}</ul>
    ${live && inRace && !isHost ? `<p><button type="button" data-leave-race>Leave the race</button>
      <span class="hint">Your chariots: ${esc(walkAway)}.</span></p>` : ""}
    ${pauses(room)}`;
}

const at = (iso) => new Date(iso).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });

function pauses(room) {
  const all = [...(room.pauses ?? []), ...(room.pause ? [room.pause] : [])];
  if (!all.length) return "";
  return `<h3>Pauses</h3><ul class="pauses">${all.map((p) => `<li>${p.turn ? `Turn ${p.turn}` : "Preparation"}: ${esc(p.name)} paused at ${at(p.at)}${
    p.resumed ? `, ${p.resumedBy === "Time" ? "ran out" : `${esc(p.resumedBy)} resumed`} at ${at(p.resumed)}` : ", still paused"}</li>`).join("")}</ul>`;
}
