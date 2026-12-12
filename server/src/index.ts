// Read The Room game server — runs as a Neon Function (Node 24, Hono).
import { Hono, type Context } from "hono";
import type { GameState } from "../../shared/types";
import { cors } from "hono/cors";
import { HTTPException } from "hono/http-exception";
import { randomUUID } from "node:crypto";
import * as auth from "./auth";
import { runTimed, serverTimingHeader } from "./timing";
import { ensureSeeded, loadPackData, pool, replaceCards, tx } from "./db";
import * as rooms from "./rooms";
import type { PackSummary } from "../../shared/types";
import { photoPath } from "./photos";
import { brainEnabled, think } from "./brain";
import { searchSounds, soundboardEnabled } from "./freesound";
import { soundRoutes } from "./sounds";
import { uploadsEnabled } from "./storage";
import { sanitizeWork } from "../../shared/bots";

const app = new Hono();

// Auth uses bearer tokens (no cookies), so any origin is fine. Tauri uses
// tauri://localhost (macOS/Linux) and http://tauri.localhost (Windows).
app.use("*", cors({ origin: "*", allowHeaders: ["authorization", "content-type", "x-audience"], allowMethods: ["GET", "POST", "PUT", "DELETE", "OPTIONS"], exposeHeaders: ["Server-Timing"], maxAge: 600 }));

app.onError((e, c) => {
  if (e instanceof HTTPException) return c.json({ error: e.message || "Request failed" }, e.status);
  console.error(e);
  return c.json({ error: "Something went wrong on the server." }, 500);
});

app.use("*", async (c, next) => {
  const t0 = performance.now();
  const { stats } = await runTimed(async () => {
    await ensureSeeded();
    await next();
  });
  c.res.headers.set("Server-Timing", serverTimingHeader(performance.now() - t0, stats));
});

async function body<T>(c: Context): Promise<T> {
  try {
    return (await c.req.json()) as T;
  } catch {
    throw new HTTPException(400, { message: "Invalid JSON body." });
  }
}

const str = (v: unknown, max: number, field: string, min = 1) => {
  if (typeof v !== "string") throw new HTTPException(400, { message: `${field} is required.` });
  const t = v.trim();
  if (t.length < min || t.length > max) throw new HTTPException(400, { message: `${field} must be ${min}-${max} characters.` });
  return t;
};

// ---------------------------------------------------------------- meta
app.get("/", (c) => c.json({ name: "readtheroom", ok: true }));
app.get("/config", async (c) =>
  c.json({
    realtimeUrl: process.env.NEON_REALTIME_URL ?? null,
    realtime: !!process.env.NEON_REALTIME_SECRET,
    soundboard: await soundboardEnabled(),
    uploads: await uploadsEnabled(),
  }),
);

soundRoutes(app);

// ---------------------------------------------------------------- soundboard (Freesound)
app.get("/sounds", async (c) => {
  const u = await auth.requireUser(c);
  return c.json({ sounds: await searchSounds(u.id, c.req.query("q") ?? "") });
});

// ---------------------------------------------------------------- smarter bots (offline games)
// Offline games run in the client, so they ask through here (the API key stays on the server).
// Public, so it is capped: per address, and overall per instance.
const thinkHits = new Map<string, number[]>();
const PER_IP = { max: 40, windowMs: 10 * 60_000 };
let globalHits: number[] = [];
const GLOBAL = { max: 300, windowMs: 60_000 };
function allowThink(ip: string) {
  const now = Date.now();
  globalHits = globalHits.filter((t) => now - t < GLOBAL.windowMs);
  const mine = (thinkHits.get(ip) ?? []).filter((t) => now - t < PER_IP.windowMs);
  if (mine.length >= PER_IP.max || globalHits.length >= GLOBAL.max) return false;
  mine.push(now);
  globalHits.push(now);
  thinkHits.set(ip, mine);
  if (thinkHits.size > 5000) for (const [k, v] of thinkHits) if (!v.some((t) => now - t < PER_IP.windowMs)) thinkHits.delete(k);
  return true;
}

