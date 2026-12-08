// Procedural background music (WebAudio). Two loops:
//  - "pause": slow electric-piano ii–V–I with a soft bass, heavily filtered.
//  - "intermission": a light swing groove for the lobby, between rounds and results.
// Everything is synthesized at runtime, so there are no audio files to ship or license.
import { useSettings } from "../lib/settings";
import { audioContext } from "./audio";

export type Track = "pause" | "intermission" | "round";
/** "tense" thins the in-game loop out (no kick/snare, a ticking rim) while the judge decides. */
export type Mood = "full" | "tense";
let mood: Mood = "full";
export function setMusicMood(m: Mood) {
  mood = m;
}

let ctx: AudioContext | null = null;
let input: GainNode | null = null; // tracks connect here
let master: GainNode | null = null;
let noise: AudioBuffer | null = null;
let current: { name: Track; stop(): void } | null = null;

const level = () => {
  const s = useSettings.getState();
  return s.muted ? 0 : s.volume * s.musicVolume * 0.55;
};
const hz = (midi: number) => 440 * Math.pow(2, (midi - 69) / 12);

function setup() {
  if (ctx) return ctx;
  ctx = audioContext();
  if (!ctx) return null;
  master = ctx.createGain();
  master.gain.value = level();
  const comp = ctx.createDynamicsCompressor();
  comp.threshold.value = -18;
  comp.ratio.value = 3;
  master.connect(comp).connect(ctx.destination);

  // small room reverb from a generated impulse
  const len = Math.floor(ctx.sampleRate * 2.2);
  const ir = ctx.createBuffer(2, len, ctx.sampleRate);
  for (let ch = 0; ch < 2; ch++) {
    const d = ir.getChannelData(ch);
    for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 3);
  }
  const verb = ctx.createConvolver();
  verb.buffer = ir;
  const wet = ctx.createGain();
  wet.gain.value = 0.28;
  input = ctx.createGain();
  input.connect(master);
  input.connect(verb).connect(wet).connect(master);

  noise = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate);
  const nd = noise.getChannelData(0);
  for (let i = 0; i < nd.length; i++) nd[i] = Math.random() * 2 - 1;

  useSettings.subscribe(() => master!.gain.setTargetAtTime(level(), ctx!.currentTime, 0.08));
  return ctx;
}

/* ------------------------------------------------------------ instruments */

function env(g: GainNode, t: number, peak: number, attack: number, decay: number) {
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(peak, t + attack);
  g.gain.exponentialRampToValueAtTime(0.0001, t + attack + decay);
}

function epiano(out: AudioNode, t: number, midi: number, dur: number, vel: number) {
  const c = ctx!;
  const g = c.createGain();
  env(g, t, vel * 0.16, 0.012, dur);
  const body = c.createOscillator();
  body.type = "sine";
  body.frequency.value = hz(midi);
  const tine = c.createOscillator();
  tine.type = "sine";
  tine.frequency.value = hz(midi) * 4;
  const tg = c.createGain();
  env(tg, t, vel * 0.05, 0.004, 0.35);
  body.connect(g);
  tine.connect(tg).connect(g);
  g.connect(out);
  body.start(t);
  tine.start(t);
  body.stop(t + dur + 0.1);
  tine.stop(t + 0.5);
}

function vibes(out: AudioNode, t: number, midi: number, vel: number) {
  const c = ctx!;
  const o = c.createOscillator();
  o.type = "sine";
  o.frequency.value = hz(midi);
  const trem = c.createOscillator();
  trem.frequency.value = 5.5;
  const tremDepth = c.createGain();
  tremDepth.gain.value = vel * 0.04;
  const g = c.createGain();
  env(g, t, vel * 0.12, 0.006, 1.3);
  trem.connect(tremDepth).connect(g.gain);
  o.connect(g).connect(out);
  o.start(t);
  trem.start(t);
  o.stop(t + 1.5);
  trem.stop(t + 1.5);
}

function bass(out: AudioNode, t: number, midi: number, dur: number, vel: number) {
  const c = ctx!;
  const o = c.createOscillator();
  o.type = "triangle";
  o.frequency.value = hz(midi);
  const f = c.createBiquadFilter();
  f.type = "lowpass";
  f.frequency.value = 520;
  const g = c.createGain();
  env(g, t, vel * 0.32, 0.01, dur);
  o.connect(f).connect(g).connect(out);
  o.start(t);
  o.stop(t + dur + 0.1);
}

function pluck(out: AudioNode, t: number, midi: number, vel: number) {
  const c = ctx!;
  const o = c.createOscillator();
  o.type = "triangle";
  o.frequency.value = hz(midi);
  const f = c.createBiquadFilter();
  f.type = "lowpass";
  f.frequency.setValueAtTime(3200, t);
  f.frequency.exponentialRampToValueAtTime(700, t + 0.35);
  const g = c.createGain();
  env(g, t, vel * 0.11, 0.004, 0.6);
  o.connect(f).connect(g).connect(out);
  o.start(t);
  o.stop(t + 0.7);
}

