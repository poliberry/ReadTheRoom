// Upload one audio file to a sound pack: measure it, ask the server for a signed upload link,
// send the file straight to storage (with progress), then tell the server it's there.
import { SOUND_LIMITS, SOUND_TYPES, type SoundPack, type SoundPackKind } from "../../shared/types";
import { api } from "./api";

const BY_EXT: Record<string, string> = { mp3: "audio/mpeg", m4a: "audio/mp4", aac: "audio/aac", ogg: "audio/ogg", oga: "audio/ogg", opus: "audio/opus", webm: "audio/webm", wav: "audio/wav", flac: "audio/flac" };

/** The file's audio type (some systems leave File.type empty, so fall back to the extension). */
export function audioType(f: File) {
  const t = f.type.toLowerCase();
  if (SOUND_TYPES[t]) return t;
  return BY_EXT[f.name.split(".").pop()?.toLowerCase() ?? ""] ?? t;
}

/** How long the file plays, in seconds (rejects if it won't play here). */
export function measure(f: File): Promise<number> {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(f);
    const a = new Audio();
    const done = (v: number | null) => {
      URL.revokeObjectURL(url);
      a.removeAttribute("src");
      if (v && v > 0 && Number.isFinite(v)) resolve(v);
      else reject(new Error("That file doesn't play here. Try an MP3."));
    };
    const timer = window.setTimeout(() => done(null), 10_000);
    a.preload = "metadata";
    a.onloadedmetadata = () => {
      if (Number.isFinite(a.duration)) return window.clearTimeout(timer), done(a.duration);
      // some WebM files only know their length once you seek to the end
      a.ontimeupdate = () => {
        a.ontimeupdate = null;
        window.clearTimeout(timer);
        done(a.duration);
      };
      a.currentTime = 1e9;
    };
    a.onerror = () => (window.clearTimeout(timer), done(null));
    a.src = url;
  });
}

/** Check a file before uploading; returns why it can't go in, or null. */
export function checkFile(f: File, kind: SoundPackKind): string | null {
  const ext = SOUND_TYPES[audioType(f)];
  if (!ext) return `${f.name}: not an audio file we can use.`;
  if (kind === "music" && (ext === "wav" || ext === "flac")) return `${f.name}: WAV and FLAC are too big for music. Use MP3 or M4A.`;
  const max = SOUND_LIMITS[kind].fileBytes;
  if (f.size > max) return `${f.name}: too big (up to ${Math.round(max / 1024 / 1024)} MB${kind === "board" ? " for clips" : ""}).`;
  return null;
}

/** Send the file; `onProgress` gets 0..1. Resolves to the pack as it is afterwards. */
export async function uploadSound(packId: string, kind: SoundPackKind, f: File, onProgress: (p: number) => void): Promise<SoundPack> {
  const problem = checkFile(f, kind);
  if (problem) throw new Error(problem);
  const duration = await measure(f);
  if (kind === "board" && duration > SOUND_LIMITS.board.seconds + 0.5)
    throw new Error(`${f.name}: clips can be up to ${SOUND_LIMITS.board.seconds} seconds (this one is ${Math.round(duration)}).`);
  const type = audioType(f);
  const { fileId, upload } = await api.startSoundUpload(packId, { name: f.name, type, bytes: f.size, duration });
  await new Promise<void>((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open(upload.method, upload.url);
    for (const [k, v] of Object.entries(upload.headers)) xhr.setRequestHeader(k, v);
    xhr.upload.onprogress = (e) => e.lengthComputable && onProgress(e.loaded / e.total);
    xhr.onload = () => (xhr.status >= 200 && xhr.status < 300 ? resolve() : reject(new Error(`Upload failed (${xhr.status}). Try again.`)));
    xhr.onerror = () => reject(new Error("Upload failed. Check your connection."));
    xhr.send(f);
  });
  onProgress(1);
  return api.finishSoundUpload(packId, fileId);
}