app.post("/bots/think", async (c) => {
  if (!(await brainEnabled())) return c.json({ error: "Smarter bots aren't set up on this server." }, 503);
  const ip = (c.req.header("x-forwarded-for") ?? "").split(",")[0].trim() || "unknown";
  if (!allowThink(ip)) return c.json({ error: "Bots are thinking too much. Try again in a bit." }, 429);
  const work = sanitizeWork(await body<unknown>(c));
  if (!work) throw new HTTPException(400, { message: "Invalid request." });
  const plan = await think(work);
  if (plan && work.kind === "chat") await rooms.findBotSound(plan, `ip:${ip}`);
  return plan ? c.json({ plan }) : c.json({ error: "No answer." }, 502);
});

// ---------------------------------------------------------------- auth
app.post("/auth/sign-up", async (c) => {
  const b = await body<{ email: string; password: string; name: string }>(c);
  const name = str(b.name, 24, "Display name", 2);
  const res = await auth.signUp(c, str(b.email, 200, "Email", 3), str(b.password, 128, "Password", 8), name);
  await pool.query(
    `INSERT INTO profiles (user_id, name) VALUES ($1, $2) ON CONFLICT (user_id) DO UPDATE SET name = EXCLUDED.name`,
    [res.user.id, name],
  );
  return c.json(res);
});

app.post("/auth/sign-in", async (c) => {
  const b = await body<{ email: string; password: string }>(c);
  const res = await auth.signIn(c, str(b.email, 200, "Email", 3), str(b.password, 128, "Password", 1));
  await pool.query(
    `INSERT INTO profiles (user_id, name) VALUES ($1, $2) ON CONFLICT (user_id) DO NOTHING`,
    [res.user.id, res.user.name],
  );
  return c.json(res);
});

app.post("/auth/token", async (c) => {
  const b = await body<{ session: string }>(c);
  return c.json(await auth.refresh(c, str(b.session, 4096, "session")));
});

app.post("/auth/sign-out", async (c) => {
  const b = await body<{ session: string }>(c);
  if (b.session) await auth.signOut(c, b.session);
  return c.json({ ok: true });
});

// ---------------------------------------------------------------- profile
app.get("/me", async (c) => {
  const u = await auth.requireUser(c);
  const { rows } = await pool.query(
    `INSERT INTO profiles (user_id, name) VALUES ($1, $2) ON CONFLICT (user_id) DO UPDATE SET user_id = EXCLUDED.user_id
     RETURNING name, avatar, photo_version, card_points, games_played, games_won, rounds_won, favs_received, favs_given,
       backed_winners, reactions_received, crowd_wins, cards_written, purchases, play_ms`,
    [u.id, u.name],
  );
  const p = rows[0];
  return c.json({
    id: u.id,
    email: u.email,
    name: p.name,
    avatar: p.avatar,
    photo: photoPath(u.id, p.photo_version),
    cardPoints: p.card_points,
    gamesPlayed: p.games_played,
    gamesWon: p.games_won,
    roundsWon: p.rounds_won,
    stats: {
      gamesPlayed: p.games_played,
      gamesWon: p.games_won,
      roundsWon: p.rounds_won,
      favsReceived: p.favs_received,
      favsGiven: p.favs_given,
      backed: p.backed_winners,
      reactionsReceived: p.reactions_received,
      crowdWins: p.crowd_wins,
      cardsWritten: p.cards_written,
      purchases: p.purchases,
      hoursPlayed: Math.floor(Number(p.play_ms) / 3_600_000),
    },
    roomId: await rooms.currentRoom(u),
  });
});

app.put("/me", async (c) => {
  const u = await auth.requireUser(c);
  const b = await body<{ name?: string; avatar?: number }>(c);
  const name = b.name !== undefined ? str(b.name, 24, "Display name", 2) : null;
  const avatar = b.avatar !== undefined ? Math.max(0, Math.min(11, Math.round(Number(b.avatar)) || 0)) : null;
  await pool.query(
    `UPDATE profiles SET name = coalesce($2, name), avatar = coalesce($3, avatar), updated_at = now() WHERE user_id = $1`,
    [u.id, name, avatar],
  );
  return c.json({ ok: true });
});

