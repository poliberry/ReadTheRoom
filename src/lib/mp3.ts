// Turns any audio file this browser can read into an MP3, the one format every player of the
// game can play: the desktop app plays sound with the system's web engine, and macOS's won't
// play OGG while the Linux build's can't play AAC. Decoding uses the browser; encoding runs in
// a worker (mp3.worker.ts).
import { decode } from "../ui/webClip";
import type { Mp3Job, Mp3Reply } from "./mp3.worker";

const RATE = 44100;

/** Already an MP3? Then it goes up as it is. */
export const isMp3 = (f: File) => f.type === "audio/mpeg" || f.type === "audio/mp3" || (!f.type && /\.mp3$/i.test(f.name));

const mp3Name = (name: string) => `${name.replace(/\.[a-z0-9]{1,5}$/i, "")}.mp3`;

/** Decode a file with the browser (resampled to 44.1 kHz). Web Audio, not <audio>: see webClip.ts. */
export async function decodeFile(f: File): Promise<AudioBuffer> {
  try {
    const Offline = window.OfflineAudioContext ?? (window as unknown as { webkitOfflineAudioContext: typeof OfflineAudioContext }).webkitOfflineAudioContext;
    return await decode(new Offline(2, 1, RATE), await f.arrayBuffer());
  } catch {
    throw new Error(`${f.name}: couldn't read that audio file. Try another copy of it, or add it from a browser like Chrome.`);
  }
}

/** Decode with the browser, then encode. `onProgress` gets 0..1. */
export async function toMp3(f: File, opts: { kbps?: number; onProgress?: (p: number) => void } = {}): Promise<{ file: File; duration: number }> {
  const audio = await decodeFile(f);
  const channels = [audio.getChannelData(0).slice()];
  if (audio.numberOfChannels > 1) channels.push(audio.getChannelData(1).slice());
  const job: Mp3Job = { channels, sampleRate: audio.sampleRate, kbps: opts.kbps ?? 128 };
  const data = await new Promise<Uint8Array[]>((resolve, reject) => {
    const w = new Worker(new URL("./mp3.worker.ts", import.meta.url), { type: "module" });
    w.onmessage = (e: MessageEvent<Mp3Reply>) => {
      const m = e.data;
      if (m.type === "progress") return opts.onProgress?.(m.value);
      w.terminate();
      if (m.type === "done") resolve(m.data);
      else reject(new Error(`${f.name}: couldn't convert it (${m.message}).`));
    };
    w.onerror = (e) => (w.terminate(), reject(new Error(`${f.name}: couldn't convert it (${e.message || "worker failed"}).`)));
    w.postMessage(
      job,
      channels.map((c) => c.buffer),
    );
  });
  return { file: new File(data as BlobPart[], mp3Name(f.name), { type: "audio/mpeg" }), duration: audio.duration };
}
