import { TEAMS } from "./hostsetup.js";

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

const row = (name, value, what) => `<tr><th scope="row">${name}</th><td><strong>${value}</strong>${what ? `<span class="what">${what}</span>` : ""}</td></tr>`;

/// Rules in force for this race; room is null in the hot-seat demo.
export function raceInfo(track, room, names) {
  const rules = room?.rules ?? { teams: "byTheBook" };
  const [teams, teamsWhat] = TEAMS[rules.teams] ?? [rules.teams, ""];
  const host = room && (names[room.host] ?? room.host);
  return `<table class="info">
    ${room ? row("Race", room.code, `hosted by ${esc(host)} · ${room.members.length} of ${room.seats} players`) : row("Race", "Hot-seat demo")}
    ${row("Track", esc(track.name))}
    ${row("Ruleset", "Standard Game", "rules 1–10")}
    ${row("Teams", teams, teamsWhat)}
    ${room ? row("Undo", rules.undo ? "Allowed" : "Off", rules.undo
      ? "the mover may take back steps that rolled no dice, until their move ends"
      : "every step is final") : ""}
  </table>
  <h3>Not in play</h3>
  <ul class="off">
    <li>Advanced Game (rules 11–18): turn timers, wrecks, injuries, runaways</li>
    <li>Optional rules (27)</li>
    <li>Wreckus Maximus (28)</li>
  </ul>
  ${room ? `<p class="hint">The host fixed these when creating the race; they cannot change mid-race. Your own Settings menu only changes how this browser shows the race.</p>` : ""}`;
}