// Card Points won or spent in offline games (vs bots) on this account.
app.post("/me/card-points", async (c) => {
  const u = await auth.requireUser(c);
  const b = await body<{ delta?: number }>(c);
  // offline games report what they won (at most a game win, a card win, favourites and an hour's bonus at once)
  const delta = Math.max(-100, Math.min(40, Math.round(Number(b.delta)) || 0));
  const { rows } = await pool.query(
    "UPDATE profiles SET card_points = GREATEST(0, card_points + $2) WHERE user_id = $1 RETURNING card_points",
    [u.id, delta],
  );
  return c.json({ cardPoints: rows[0]?.card_points ?? 0 });
});

// ---------------------------------------------------------------- profile photos
const PHOTO_TYPES = ["image/webp", "image/jpeg", "image/png"];
const PHOTO_MAX = 96 * 1024;

app.put("/me/photo", async (c) => {
  const u = await auth.requireUser(c);
  const b = await body<{ data?: string }>(c);
  const m = /^data:(image\/(?:webp|jpeg|png));base64,([A-Za-z0-9+/=]+)$/.exec(b.data ?? "");
  if (!m || !PHOTO_TYPES.includes(m[1])) throw new HTTPException(400, { message: "Pick a PNG, JPEG or WebP image." });
  const bytes = Buffer.from(m[2], "base64");
  if (bytes.length > PHOTO_MAX) throw new HTTPException(413, { message: "That image is too big. Try a smaller one." });
  const { rows } = await tx(async (cl) => {
    await cl.query(
      `INSERT INTO profile_photos (user_id, mime, image) VALUES ($1, $2, $3)
       ON CONFLICT (user_id) DO UPDATE SET mime = EXCLUDED.mime, image = EXCLUDED.image, updated_at = now()`,
      [u.id, m[1], bytes],
    );
    return cl.query(
      `INSERT INTO profiles (user_id, name, photo_version) VALUES ($1, $2, 1)
       ON CONFLICT (user_id) DO UPDATE SET photo_version = profiles.photo_version + 1, updated_at = now()
       RETURNING photo_version`,
      [u.id, u.name],
    );
  });
  return c.json({ photo: photoPath(u.id, rows[0].photo_version) });
});

app.delete("/me/photo", async (c) => {
  const u = await auth.requireUser(c);
  await tx(async (cl) => {
    await cl.query("DELETE FROM profile_photos WHERE user_id = $1", [u.id]);
    await cl.query("UPDATE profiles SET photo_version = 0, updated_at = now() WHERE user_id = $1", [u.id]);
  });
  return c.json({ photo: null });
});

app.get("/photos/:id", async (c) => {
  const id = c.req.param("id");
  if (!/^[0-9a-f-]{36}$/i.test(id)) throw new HTTPException(404, { message: "Not found." });
  const { rows } = await pool.query("SELECT mime, image FROM profile_photos WHERE user_id = $1", [id]);
  if (!rows[0]) throw new HTTPException(404, { message: "Not found." });
  // URLs carry ?v=<photo_version>, so a given URL never changes.
  return c.body(new Uint8Array(rows[0].image), 200, {
    "content-type": rows[0].mime,
    "cache-control": c.req.query("v") ? "public, max-age=31536000, immutable" : "public, max-age=60",
  });
});

// ---------------------------------------------------------------- packs
const packCols = `id, name, description, owner_id, owner_name, is_public, is_official, prompt_count, response_count, play_count, updated_at, nsfw`;
const toSummary = (r: Record<string, any>): PackSummary => ({
  id: r.id,
  name: r.name,
  description: r.description,
  ownerId: r.owner_id,
  ownerName: r.owner_name,
  isPublic: r.is_public,
  isOfficial: r.is_official,
  promptCount: r.prompt_count,
  responseCount: r.response_count,
  playCount: r.play_count,
  updatedAt: new Date(r.updated_at).toISOString(),
  nsfw: !!r.nsfw,
});

app.get("/packs", async (c) => {
  const scope = c.req.query("scope") ?? "public";
  const q = (c.req.query("q") ?? "").trim().slice(0, 60);
  if (scope === "mine") {
    const u = await auth.requireUser(c);
    const { rows } = await pool.query(`SELECT ${packCols} FROM packs WHERE owner_id = $1 ORDER BY updated_at DESC`, [u.id]);
    return c.json(rows.map(toSummary));
  }
  const { rows } = await pool.query(
    `SELECT ${packCols} FROM packs WHERE is_public AND NOT hidden AND ($1 = '' OR name ILIKE '%' || $1 || '%' OR description ILIKE '%' || $1 || '%')
     ORDER BY is_official DESC, play_count DESC, updated_at DESC LIMIT 100`,
    [q],
  );
  return c.json(rows.map(toSummary));
});

