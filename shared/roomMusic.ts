/** Room music: a music pack of uploaded tracks, played on repeat in a private room. */
export type RoomMusic = PackMusic;
export interface PackMusic {
  kind: "pack";
  /** The sound pack's id. */
  id: string;
  name: string;
  tracks: { name: string; url: string }[];
}

/** Most tracks a music pack can hold. */
export const MAX_TRACKS = 25;
const PACK_ID = /^sp_[a-z0-9]{6,40}$/;

const text = (v: unknown, max: number) => (typeof v === "string" ? v.replace(/\s+/g, " ").trim().slice(0, max) : "");

/** Re-check a stored value (anything from a client is suspect). Only music packs count. */
export function cleanRoomMusic(m: unknown): RoomMusic | null {
  if (!m || typeof m !== "object") return null;
  const { kind, id } = m as { kind?: unknown; id?: unknown };
  if (kind !== "pack" || typeof id !== "string" || !PACK_ID.test(id)) return null;
  const name = text((m as { name?: unknown }).name, 80);
  const raw = (m as { tracks?: unknown }).tracks;
  if (!Array.isArray(raw)) return null;
  const tracks = raw
    .slice(0, MAX_TRACKS)
    .map((t) => ({ name: text((t as { name?: unknown })?.name, 80) || "Track", url: String((t as { url?: unknown })?.url ?? "") }))
    .filter((t) => /^https?:\/\/[^\s"'<>]+$/.test(t.url) && t.url.length < 600);
  return tracks.length ? { kind, id, name: name || "Music pack", tracks } : null;
}