function kick(out: AudioNode, t: number, vel: number) {
  const c = ctx!;
  const o = c.createOscillator();
  o.frequency.setValueAtTime(110, t);
  o.frequency.exponentialRampToValueAtTime(42, t + 0.14);
  const g = c.createGain();
  env(g, t, vel * 0.45, 0.004, 0.24);
  o.connect(g).connect(out);
  o.start(t);
  o.stop(t + 0.3);
}

function noiseHit(out: AudioNode, t: number, vel: number, type: BiquadFilterType, freq: number, decay: number) {
  const c = ctx!;
  const src = c.createBufferSource();
  src.buffer = noise;
  const f = c.createBiquadFilter();
  f.type = type;
  f.frequency.value = freq;
  const g = c.createGain();
  env(g, t, vel, 0.002, decay);
  src.connect(f).connect(g).connect(out);
  src.start(t, Math.random() * 0.5);
  src.stop(t + decay + 0.05);
}

/* ------------------------------------------------------------ tracks */

interface TrackDef {
  bpm: number;
  bars: number;
  cutoff: number;
  gain: number;
  step(out: AudioNode, t: number, step: number, stepDur: number): void;
}

// [bass root, voicing]
const PAUSE_CHORDS: [number, number[]][] = [
  [38, [53, 57, 60, 64]], // Dm9
  [43, [53, 59, 64, 69]], // G13
  [36, [52, 55, 59, 62]], // Cmaj9
  [45, [55, 61, 65, 70]], // A7b9
];
const PAUSE_MELODY: [number, number, number][] = [
  [0, 4, 74], [0, 8, 72], [0, 12, 69],
  [1, 6, 71], [1, 12, 67],
  [2, 4, 76], [2, 10, 74],
  [3, 0, 73], [3, 8, 70],
];

const GROOVE_CHORDS: [number, number[]][] = [
  [41, [57, 60, 64]], // Fmaj7
  [40, [55, 59, 62]], // Em7
  [38, [53, 57, 60]], // Dm7
  [43, [53, 59, 62]], // G7
];
const GROOVE_MELODY: [number, number, number][] = [
  [0, 2, 72], [0, 6, 76], [0, 10, 79], [0, 14, 77],
  [1, 4, 76], [1, 8, 74], [1, 12, 71],
  [2, 2, 69], [2, 6, 72], [2, 10, 77], [2, 14, 76],
  [3, 4, 74], [3, 8, 71], [3, 12, 67],
];

// In-game loop: a mellow lo-fi groove in A minor.
const ROUND_CHORDS: [number, number[]][] = [
  [45, [55, 59, 60, 64]], // Am9
  [41, [52, 55, 57, 60]], // Fmaj9
  [38, [53, 57, 60, 64]], // Dm9
  [40, [50, 56, 59, 65]], // E7b9
];
const ROUND_MELODY: [number, number, number][] = [
  [0, 3, 76], [0, 6, 72], [0, 11, 74],
  [1, 2, 72], [1, 8, 69],
  [2, 3, 77], [2, 6, 76], [2, 11, 72],
  [3, 4, 71], [3, 10, 68],
];