app.get("/packs/:id", async (c) => {
  let userId: string | null = null;
  if (c.req.header("authorization")) userId = (await auth.requireUser(c).catch(() => null))?.id ?? null;
  const [p] = await loadPackData([c.req.param("id")], userId);
  if (!p) throw new HTTPException(404, { message: "Pack not found." });
  return c.json(p);
});

interface PackInput {
  name: string;
  description?: string;
  isPublic?: boolean;
  nsfw?: boolean;
  prompts: { text: string; pick?: number }[];
  responses: string[];
}

function validatePack(b: PackInput) {
  const name = str(b.name, 60, "Pack name", 3);
  const description = typeof b.description === "string" ? b.description.trim().slice(0, 240) : "";
  if (!Array.isArray(b.prompts) || !Array.isArray(b.responses)) throw new HTTPException(400, { message: "Cards missing." });
  if (b.prompts.length > 2000 || b.responses.length > 5000) throw new HTTPException(400, { message: "Pack is too large." });
  const seen = new Set<string>();
  const prompts = b.prompts
    .map((p) => {
      const text = String(p?.text ?? "").trim().replace(/_{2,}/g, "_").slice(0, 200);
      const blanks = (text.match(/_/g) ?? []).length;
      const pick = Math.max(1, Math.min(3, Math.round(Number(p?.pick)) || blanks || 1));
      return { text, pick };
    })
    .filter((p) => p.text && !seen.has("p" + p.text.toLowerCase()) && seen.add("p" + p.text.toLowerCase()));
  const responses = b.responses
    .map((r) => String(r ?? "").trim().slice(0, 150))
    .filter((r) => r && !seen.has("r" + r.toLowerCase()) && seen.add("r" + r.toLowerCase()));
  if (prompts.length + responses.length === 0) throw new HTTPException(400, { message: "Add at least one card." });
  return { name, description, isPublic: !!b.isPublic, nsfw: !!b.nsfw, prompts, responses };
}

app.post("/packs", async (c) => {
  const u = await auth.requireUser(c);
  const p = validatePack(await body<PackInput>(c));
  const { rows: count } = await pool.query("SELECT count(*)::int AS n FROM packs WHERE owner_id = $1", [u.id]);
  if (count[0].n >= 50) throw new HTTPException(400, { message: "You can own at most 50 packs." });
  const id = randomUUID();
  const row = await tx(async (cl) => {
    const prof = await cl.query("SELECT name FROM profiles WHERE user_id = $1", [u.id]);
    const { rows } = await cl.query(
      `INSERT INTO packs (id, owner_id, owner_name, name, description, is_public, prompt_count, response_count, nsfw)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING ${packCols}`,
      [id, u.id, prof.rows[0]?.name ?? u.name, p.name, p.description, p.isPublic, p.prompts.length, p.responses.length, p.nsfw],
    );
    await replaceCards(cl, id, p.prompts, p.responses);
    return rows[0];
  });
  return c.json(toSummary(row));
});

app.put("/packs/:id", async (c) => {
  const u = await auth.requireUser(c);
  const p = validatePack(await body<PackInput>(c));
  const row = await tx(async (cl) => {
    const { rows } = await cl.query(
      `UPDATE packs SET name = $3, description = $4, is_public = $5, prompt_count = $6, response_count = $7, nsfw = $8, updated_at = now()
       WHERE id = $1 AND owner_id = $2 AND NOT is_official RETURNING ${packCols}`,
      [c.req.param("id"), u.id, p.name, p.description, p.isPublic, p.prompts.length, p.responses.length, p.nsfw],
    );
    if (!rows[0]) throw new HTTPException(404, { message: "Pack not found or not yours." });
    await replaceCards(cl, rows[0].id, p.prompts, p.responses);
    return rows[0];
  });
  return c.json(toSummary(row));
});

