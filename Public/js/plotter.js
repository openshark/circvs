import { api } from "./api.js";
import { settings, saveSetting } from "./settings.js";
import { APPROACH, TARGET } from "./events.js";
import { who } from "./names.js";
import { hand, isNeutral } from "./track.js";

/// A step as the panel lists it. Neutral ground has no inside, so there it goes by the driver's left and right.
function label(track, a, square) {
  const way = a.side && isNeutral(track, square) ? hand(track, square, a.side) : a.side;
  switch (a.type) {
    case "forward": return "Forward";
    case "laneChange": return `Lane change ${way}`;
    case "sideslip": return `Sideslip ${way}`;
    default: return `Brake ${a.count}`;
  }
}

/// As the engine charges it (Track.cost): by the square the team lands on.
function cost(track, a, square) {
  switch (a.type) {
    case "forward": return 1;
    case "laneChange": return a.side === "inside" && !isNeutral(track, square) ? 2 : 1;
    case "sideslip": return 3;
    default: return a.count;
  }
}

// Field-wise: the server's JSON key order is not stable on Linux.
const same = (a, b) => a.type === b.type && a.count === b.count && a.side === b.side;

/// Consecutive identical lines as one, counted.
function grouped(lines) {
  const out = [];
  for (const line of lines) {
    const last = out.at(-1);
    if (last && last.label === line.label && last.cost === line.cost) last.n += 1;
    else out.push({ ...line, n: 1 });
  }
  return out;
}

/// `steps`: each action with the square it lands on.
const priced = (track, steps) => steps.map(({ action, square }) => ({ label: label(track, action, square), cost: cost(track, action, square) }));
const runs = (track, steps) => grouped(priced(track, steps));

const ARM = { dust: "Throw dust at", knife: "Throw knife at", smallKnife: "Throw small knife at", spear: "Spear" };
const attackLabel = (kind, defender, target, approach, dragged = false) =>
  `${kind === "lash" ? "Lash" : "Ram"} ${who(defender)}'s ${dragged ? "dragged driver" : kind === "lash" && target === "car" ? "driver" : TARGET[target]}${APPROACH[approach] ?? ""}`;
const weaponLabel = (weapon, defender, target) => `${ARM[weapon]} ${who(defender)}'s ${target === "car" ? "driver" : "team"}`;

const LOST = {
  jostle: "Lost: jostled",
  horseInjury: "Lost: horse hurt",
  ranDown: "Lost: ran down a driver",
  bribe: "Lost: bribed to go slow",
  stuck: "Lost: stuck",
};

/// What the MFs of the part already sent went on (MFSpend in the engine).
const spent = (track, ledger) => ledger.map((e) => ({
  cost: e.mfs,
  label: e.lost ? LOST[e.lost]
    : e.weapon ? weaponLabel(e.weapon, e.defender, e.target)
    : e.attack ? attackLabel(e.attack, e.defender, e.target, e.approach)
    : label(track, e.action, e.square),
}));

const SOURCE = {
  turnSpeed: "Turn Speed", injuries: "injuries", owed: "owed from last turn", blinded: "blinded",
  standingStart: "standing start", cutFree: "cutting a horse free", whip: "whipped", lash: "lashed",
};

/// The small bone die on the line undo can't go past.
const CAST_DIE = `<svg viewBox="0 0 18 18" aria-hidden="true"><g transform="rotate(-14 9 9)"><rect x="2.5" y="2.5" width="13" height="13" rx="2.6"/>${
  [[5.5, 5.5], [12.5, 5.5], [9, 9], [5.5, 12.5], [12.5, 12.5]].map(([x, y]) => `<circle cx="${x}" cy="${y}" r="1.25"/>`).join("")}</g></svg>`;

/// How the starting MFs came about, when they aren't just the Turn Speed written.
const makeUp = (sources) => (sources.length < 2 ? "" : `${sources.map((s, i) =>
  `${SOURCE[s.reason]} ${i ? (s.mfs < 0 ? "−" : "+") : ""}${Math.abs(s.mfs)}`).join(", ")} = ${sources.reduce((n, s) => n + s.mfs, 0)} MF`);

