// Synthesized sound effects: interface sounds for menus plus the card/table sounds.
// No audio files ship with the game; everything is built from oscillators and noise.
import { useSettings } from "../lib/settings";
import { audioContext } from "./audio";

let master: GainNode | null = null;
let noiseBuf: AudioBuffer | null = null;

function out() {
  const ctx = audioContext();
  if (!ctx) return null;
  if (ctx.state !== "running") ctx.resume().catch(() => {});
  if (!master) {
    master = ctx.createGain();
    master.connect(ctx.destination);
    const sync = () => {
      const s = useSettings.getState();
      master!.gain.setTargetAtTime(s.muted ? 0 : s.volume * s.sfxVolume, ctx.currentTime, 0.02);
    };
    sync();
    useSettings.subscribe(sync);
  }
  if (!noiseBuf) {
    noiseBuf = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate);
    const d = noiseBuf.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
  }
  return { a: ctx, dest: master };
}

function audible() {
  const s = useSettings.getState();
  return !s.muted && s.volume > 0 && s.sfxVolume > 0;
}
const uiOn = () => audible() && useSettings.getState().uiSounds;

function tone(freq: number, dur: number, type: OscillatorType = "sine", gain = 0.08, delay = 0, slideTo?: number, attack = 0.006) {
  const o2 = out();
  if (!o2) return;
  const { a, dest } = o2;
  const t = a.currentTime + delay;
  const o = a.createOscillator();
  const g = a.createGain();
  o.type = type;
  o.frequency.setValueAtTime(freq, t);
  if (slideTo) o.frequency.exponentialRampToValueAtTime(slideTo, t + dur);
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(gain, t + attack);
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  o.connect(g).connect(dest);
  o.start(t);
  o.stop(t + dur + 0.03);
}

/** Filtered noise burst: clicks, paper and card-on-felt sounds. */
function noise(dur: number, gain: number, freq: number, type: BiquadFilterType = "bandpass", delay = 0, q = 0.8, sweepTo?: number) {
  const o2 = out();
  if (!o2) return;
  const { a, dest } = o2;
  const t = a.currentTime + delay;
  const src = a.createBufferSource();
  src.buffer = noiseBuf;
  const f = a.createBiquadFilter();
  f.type = type;
  f.frequency.setValueAtTime(freq, t);
  if (sweepTo) f.frequency.exponentialRampToValueAtTime(sweepTo, t + dur);
  f.Q.value = q;
  const g = a.createGain();
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(gain, t + Math.min(0.012, dur / 3));
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  src.connect(f).connect(g).connect(dest);
  src.start(t, Math.random() * 0.8);
  src.stop(t + dur + 0.03);
}

/** Soft bell: a sine with a quieter, faster-decaying overtone. */
function bell(freq: number, gain: number, delay = 0, dur = 0.5) {
  tone(freq, dur, "sine", gain, delay, undefined, 0.004);
  tone(freq * 2.76, dur * 0.35, "sine", gain * 0.25, delay, undefined, 0.002);
}

const safe =
  <A extends unknown[]>(fn: (...a: A) => void, gate: () => boolean = audible) =>
  (...args: A) => {
    if (!gate()) return;
    try {
      fn(...args);
    } catch {
      /* audio unavailable */
    }
  };

const ui = <A extends unknown[]>(fn: (...a: A) => void) => safe(fn, uiOn);

/** A held note with a lowpass (horns, brass): optional pitch bend down and vibrato. */
function held(freq: number, dur: number, gain: number, delay = 0, o: { type?: OscillatorType; cutoff?: number; bend?: number; vibrato?: number; detune?: number } = {}) {
  const o2 = out();
  if (!o2) return;
  const { a, dest } = o2;
  const t = a.currentTime + delay;
  const g = a.createGain();
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(gain, t + 0.03);
  g.gain.setValueAtTime(gain, t + Math.max(0.04, dur - 0.08));
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  const f = a.createBiquadFilter();
  f.type = "lowpass";
  f.frequency.value = o.cutoff ?? 2400;
  f.connect(g).connect(dest);
  for (const d of o.detune ? [-o.detune, o.detune] : [0]) {
    const osc = a.createOscillator();
    osc.type = o.type ?? "sawtooth";
    osc.frequency.setValueAtTime(freq, t);
    if (o.bend) osc.frequency.exponentialRampToValueAtTime(freq * o.bend, t + dur);
    osc.detune.value = d;
    if (o.vibrato) {
      const lfo = a.createOscillator();
      lfo.frequency.value = 5.5;
      const depth = a.createGain();
      depth.gain.setValueAtTime(0, t);
      depth.gain.linearRampToValueAtTime(o.vibrato, t + dur * 0.5);
      lfo.connect(depth).connect(osc.frequency);
      lfo.start(t);
      lfo.stop(t + dur + 0.05);
    }
    osc.connect(f);
    osc.start(t);
    osc.stop(t + dur + 0.05);
  }
}