const TRACKS: Record<Track, TrackDef> = {
  pause: {
    bpm: 68,
    bars: 4,
    cutoff: 2400,
    gain: 1.9,
    step(out, t, step, sd) {
      const bar = Math.floor(step / 16);
      const s = step % 16;
      const [root, voicing] = PAUSE_CHORDS[bar];
      if (s === 0) voicing.forEach((n, i) => epiano(out, t + i * 0.025, n, sd * 14, 0.9));
      if (s === 10) voicing.slice(1).forEach((n) => epiano(out, t, n, sd * 6, 0.45));
      if (s === 0) bass(out, t, root, sd * 7, 0.8);
      if (s === 8) bass(out, t, root + 7, sd * 6, 0.6);
      for (const [b, st, n] of PAUSE_MELODY) if (b === bar && st === s) vibes(out, t, n, 0.55);
      if (s % 4 === 2) noiseHit(out, t, 0.012, "highpass", 8000, 0.03); // faint brush
    },
  },
  round: {
    bpm: 88,
    bars: 4,
    cutoff: 5200,
    gain: 0.8,
    step(out, t, step, sd) {
      const bar = Math.floor(step / 16);
      const s = step % 16;
      const [root, voicing] = ROUND_CHORDS[bar];
      const tense = mood === "tense";
      const tt = s % 2 === 1 ? t + sd * 0.18 : t; // light swing on the 16ths
      // keys: long chord on 1, a softer re-strike on the "and" of 2
      if (s === 0) voicing.forEach((n, i) => epiano(out, t + i * 0.018, n, sd * 9, tense ? 0.5 : 0.7));
      if (s === 6 && !tense) voicing.slice(1).forEach((n) => epiano(out, tt, n, sd * 4, 0.4));
      // bass
      if (s === 0) bass(out, t, root, sd * (tense ? 14 : 8), 0.85);
      if (!tense && s === 10) bass(out, tt, root + 7, sd * 3, 0.6);
      if (!tense && s === 14) bass(out, t, root + 12, sd * 1.6, 0.5);
      if (tense) {
        // hold your breath: a ticking rim on the quarters, hats only on the off-beats
        if (s % 4 === 0) noiseHit(out, t, 0.05, "bandpass", 2400, 0.04);
        if (s % 4 === 2) noiseHit(out, t, 0.025, "highpass", 8000, 0.03);
        return;
      }
      // drums
      if (s === 0 || s === 7 || s === 10) kick(out, tt, s === 0 ? 0.9 : 0.6);
      if (s === 4 || s === 12) {
        noiseHit(out, t, 0.11, "bandpass", 1700, 0.12);
        noiseHit(out, t + 0.012, 0.05, "highpass", 5000, 0.08);
      }
      if (s % 2 === 0) noiseHit(out, tt, s % 4 === 0 ? 0.03 : 0.045, "highpass", 7800, 0.03);
      else noiseHit(out, tt, 0.012, "highpass", 9500, 0.02);
      for (const [b, st, n] of ROUND_MELODY) if (b === bar && st === s) pluck(out, tt, n, 0.55);
    },
  },
  intermission: {
    bpm: 104,
    bars: 4,
    cutoff: 6500,
    gain: 1,
    step(out, t, step, sd) {
      const bar = Math.floor(step / 16);
      const s = step % 16;
      const [root, voicing] = GROOVE_CHORDS[bar];
      const nextRoot = GROOVE_CHORDS[(bar + 1) % GROOVE_CHORDS.length][0];
      // swing the off-beat eighths
      const tt = s % 4 === 2 ? t + sd * 0.6 : t;
      // walking bass on quarters
      if (s % 4 === 0) {
        const walk = [root, root + 4, root + 7, nextRoot + (nextRoot > root ? -1 : 1)];
        bass(out, t, walk[s / 4], sd * 3.2, s === 0 ? 0.95 : 0.75);
      }
      // comping: long chord on 1, short stabs on the "and" of 2 and 4
      if (s === 0) voicing.forEach((n) => epiano(out, t, n + 12, sd * 5, 0.5));
      if (s === 6 || s === 14) voicing.forEach((n) => epiano(out, tt, n + 12, sd * 1.4, 0.65));
      // drums
      if (s === 0 || s === 8 || (s === 10 && bar % 2 === 1)) kick(out, tt, s === 0 ? 1 : 0.75);
      if (s === 4 || s === 12) noiseHit(out, t, 0.09, "bandpass", 1900, 0.09);
      if (s % 2 === 0) noiseHit(out, tt, s % 4 === 0 ? 0.035 : 0.055, "highpass", 7500, 0.035);
      for (const [b, st, n] of GROOVE_MELODY) if (b === bar && st === s) vibes(out, tt, n, 0.6);
    },
  },
};

function start(name: Track) {
  const c = setup();
  if (!c) return null;
  const def = TRACKS[name];
  const bus = c.createGain();
  bus.gain.value = 0.0001;
  bus.gain.setTargetAtTime(def.gain, c.currentTime, 0.35);
  const filter = c.createBiquadFilter();
  filter.type = "lowpass";
  filter.frequency.value = def.cutoff;
  bus.connect(filter).connect(input!);
  const sd = 60 / def.bpm / 4;
  let step = 0;
  let next = c.currentTime + 0.1;
  const tick = () => {
    while (next < c.currentTime + 0.3) {
      def.step(bus, next, step, sd);
      next += sd;
      step = (step + 1) % (16 * def.bars);
    }
  };
  tick();
  const timer = window.setInterval(tick, 60);
  return {
    name,
    stop() {
      window.clearInterval(timer);
      bus.gain.cancelScheduledValues(c.currentTime);
      bus.gain.setTargetAtTime(0.0001, c.currentTime, 0.3);
      window.setTimeout(() => bus.disconnect(), 2500);
    },
  };
}

/** Switch the background loop (null = silence). Crossfades; safe to call every render.
 *  If the audio context is still suspended (no gesture yet), the loop simply waits:
 *  the scheduler follows ctx.currentTime, which doesn't move until audio is allowed. */
export function setMusic(name: Track | null) {
  if ((current?.name ?? null) === name) return;
  current?.stop();
  current = name ? start(name) : null;
}