app.delete("/packs/:id", async (c) => {
  const u = await auth.requireUser(c);
  const { rowCount } = await pool.query("DELETE FROM packs WHERE id = $1 AND owner_id = $2 AND NOT is_official", [c.req.param("id"), u.id]);
  if (!rowCount) throw new HTTPException(404, { message: "Pack not found or not yours." });
  return c.json({ ok: true });
});

// ---------------------------------------------------------------- reports
/** Distinct reports that hide a community pack or a hall of fame entry until it's looked at. */
const REPORTS_TO_HIDE = 3;
const reason = (v: unknown) => (typeof v === "string" ? v.trim().slice(0, 200) : "");

app.post("/packs/:id/report", async (c) => {
  const u = await auth.requireUser(c);
  const id = c.req.param("id");
  const b = await body<{ reason?: string }>(c);
  const { rows } = await pool.query("SELECT owner_id, is_official FROM packs WHERE id = $1", [id]);
  if (!rows[0]) throw new HTTPException(404, { message: "Pack not found." });
  if (rows[0].is_official) throw new HTTPException(400, { message: "Official packs can't be reported. Turn 18+ packs off instead." });
  if (rows[0].owner_id === u.id) throw new HTTPException(400, { message: "That's your own pack." });
  await pool.query(`INSERT INTO reports (kind, target, reporter, reason) VALUES ('pack', $1, $2, $3) ON CONFLICT DO NOTHING`, [id, u.id, reason(b.reason)]);
  await pool.query(
    `UPDATE packs SET hidden = true WHERE id = $1 AND (SELECT count(*) FROM reports WHERE kind = 'pack' AND target = $1) >= $2`,
    [id, REPORTS_TO_HIDE],
  );
  return c.json({ ok: true });
});

// ---------------------------------------------------------------- hall of fame
app.get("/hall", async (c) => {
  const scope = c.req.query("scope") ?? "week";
  const nsfw = c.req.query("nsfw") === "1";
  const cols = `id, prompt, answers, winner_id, winner_name, judge_name, favourites, reactions, crowd, nsfw, created_at`;
  const rank = `(favourites * 3 + reactions + crowd * 2) DESC, created_at DESC`;
  let rows: Record<string, any>[];
  if (scope === "me") {
    const u = await auth.requireUser(c);
    ({ rows } = await pool.query(`SELECT ${cols} FROM hall_of_fame WHERE winner_id = $1 AND NOT hidden ORDER BY ${rank} LIMIT 50`, [u.id]));
  } else if (scope === "room") {
    const u = await auth.requireUser(c);
    const room = c.req.query("room") ?? "";
    if (!/^[0-9a-f-]{36}$/i.test(room)) throw new HTTPException(400, { message: "Which room?" });
    ({ rows } = await pool.query(
      `SELECT ${cols} FROM hall_of_fame h WHERE room_id = $1 AND NOT hidden
         AND EXISTS (SELECT 1 FROM room_members m WHERE m.room_id = $1 AND m.user_id = $2) ORDER BY ${rank} LIMIT 50`,
      [room, u.id],
    ));
  } else {
    const since = scope === "all" ? "1970-01-01" : new Date(Date.now() - 7 * 86_400_000).toISOString();
    ({ rows } = await pool.query(
      `SELECT ${cols} FROM hall_of_fame WHERE created_at > $1 AND NOT hidden AND ($2 OR NOT nsfw)
         AND (favourites + reactions + crowd) > 0 ORDER BY ${rank} LIMIT 50`,
      [since, nsfw],
    ));
  }
  return c.json(
    rows.map((r) => ({
      id: String(r.id),
      prompt: r.prompt,
      answers: r.answers,
      winnerId: r.winner_id,
      winnerName: r.winner_name,
      judgeName: r.judge_name,
      favourites: r.favourites,
      reactions: r.reactions,
      crowd: r.crowd,
      nsfw: r.nsfw,
      at: new Date(r.created_at).toISOString(),
    })),
  );
});

