import { speedBreakdown } from "./chariots.js";
import { skidText, strainTerms } from "./conditions.js";

const KEY = "circvs.coach";

const load = () => { try { return JSON.parse(localStorage.getItem(KEY)) ?? {}; } catch { return {}; } };

export function ahead(track, id, n) {
  const out = [id];
  while (out.length <= n) out.push(track.squares[out.at(-1)].next);
  return out;
}

function cornerAhead({ view, mine, track }) {
  if (view.stage.kind !== "orders" || view.turn === 1 || !view.awaitingOrders.includes(mine.faction)) return null;
  const { max } = speedBreakdown(mine.stats);
  const lane = ahead(track, mine.team, max);
  const squares = lane.findIndex((id) => track.squares[id].safeSpeed != null);
  if (squares < 1) return null;
  const { safeSpeed: dry, lane: number } = track.squares[lane[squares]];
  // Mud lowers every corner's safe speed.
  const safe = Math.max(dry - (view.conditions?.cornerSpeedDrop ?? 0), 0);
  return max > safe ? { squares, safe, lane: number } : null;
}

const placesOf = (view, ...factions) => view.chariots.filter((c) => factions.includes(c.faction)).flatMap((c) => [c.car, c.team]);
const myMove = ({ mine, plotter }) => plotter?.faction === mine.faction;
const moveKey = ({ plotter }) => `move${plotter.start.turn}`;
const pendingOnMe = ({ view, mine }) => (view.phase?.pendingAttack?.defender === mine.faction ? view.phase.pendingAttack : null);

/// Older cards are collapsed, so their charts are out of sight.
const NEWEST_CARD = ".live-info .result-card:not(details)";

const DEFENCES = {
  brake: "<b>Brake</b> drops you back a square for 2 endurance.",
  evade: "<b>Evade</b> swerves to another lane, paid for out of your next move.",
};