/** Table effects bought with Card Points (see EFFECTS in shared/types). */
const EFFECT_SOUNDS: Record<string, () => void> = {
  airhorn: () => {
    // "BWAH BWAH BWAAAAH"
    [0, 0.2, 0.4].forEach((d, i) => {
      const dur = i === 2 ? 0.85 : 0.15;
      held(466, dur, 0.07, d, { cutoff: 3200, detune: 12, bend: 0.985 });
      held(698, dur, 0.035, d, { type: "square", cutoff: 2600 });
      held(233, dur, 0.04, d, { cutoff: 1200 });
    });
  },
  drumroll: () => {
    const len = 1.5;
    for (let t = 0; t < len; t += 0.045) noise(0.05, 0.02 + (t / len) * 0.07, 1700, "bandpass", t, 0.9);
    tone(120, 0.35, "sine", 0.25, len, 45);
    noise(1.4, 0.09, 5200, "highpass", len, 0.6);
  },
  rimshot: () => {
    tone(190, 0.16, "sine", 0.22, 0, 115);
    tone(150, 0.2, "sine", 0.22, 0.17, 90);
    tone(110, 0.25, "sine", 0.18, 0.36, 50);
    noise(0.9, 0.07, 6500, "highpass", 0.36, 0.5);
  },
  trombone: () => {
    // "wah wah wah waaah"
    [311, 294, 277].forEach((f, i) => held(f, 0.36, 0.08, i * 0.4, { cutoff: 1100, bend: 0.985 }));
    held(262, 1.3, 0.08, 1.2, { cutoff: 1000, vibrato: 7, bend: 0.97 });
  },
  applause: () => {
    for (let i = 0; i < 140; i++) {
      // dense at the start, thinning out
      const d = Math.pow(Math.random(), 1.6) * 2.6;
      noise(0.04, 0.015 + Math.random() * 0.03, 900 + Math.random() * 1800, "bandpass", d, 1.4);
    }
  },
  crickets: () => {
    for (let g = 0; g < 6; g++) for (let k = 0; k < 3; k++) tone(4400, 0.035, "sine", 0.03, g * 0.45 + k * 0.06 + (g % 2) * 0.08);
  },
};

export const sfx = {
  /** A table effect's sound (or nothing for the visual ones). */
  effect: safe((id: string) => EFFECT_SOUNDS[id]?.()),
  /* ---------------- interface ---------------- */
  hover: ui(() => {
    noise(0.025, 0.022, 5200, "highpass", 0, 0.7);
    tone(2300, 0.03, "sine", 0.007);
  }),
  click: ui(() => {
    noise(0.018, 0.05, 3400, "bandpass", 0, 1.2);
    tone(900, 0.06, "sine", 0.085, 0, 480);
  }),
  confirm: ui(() => {
    noise(0.018, 0.05, 3400, "bandpass", 0, 1.2);
    tone(900, 0.05, "sine", 0.07, 0, 520);
    bell(784, 0.045, 0.03, 0.22);
    bell(1175, 0.04, 0.09, 0.3);
  }),
  back: ui(() => {
    noise(0.018, 0.045, 3000, "bandpass", 0, 1.2);
    tone(700, 0.08, "sine", 0.08, 0, 400);
  }),
  toggle: ui((on: boolean) => {
    noise(0.015, 0.04, 4200, "bandpass", 0, 1.5);
    tone(on ? 560 : 840, 0.07, "sine", 0.07, 0.005, on ? 880 : 520);
  }),
  tab: ui(() => {
    noise(0.05, 0.035, 2600, "bandpass", 0, 0.9, 4200);
    tone(1250, 0.035, "triangle", 0.025);
  }),
  slide: ui((v: number) => tone(420 + v * 760, 0.03, "sine", 0.035)),
  type: ui(() => {
    noise(0.016, 0.018, 2600 + Math.random() * 1600, "bandpass", 0, 2);
  }),
  open: ui(() => {
    noise(0.16, 0.05, 900, "bandpass", 0, 0.7, 2600);
    tone(170, 0.12, "sine", 0.08, 0.02, 110);
  }),
  close: ui(() => {
    noise(0.1, 0.035, 2400, "bandpass", 0, 0.7, 900);
    tone(260, 0.07, "sine", 0.04, 0, 180);
  }),
  notify: ui(() => {
    bell(1319, 0.04, 0, 0.45);
    bell(1760, 0.035, 0.08, 0.6);
  }),
  denied: ui(() => {
    tone(196, 0.07, "triangle", 0.06);
    tone(185, 0.09, "triangle", 0.06, 0.08);
  }),

  /* ---------------- table ---------------- */
  select: safe(() => {
    noise(0.06, 0.05, 3200);
    tone(620, 0.06, "triangle", 0.035, 0, 760);
  }),
  card: safe(() => noise(0.13, 0.08, 1800, "bandpass", 0, 0.7)),
  deal: safe(() => {
    for (let i = 0; i < 6; i++) noise(0.08, 0.05, 2000 + i * 120, "bandpass", i * 0.06, 0.7);
  }),
  play: safe(() => {
    noise(0.16, 0.1, 1500, "bandpass", 0, 0.7);
    tone(220, 0.09, "sine", 0.06, 0.08, 140);
  }),
  yourTurn: safe(() => {
    bell(587, 0.05);
    bell(880, 0.05, 0.09);
  }),
  win: safe(() => [523, 659, 784, 1047].forEach((f, i) => bell(f, 0.06, i * 0.08, 0.5))),
  point: safe(() => tone(1046, 0.12, "triangle", 0.05, 0, 1568)),
  lose: safe(() => tone(300, 0.28, "sine", 0.05, 0, 200)),
  tick: safe(() => tone(1500, 0.02, "square", 0.015)),
};
