/// Replays a race's event log from its line-up, one chariot's move at a time.

const PLACED = ["moved", "forcedSideslip", "braked", "evaded", "swerved"];

/// A step ends with each chariot's phase; the last step is the move still in progress.
export function replaySteps(events) {
  const steps = [];
  let from = 0, turn = 1;
  events.forEach((e, i) => {
    if (e.turnStarted) turn = e.turnStarted.turn;
    if (e.phaseEnded) {
      steps.push({ from, to: i + 1, turn, faction: e.phaseEnded._0 });
      from = i + 1;
    }
  });
  if (from < events.length) steps.push({ from, to: events.length, turn, faction: null });
  return steps;
}

/// Positions after `to` events, plus the paths and attacks made in [from, to).
/// `isCorner(square)` counts corners entered, for the lap dots.
export function replay(lineUp, events, from, to, isCorner = () => false) {
  const at = Object.fromEntries(Object.entries(lineUp).map(([f, p]) => [f, { ...p, status: "racing", cornersEntered: 0 }]));
  const paths = {};
  const clashes = [];
  let open = false;
  events.slice(0, to).forEach((e, i) => {
    const [kind, p] = Object.entries(e)[0];
    const live = i >= from;
    if (["moved", "phaseEnded", "attacked"].includes(kind)) open = false;
    else if (open && live) clashes.at(-1).outcome.push(e);
    if (PLACED.includes(kind)) {
      const f = p._0;
      if (live) {
        paths[f] ??= [at[f].team];
        if (paths[f].at(-1) !== p.team) paths[f].push(p.team);
      }
      if (isCorner(p.team) && !isCorner(at[f].team)) at[f].cornersEntered += 1;
      at[f] = { ...at[f], team: p.team, car: p.car };
    } else if (kind === "flipped") {
      at[p._0].status = "flipped";
    } else if (kind === "finished") {
      at[p._0].status = "finished";
    } else if (kind === "attacked" && live) {
      const a = p._0;
      clashes.push({ attacker: a.attacker, defender: a.defender, kind: a.kind, involuntary: a.involuntary,
        from: at[a.attacker].team, at: at[a.defender].team, outcome: [] });
      open = true;
    }
  });
  const trails = Object.entries(paths).filter(([, s]) => s.length > 1).map(([faction, squares]) => ({ faction, squares }));
  return { at, trails, clashes };
}