/// In order of precedence. `during` names the moment: the lesson stays up while it holds the same value.
/// `zoom` gives the squares to close in on; without it the whole track shows.
const LESSONS = [
  {
    id: "build", title: "Build your chariot",
    during: ({ room, me }) => room.phase === "setup" && room.setup.entrants.some((e) => e.owner === me.id && !e.submitted),
    text: () => "You have <b>4 points</b> to spend on the driver, car, team speed and endurance. <b>Balanced</b> is a good first build, and it's picked for you. Press Ready when you like it.",
    ring: ['[data-quick="Balanced"]', ".budget .ready"],
  },
  {
    id: "speed", title: "Lock in your speed",
    during: ({ view, mine }) => view?.stage.kind === "orders" && view.turn === 1 && view.awaitingOrders.includes(mine.faction),
    text: () => "Everyone picks a <b>Turn Speed</b> in secret, and you must then use all of it. The start is a long straight, so go flat out: keep the highest number. A die comes off it this turn, because you start from a standstill.",
    ring: ["#orders input", "#orders button"],
  },
  {
    id: "weather", title: "Weather on the track",
    during: ({ view, mine }) => ["rain", "mud"].includes(view?.conditions?.weather) && view.chariots.some((c) => c.faction === mine?.faction),
    text: ({ view, mine }) => {
      const c = view.conditions;
      return `The weather board on the spina shows the weather all race, with its modifiers and restrictions. ${c.weather === "mud" ? "In <b>mud</b> teams are 2 slower and every corner is <b>3 slower</b>: the board shows the lowered safe speeds." : "In <b>rain</b> teams are 1 slower."} Corner strain rolls are rougher (yours: 3 dice ${strainTerms(mine.faction, c)}), and a lane change may skid one lane further (${skidText(mine.faction, c) || "not for a heavy car"}). Click the board for the details.`;
    },
    ring: ["#status .sky", "#sky-strip"],
  },
  {
    id: "start", title: "Your chariot is drawn",
    during: ({ view, mine }) => view?.stage.kind === "awaitingStart" && view.stage.faction === mine.faction,
    text: () => "Chariots move one at a time, in a random order each turn, and a bright glow pulses under the one whose turn it is. <b>Move</b> runs at the speed you locked in. <b>Whip and move</b> adds a die of speed but costs the team endurance, which never comes back.",
    ring: ["#go", "#whip"],
  },
  {
    id: "plot", title: "Plot your move",
    during: (s) => myMove(s) && moveKey(s),
    text: ({ coarse, plotter, track }) => `${plotter?.showReach
      ? `The shaded squares are every place this move can reach. ${coarse ? "Tap one" : "Hover one to see the route and its cost, click it"} to plot the cheapest route there, or step one green square at a time. Red shading means a corner strain check on the way.`
      : `${coarse ? "Tap" : "Click"} a green square, or any square further ahead.`}${coarse ? "" : " The keys work too: ↑ forward, ← a lane to your left, → a lane to your right."} Straight on costs 1, a lane outward 1, a lane inward 2${track.squares.some((s) => s.coincident != null) ? " (1 either way in the marked middle of the crossing)" : ""}. Inside lanes are shorter but their corners are slower. Use up every movement factor, then press <b>End move</b>. Undo is free until you do.${coarse ? " Pinch to zoom the board, drag to move it, and tap <b>Fit</b> for the whole track." : ""}`,
    ring: [".controls .mf", "#undo"],
    zoom: ({ view, mine, track }) => [mine.car, ...ahead(track, mine.team, view.phase?.remaining ?? 0)],
  },
  {
    id: "corner", title: "Watch the corner",
    during: (s) => s.view && Boolean(cornerAhead(s)),
    text: (s) => {
      const { squares, safe, lane } = cornerAhead(s);
      const short = squares - 1;
      return `The corner is <b>${squares} ${squares === 1 ? "square" : "squares"}</b> ahead, and lane ${lane} is safe at <b>${safe}</b>. Your whole Turn Speed counts, not just what's left when you get there. ${short > safe
        ? `Pick ${short} or less to stop short, or more to go round and strain the team.`
        : `Pick ${safe} or less to go round safely. Every point over strains the team.`}`;
    },
    ring: ["#orders input"],
    zoom: (s) => [s.mine.car, ...ahead(s.track, s.mine.team, cornerAhead(s).squares + 4)],
  },
  {
    id: "strain", title: "Corners strain the team",
    during: (s) => myMove(s) && s.plotter.path.length > 0 && s.view.forecasts?.length > 0 && moveKey(s),
    stays: (s) => myMove(s) && moveKey(s),
    text: () => "At this speed you're too fast for the lane. You lose 1 endurance for each point over, then roll on the <b>Corner Strain</b> chart: anything from no effect to a flip. Your odds are in orange. Undo and swing out a lane to lower them.",
    ring: [".risk"],
    zoom: ({ view, plotter, mine, track }) => [...placesOf(plotter.start, mine.faction), ...view.forecasts.flatMap((f) => ahead(track, f.square, 2))],
  },
  {
    id: "attack", title: "You can attack",
    during: (s) => myMove(s) && !s.plotter.done && s.view.attackOptions?.length > 0 && `at${s.plotter.start.eventCount}`,
    stays: (s) => myMove(s) && `at${s.plotter.start.eventCount}`,
    text: () => "Alongside a rival, you can strike for <b>1 movement factor</b>. <b>Ram</b> damages horses or wheels, but your own car can take the hit. <b>Lash</b> the team to drain its endurance, or the driver to wound them. Or save it and drive on.",
    ring: [".attacks"],
    zoom: ({ view, mine }) => placesOf(view, mine.faction, ...view.attackOptions.map((o) => o.defender)),
  },
  {
    id: "defend", title: "You're under attack",
    during: (s) => s.view && pendingOnMe(s) && `at${s.view.eventCount}`,
    text: ({ view }) => {
      const ways = view.defenceOptions.map((o) => DEFENCES[o]).filter(Boolean);
      return `<b>Hold</b> takes the hit. ${ways.length ? `${ways.join(" ")} To get away you must roll at least what the attacker rolls, so a better driver helps.`
        : "There's no way to brake or evade this one."}`;
    },
    ring: [".controls .actions:not(.attacks)"],
    zoom: ({ view, mine }) => placesOf(view, mine.faction, view.stage.faction),
  },
  {
    id: "dragged", title: "Your driver is dragged",
    during: ({ view, mine }) => view?.cutLoose?.faction === mine?.faction && `cut${view.eventCount}`,
    text: ({ view }) => `Your chariot flipped and the horses run on, dragging your driver. He gets <b>one chance</b> to cut free: 2 dice, ${view.cutLoose.need} or less. <b>Cut free</b> and he's on foot, running for cover. <b>Hang on</b> and he takes hits every time the team moves, but he still places if he's alive when it crosses the line.`,
    ring: [".controls .actions"],
    zoom: ({ view, mine }) => placesOf(view, mine.faction),
  },
  {
    id: "on-foot", title: "Your driver is on foot",
    during: ({ view, mine }) => view?.footMoves?.some((a) => a.faction === mine?.faction) && `foot${view.turn}`,
    text: () => "Chariots run down a driver on foot, so get him off the track. Click squares, highlighted, to send him: no diagonals. Each step along the wall of the inside or outside lane is a roll to <b>climb out</b>: even, and he's safe. <b>Run for the wall</b> plots that for you.",
    ring: ["#foot-auto", "#foot-send"],
    zoom: ({ view, mine }) => [view.footMoves.find((a) => a.faction === mine.faction).square],
  },
  {
    id: "charts", title: "Read the dice", ok: true,
    during: ({ view, panel, seen }) => view && seen.includes("plot") && Boolean(panel.querySelector(`${NEWEST_CARD} details.chart`)),
    text: () => "Every roll shows up under <b>Results</b>, with the <b>chart</b> it was read on and your result marked. Each event has its own box, with the names in team colours: gold with a ✓ went well for the chariot named, red with a ✗ went badly. All of them are under <b>Charts</b>, at the top or in <b>Menu</b>, any time.",
    ring: [NEWEST_CARD, "#charts-button", "#menu-button", '#tabs [data-tab="results"]'],
  },
];

