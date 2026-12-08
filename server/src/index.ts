// Read The Room game server — runs as a Neon Function (Node 24, Hono).
import { Hono, type Context } from "hono";
import { cors } from "hono/cors";
import { HTTPException } from "hono/http-exception";
import { randomUUID } from "node:crypto";
import * as auth from "./auth";
import { ensureSeeded, loadPackData, pool, replaceCards, tx } from "./db";
import * as rooms from "./rooms";
import type { PackSummary } from "../../shared/types";

const app = new Hono();

// Auth uses bearer tokens (no cookies), so any origin is fine. Tauri uses
// tauri://localhost (macOS/Linux) and http://tauri.localhost (Windows).
app.use("*", cors({ origin: "*", allowHeaders: ["authorization", "content-type"], allowMethods: ["GET", "POST", "PUT", "DELETE", "OPTIONS"], maxAge: 600 }));

app.onError((e, c) => {
  if (e instanceof HTTPException) return c.json({ error: e.message || "Request failed" }, e.status);
  console.error(e);
  return c.json({ error: "Something went wrong on the server." }, 500);
});

app.use("*", async (_c, next) => {
  await ensureSeeded();
  await next();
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
app.get("/config", (c) =>
  c.json({
    realtimeUrl: process.env.NEON_REALTIME_URL ?? null,
    realtime: !!process.env.NEON_REALTIME_SECRET,
  }),
);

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
     RETURNING name, avatar, games_played, games_won, rounds_won`,
    [u.id, u.name],
  );
  const p = rows[0];
  return c.json({
    id: u.id,
    email: u.email,
    name: p.name,
    avatar: p.avatar,
    gamesPlayed: p.games_played,
    gamesWon: p.games_won,
    roundsWon: p.rounds_won,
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

// ---------------------------------------------------------------- packs
const packCols = `id, name, description, owner_id, owner_name, is_public, is_official, prompt_count, response_count, play_count, updated_at`;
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
    `SELECT ${packCols} FROM packs WHERE is_public AND ($1 = '' OR name ILIKE '%' || $1 || '%' OR description ILIKE '%' || $1 || '%')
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
  return { name, description, isPublic: !!b.isPublic, prompts, responses };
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
      `INSERT INTO packs (id, owner_id, owner_name, name, description, is_public, prompt_count, response_count)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING ${packCols}`,
      [id, u.id, prof.rows[0]?.name ?? u.name, p.name, p.description, p.isPublic, p.prompts.length, p.responses.length],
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
      `UPDATE packs SET name = $3, description = $4, is_public = $5, prompt_count = $6, response_count = $7, updated_at = now()
       WHERE id = $1 AND owner_id = $2 AND NOT is_official RETURNING ${packCols}`,
      [c.req.param("id"), u.id, p.name, p.description, p.isPublic, p.prompts.length, p.responses.length],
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
  const id = await rooms.quickMatch(u);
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
  switch (action) {
    case "submit":
      await rooms.actions.submit(id, u, Array.isArray(b.cardIds) ? b.cardIds.map(String) : []);
      break;
    case "judge":
      await rooms.actions.judge(id, u, Number(b.index));
      break;
    case "start":
      await rooms.start(id, u);
      break;
    case "bot":
      await rooms.actions.addBot(id, u);
      break;
    case "kick":
      await rooms.kick(id, u, String(b.playerId));
      break;
    case "settings":
      await rooms.updateSettings(id, u, b);
      break;
    case "tick":
      await rooms.actions.tick(id, u);
      break;
    case "leave":
      await rooms.leaveRoom(id, u);
      return c.json({ ok: true });
    default:
      throw new HTTPException(404, { message: "Unknown action." });
  }
  return c.json(await rooms.snapshot(id, u.id));
});

export default app;
