// Encodes decoded audio to MP3 off the main thread, so the page stays smooth while a
// four-minute track converts. Uses LAME (via @breezystack/lamejs, LGPL-3.0), kept in this
// separate file.
import { Mp3Encoder } from "@breezystack/lamejs";

export interface Mp3Job {
  channels: Float32Array[]; // 1 or 2, at `sampleRate`
  sampleRate: number;
  kbps: number;
}
export type Mp3Reply = { type: "progress"; value: number } | { type: "done"; data: Uint8Array[] } | { type: "error"; message: string };

const BLOCK = 1152 * 20;
const toInt16 = (f: Float32Array, from: number, to: number) => {
  const out = new Int16Array(to - from);
  for (let i = from; i < to; i++) {
    const s = Math.max(-1, Math.min(1, f[i]));
    out[i - from] = s < 0 ? s * 0x8000 : s * 0x7fff;
  }
  return out;
};

self.onmessage = (e: MessageEvent<Mp3Job>) => {
  const post = (m: Mp3Reply, transfer: Transferable[] = []) => (self as unknown as Worker).postMessage(m, transfer);
  try {
    const { channels, sampleRate, kbps } = e.data;
    const stereo = channels.length > 1;
    const enc = new Mp3Encoder(stereo ? 2 : 1, sampleRate, kbps);
    const len = channels[0].length;
    const data: Uint8Array[] = [];
    let last = 0;
    for (let i = 0; i < len; i += BLOCK) {
      const end = Math.min(len, i + BLOCK);
      const out = stereo ? enc.encodeBuffer(toInt16(channels[0], i, end), toInt16(channels[1], i, end)) : enc.encodeBuffer(toInt16(channels[0], i, end));
      if (out.length) data.push(out.slice());
      const p = end / len;
      if (p - last > 0.02) post({ type: "progress", value: (last = p) });
    }
    const tail = enc.flush();
    if (tail.length) data.push(tail.slice());
    post({ type: "done", data }, data.map((d) => d.buffer));
  } catch (err) {
    post({ type: "error", message: err instanceof Error ? err.message : String(err) });
  }
};
