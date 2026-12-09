// The soundboard: searches Freesound.org (https://freesound.org/docs/api/) for short clips.
// The key comes from the FREESOUND_API_KEY environment variable, or else from the database
// (private.settings), which can be set from the Neon console's SQL editor without a redeploy:
//   INSERT INTO private.settings (name, value) VALUES ('FREESOUND_API_KEY', '...')
//   ON CONFLICT (name) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
// Clips are always looked up here, never taken from a client, so a player can't make the
// table play some other address.
import { HTTPException } from "hono/http-exception";
import { SOUNDBOARD_MAX_SECONDS, type BoardSound } from "../../shared/types";
import { pool } from "./db";

const BASE = (process.env.FREESOUND_API_BASE || "https://freesound.org/apiv2").replace(/\/$/, "");
const PREVIEW_HOSTS = (process.env.FREESOUND_PREVIEW_HOSTS || "cdn.freesound.org,freesound.org").split(",").map((h) => h.trim());
const FIELDS = "id,name,username,license,previews,duration";
const TIMEOUT_MS = 8000;

const KEY_TTL_MS = 60_000;
let cachedKey: { value: string | null; at: number } = { value: null, at: 0 };
async function apiKey(): Promise<string | null> {
  if (process.env.FREESOUND_API_KEY) return process.env.FREESOUND_API_KEY.trim();
  if (Date.now() - cachedKey.at < KEY_TTL_MS) return cachedKey.value;
  try {
    const { rows } = await pool.query("SELECT value FROM private.settings WHERE name = 'FREESOUND_API_KEY'");
    cachedKey = { value: rows[0]?.value?.trim() || null, at: Date.now() };
  } catch {
    cachedKey = { value: null, at: Date.now() }; // table missing: same as no key
  }
  return cachedKey.value;
}

export const soundboardEnabled = async () => !!(await apiKey());

/** "http://creativecommons.org/licenses/by-nc/4.0/" (or "Attribution NonCommercial") -> "CC BY-NC" */
export function shortLicense(l: unknown): string {
  const s = String(l ?? "").toLowerCase();
  if (s.includes("zero") || s.includes("cc0") || s.includes("creative commons 0")) return "CC0";
  if (s.includes("sampling")) return "Sampling+";
  if (s.includes("by-nc") || s.includes("noncommercial")) return "CC BY-NC";
  if (s.includes("/by/") || s.includes("attribution")) return "CC BY";
  return "CC";
}

interface Raw {
  id?: unknown;
  name?: unknown;
  username?: unknown;
  license?: unknown;
  duration?: unknown;
  previews?: Record<string, unknown>;
}

function toSound(r: Raw): BoardSound | null {
  const id = Number(r.id);
  const duration = Number(r.duration);
  const preview = String(r.previews?.["preview-hq-mp3"] ?? r.previews?.["preview-lq-mp3"] ?? "");
  let host = "";
  try {
    const u = new URL(preview);
    host = u.protocol === "https:" || process.env.FREESOUND_PREVIEW_HOSTS ? u.hostname : "";
  } catch {
    return null;
  }
  if (!Number.isInteger(id) || id <= 0 || !PREVIEW_HOSTS.includes(host)) return null;
  if (!(duration > 0 && duration <= SOUNDBOARD_MAX_SECONDS)) return null;
  const name = String(r.name ?? "")
    .replace(/\.(wav|mp3|ogg|flac|aiff?|m4a)$/i, "")
    .replace(/[_\s]+/g, " ")
    .trim()
    .slice(0, 80);
  return { id, name: name || "Sound", user: String(r.username ?? "").slice(0, 40), license: shortLicense(r.license), preview, duration: Math.round(duration * 10) / 10 };
}

async function call(path: string): Promise<unknown> {
  const key = await apiKey();
  if (!key) throw new HTTPException(503, { message: "The soundboard isn't set up yet." });
  let res: Response;
  try {
    res = await fetch(`${BASE}${path}`, { headers: { authorization: `Token ${key}` }, signal: AbortSignal.timeout(TIMEOUT_MS) });
  } catch {
    throw new HTTPException(502, { message: "Freesound didn't answer. Try again in a moment." });
  }
  if (res.status === 404) return null;
  if (res.status === 429) throw new HTTPException(429, { message: "The soundboard is busy. Try again in a minute." });
  if (!res.ok) {
    console.error("freesound", path.split("?")[0], res.status, (await res.text().catch(() => "")).slice(0, 200));
    throw new HTTPException(502, { message: "Freesound couldn't search right now." });
  }
  return res.json();
}

// a little cache: the same few searches ("bruh", "fart") come up a lot, and Freesound counts requests
const CACHE_MS = 30 * 60_000;
const searches = new Map<string, { at: number; sounds: BoardSound[] }>();
const byId = new Map<number, { at: number; sound: BoardSound }>();
function remember<K, V extends { at: number }>(m: Map<K, V>, k: K, v: V) {
  m.set(k, v);
  if (m.size > 300) m.delete(m.keys().next().value as K);
}

// each player gets a handful of searches a minute
const recent = new Map<string, number[]>();
function limit(userId: string) {
  const now = Date.now();
  const mine = (recent.get(userId) ?? []).filter((t) => now - t < 60_000);
  if (mine.length >= 12) throw new HTTPException(429, { message: "Slow down a little: try again in a minute." });
  mine.push(now);
  recent.set(userId, mine);
  if (recent.size > 2000) recent.delete(recent.keys().next().value as string);
}

/** Short clips matching `q`, best first. */
export async function searchSounds(userId: string, q: string): Promise<BoardSound[]> {
  const query = q.replace(/\s+/g, " ").trim().slice(0, 60);
  if (!query) return [];
  const k = query.toLowerCase();
  const hit = searches.get(k);
  if (hit && Date.now() - hit.at < CACHE_MS) return hit.sounds;
  limit(userId);
  const params = new URLSearchParams({ query, fields: FIELDS, filter: `duration:[0.2 TO ${SOUNDBOARD_MAX_SECONDS}]`, page_size: "24", sort: "score" });
  const data = (await call(`/search/text/?${params}`)) as { results?: Raw[] } | null;
  const sounds = (data?.results ?? []).map(toSound).filter((x): x is BoardSound => !!x);
  remember(searches, k, { at: Date.now(), sounds });
  for (const s of sounds) remember(byId, s.id, { at: Date.now(), sound: s });
  return sounds;
}

/** One clip, as Freesound has it now. */
export async function getSound(id: number): Promise<BoardSound> {
  if (!Number.isInteger(id) || id <= 0) throw new HTTPException(400, { message: "Pick a sound." });
  const hit = byId.get(id);
  if (hit && Date.now() - hit.at < CACHE_MS) return hit.sound;
  const raw = (await call(`/sounds/${id}/?fields=${FIELDS}`)) as Raw | null;
  const sound = raw && toSound(raw);
  if (!sound) throw new HTTPException(400, { message: "That sound can't be played on the soundboard." });
  remember(byId, id, { at: Date.now(), sound });
  return sound;
}