/// The plotted steps with their landing squares: the last of the move's `squares`, as a brake stays put.
function landed(path, squares) {
  let at = squares.length - path.filter((a) => a.type !== "brake").length;
  return path.map((action) => ({ action, square: action.type === "brake" ? squares[at - 1] : squares[at++] }));
}

const coarse = matchMedia("(pointer: coarse)");

/// One floating label for the hovered route, shared by every plotter.
function reachTip() {
  let tip = document.getElementById("reach-tip");
  if (!tip) {
    tip = Object.assign(document.createElement("div"), { id: "reach-tip", hidden: true });
    tip.setAttribute("role", "tooltip");
    document.body.append(tip);
  }
  return tip;
}
const TAP_SLOP = 24;

/// A fingertip covers several squares when zoomed out, so a near miss counts as the closest highlighted one.
function nearestOption(board, e) {
  let best = null, bestD = TAP_SLOP;
  for (const node of board.querySelectorAll(".square.option, .square.path-head")) {
    const r = node.getBoundingClientRect();
    const d = Math.hypot(Math.max(r.left - e.clientX, 0, e.clientX - r.right), Math.max(r.top - e.clientY, 0, e.clientY - r.bottom));
    if (d < bestD) { best = node; bestD = d; }
  }
  return best;
}

/// Builds a path one step at a time against server previews, then commits it (plan: Move input).
/// Strict (by the book): each step commits as it is taken (11.2), with no previews (11.4).
export class MovePlotter {
  constructor({ board, panel, track, view, show, top, onCommitted, onError, strict = false, reachable = !strict, mulligan = null, replot = null }) {
    Object.assign(this, { board, panel, track, show, top, onCommitted, onError, strict, mulligan });
    // The reachability map goes with undo: off by the book (11.4) and where the host turned undo off.
    this.reachable = reachable && !strict;
    this.reach = new Map();
    this.hover = null;
    this.faction = view.stage.faction;
    this.start = view;
    this.preview = view;
    this.path = [];
    this.queue = Promise.resolve();
    this.onClick = (e) => this.serial(() => this.click(e));
    this.onKey = (e) => this.key(e);
    this.onHover = (e) => this.hovered(e);
    this.onLeave = () => this.hovered(null);
    this.onReachSetting = () => this.serial(() => this.loadReach().then(() => this.render()));
    board.addEventListener("click", this.onClick);
    board.addEventListener("mousemove", this.onHover);
    board.addEventListener("mouseleave", this.onLeave);
    document.addEventListener("keydown", this.onKey);
    document.addEventListener("reachchange", this.onReachSetting);
    this.render();
    // A move taken back is plotted again, so undo goes on a step at a time.
    if (replot?.length) this.replot(replot);
    else if (this.reachable) this.onReachSetting();
  }

  get showReach() {
    return this.reachable && settings.showReach && !this.done;
  }

  /// Every square the rest of this move can reach, each with the last step of its cheapest route.
  async loadReach() {
    this.reach = new Map();
    if (!this.showReach) return;
    try {
      const { squares } = await api.reach(this.path);
      this.reach = new Map(squares.map((e) => [e.square, e.step]));
    } catch {
      // The map is only a help: without it, plotting works as before.
    }
  }

  /// The plotted steps from the head to `id`, walking the map back.
  routeTo(id) {
    const steps = [];
    for (let at = id; at != null;) {
      const step = this.reach.get(at);
      if (!step) return null;
      steps.unshift({ square: at, ...step });
      at = step.from;
    }
    return steps;
  }

  /// Desktop: the route a click would plot, with its cost and strain risk.
  hovered(e) {
    const id = e && !coarse.matches ? Number(e.target.closest?.("[data-id]")?.dataset.id) : NaN;
    const hover = this.showReach && this.reach.has(id) ? id : null;
    const tip = reachTip();
    if (hover !== this.hover) {
      this.hover = hover;
      for (const node of this.board.querySelectorAll(".reach-route")) node.classList.remove("reach-route");
      if (hover == null) { tip.hidden = true; return; }
      const route = this.routeTo(hover);
      for (const s of route) this.mark(s.square, "reach-route");
      const last = route.at(-1);
      const pct = last.strainChance > 0 && last.strainChance < 0.01 ? "<1" : Math.round(last.strainChance * 100);
      tip.innerHTML = `<strong>${last.cost} MF · ${last.finishes ? `crosses the finish line, ${last.left} MF to spare` : last.left ? `${last.left} left` : "ends the move here"}</strong>
        <span>${runs(this.track, route).map(({ label, n }) => `${label}${n > 1 ? ` ×${n}` : ""}`).join(", ")}</span>
        ${last.checks ? `<span class="danger">${last.checks} strain check${last.checks > 1 ? "s" : ""} · ${pct}% chance of an effect</span>` : ""}`;
      tip.hidden = false;
    }
    if (hover != null) {
      const beside = (at, size, limit) => (at + 14 + size > limit ? Math.max(0, at - 14 - size) : at + 14);
      tip.style.left = `${beside(e.clientX, tip.offsetWidth, innerWidth)}px`;
      tip.style.top = `${beside(e.clientY, tip.offsetHeight, innerHeight)}px`;
    }
  }

