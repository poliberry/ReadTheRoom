/** Room music from YouTube: a playlist, or a single video on repeat. */
export interface RoomMusic {
  kind: "playlist" | "video";
  id: string;
}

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

/** Re-check a stored value (anything from a client is suspect). */
export function cleanRoomMusic(m: unknown): RoomMusic | null {
  if (!m || typeof m !== "object") return null;
  const { kind, id } = m as Partial<RoomMusic>;
  if (kind === "playlist" && typeof id === "string" && PLAYLIST_ID.test(id)) return { kind, id };
  if (kind === "video" && typeof id === "string" && VIDEO_ID.test(id)) return { kind, id };
  return null;
}
