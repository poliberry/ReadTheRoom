import type { BotPlan, BotWork } from "../../shared/bots";
import type { Stats } from "../../shared/achievements";
import type { BoardSound, GameMode, GameSettings, PackData, PackSummary, PublicView, ResponseCard, RoomInfo, SoundPack, SoundPackKind, SoundPackSummary, TempMine, TempReaction } from "../../shared/types";

export const API_URL = (import.meta.env.VITE_API_URL || "https://api.wildmouth.games/read-the-room").replace(/\/$/, "");

/** The web version of the game: where audience and Discord links point. */
export const WEB_URL = "https://poliberry.github.io/ReadTheRoom/";
/** The Wildmouth phone page: the audience types the room code there, or opens this + code. */
export const PHONE_URL = "https://play.wildmouth.games/";
const webBase = () =>
  typeof location !== "undefined" && /^https?:$/.test(location.protocol) && !/tauri/.test(location.host) ? location.origin + location.pathname : WEB_URL;
/** Link for watching a room from a phone (audience mode), through the phone page. */
export const watchLink = (code: string) => `${PHONE_URL}${encodeURIComponent(code)}`;
/** Opens the game in a browser and joins the room once signed in: works for anyone, app or not. */
export const joinLink = (code: string) => `${webBase()}?join=${encodeURIComponent(code)}`;

export class ApiError extends Error {
  constructor(
    message: string,
    public status: number,
  ) {
    super(message);
  }
}

export interface Snapshot {
  room: { id: string; code: string; isPublic: boolean };
  view: PublicView;
  hand: ResponseCard[];
  submitted: ResponseCard[];
  /** Room Temperature: your own secret picks this round. */
  temp?: TempMine;
}

export interface AuthResult {
  session?: string;
  jwt: string;
  user: { id: string; name: string; email: string };
}

export interface Me {
  id: string;
  email: string;
  name: string;
  avatar: number;
  photo: string | null;
  cardPoints: number;
  gamesPlayed: number;
  gamesWon: number;
  roundsWon: number;
  stats?: Stats;
  roomId: string | null;
}

export interface HallEntry {
  id: string;
  prompt: string;
  answers: string[];
  winnerId: string | null;
  winnerName: string;
  judgeName: string;
  favourites: number;
  reactions: number;
  crowd: number;
  nsfw: boolean;
  at: string;
}

export interface WatchSnapshot {
  room: { id: string; code: string };
  view: PublicView;
}

export interface PackInput {
  name: string;
  description: string;
  isPublic: boolean;
  nsfw?: boolean;
  prompts: { text: string; pick: number }[];
  responses: string[];
}

/** Server clock minus local clock, estimated from response Date headers (ms). */
export let serverOffset = 0;

type TokenProvider = () => Promise<string | null>;
let tokenProvider: TokenProvider = async () => null;
export function setTokenProvider(p: TokenProvider) {
  tokenProvider = p;
}

