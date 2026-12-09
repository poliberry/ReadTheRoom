/** Room music: a YouTube playlist or video (on repeat), or a music pack of uploaded tracks. */
export type RoomMusic = YouTubeMusic | PackMusic;
export interface YouTubeMusic {
  kind: "playlist" | "video";
  id: string;
  /** The sound pack it came from, if any (shown in the lobby). */
  name?: string;
}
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

const PLAYLIST_ID = /^[A-Za-z0-9_-]{12,64}$/;
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;
const HOSTS = /(^|\.)(youtube\.com|youtube-nocookie\.com|youtu\.be)$/i;

/**
 * Read a YouTube link (or a bare playlist id). Playlist links win over the video they open on,
 * so "watch?v=…&list=…" plays the whole playlist. Returns null for anything else.
 */
export function parseYouTube(input: unknown): RoomMusic | null {
  const raw = String(input ?? "").trim();
  if (!raw || raw.length > 500) return null;
  if (PLAYLIST_ID.test(raw) && !VIDEO_ID.test(raw)) return { kind: "playlist", id: raw };
  let url: URL;
  try {
    url = new URL(/^[a-z]+:\/\//i.test(raw) ? raw : `https://${raw}`);
  } catch {
    return null;
  }
  if (!/^https?:$/.test(url.protocol) || !HOSTS.test(url.hostname)) return null;
  const list = url.searchParams.get("list");
  if (list && PLAYLIST_ID.test(list)) return { kind: "playlist", id: list };
  const v = url.hostname.toLowerCase().endsWith("youtu.be") ? url.pathname.slice(1).split("/")[0] : url.searchParams.get("v");
  if (v && VIDEO_ID.test(v)) return { kind: "video", id: v };
  // youtube.com/shorts/ID, /embed/ID, /live/ID
  const m = url.pathname.match(/^\/(?:shorts|embed|live)\/([A-Za-z0-9_-]{11})/);
  if (m) return { kind: "video", id: m[1] };
  return null;
}

const text = (v: unknown, max: number) => (typeof v === "string" ? v.replace(/\s+/g, " ").trim().slice(0, max) : "");

/** Re-check a stored value (anything from a client is suspect). */
export function cleanRoomMusic(m: unknown): RoomMusic | null {
  if (!m || typeof m !== "object") return null;
  const { kind, id } = m as { kind?: unknown; id?: unknown };
  const name = text((m as { name?: unknown }).name, 80);
  if ((kind === "playlist" && typeof id === "string" && PLAYLIST_ID.test(id)) || (kind === "video" && typeof id === "string" && VIDEO_ID.test(id)))
    return name ? { kind, id, name } : { kind, id };
  if (kind === "pack" && typeof id === "string" && PACK_ID.test(id)) {
    const raw = (m as { tracks?: unknown }).tracks;
    if (!Array.isArray(raw)) return null;
    const tracks = raw
      .slice(0, MAX_TRACKS)
      .map((t) => ({ name: text((t as { name?: unknown })?.name, 80) || "Track", url: String((t as { url?: unknown })?.url ?? "") }))
      .filter((t) => /^https?:\/\/[^\s"'<>]+$/.test(t.url) && t.url.length < 600);
    return tracks.length ? { kind, id, name: name || "Music pack", tracks } : null;
  }
  return null;
}
