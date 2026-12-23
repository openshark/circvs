/// Race sounds, synthesised in the browser: no audio files, so nothing to license.
import { settings } from "./settings.js";

let ctx = null;
let master = null;
let batch = null;

const noiseBuffers = new WeakMap();
function noiseBuffer(ac) {
  let buffer = noiseBuffers.get(ac);
  if (!buffer) {
    buffer = ac.createBuffer(1, ac.sampleRate * 2, ac.sampleRate);
    const data = buffer.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
    noiseBuffers.set(ac, buffer);
  }
  return buffer;
}

const between = (low, high) => low + Math.random() * (high - low);

function envelope(ac, out, t, { gain, attack = 0.002, hold = 0, dur }) {
  const g = ac.createGain();
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(gain, t + attack);
  g.gain.setValueAtTime(gain, t + attack + hold);
  g.gain.exponentialRampToValueAtTime(0.0001, t + attack + hold + dur);
  g.connect(out);
  return { node: g, end: t + attack + hold + dur };
}

function noise(ac, out, t, { type = "bandpass", freq, to = freq, q = 1, ...shape }) {
  const env = envelope(ac, out, t, shape);
  const filter = ac.createBiquadFilter();
  filter.type = type;
  filter.Q.value = q;
  filter.frequency.setValueAtTime(freq, t);
  filter.frequency.exponentialRampToValueAtTime(to, env.end);
  const source = ac.createBufferSource();
  source.buffer = noiseBuffer(ac);
  source.loop = true;
  source.connect(filter).connect(env.node);
  source.start(t, Math.random());
  source.stop(env.end);
}

function thump(ac, out, t, { freq, to, ...shape }) {
  const env = envelope(ac, out, t, shape);
  const osc = ac.createOscillator();
  osc.frequency.setValueAtTime(freq, t);
  osc.frequency.exponentialRampToValueAtTime(to, env.end);
  osc.connect(env.node);
  osc.start(t);
  osc.stop(env.end);
}

function hoof(ac, out, t, gain) {
  thump(ac, out, t, { freq: between(150, 190), to: 60, dur: 0.09, gain: 0.7 * gain });
  noise(ac, out, t, { freq: between(700, 1100), q: 1.2, dur: 0.035, gain: 0.6 * gain });
}

function crowd(ac, out, t, { gain, attack, hold, dur }) {
  for (const [freq, level] of [[480, 1], [950, 0.7], [1700, 0.35]]) {
    noise(ac, out, t, { freq, to: freq * 0.8, q: 1.4, gain: gain * level, attack, hold, dur });
  }
}

/// One syllable of chicken: a buzzing voice through two throat resonances. `bend`: [share of `dur`, pitch] pairs.
function bawk(ac, out, t, { pitch, bend = [[1, 0.75]], dur, gain, rasp = 0.25 }) {
  const env = envelope(ac, out, t, { gain, attack: 0.012, hold: dur * 0.55, dur: dur * 0.45 });
  const voice = ac.createOscillator();
  voice.type = "sawtooth";
  voice.frequency.setValueAtTime(pitch, t);
  for (const [at, by] of bend) voice.frequency.linearRampToValueAtTime(pitch * by, t + dur * at);
  for (const [freq, q, level] of [[1050, 5, 1.6], [2500, 7, 1]]) {
    const throat = ac.createBiquadFilter(), part = ac.createGain();
    throat.type = "bandpass";
    throat.frequency.value = freq * between(0.93, 1.07);
    throat.Q.value = q;
    part.gain.value = level;
    voice.connect(throat).connect(part).connect(env.node);
  }
  voice.start(t);
  voice.stop(env.end);
  noise(ac, out, t, { freq: 2100, q: 2, gain: gain * rasp, attack: 0.01, hold: dur * 0.4, dur: dur * 0.4 });
}

const buk = (ac, out, t, gain = 0.8) => bawk(ac, out, t, { pitch: between(430, 520), dur: 0.09, gain });
const gawk = (ac, out, t, gain = 1) => bawk(ac, out, t, { pitch: between(500, 560), bend: [[0.25, 1.75], [0.6, 1.6], [1, 0.8]], dur: 0.48, gain, rasp: 0.5 });

