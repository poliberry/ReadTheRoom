// Tiny WebAudio synth for UI feedback — no audio assets needed.
import { useSettings } from "../lib/settings";

let ctx: AudioContext | null = null;
let master: GainNode | null = null;

function out() {
  ctx ??= new AudioContext();
  if (ctx.state === "suspended") ctx.resume().catch(() => {});
  if (!master) {
    master = ctx.createGain();
    master.connect(ctx.destination);
  }
  const s = useSettings.getState();
  master.gain.value = s.muted ? 0 : s.volume;
  return { a: ctx, dest: master };
}

function enabled() {
  const s = useSettings.getState();
  return !s.muted && s.volume > 0;
}

function tone(freq: number, dur: number, type: OscillatorType = "sine", gain = 0.08, delay = 0, slideTo?: number) {
  if (!enabled()) return;
  try {
    const { a, dest } = out();
    const t = a.currentTime + delay;
    const o = a.createOscillator();
    const g = a.createGain();
    o.type = type;
    o.frequency.setValueAtTime(freq, t);
    if (slideTo) o.frequency.exponentialRampToValueAtTime(slideTo, t + dur);
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(gain, t + 0.008);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g).connect(dest);
    o.start(t);
    o.stop(t + dur + 0.02);
  } catch {
    /* audio unavailable */
  }
}

/** Filtered noise burst — reads as a card sliding on felt. */
function swish(dur: number, gain = 0.05, delay = 0, freq = 2200) {
  if (!enabled()) return;
  try {
    const { a, dest } = out();
    const buf = a.createBuffer(1, Math.floor(a.sampleRate * dur), a.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < d.length; i++) {
      const env = Math.sin((Math.PI * i) / d.length) ** 1.5;
      d[i] = (Math.random() * 2 - 1) * env;
    }
    const src = a.createBufferSource();
    const f = a.createBiquadFilter();
    f.type = "bandpass";
    f.frequency.value = freq;
    f.Q.value = 0.7;
    const g = a.createGain();
    g.gain.value = gain;
    src.buffer = buf;
    src.connect(f).connect(g).connect(dest);
    src.start(a.currentTime + delay);
  } catch {
    /* audio unavailable */
  }
}

export const sfx = {
  click: () => tone(880, 0.035, "triangle", 0.04),
  hover: () => tone(1320, 0.02, "sine", 0.015),
  select: () => {
    swish(0.06, 0.05, 0, 3200);
    tone(620, 0.06, "triangle", 0.035, 0, 760);
  },
  card: () => swish(0.13, 0.08, 0, 1800),
  deal: () => {
    for (let i = 0; i < 6; i++) swish(0.08, 0.05, i * 0.06, 2000 + i * 120);
  },
  play: () => {
    swish(0.16, 0.1, 0, 1500);
    tone(220, 0.09, "sine", 0.06, 0.08, 140);
  },
  yourTurn: () => {
    tone(587, 0.1, "triangle", 0.05);
    tone(880, 0.16, "triangle", 0.045, 0.09);
  },
  win: () => [523, 659, 784, 1047].forEach((f, i) => tone(f, 0.22, "triangle", 0.06, i * 0.08)),
  point: () => tone(1046, 0.12, "triangle", 0.05, 0, 1568),
  lose: () => tone(300, 0.28, "sine", 0.05, 0, 200),
  tick: () => tone(1500, 0.02, "square", 0.015),
};