/// Issue 51: each lesson shows the first time its moment comes up. It only points; every control keeps working.
export function initCoach({ panel, zoom, state }) {
  const el = document.getElementById("coach");
  const coarse = matchMedia("(pointer: coarse)");
  let saved = load();
  let current = null;
  let moment = null;
  let closeUp = false;

  const save = () => localStorage.setItem(KEY, JSON.stringify(saved));
  const finish = (lesson) => {
    if (saved.seen.includes(lesson.id)) return;
    saved.seen.push(lesson.id);
    save();
  };
  const unring = () => { for (const node of document.querySelectorAll(".coach-ring")) node.classList.remove("coach-ring"); };
  const wholeTrack = () => { if (closeUp) zoom.fit(); closeUp = false; };

  function hide() {
    el.hidden = true;
    document.body.classList.remove("coached");
    unring();
    wholeTrack();
  }

  function draw({ lesson = null, title, text, button = null }) {
    el.hidden = false;
    document.body.classList.add("coached");
    const html = `<div class="coach-count"><b>${lesson ? `Lesson ${LESSONS.indexOf(lesson) + 1} of ${LESSONS.length}` : `${saved.seen.length} of ${LESSONS.length} lessons`}</b>
      <span class="pips" aria-hidden="true">${LESSONS.map((l) => `<i class="${l === lesson ? "now" : saved.seen.includes(l.id) ? "done" : ""}"></i>`).join("")}</span></div>
      <div class="words"><h2>${title}</h2><p>${text}</p></div>
      <div class="do">${button ? `<button type="button" class="ok" data-coach="${button.does}">${button.label}</button>` : ""}
        ${button?.does === "stop" ? "" : `<button type="button" data-coach="stop">Stop the walkthrough</button>`}</div>`;
    // Rewriting the same words would make a screen reader say them again.
    if (el.dataset.html !== html) el.innerHTML = el.dataset.html = html;
  }

  function between(s) {
    const left = LESSONS.filter((l) => !saved.seen.includes(l.id));
    const close = { label: "Close", does: "stop" };
    const rules = `<a href="/rules" target="_blank" rel="noopener">the rules</a>`;
    if (s.view?.stage.kind === "over") {
      return draw({ title: "That's your first race", button: close,
        text: "Full results shows how the whole race went. " + (left.length ? `These didn't come up this time: ${left.map((l) => l.title.toLowerCase()).join(", ")}. They're in ${rules}.` : "You've seen every lesson. Start a race from the lobby when you want another.") });
    }
    if (s.view && s.mine?.status !== "racing") return draw({ title: "Your chariot is out", text: "The others race on without you, a turn at a time: press <b>Next turn</b> to watch, or <b>Play to the finish</b>. " + (s.room.mulligan != null ? "Or press <b>Mulligan</b>, under them, to undo your way back and try again; the race then doesn't count." : "Or go back to the lobby and start another."), button: close });
    if (!left.length) return draw({ title: "That's every lesson", text: `Finish the race, and good luck. The rest is in ${rules}.`, button: close });
    draw(s.busy ? { title: "The others are moving", text: "Watch them race: the glow shows whose turn it is, and in an attack the attacker glows gold and its target red. You'll get the next lesson when you need it." }
      : { title: "Keep racing", text: `Still to come, when the moment arises: ${left.map((l) => l.title.toLowerCase()).join(", ")}. ${s.room.mulligan != null ? "If it all goes wrong, the small <b>Mulligan</b> link under your decision takes back something final, but the race then doesn't count. " : ""}Need a break? <b>Pause</b> stops the race; <b>Step away</b>, under your decision, picks a driver to race on without you.` });
  }

  function update() {
    const s = state();
    if (!s.room?.rules?.firstRace || s.room.host !== s.me?.id || s.replaying) return;
    if (saved.code !== s.room.code) { saved = { code: s.room.code, seen: [] }; save(); }
    if (saved.stopped || s.room.phase === "lobby") return;
    // Looking back isn't part of the race: leave the strip as it was.
    if (s.looking) return;
    Object.assign(s, { panel, coarse: coarse.matches, seen: saved.seen });
    s.view = s.room.phase === "racing" ? s.plotter?.preview ?? s.latest : null;
    s.mine = s.view?.chariots.find((c) => c.owner === s.me.id);
    const live = !s.busy && (s.room.phase === "setup" || (s.mine?.status === "racing" && s.view.stage.kind !== "over"));

    if (current && !current.ok && !(live && (current.stays ?? current.during)(s) === moment)) {
      finish(current);
      current = null;
    }
    if (!current || current.ok) {
      const next = live ? LESSONS.find((l) => !saved.seen.includes(l.id) && l.during(s)) ?? null : null;
      if (next?.zoom) {
        closeUp = zoom.frame(next.zoom(s)) || closeUp;
      } else wholeTrack();
      current = next;
      moment = next?.during(s);
    }
    unring();
    if (!current) return between(s);
    draw({ lesson: current, title: current.title, text: current.text(s), button: current.ok ? { label: "Got it", does: "ok" } : null });
    for (const selector of current.ring) for (const node of document.querySelectorAll(selector)) node.classList.add("coach-ring");
  }

  el.addEventListener("click", (e) => {
    const does = e.target.closest("[data-coach]")?.dataset.coach;
    if (!does) return;
    if (does === "ok") {
      finish(current);
      return update();
    }
    saved.stopped = true;
    save();
    hide();
  });
  new MutationObserver(update).observe(panel, { childList: true });
}
