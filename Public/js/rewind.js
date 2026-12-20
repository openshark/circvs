/// Replays a race's event log from its line-up, one chariot's move at a time.

export const PLACED = ["moved", "forcedSideslip", "braked", "evaded", "swerved", "bolted"];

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

/// The attack still being settled after the first `to` events: declared, and nobody has moved on since.
/// The defender's brake, evade or swerve belongs to the attack, as `replay`'s clashes count it.
/// `pending` is the attack already waiting before the first event, if any.
export function openAttack(events, to, pending = null) {
  for (let i = to - 1; i >= 0; i--) {
    const [kind, p] = Object.entries(events[i])[0];
    if (kind === "attacked") return p._0.fromWreck ? null : p._0;
    if (kind === "moved" || kind === "phaseEnded" || kind === "turnStarted") return null;
  }
  return pending?.fromWreck ? null : pending;
}

/// Positions after `to` events, plus the paths and attacks made in [from, to).
/// `entersCorner(square, entered)` says whether a team on `square` enters the next corner in race
/// order after `entered` corners (10.1), as the engine counts them, for the lap dots.
/// `markers` are the lap markers before the first event; the result has them after `to`.
export function replay(lineUp, events, from, to, entersCorner = () => false, markers = null) {
  const at = Object.fromEntries(Object.entries(lineUp).map(([f, p]) => [f, { ...p, status: "racing", cornersEntered: 0 }]));
  const paths = {};
  const clashes = [];
  const wrecks = [];
  const drivers = {};
  let open = false;
  let marks = markers && { eggs: markers.eggs, dolphins: markers.dolphins };
  events.slice(0, to).forEach((e, i) => {
    const [kind, p] = Object.entries(e)[0];
    const live = i >= from;
    if (["moved", "phaseEnded", "attacked"].includes(kind)) open = false;
    else if (open && live) clashes.at(-1).outcome.push(e);
    if (PLACED.includes(kind)) {
      const f = p._0;
      if (at[f].status === "flipped") at[f].status = "runaway";
      if (live) {
        paths[f] ??= [at[f].team];
        if (paths[f].at(-1) !== p.team) paths[f].push(p.team);
      }
      if (entersCorner(p.team, at[f].cornersEntered)) at[f].cornersEntered += 1;
      at[f] = { ...at[f], team: p.team, car: p.car };
    } else if (kind === "markerRemoved") {
      marks = { eggs: p.eggs, dolphins: p.dolphins };
    } else if (kind === "onFoot") {
      drivers[p._0] = { faction: p._0, square: p.square };
    } else if (kind === "ranForCover") {
      if (drivers[p._0]) drivers[p._0].square = p.path.at(-1);
    } else if (kind === "climbedWall" && p.escaped) {
      delete drivers[p._0];
    } else if (kind === "ranDown") {
      delete drivers[p.driver];
    } else if (kind === "carcass") {
      wrecks.push({ faction: p._0, square: p.square, carcass: true });
    } else if (kind === "wreckLanded") {
      wrecks.push({ faction: p._0, square: p.square });
    } else if (kind === "flipped") {
      at[p._0].status = "flipped";
      at[p._0].dragging = true;
      at[p._0].emptyCar = p._1 === "pulledOut";
    } else if (kind === "ranAway") {
      // The team runs on from the moment its chariot flips, so it is on the board before it moves.
      // Races logged before this event fall back to the flip above and its team's next move.
      const c = at[p._0];
      at[p._0] = { ...c, status: "runaway", dragging: p.dragging, emptyCar: p.emptyCar,
        car: p.dragging || p.emptyCar ? c.car : c.team };
    } else if (kind === "carWrecked" || kind === "teamDown") {
      at[p._0].emptyCar = false;
    } else if (kind === "cutLoose" && p.freed || kind === "driverKilled") {
      at[p._0].dragging = false;
    } else if (kind === "teamLeft") {
      at[p._0].status = "flipped";
    } else if (kind === "finished") {
      at[p._0].status = "finished";
      at[p._0].finishRemaining = p.remaining;
    } else if (kind === "attacked" && live) {
      const a = p._0;
      clashes.push({ attacker: a.attacker, defender: a.defender, kind: a.kind, involuntary: a.involuntary,
        from: at[a.attacker].team, at: at[a.defender].team, outcome: [] });
      open = true;
    }
  });
  const trails = Object.entries(paths).filter(([, s]) => s.length > 1).map(([faction, squares]) => ({ faction, squares }));
  return { at, trails, clashes, wrecks, drivers, markers: marks };
}