  /// Steps build on the previous preview, so input is handled one at a time.
  serial(task) {
    this.queue = this.queue.then(task, task);
    return this.queue;
  }

  stop() {
    this.board.removeEventListener("click", this.onClick);
    this.board.removeEventListener("mousemove", this.onHover);
    this.board.removeEventListener("mouseleave", this.onLeave);
    document.removeEventListener("keydown", this.onKey);
    document.removeEventListener("reachchange", this.onReachSetting);
    reachTip().hidden = true;
    this.clearMarks();
  }

  get done() {
    return this.preview.stage.kind !== "moving" || this.preview.stage.faction !== this.faction;
  }

  /// The plotted move crosses the finish line.
  get finishing() {
    return this.done && this.path.length > 0 && this.preview.chariots.find((c) => c.faction === this.faction).status === "finished";
  }

  /// Whether Lane 1 lies on the driver's left where a lane change from the head lands. The
  /// engine reads the side one square ahead (Track.laneChangeTarget), so this does too.
  insideOnLeft() {
    return hand(this.track, this.track.squares[this.head].next, "inside") === "left";
  }

  get head() {
    return this.preview.chariots.find((c) => c.faction === this.faction).team;
  }

  async setPath(path) {
    try {
      this.preview = path.length ? await api.preview(path) : this.start;
      this.path = path;
      await this.loadReach();
    } catch (err) {
      this.onError(err);
    }
    this.hover = null;
    reachTip().hidden = true;
    this.render();
  }

  async push(action) {
    if (!this.strict) return this.setPath([...this.path, action]);
    try {
      this.onCommitted(await api.commit([action]));
    } catch (err) {
      this.onError(err);
    }
  }

  get canUndo() {
    return !this.strict && (this.path.length > 0 || this.committedUndo);
  }

  get committedUndo() {
    return this.start.canUndo && settings.allowUndo;
  }

  /// Only a mulligan can take back what comes next.
  get needsMulligan() {
    return !this.strict && !this.canUndo && !!this.mulligan?.label();
  }

  /// Past the plotted path, takes back the last committed step, or offers a mulligan where that is final.
  async undo() {
    if (this.strict) return;
    if (this.path.length) return this.setPath(this.path.slice(0, -1));
    if (this.needsMulligan) return this.mulligan.press();
    if (!this.committedUndo) return;
    try {
      const view = await api.undoCommit();
      this.onCommitted(view);
    } catch (err) {
      this.onError(err);
    }
  }

  async commit() {
    if (!this.done && !this.path.length) return;
    try {
      this.onCommitted(await api.commit(this.path));
    } catch (err) {
      this.onError(err);
    }
  }

  /// Attacks happen where the chariot is, so the plotted path is committed first.
  async attack(option, kind) {
    try {
      if (this.path.length) {
        const view = await api.commit(this.path);
        if (view.outcome?.interrupted) return this.onCommitted(view);
      }
      this.onCommitted(await api.attack(option.defender, kind, option.target, option.approach));
    } catch (err) {
      this.onError(err);
    }
  }

  async weapon(option) {
    try {
      if (this.path.length) {
        const view = await api.commit(this.path);
        if (view.outcome?.interrupted) return this.onCommitted(view);
      }
      this.onCommitted(await api.weapon(option.weapon, option.defender, option.target));
    } catch (err) {
      this.onError(err);
    }
  }