app.post("/hall/:id/report", async (c) => {
  const u = await auth.requireUser(c);
  const id = c.req.param("id");
  if (!/^\d+$/.test(id)) throw new HTTPException(404, { message: "Not found." });
  const b = await body<{ reason?: string }>(c);
  await pool.query(`INSERT INTO reports (kind, target, reporter, reason) VALUES ('hall', $1, $2, $3) ON CONFLICT DO NOTHING`, [id, u.id, reason(b.reason)]);
  await pool.query(
    `UPDATE hall_of_fame SET hidden = true WHERE id = $1::bigint AND (SELECT count(*) FROM reports WHERE kind = 'hall' AND target = $1) >= $2`,
    [id, REPORTS_TO_HIDE],
  );
  return c.json({ ok: true });
});

// ---------------------------------------------------------------- audience (no account needed)
const watchHits = new Map<string, number[]>();
function allowWatch(ip: string) {
  const now = Date.now();
  const mine = (watchHits.get(ip) ?? []).filter((t) => now - t < 10 * 60_000);
  if (mine.length >= 30) return false;
  mine.push(now);
  watchHits.set(ip, mine);
  if (watchHits.size > 5000) watchHits.clear();
  return true;
}

app.post("/watch", async (c) => {
  const ip = (c.req.header("x-forwarded-for") ?? "").split(",")[0].trim() || "unknown";
  if (!allowWatch(ip)) throw new HTTPException(429, { message: "Too many tries. Wait a few minutes." });
  const b = await body<{ code?: string }>(c);
  const w = await rooms.watchRoom(str(b.code, 10, "Room code"));
  return c.json({ ...w, ...(await rooms.audienceView(w.roomId)) });
});

app.get("/watch/:id", async (c) => {
  const id = c.req.param("id");
  await rooms.audienceOf(id, c.req.header("x-audience"));
  return c.json(await rooms.audienceView(id));
});

app.post("/watch/:id/vote", async (c) => {
  const id = c.req.param("id");
  const aid = await rooms.audienceOf(id, c.req.header("x-audience"));
  const b = await body<{ index?: number }>(c);
  await rooms.crowdVote(id, aid, Number(b.index));
  return c.json(await rooms.audienceView(id));
});

/** Room Temperature: the audience taps along. */
app.post("/watch/:id/tap", async (c) => {
  const id = c.req.param("id");
  const aid = await rooms.audienceOf(id, c.req.header("x-audience"));
  const b = await body<{ reaction?: string }>(c);
  await rooms.crowdTap(id, aid, String(b.reaction ?? ""));
  return c.json(await rooms.audienceView(id));
});

/** The bot arena: a bots-only game anyone can watch. Answers with its room code, for POST /watch. */
app.post("/arena", async (c) => {
  const ip = (c.req.header("x-forwarded-for") ?? "").split(",")[0].trim() || "unknown";
  if (!allowWatch(ip)) throw new HTTPException(429, { message: "Too many tries. Wait a few minutes." });
  return c.json({ code: await rooms.arenaCode() });
});

/** Watchers of the bot arena keep its clock going (no player is there to). Other rooms: a plain read. */
app.post("/watch/:id/tick", async (c) => {
  const id = c.req.param("id");
  await rooms.audienceOf(id, c.req.header("x-audience"));
  await rooms.watchTick(id);
  return c.json(await rooms.audienceView(id));
});

app.post("/watch/:id/live", async (c) => {
  const id = c.req.param("id");
  const aid = await rooms.audienceOf(id, c.req.header("x-audience"));
  return c.json({ sealed: await rooms.sealAudience(id, aid) });
});

// ---------------------------------------------------------------- rooms
app.get("/rooms", async (c) => c.json(await rooms.listPublicRooms()));

app.post("/rooms", async (c) => {
  const u = await auth.requireUser(c);
  if (Math.random() < 0.05) rooms.cleanupStaleRooms().catch(() => {});
  const b = await body<{ isPublic?: boolean; settings?: Record<string, unknown> }>(c);
  const id = await rooms.createRoom(u, b);
  return c.json(await rooms.snapshot(id, u.id));
});

app.post("/rooms/join", async (c) => {
  const u = await auth.requireUser(c);
  const b = await body<{ code?: string; roomId?: string }>(c);
  const id = b.roomId ? String(b.roomId) : await rooms.roomIdForCode(str(b.code, 10, "Room code"));
  await rooms.joinRoom(u, id);
  return c.json(await rooms.snapshot(id, u.id));
});