async function request<T>(path: string, opts: { method?: string; body?: unknown; auth?: boolean; headers?: Record<string, string> } = {}): Promise<T> {
  const headers: Record<string, string> = { ...opts.headers };
  if (opts.body !== undefined) headers["content-type"] = "application/json";
  if (opts.auth !== false) {
    const t = await tokenProvider();
    if (t) headers.authorization = `Bearer ${t}`;
  }
  const sent = Date.now();
  let res: Response;
  try {
    res = await fetch(API_URL + path, {
      method: opts.method ?? "GET",
      headers,
      body: opts.body !== undefined ? JSON.stringify(opts.body) : undefined,
    });
  } catch {
    throw new ApiError("Can't reach the game server. Check your connection.", 0);
  }
  const date = res.headers.get("date");
  if (date) {
    const rtt = Date.now() - sent;
    const est = new Date(date).getTime() + 500 - (sent + rtt / 2);
    if (Number.isFinite(est)) serverOffset = serverOffset === 0 ? est : serverOffset * 0.7 + est * 0.3;
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new ApiError((data as { error?: string }).error ?? `Request failed (${res.status})`, res.status);
  return data as T;
}

const post = <T>(path: string, body?: unknown) => request<T>(path, { method: "POST", body: body ?? {} });

export const api = {
  config: () => request<{ realtimeUrl: string | null; realtime: boolean; soundboard?: boolean; uploads?: boolean }>("/config", { auth: false }),

  /** Sound packs (music and soundboard). */
  soundPacks: (scope: "public" | "mine", kind?: SoundPackKind, q = "") =>
    request<SoundPackSummary[]>(`/sound-packs?scope=${scope}${kind ? `&kind=${kind}` : ""}&q=${encodeURIComponent(q)}`, { auth: scope === "mine" }),
  soundPack: (id: string) => request<SoundPack>(`/sound-packs/${encodeURIComponent(id)}`),
  createSoundPack: (p: { kind: SoundPackKind; name: string; description?: string; isPublic?: boolean }) => post<SoundPack>("/sound-packs", p),
  updateSoundPack: (id: string, p: { name?: string; description?: string; isPublic?: boolean }) =>
    request<SoundPack>(`/sound-packs/${encodeURIComponent(id)}`, { method: "PATCH", body: p }),
  deleteSoundPack: (id: string) => request(`/sound-packs/${encodeURIComponent(id)}`, { method: "DELETE" }),
  startSoundUpload: (id: string, f: { name: string; type: string; bytes: number; duration: number }) =>
    post<{ fileId: number; upload: { url: string; method: string; headers: Record<string, string> } }>(`/sound-packs/${encodeURIComponent(id)}/files`, f),
  finishSoundUpload: (id: string, fileId: number) => post<SoundPack>(`/sound-packs/${encodeURIComponent(id)}/files/${fileId}/done`),
  renameSoundFile: (id: string, fileId: number, name: string) =>
    request<SoundPack>(`/sound-packs/${encodeURIComponent(id)}/files/${fileId}`, { method: "PATCH", body: { name } }),
  deleteSoundFile: (id: string, fileId: number) => request<SoundPack>(`/sound-packs/${encodeURIComponent(id)}/files/${fileId}`, { method: "DELETE" }),
  reportSoundPack: (id: string, reason = "") => post(`/sound-packs/${encodeURIComponent(id)}/report`, { reason }),
  /** Soundboard: short clips from Freesound.org. */
  searchSounds: (q: string) => request<{ sounds: BoardSound[] }>(`/sounds?q=${encodeURIComponent(q)}`),

  signUp: (email: string, password: string, name: string) =>
    request<AuthResult>("/auth/sign-up", { method: "POST", body: { email, password, name }, auth: false }),
  signIn: (email: string, password: string) =>
    request<AuthResult>("/auth/sign-in", { method: "POST", body: { email, password }, auth: false }),
  refresh: (session: string) => request<AuthResult>("/auth/token", { method: "POST", body: { session }, auth: false }),
  signOut: (session: string) => request("/auth/sign-out", { method: "POST", body: { session }, auth: false }),

  /** Smarter bots for offline games: ask the server's free model what the bots should do. */
  botThink: (work: BotWork) => request<{ plan: BotPlan }>("/bots/think", { method: "POST", body: work, auth: false }),

  me: () => request<Me>("/me"),
  updateMe: (patch: { name?: string; avatar?: number }) => request("/me", { method: "PUT", body: patch }),
  setPhoto: (data: string) => request<{ photo: string }>("/me/photo", { method: "PUT", body: { data } }),
  removePhoto: () => request<{ photo: null }>("/me/photo", { method: "DELETE" }),
  addCardPoints: (delta: number) => request<{ cardPoints: number }>("/me/card-points", { method: "POST", body: { delta } }),

  listPacks: (scope: "public" | "mine", q = "") =>
    remember(packsKey(scope, q), request<PackSummary[]>(`/packs?scope=${scope}&q=${encodeURIComponent(q)}`)),
  getPack: (id: string) => request<PackData>(`/packs/${encodeURIComponent(id)}`),
  createPack: (p: PackInput) => forgetPacks(request<PackSummary>("/packs", { method: "POST", body: p })),
  updatePack: (id: string, p: PackInput) => forgetPacks(request<PackSummary>(`/packs/${encodeURIComponent(id)}`, { method: "PUT", body: p })),
  deletePack: (id: string) => forgetPacks(request(`/packs/${encodeURIComponent(id)}`, { method: "DELETE" })),

  listRooms: () => remember("rooms", request<RoomInfo[]>("/rooms")),
  createRoom: (isPublic: boolean, settings: Partial<GameSettings>) => post<Snapshot>("/rooms", { isPublic, settings }),
  joinRoom: (code: string) => post<Snapshot>("/rooms/join", { code }),
  joinRoomById: (roomId: string) => post<Snapshot>("/rooms/join", { roomId }),
  quickMatch: (mode: GameMode = "classic") => post<Snapshot>("/rooms/quick", { mode }),
  room: (id: string) => request<Snapshot>(`/rooms/${id}`),
  live: (id: string) => post<{ sealed: unknown }>(`/rooms/${id}/live`),
  action: (id: string, action: string, body?: unknown) => post<Snapshot>(`/rooms/${id}/${action}`, body),
  leave: (id: string) => post(`/rooms/${id}/leave`),

  reportPack: (id: string, reason = "") => post(`/packs/${encodeURIComponent(id)}/report`, { reason }),
  hall: (scope: "week" | "all" | "me" | "room", opts: { room?: string; nsfw?: boolean } = {}) =>
    request<HallEntry[]>(`/hall?scope=${scope}${opts.room ? `&room=${opts.room}` : ""}${opts.nsfw ? "&nsfw=1" : ""}`, { auth: scope === "me" || scope === "room" }),
  reportHall: (id: string, reason = "") => post(`/hall/${id}/report`, { reason }),

  // audience: no account needed, a per-room credential instead
  watch: (code: string) => request<WatchSnapshot & { roomId: string; audienceId: string; token: string }>("/watch", { method: "POST", body: { code }, auth: false }),
  watchView: (id: string, cred: string) => request<WatchSnapshot>(`/watch/${id}`, { auth: false, headers: { "x-audience": cred } }),
  watchVote: (id: string, cred: string, index: number) =>
    request<WatchSnapshot>(`/watch/${id}/vote`, { method: "POST", body: { index }, auth: false, headers: { "x-audience": cred } }),
  /** Room Temperature: the audience's tap at the React (shown at the Read, never scored). */
  watchTap: (id: string, cred: string, reaction: TempReaction) =>
    request<WatchSnapshot>(`/watch/${id}/tap`, { method: "POST", body: { reaction }, auth: false, headers: { "x-audience": cred } }),
  watchTick: (id: string, cred: string) => request<WatchSnapshot>(`/watch/${id}/tick`, { method: "POST", body: {}, auth: false, headers: { "x-audience": cred } }),
  /** The bot arena's room code (a bots-only game anyone can watch). */
  arena: () => request<{ code: string }>("/arena", { method: "POST", body: {}, auth: false }),
  watchLive: (id: string, cred: string) => request<{ sealed: unknown }>(`/watch/${id}/live`, { method: "POST", body: {}, auth: false, headers: { "x-audience": cred } }),
};

/** Full URL for a player photo: API paths (/photos/...) get the API host; data: URLs pass through. */
// ---------------------------------------------------------------- last-known results
// Lists (packs, open rooms) are shown straight away from the last response while a fresh copy loads,
// so moving between screens never waits on the network.
const lastResult = new Map<string, unknown>();
const packsKey = (scope: "public" | "mine", q = "") => `packs:${scope}:${q}`;
function remember<T>(key: string, p: Promise<T>): Promise<T> {
  return p.then((v) => {
    lastResult.set(key, v);
    return v;
  });
}
function forgetPacks<T>(p: Promise<T>): Promise<T> {
  return p.then((v) => {
    for (const k of [...lastResult.keys()]) if (k.startsWith("packs:")) lastResult.delete(k);
    return v;
  });
}
/** The last successful result of `listPacks(scope, q)`, if any. */
export const cachedPacks = (scope: "public" | "mine", q = "") => lastResult.get(packsKey(scope, q)) as PackSummary[] | undefined;
/** The last successful result of `listRooms()`, if any. */
export const cachedRooms = () => lastResult.get("rooms") as RoomInfo[] | undefined;
/** Drop everything (e.g. when the signed-in user changes). */
export const clearCache = () => lastResult.clear();

export const photoUrl = (photo: string | null | undefined) => (!photo ? null : photo.startsWith("/") ? API_URL + photo : photo);