/// Each sound starts at `t` on the context's clock; `amount` is how many events asked for it.
export const SOUNDS = {
  hooves(ac, out, t, amount = 4) {
    const strides = Math.min(2 + Math.floor(amount / 3), 5);
    for (let s = 0; s < strides; s++) {
      for (const [beat, gain] of [[0, 0.55], [0.1, 0.7], [0.19, 1]]) {
        const at = t + s * 0.4 + beat;
        hoof(ac, out, at + between(0, 0.015), gain * 0.7);
        hoof(ac, out, at + between(0.02, 0.045), gain * 0.4);
      }
    }
    noise(ac, out, t, { type: "lowpass", freq: 170, gain: 0.22, attack: 0.1, hold: strides * 0.4 - 0.2, dur: 0.3 });
  },
  whip(ac, out, t) {
    noise(ac, out, t, { freq: 700, to: 3600, q: 2, gain: 0.25, attack: 0.11, dur: 0.03 });
    noise(ac, out, t + 0.13, { type: "highpass", freq: 1800, gain: 1, attack: 0.001, dur: 0.06 });
    noise(ac, out, t + 0.2, { freq: 2400, gain: 0.18, dur: 0.12 });
  },
  ram(ac, out, t) {
    thump(ac, out, t, { freq: 170, to: 55, dur: 0.22, gain: 1 });
    noise(ac, out, t, { freq: 650, q: 1.5, dur: 0.12, gain: 0.9 });
    noise(ac, out, t + 0.07, { freq: 1500, q: 5, dur: 0.06, gain: 0.7 });
  },
  skid(ac, out, t) {
    noise(ac, out, t, { freq: 1900, to: 900, q: 1.2, gain: 0.7, attack: 0.04, hold: 0.1, dur: 0.3 });
    noise(ac, out, t, { type: "lowpass", freq: 260, gain: 0.6, attack: 0.04, hold: 0.1, dur: 0.25 });
  },
  crash(ac, out, t) {
    thump(ac, out, t, { freq: 130, to: 32, dur: 0.5, gain: 1 });
    noise(ac, out, t, { type: "lowpass", freq: 3200, to: 220, dur: 0.8, gain: 0.8 });
    for (let i = 0; i < 8; i++) {
      noise(ac, out, t + 0.04 + i * 0.08 + between(0, 0.05), { freq: between(900, 2600), q: 5, dur: 0.05, gain: 1.1 - i * 0.1 });
    }
  },
  gasp: (ac, out, t) => crowd(ac, out, t, { gain: 0.6, attack: 0.15, hold: 0.1, dur: 0.9 }),
  cheer: (ac, out, t) => crowd(ac, out, t, { gain: 0.7, attack: 0.3, hold: 0.4, dur: 1.2 }),
  roar: (ac, out, t) => crowd(ac, out, t, { gain: 1, attack: 0.4, hold: 1.6, dur: 2 }),
  cluck(ac, out, t) {
    for (const at of [0, 0.2, 0.46]) buk(ac, out, t + at + between(0, 0.03));
  },
  squawk: (ac, out, t) => gawk(ac, out, t),
  /// Buk, buk, buk, ba-GAWK, and a second hen joins in.
  cackle(ac, out, t) {
    [0, 0.17, 0.34, 0.5].forEach((at) => buk(ac, out, t + at));
    gawk(ac, out, t + 0.64);
    [1.22, 1.35, 1.47].forEach((at) => buk(ac, out, t + at, 0.5));
    gawk(ac, out, t + 1.6, 0.7);
  },
  tick(ac, out, t) {
    thump(ac, out, t, { freq: 1050, to: 800, dur: 0.05, gain: 0.5 });
    noise(ac, out, t, { freq: 2600, q: 3, dur: 0.015, gain: 0.5 });
  },
  dice(ac, out, t) {
    for (let i = 0; i < 7; i++) {
      const at = t + i * 0.07 + between(0, 0.03);
      const gain = 1.2 - i * 0.12;
      noise(ac, out, at, { freq: between(2200, 3800), q: 4, dur: 0.025, gain });
      thump(ac, out, at, { freq: between(900, 1300), to: 700, dur: 0.02, gain: gain * 0.3 });
    }
  },
};

function cueFor(event) {
  const [kind, p] = Object.entries(event)[0];
  switch (kind) {
    case "moved": return ["hooves"];
    case "strained": return ["whip"];
    case "attacked": return [p._0.kind === "lash" ? "whip" : "ram"];
    case "wreckJump": return ["ram"];
    case "showdown": return p.crash ? ["crash"] : ["skid", "cluck"];
    case "skid": return p.skidded ? ["skid"] : [];
    case "forcedSideslip": case "swerved": case "braked": return ["skid"];
    case "flipped": return ["crash", "gasp"];
    case "driverKilled": case "ranDown": return ["gasp"];
    case "markerRemoved": case "finalTurn": return ["cheer"];
    case "finished": case "raceOver": return ["roar"];
    default: return [];
  }
}

/// Each sound once per batch, in the order first asked for, with how many events asked.
export function cues(events) {
  const counts = new Map();
  for (const name of events.flatMap(cueFor)) counts.set(name, (counts.get(name) ?? 0) + 1);
  return [...counts].map(([name, amount]) => ({ name, amount }));
}

const DICE_SETTLE = 0.55;
const GAP = 0.35;

/// Hooves run under the rest; results wait for the dice to land.
export function schedule(ac, out, t, list, rolled = false) {
  let next = t + (rolled ? DICE_SETTLE : 0);
  for (const { name, amount } of list) {
    if (name === "hooves") {
      SOUNDS.hooves(ac, out, t, amount);
      next = Math.max(next, t + GAP);
    } else {
      SOUNDS[name](ac, out, next, amount);
      next += GAP;
    }
  }
}

/// Squared, because loudness is heard roughly logarithmically.
const level = () => (Number(settings.volume) / 100) ** 2;

/// Browsers only start audio from a click or key, and iOS suspends it again after an interruption.
async function unlock() {
  if (!settings.sound) return;
  if (!ctx) {
    ctx = new AudioContext();
    const limiter = ctx.createDynamicsCompressor();
    master = ctx.createGain();
    master.gain.value = level();
    master.connect(limiter).connect(ctx.destination);
  }
  if (ctx.state !== "running") await ctx.resume();
}
for (const type of ["click", "keydown"]) document.addEventListener(type, () => unlock().catch(() => {}), true);

/// Anything asked for before audio may start is dropped, not saved up to play late.
const ready = () => settings.sound && ctx?.state === "running";

/// The next move's sounds replace the last move's, which fade out.
export function playEvents(events, dice = []) {
  if (!ready()) return;
  const list = cues(events);
  if (!list.length) return;
  const now = ctx.currentTime;
  batch?.gain.setTargetAtTime(0, now, 0.08);
  batch = ctx.createGain();
  batch.connect(master);
  schedule(ctx, batch, now + 0.02, list, dice.some((d) => d?.length));
}

export function playSound(name) {
  if (ready()) SOUNDS[name](ctx, master, ctx.currentTime + 0.02);
}

document.addEventListener("soundchange", async () => {
  await unlock().catch(() => {});
  if (master) master.gain.setValueAtTime(settings.sound ? level() : 0, ctx.currentTime);
  playSound("whip");
});
