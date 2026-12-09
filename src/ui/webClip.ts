// Plays sound files (sound pack tracks and clips) through Web Audio rather than <audio>.
// The desktop app's web engine on Linux (WebKitGTK) builds a GStreamer pipeline for every
// <audio> element and is unreliable with them, while fetch + decodeAudioData + the game's one
// AudioContext (the same path the built-in music uses) works everywhere.
import { useSettings } from "../lib/settings";
import { audioContext } from "./audio";

type Settings = ReturnType<typeof useSettings.getState>;
export type Bus = "sfx" | "music";
export const busLevel = (s: Settings, bus: Bus) => (s.muted ? 0 : Math.max(0, Math.min(1, s.volume * (bus === "music" ? s.musicVolume : s.sfxVolume))));

/** decodeAudioData, in its promise or (older WebKit) callback form. */
export function decode(ctx: BaseAudioContext, data: ArrayBuffer): Promise<AudioBuffer> {
  return new Promise((resolve, reject) => {
    const p = ctx.decodeAudioData(data, resolve, (e) => reject(e ?? new Error("decode failed")));
    if (p && typeof (p as Promise<AudioBuffer>).then === "function") (p as Promise<AudioBuffer>).then(resolve, reject);
  });
}

// short clips are kept (a few), music tracks aren't: a decoded four-minute track is ~85 MB
const clips = new Map<string, Promise<AudioBuffer>>();
const KEEP = 8;

/** Download and decode a file. `keep` caches it (for short clips played again and again). */
export function loadBuffer(url: string, keep = false): Promise<AudioBuffer> {
  const hit = clips.get(url);
  if (hit) {
    clips.delete(url);
    clips.set(url, hit);
    return hit;
  }
  const ctx = audioContext();
  if (!ctx) return Promise.reject(new Error("No audio on this device."));
  const p = fetch(url)
    .then((r) => {
      if (!r.ok) throw new Error(`Couldn't load the sound (${r.status}).`);
      return r.arrayBuffer();
    })
    .then((data) => decode(ctx, data));
  if (keep) {
    clips.set(url, p);
    p.catch(() => clips.delete(url));
    while (clips.size > KEEP) clips.delete(clips.keys().next().value!);
  }
  return p;
}

/** Wait until the AudioContext runs (WebKit wants a click first; audio.ts resumes it on one). */
export function whenRunning(ctx: AudioContext, onWaiting?: () => void): Promise<void> {
  if (ctx.state === "running") return Promise.resolve();
  ctx.resume().catch(() => {});
  onWaiting?.();
  return new Promise((resolve) => {
    const check = () => {
      if (ctx.state === "running") {
        ctx.removeEventListener("statechange", check);
        window.clearInterval(t);
        resolve();
      }
    };
    ctx.addEventListener("statechange", check);
    const t = window.setInterval(check, 400);
  });
}

export interface Playing {
  stop: () => void;
}

/**
 * Play a decoded buffer on a bus whose volume follows the settings. `maxSeconds` cuts it off;
 * `onEnded` runs when it finishes by itself (not after stop()).
 */
export function playBuffer(buf: AudioBuffer, opts: { bus: Bus; maxSeconds?: number; onEnded?: () => void }): Playing | null {
  const ctx = audioContext();
  if (!ctx) return null;
  const gain = ctx.createGain();
  gain.gain.value = busLevel(useSettings.getState(), opts.bus);
  gain.connect(ctx.destination);
  const unsub = useSettings.subscribe((s) => gain.gain.setTargetAtTime(busLevel(s, opts.bus), ctx.currentTime, 0.05));
  const src = ctx.createBufferSource();
  src.buffer = buf;
  src.connect(gain);
  let done = false;
  const finish = () => {
    if (done) return;
    done = true;
    unsub();
    try {
      src.stop();
    } catch {
      /* not started or already stopped */
    }
    src.disconnect();
    gain.disconnect();
  };
  src.onended = () => {
    if (done) return;
    finish();
    opts.onEnded?.();
  };
  src.start(0, 0, opts.maxSeconds ? Math.min(buf.duration, opts.maxSeconds) : undefined);
  return { stop: finish };
}

/** Load and play a file once (previews, soundboard clips). Resolves once it starts. */
export async function playUrl(url: string, opts: { bus: Bus; maxSeconds?: number; onEnded?: () => void; keep?: boolean }): Promise<Playing | null> {
  const ctx = audioContext();
  if (!ctx) return null;
  const buf = await loadBuffer(url, opts.keep ?? !!opts.maxSeconds);
  await whenRunning(ctx);
  return playBuffer(buf, opts);
}

/** An <audio> element, for when a file can't be fetched for Web Audio (another site's rules). */
function playElement(url: string, opts: { bus: Bus; maxSeconds?: number; onEnded?: () => void }): Promise<Playing> {
  const a = new Audio(url);
  a.volume = busLevel(useSettings.getState(), opts.bus);
  let done = false;
  let timer = 0;
  const release = () => {
    if (done) return;
    done = true;
    window.clearTimeout(timer);
    a.pause();
    // let the engine drop its decoder (WebKitGTK keeps a GStreamer pipeline per element)
    a.removeAttribute("src");
    a.load();
  };
  a.onended = () => (release(), opts.onEnded?.());
  if (opts.maxSeconds) timer = window.setTimeout(() => (release(), opts.onEnded?.()), opts.maxSeconds * 1000 + 300);
  return a.play().then(
    () => ({ stop: release }),
    (e) => {
      release();
      throw e;
    },
  );
}

/** Web Audio first; an <audio> element if the file couldn't be fetched or decoded that way. */
export async function playAny(url: string, opts: { bus: Bus; maxSeconds?: number; onEnded?: () => void; keep?: boolean }): Promise<Playing | null> {
  try {
    return await playUrl(url, opts);
  } catch {
    return playElement(url, opts);
  }
}