  async click(e) {
    let hit = e.target.closest("[data-id]");
    if (coarse.matches && !hit?.matches(".option, .path-head")) hit = nearestOption(this.board, e) ?? hit;
    const id = Number(hit?.dataset.id);
    if (Number.isNaN(id)) return;
    if (id === this.head) return this.undo();
    const option = this.preview.options.find((o) => o.team === id && o.action.type !== "brake");
    if (option) return this.push(option.action);
    if (this.done || this.strict) return;
    const route = this.showReach && this.routeTo(id);
    if (route) return this.setPath([...this.path, ...route.map((s) => s.action)]);
    try {
      const { path } = await api.route(this.path, id);
      await this.setPath(path);
    } catch (err) {
      this.onError(err);
    }
  }

  key(e) {
    if (e.target.closest("input, textarea")) return;
    // ← and → follow the driver's own left and right. On the oval that is inside and outside;
    // round a Figure 8's second spina, where the course turns right, the inside is on the right.
    const [left, right] = this.insideOnLeft() ? ["inside", "outside"] : ["outside", "inside"];
    const moves = {
      ArrowUp: { type: "forward" },
      ArrowLeft: { type: "laneChange", side: left },
      ArrowRight: { type: "laneChange", side: right },
    };
    if (moves[e.key]) {
      this.serial(() => {
        const option = this.preview.options.find((o) => same(o.action, moves[e.key]));
        if (option) return this.push(option.action);
      });
    } else if (e.key.toLowerCase() === "r" && this.reachable && !e.metaKey && !e.ctrlKey && !e.altKey) {
      saveSetting("showReach", !settings.showReach);
    } else if (e.key === "Backspace") {
      // Held down, it stops at a final event.
      if (!(e.repeat && this.needsMulligan)) this.serial(() => this.undo());
    } else if (e.key === "Enter") {
      this.serial(() => this.commit());
    } else {
      return;
    }
    e.preventDefault();
  }

  replot(path) {
    this.serial(() => { if (path.length && !this.path.length && !this.done) return this.setPath(path); });
  }

  /// The offer can change while a move is being plotted.
  syncUndo() {
    const button = this.panel.querySelector("#undo");
    if (!button) return;
    button.textContent = this.needsMulligan ? this.mulligan.label() : "Undo";
    button.title = this.needsMulligan ? this.mulligan.title() : "";
    button.disabled = !this.canUndo && !this.needsMulligan;
  }

  clearMarks() {
    for (const node of this.board.querySelectorAll(".option, .path-step, .path-head, .strain-risk, .attack-target, .reach, .reach-end, .reach-finish, .reach-strain, .reach-route")) {
      node.classList.remove("option", "path-step", "path-head", "strain-risk", "attack-target", "reach", "reach-end", "reach-finish", "reach-strain", "reach-route");
    }
  }

  mark(id, cls) {
    for (const node of this.board.querySelectorAll(`[data-id="${id}"]`)) node.classList.add(cls);
  }