app.post("/rooms/quick", async (c) => {
  const u = await auth.requireUser(c);
  const b = c.req.header("content-type")?.includes("json") ? await body<{ mode?: string }>(c) : {};
  const id = await rooms.quickMatch(u, rooms.modeOf(b.mode));
  return c.json(await rooms.snapshot(id, u.id));
});

app.get("/rooms/:id", async (c) => {
  const u = await auth.requireUser(c);
  return c.json(await rooms.snapshot(c.req.param("id"), u.id));
});

app.post("/rooms/:id/live", async (c) => {
  const u = await auth.requireUser(c);
  const sealed = await rooms.sealLive(c.req.param("id"), u);
  return c.json({ sealed });
});

app.post("/rooms/:id/:action", async (c) => {
  const u = await auth.requireUser(c);
  const id = c.req.param("id");
  const action = c.req.param("action");
  const b = c.req.header("content-type")?.includes("json") ? await body<Record<string, any>>(c) : {};
  // frequent actions answer from the state they just wrote; the rest re-read the room
  let state: GameState | undefined;
  switch (action) {
    case "submit":
      state = await rooms.actions.submit(id, u, Array.isArray(b.cardIds) ? b.cardIds.map(String) : []);
      break;
    case "judge":
      state = await rooms.actions.judge(id, u, Number(b.index));
      break;
    case "prompt":
      state = await rooms.actions.choosePrompt(id, u, Number(b.index));
      break;
    case "write":
      state = await rooms.actions.writeCard(id, u, String(b.kind), String(b.text ?? ""));
      break;
    case "share":
      state = await rooms.actions.sharePack(id, u, String(b.packId));
      break;
    case "unshare":
      state = await rooms.actions.unsharePack(id, u, String(b.packId));
      break;
    case "start":
      await rooms.start(id, u);
      break;
    case "bot":
      state = await rooms.actions.addBot(id, u);
      break;
    case "kick":
      await rooms.kick(id, u, String(b.playerId));
      break;
    case "settings":
      await rooms.updateSettings(id, u, b);
      break;
    case "react":
      state = await rooms.actions.react(id, u, Number(b.index), typeof b.emoji === "string" ? b.emoji : null);
      break;
    case "favourite":
      state = await rooms.actions.favourite(id, u, Number(b.index));
      break;
    // Room Temperature: the spotlight's line, a secret prediction, and a tap
    case "pitch":
      state = await rooms.actions.pitch(id, u, Number(b.promptIndex), Array.isArray(b.cardIds) ? b.cardIds.map(String) : []);
      break;
    case "predict":
      state = await rooms.actions.predict(id, u, String(b.reaction ?? ""));
      break;
    case "tap":
      state = await rooms.actions.tap(id, u, String(b.reaction ?? ""));
      break;
    case "tick":
      state = await rooms.actions.tick(id, u);
      break;
    case "say":
      state = await rooms.actions.say(id, u, String(b.text ?? ""));
      break;
    case "emote":
      state = await rooms.actions.emote(id, u, String(b.emote ?? ""));
      break;
    case "music":
      state = b.pack ? await rooms.actions.musicPack(id, u, String(b.pack)) : await rooms.actions.music(id, u, String(b.input ?? ""));
      break;
    case "effect":
      state = await rooms.actions.effect(id, u, String(b.effect ?? ""));
      break;
    case "sound":
      state = await rooms.actions.sound(id, u, { id: Number(b.id), clip: Number(b.clip) || undefined });
      break;
    case "buy":
      state = await rooms.actions.buy(id, u, String(b.item ?? ""), String(b.text ?? ""));
      break;
    case "rematch":
      state = await rooms.actions.rematch(id, u);
      break;
    case "end":
      state = await rooms.actions.end(id, u);
      break;
    case "report":
      state = await rooms.actions.report(id, u, String(b.text ?? ""), reason(b.reason));
      break;
    case "leave":
      await rooms.leaveRoom(id, u);
      return c.json({ ok: true });
    default:
      throw new HTTPException(404, { message: "Unknown action." });
  }
  return c.json(state ? rooms.snapshotOf(state, u.id) : await rooms.snapshot(id, u.id));
});

export default app;
