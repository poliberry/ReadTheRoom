// Upload one audio file to a sound pack: convert it to MP3 if it isn't one (the format every
// player can play), measure it, ask the server for a signed upload link, send the file straight
// to storage (with progress), then tell the server it's there.
import { SOUND_LIMITS, SOUND_TYPES, type SoundPack, type SoundPackKind } from "../../shared/types";
import { api } from "./api";
import { decodeFile, isMp3, toMp3 } from "./mp3";

const BY_EXT: Record<string, string> = {
  mp3: "audio/mpeg",
  m4a: "audio/mp4",
  aac: "audio/aac",
  ogg: "audio/ogg",
  oga: "audio/ogg",
  opus: "audio/opus",
  webm: "audio/webm",
  wav: "audio/wav",
  flac: "audio/flac",
};

/** The file's audio type (some systems leave File.type empty, so fall back to the extension). */
export function audioType(f: File) {
  const t = f.type.toLowerCase();
  if (SOUND_TYPES[t]) return t;
  return BY_EXT[f.name.split(".").pop()?.toLowerCase() ?? ""] ?? t;
}

/** How long the file plays, in seconds. Decoded with Web Audio rather than an <audio> element,
 * which the Linux app's engine handles badly (see webClip.ts). */
export async function measure(f: File): Promise<number> {
  const audio = await decodeFile(f);
  if (!(audio.duration > 0)) throw new Error(`${f.name}: that file is silent or empty.`);
  return audio.duration;
}

/** Biggest file we'll try to convert (it gets much smaller as an MP3). */
const INPUT_BYTES = { music: 250 * 1024 * 1024, board: 30 * 1024 * 1024 };

/** Check a file before uploading; returns why it can't go in, or null. */
export function checkFile(f: File, kind: SoundPackKind): string | null {
  const t = audioType(f);
  if (!SOUND_TYPES[t] && t !== "audio/flac" && !t.startsWith("audio/")) return `${f.name}: not an audio file we can use.`;
  const max = isMp3(f) ? SOUND_LIMITS[kind].fileBytes : INPUT_BYTES[kind];
  if (f.size > max) return `${f.name}: too big (up to ${Math.round(max / 1024 / 1024)} MB${kind === "board" ? " for clips" : ""}).`;
  return null;
}

export type UploadStage = "converting" | "uploading";

/** Send the file; `onProgress` gets 0..1 for each stage. Resolves to the pack as it is afterwards. */
export async function uploadSound(packId: string, kind: SoundPackKind, input: File, onProgress: (p: number, stage: UploadStage) => void): Promise<SoundPack> {
  const problem = checkFile(input, kind);
  if (problem) throw new Error(problem);
  let f = input;
  let duration: number;
  if (isMp3(input)) duration = await measure(input);
  else {
    onProgress(0, "converting");
    const converted = await toMp3(input, { kbps: kind === "board" ? 96 : 128, onProgress: (p) => onProgress(p, "converting") });
    f = converted.file;
    duration = converted.duration;
  }
  if (kind === "board" && duration > SOUND_LIMITS.board.seconds + 0.5)
    throw new Error(`${input.name}: clips can be up to ${SOUND_LIMITS.board.seconds} seconds (this one is ${Math.round(duration)}).`);
  const max = SOUND_LIMITS[kind].fileBytes;
  if (f.size > max)
    throw new Error(`${input.name}: too big even as an MP3 (up to ${Math.round(max / 1024 / 1024)} MB${kind === "board" ? " for clips" : ""}).`);
  onProgress(0, "uploading");
  const { fileId, upload } = await api.startSoundUpload(packId, { name: input.name, type: "audio/mpeg", bytes: f.size, duration });
  await new Promise<void>((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open(upload.method, upload.url);
    for (const [k, v] of Object.entries(upload.headers)) xhr.setRequestHeader(k, v);
    xhr.upload.onprogress = (e) => e.lengthComputable && onProgress(e.loaded / e.total, "uploading");
    xhr.onload = () => (xhr.status >= 200 && xhr.status < 300 ? resolve() : reject(new Error(`Upload failed (${xhr.status}). Try again.`)));
    xhr.onerror = () => reject(new Error("Upload failed. Check your connection."));
    xhr.send(f);
  });
  onProgress(1, "uploading");
  return api.finishSoundUpload(packId, fileId);
}