  render() {
    this.show(this.preview);
    this.clearMarks();
    const startTeam = this.start.chariots.find((c) => c.faction === this.faction).team;
    // The last MF plotted ends the phase in the preview: keep showing the plotted move until End move.
    const final = this.done && this.path.length > 0;
    let squares = [startTeam];
    if (!this.done) squares = this.preview.phase.path;
    else if (final) squares = this.preview.trails?.find((t) => t.faction === this.faction)?.squares ?? [startTeam, this.head];
    for (const id of squares) this.mark(id, "path-step");
    this.mark(this.head, "path-head");
    if (this.showReach) {
      for (const [id, step] of this.reach) {
        this.mark(id, "reach");
        if (step.finishes) this.mark(id, "reach-finish");
        else if (!step.left) this.mark(id, "reach-end");
        if (step.checks) this.mark(id, "reach-strain");
      }
    }
    if (!this.done) {
      for (const o of this.preview.options) if (o.action.type !== "brake") this.mark(o.team, "option");
    }
    const forecasts = this.path.length ? this.preview.forecasts : [];
    for (const f of forecasts) this.mark(f.square, "strain-risk");
    const flips = this.path.length ? this.preview.events.filter((e) => e.flipped) : [];
    const pct = (x) => `${Math.round(x * 100)}%`;
    const risk = forecasts.map((f) => `<li>Lane ${this.track.squares[f.square].lane} corner: ${f.points} strain points,
      −${f.enduranceLost} endurance · flip ${pct(f.flipChance)} · any effect ${pct(f.effectChance)}</li>`).join("")
      + flips.map(() => `<li class="danger">This path flips the chariot</li>`).join("");
    const view = final ? { ...this.preview, phase: this.start.phase } : this.done ? this.start : this.preview;
    const attacks = this.done ? [] : this.preview.attackOptions;
    for (const o of attacks) {
      const d = this.preview.chariots.find((c) => c.faction === o.defender);
      this.mark(o.target === "team" ? d.team : d.car, "attack-target");
    }
    const dragged = (o) => o.target === "car" && this.preview.chariots.find((c) => c.faction === o.defender)?.status === "runaway";
    const attackButtons = attacks.flatMap((o) => o.kinds.map((k) =>
      `<button type="button" class="attack" data-attack="${attacks.indexOf(o)}" data-kind="${k}">
        ${attackLabel(k, o.defender, o.target, o.approach, dragged(o))}</button>`)).join("");

    const weapons = this.done ? [] : this.preview.weaponOptions ?? [];
    const weaponButtons = weapons.map((o, i) => `<button type="button" class="attack" data-weapon="${i}">${weaponLabel(o.weapon, o.defender, o.target)}${o.range ? ` (range ${o.range})` : ""} · ${o.weapon === "spear" ? 2 : 1} MF</button>`).join("");
    const phase = this.preview.phase ?? this.start.phase;
    const left = this.done ? 0 : phase.remaining;
    const finishing = this.finishing;
    const spare = finishing ? this.preview.chariots.find((c) => c.faction === this.faction).finishRemaining ?? 0 : 0;
    const f = this.faction;
    // Everything this move's MFs went on: what is already sent, then the steps plotted since.
    const began = this.start.phase;
    const total = began.sources?.reduce((n, s) => n + s.mfs, 0) ?? began.turnSpeed + began.strainAdded + began.lashAdded;
    const sent = spent(this.track, began.ledger ?? []), plotted = priced(this.track, landed(this.path, squares));
    // The die is cast: a roll, an attack and the like make everything sent before them final.
    const fixed = this.committedUndo ? this.start.finalSpends ?? sent.length : sent.length;
    const open = [...sent.slice(fixed), ...plotted];
    // A plotted move that ends early, stuck or flipped, leaves MFs no step accounts for.
    const unspent = final && !finishing ? began.remaining - plotted.reduce((n, l) => n + l.cost, 0) : 0;
    if (unspent > 0) open.push({ label: "Lost: the move ends here", cost: unspent });
    const used = [...sent.slice(0, fixed), ...open].reduce((n, l) => n + l.cost, 0);
    const settled = grouped(sent.slice(0, fixed)), free = grouped(open);
    const list = (lines, from, cls = "") => (lines.length ? `<ol class="steps${cls}" start="${from}">${lines.map(({ label, cost, n }) =>
      `<li>${label}${n > 1 ? ` ×${n}` : ""} <span class="cost">${cost * n}</span></li>`).join("")}</ol>` : "");
    const extras = this.done ? [] : this.preview.options.filter((o) => o.action.type === "sideslip" || same(o.action, { type: "brake", count: 1 }));
    const boxedIn = !this.done && left > 0 && this.preview.options.every((o) => o.action.type === "brake");
    const slipEarly = !this.done && this.preview.options.some((o) => o.action.type === "sideslip") && this.preview.options.some((o) => o.action.type === "forward");
    const brakeAll = boxedIn && this.preview.options.find((o) => same(o.action, { type: "brake", count: left }));
    if (brakeAll && left > 1) extras.push(brakeAll);
    this.panel.innerHTML = this.top(view, f) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span><span class="cap">${who(f)}</span> moving</h2>
      <p class="mf">${finishing ? `<strong>${spare}</strong> of ${total} MF to spare`
        : `<strong>${left}</strong> of ${total} movement factors left`}</p>
      ${makeUp(began.sources ?? []) ? `<p class="hint">${makeUp(began.sources)}</p>` : ""}
      ${list(settled, 1, " final")}
      ${settled.length && !this.strict ? `<p class="no-undo" title="Undo can't take back what is above this line">${CAST_DIE}<span>The die is cast</span></p>` : ""}
      ${list(free, settled.length + 1)}
      ${used ? `<p class="spent">Spent <span class="cost">${used}</span></p>` : ""}
      ${risk ? `<ul class="risk">${risk}<li><a href="/rules#corners" target="_blank" rel="noopener">How corners work</a></li></ul>` : ""}
      ${this.strict ? `<p class="hint">By the book: each step is final and there is no plotting ahead. Out of time, the team runs straight ahead at its Turn Speed.</p>` : ""}
      ${finishing ? `<p class="hint">Across the finish line with ${spare} MF to spare. Spare MFs count for placing: more is better. ${coarse.matches ? "Tap Finish" : "Press Finish or Enter"} to make the move, or undo a step.</p>`
        : final ? `<p class="hint">All movement factors plotted. ${coarse.matches ? "Tap End move" : "Press End move or Enter"} to make the move, or undo a step.</p>` : ""}
      ${slipEarly ? `<p class="hint">Every way ahead runs into a chariot before your MFs are spent, so you may sideslip now.</p>` : ""}
      ${finishing ? "" : boxedIn ? `<p class="warn">Boxed in: no free square ahead or beside you. Every MF must be spent, so brake the rest at 1 endurance each${attacks.length ? ", or attack" : ""}.</p>`
        : this.strict ? `<p class="hint how">${coarse.matches ? "Tap a highlighted square." : "Click a highlighted square, or ↑ forward, ← left, → right."} <a href="/rules/controls" target="_blank" rel="noopener">Controls</a></p>`
        : coarse.matches ? `<p class="hint how">Tap a highlighted square. Tap your team to undo. <a href="/rules/controls" target="_blank" rel="noopener">Controls</a></p>`
          : `<p class="hint">${this.showReach
            ? "Click any shaded square for the cheapest route there (outlined: spends every MF; gold: crosses the finish line; red: strain check on the way), or step with ↑ forward, ← left, → right. Click your team or Backspace to undo. Enter moves. R hides the map."
            : `Click a highlighted square or one further ahead, or ↑ forward, ← left, → right. Click your team or Backspace to undo. Enter moves.${this.reachable ? " R shows the reachability map." : ""}`} <a href="/rules/controls" target="_blank" rel="noopener">Controls</a></p>`}
      ${attackButtons ? `<div class="actions attacks"><span class="hint">Attack (1 MF):</span> ${attackButtons}</div>` : ""}
      ${weaponButtons ? `<div class="actions attacks"><span class="hint">Weapons:</span> ${weaponButtons}</div>` : ""}
      <div class="actions">
        ${extras.map((o, i) => `<button type="button" data-extra="${i}">${label(this.track, o.action, o.team)} (${cost(this.track, o.action, o.team)})</button>`).join("")}
        <button type="button" id="undo"${this.strict ? " hidden" : ""}>Undo</button>
        <button type="button" id="commit" ${this.done || this.path.length ? "" : "disabled"}${this.strict ? " hidden" : ""}>${finishing ? `Finish (${spare} MF spare)` : this.done ? "End move" : "Move so far"}</button>
      </div></div>`;
    this.panel.querySelectorAll("[data-extra]").forEach((b) =>
      b.addEventListener("click", () => this.serial(() => this.push(extras[Number(b.dataset.extra)].action))));
    this.panel.querySelectorAll("[data-attack]").forEach((b) =>
      b.addEventListener("click", () => this.serial(() => this.attack(attacks[Number(b.dataset.attack)], b.dataset.kind))));
    this.panel.querySelectorAll("[data-weapon]").forEach((b) =>
      b.addEventListener("click", () => this.serial(() => this.weapon(weapons[Number(b.dataset.weapon)]))));
    this.syncUndo();
    this.panel.querySelector("#undo").addEventListener("click", () => this.serial(() => this.undo()));
    const commit = this.panel.querySelector("#commit");
    commit.addEventListener("click", () => {
      // Touch: a move can't be taken back, so ending it takes a second tap.
      if (coarse.matches && !commit.classList.contains("confirm")) {
        commit.classList.add("confirm");
        commit.textContent = `Tap again: ${commit.textContent[0].toLowerCase()}${commit.textContent.slice(1)}`;
        return;
      }
      this.serial(() => this.commit());
    });
  }
}
