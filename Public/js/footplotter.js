import { api } from "./api.js";
import { who } from "./names.js";

const coarse = matchMedia("(pointer: coarse)");
const CLASSES = ["option", "foot-climb", "path-step", "path-head"];

/// A driver on foot (17.2): his owner clicks squares one at a time, legal ones highlighted, then sends him.
/// One square per two unmarked hit boxes, any direction but not diagonally; a step along an edge lane's wall
/// rolls a die to climb it (17.3), and once he starts along a wall he can't turn back.
export class FootPlotter {
  constructor({ board, panel, track, view, ask, top, onCommitted, onError, mulligan = null }) {
    Object.assign(this, { board, panel, track, view, ask, top, onCommitted, onError, mulligan });
    this.path = [];
    this.options = ask.options;
    this.queue = Promise.resolve();
    this.onClick = (e) => this.serial(() => this.click(e));
    this.onKey = (e) => this.key(e);
    board.addEventListener("click", this.onClick);
    document.addEventListener("keydown", this.onKey);
    this.render();
  }

  stop() {
    this.board.removeEventListener("click", this.onClick);
    document.removeEventListener("keydown", this.onKey);
    this.clear();
    this.stopped = true;
  }

  serial(fn) {
    this.queue = this.queue.then(fn).catch(this.onError);
    return this.queue;
  }

  get head() { return this.path.at(-1) ?? this.ask.square; }
  get left() { return this.ask.steps - this.path.length; }

  async load() {
    this.options = this.path.length ? (await api.footOptions(this.ask.faction, this.path)).options : this.ask.options;
  }

  async to(path) {
    const was = this.path;
    this.path = path;
    try { await this.load(); } catch (err) { this.path = was; throw err; }
    if (!this.stopped) this.render();
  }

  click(e) {
    let hit = e.target.closest?.("[data-id]");
    if (coarse.matches && !hit?.matches(".option")) hit = this.nearest(e) ?? hit;
    const id = Number(hit?.dataset.id);
    if (Number.isNaN(id)) return;
    // Clicking a square already on the path takes him back to it.
    const at = this.path.indexOf(id);
    if (at >= 0) return this.to(this.path.slice(0, at + 1));
    if (id === this.ask.square) return this.to([]);
    if (this.options.some((o) => o.square === id)) return this.to([...this.path, id]);
  }

  nearest(e) {
    let best = null, bestD = 24;
    for (const node of this.board.querySelectorAll(".square.option")) {
      const r = node.getBoundingClientRect();
      const d = Math.hypot(Math.max(r.left - e.clientX, 0, e.clientX - r.right), Math.max(r.top - e.clientY, 0, e.clientY - r.bottom));
      if (d < bestD) { best = node; bestD = d; }
    }
    return best;
  }

  /// Arrows step forward, back, inside and outside; Backspace takes a step back; Enter sends him.
  key(e) {
    if (e.target.closest?.("input, select, textarea") || e.metaKey || e.ctrlKey || e.altKey) return;
    const here = this.track.squares[this.head];
    const lane = (o) => this.track.squares[o.square].lane;
    const pick = {
      ArrowUp: () => this.options.find((o) => o.square === here.next),
      ArrowDown: () => this.options.find((o) => o.square === here.previous),
      ArrowLeft: () => this.options.find((o) => lane(o) < here.lane),
      ArrowRight: () => this.options.find((o) => lane(o) > here.lane),
    }[e.key];
    if (pick) {
      e.preventDefault();
      const o = pick();
      if (o) this.serial(() => this.to([...this.path, o.square]));
    } else if (e.key === "Backspace") {
      e.preventDefault();
      if (this.path.length || !e.repeat) this.serial(() => this.undo());
    } else if (e.key === "Enter" && !e.target.closest?.("button")) {
      e.preventDefault();
      this.serial(() => this.send());
    }
  }

  clear() {
    for (const node of this.board.querySelectorAll(CLASSES.map((c) => `.${c}`).join(", "))) node.classList.remove(...CLASSES);
  }

  mark(id, cls) {
    for (const node of this.board.querySelectorAll(`[data-id="${id}"]`)) node.classList.add(cls);
  }

  async send() {
    this.stop();
    this.onCommitted(await api.foot(this.ask.faction, this.path));
  }

  /// With no step left, a mulligan takes back what came before.
  undo() {
    return this.path.length ? this.to(this.path.slice(0, -1)) : this.mulligan?.press();
  }

  /// The offer can change while a run is being plotted.
  syncUndo() {
    const button = this.panel.querySelector("#foot-undo");
    if (!button) return;
    const label = this.path.length ? null : this.mulligan?.label();
    button.textContent = label ?? "Undo step";
    button.title = label ? this.mulligan.title() : "";
    button.disabled = !this.path.length && !label;
  }

  render() {
    this.clear();
    for (const id of this.path) this.mark(id, "path-step");
    this.mark(this.head, "path-head");
    for (const o of this.left > 0 ? this.options : []) {
      this.mark(o.square, "option");
      if (o.climb) this.mark(o.square, "foot-climb");
    }
    const f = this.ask.faction;
    const climbs = this.path.filter((id, i) => this.climbAt(i)).length;
    const auto = this.ask.auto;
    const isAuto = auto.length === this.path.length && auto.every((id, i) => id === this.path[i]);
    this.panel.innerHTML = this.top(this.view, f) + `<div class="controls"><h2 class="faction-${f}"><span class="swatch"></span><span class="cap">${who(f)}</span>'s driver on foot</h2>
      <p class="hint">Up to ${this.ask.steps} square${this.ask.steps === 1 ? "" : "s"} this turn (one per two hits left), any direction but not diagonally. Click squares one at a time, or use the arrow keys.</p>
      <p class="hint">Each step along the wall of Lane1 or Lane${this.track.laneCount} rolls a die to climb it: even, he's over and safe. Once he starts along a wall, he can't turn back. A chariot that runs him down kills him and loses a die of MFs. <a href="/rules/advanced#on-foot" target="_blank" rel="noopener">Driver on foot rules</a></p>
      <p class="written">${this.path.length ? `${this.path.length} of ${this.ask.steps} squares${climbs ? `, ${climbs} climb roll${climbs === 1 ? "" : "s"}` : ""}` : "Standing still"}${isAuto && auto.length ? " (run for the wall)" : ""}</p>
      <div class="actions">
        <button type="button" id="foot-auto" ${isAuto ? "disabled" : ""} title="Sideways to the nearer wall, then on along it">Run for the wall</button>
        <button type="button" id="foot-undo">Undo step</button>
        <button type="button" id="foot-send">${this.path.length ? "Go" : "Stay put"}</button>
      </div></div>`;
    this.panel.querySelector("#foot-auto").addEventListener("click", () => this.serial(() => this.to([...auto])));
    this.syncUndo();
    this.panel.querySelector("#foot-undo").addEventListener("click", () => this.serial(() => this.undo()));
    this.panel.querySelector("#foot-send").addEventListener("click", () => this.serial(() => this.send()));
  }

  /// Whether step `i` of the path runs along a wall, which is a climb roll.
  climbAt(i) {
    const from = i ? this.path[i - 1] : this.ask.square, to = this.path[i];
    const a = this.track.squares[from], b = this.track.squares[to];
    const edge = (s) => s.lane === 1 || s.lane === this.track.laneCount;
    return edge(a) && edge(b) && (a.next === to || a.previous === to);
  }
}
