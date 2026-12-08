import type pg from "pg";
import { HTTPException } from "hono/http-exception";
import { createRealtime, rawSql } from "@neon/realtime/server";
import { waitUntil } from "@neon/functions";
import type { BotWork } from "../../shared/bots";
import { brainEnabled, think } from "./brain";
import * as engine from "../../shared/engine";
import type { GameSettings, GameState, PackData, PublicView, ResponseCard, RoomInfo } from "../../shared/types";
import { loadPackData, pool, tx } from "./db";
import { photoPath } from "./photos";
import type { AuthUser } from "./auth";

const STALE_SECONDS = 45; // a member who hasn't pinged for this long is shown as disconnected
const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

let rt: ReturnType<typeof createRealtime> | null = null;
function realtime() {
  if (!process.env.NEON_REALTIME_SECRET) return null;
  rt ??= createRealtime({ secret: process.env.NEON_REALTIME_SECRET, db: process.env.NEON_DATABASE_NAME ?? "neondb" });
  return rt;
}

export interface Snapshot {
  room: { id: string; code: string; isPublic: boolean };
  view: PublicView;
  hand: ResponseCard[];
  submitted: ResponseCard[];
}

function makeCode() {
  let s = "";
  for (let i = 0; i < 5; i++) s += CODE_ALPHABET[Math.floor(Math.random() * CODE_ALPHABET.length)];
  return s;
}

function asGameError<T>(fn: () => T): T {
  try {
    return fn();
  } catch (e) {
    if (e instanceof engine.GameError) throw new HTTPException(400, { message: e.message });
    throw e;
  }
}

async function profileOf(c: pg.PoolClient | pg.Pool, user: AuthUser) {
  const { rows } = await c.query(
    `INSERT INTO profiles (user_id, name) VALUES ($1, $2)
     ON CONFLICT (user_id) DO UPDATE SET updated_at = profiles.updated_at
     RETURNING name, avatar, photo_version, card_points`,
    [user.id, user.name],
  );
  const r = rows[0] as { name: string; avatar: number; photo_version: number; card_points: number };
  return { name: r.name, avatar: r.avatar, photo: photoPath(user.id, r.photo_version), cardPoints: r.card_points };
}

async function packNames(c: pg.PoolClient, ids: string[]) {
  const { rows } = await c.query("SELECT name FROM packs WHERE id = ANY($1::text[])", [ids]);
  return rows.map((r) => r.name as string);
}

const hostIsHuman = (s: GameState) => !!s.players.find((p) => p.id === s.hostId && !p.isBot);

/** Write the room state plus its public/private projections, in one round trip. */
async function persist(c: pg.PoolClient, roomId: string, s: GameState) {
  const view = engine.toPublicView(s);
  const humans = s.players.filter((p) => !p.isBot);
  await c.query(
    `WITH room AS (
       UPDATE rooms SET state = $2, version = $3, status = $4, player_count = $5, host_id = coalesce($6::uuid, host_id),
         max_players = $7, updated_at = now() WHERE id = $1
     ), pub AS (
       INSERT INTO room_views (room_id, version, view) VALUES ($1, $3, $8)
       ON CONFLICT (room_id) DO UPDATE SET version = EXCLUDED.version, view = EXCLUDED.view
     )
     INSERT INTO room_hands (room_id, user_id, version, cards, submitted)
     SELECT $1, u.id::uuid, $3, u.cards, u.submitted
     FROM jsonb_to_recordset($9::jsonb) AS u(id text, cards jsonb, submitted jsonb)
     ON CONFLICT (room_id, user_id) DO UPDATE SET version = EXCLUDED.version, cards = EXCLUDED.cards, submitted = EXCLUDED.submitted
     WHERE room_hands.cards IS DISTINCT FROM EXCLUDED.cards OR room_hands.submitted IS DISTINCT FROM EXCLUDED.submitted`,
    [
      roomId,
      JSON.stringify(s),
      s.version,
      s.phase,
      s.players.length,
      hostIsHuman(s) ? s.hostId : null,
      s.settings.maxPlayers,
      JSON.stringify(view),
      JSON.stringify(humans.map((p) => ({ id: p.id, cards: s.hands[p.id] ?? [], submitted: s.submissions[p.id] ?? [] }))),
    ],
  );
}

async function recordGameOver(c: pg.PoolClient, s: GameState) {
  const humans = s.players.filter((p) => !p.isBot);
  for (const p of humans) {
    await c.query(
      `UPDATE profiles SET games_played = games_played + 1, games_won = games_won + $2,
         rounds_won = rounds_won + $3, updated_at = now() WHERE user_id = $1`,
      [p.id, p.id === s.gameWinnerId ? 1 : 0, p.score],
    );
  }
}

/**
 * Lock the room row, apply `fn` to its state, persist if anything changed.
 * Also refreshes presence for `userId` and marks stale members as disconnected.
 */
export async function mutate(
  roomId: string,
  userId: string | null,
  fn: (s: GameState, c: pg.PoolClient) => Promise<void> | void,
  opts: { requireMember?: boolean } = { requireMember: true },
): Promise<GameState> {
  let work: BotWork | null = null;
  const out = await tx(async (c) => {
    const { rows } = await c.query("SELECT state, code, is_public FROM rooms WHERE id = $1 FOR UPDATE", [roomId]);
    if (!rows[0]) throw new HTTPException(404, { message: "That room no longer exists." });
    const s = rows[0].state as GameState;
    roomMeta.set(s, { id: roomId, code: rows[0].code, isPublic: rows[0].is_public });
    s.botTimers ??= {};
    const before = s.version;
    const prevPhase = s.phase;

    // presence, in one round trip: mark the caller as seen, and read who has gone quiet.
    // (The SELECT sees the table as it was before the UPDATE, so the caller counts as fresh via `touched`.)
    const { rows: members } = await c.query(
      `WITH touched AS (
         UPDATE room_members SET last_seen = now() WHERE room_id = $1 AND user_id = $2::uuid RETURNING user_id
       )
       SELECT m.user_id::text AS id, (t.user_id IS NOT NULL) AS me,
              (t.user_id IS NULL AND m.last_seen < now() - make_interval(secs => $3)) AS stale
       FROM room_members m LEFT JOIN touched t ON t.user_id = m.user_id
       WHERE m.room_id = $1`,
      [roomId, userId, STALE_SECONDS],
    );
    if (userId) {
      const isMember = members.some((r) => r.me);
      if (opts.requireMember && !isMember) throw new HTTPException(403, { message: "You're not in this room." });
    }
    for (const r of members) engine.setConnected(s, r.id, !r.stale);

    const pointsBefore = new Map(s.players.filter((p) => !p.isBot).map((p) => [p.id, p.cardPoints ?? 0]));
    await fn(s, c);
    asGameError(() => engine.tick(s));
    if (await brainEnabled()) work = engine.claimBotWork(s);
    // Card Points live on the player's profile: apply what was won or spent here.
    for (const p of s.players) {
      const was = pointsBefore.get(p.id);
      const delta = (p.cardPoints ?? 0) - (was ?? 0);
      if (was !== undefined && delta !== 0)
        await c.query("UPDATE profiles SET card_points = GREATEST(0, card_points + $2) WHERE user_id = $1", [p.id, delta]);
    }

    if (s.version !== before) {
      await persist(c, roomId, s);
      if (prevPhase !== "gameOver" && s.phase === "gameOver") await recordGameOver(c, s);
    }
    return s;
  });
  // ask the model after the claim is committed; the answer arrives as its own update
  if (work) waitUntil(askBrain(roomId, work));
  return out;
}

/** Ask the model for the bots' move, then hand the answer (or the failure) to the room. */
async function askBrain(roomId: string, work: BotWork) {
  const plan = await think(work);
  try {
    await mutate(
      roomId,
      null,
      (s) => {
        if (plan) engine.applyBotPlan(s, work.key, plan);
        else engine.botBrainFailed(s, work.key);
      },
      { requireMember: false },
    );
  } catch (e) {
    console.warn(`bot brain: couldn't apply the plan: ${(e as Error).message}`);
  }
}

/** Room id/code/visibility for states loaded by `mutate`, so actions can answer without re-reading. */
const roomMeta = new WeakMap<GameState, { id: string; code: string; isPublic: boolean }>();

/** The caller's snapshot of a state `mutate` just returned (the caller is a member: mutate checked). */
export function snapshotOf(s: GameState, userId: string): Snapshot {
  const room = roomMeta.get(s);
  if (!room) throw new Error("snapshotOf: state was not loaded by mutate");
  return { room, view: engine.toPublicView(s), hand: s.hands[userId] ?? [], submitted: s.submissions[userId] ?? [] };
}

export async function snapshot(roomId: string, userId: string): Promise<Snapshot> {
  const { rows } = await pool.query(
    `SELECT r.id, r.code, r.is_public, r.state FROM rooms r
     JOIN room_members m ON m.room_id = r.id AND m.user_id = $2 WHERE r.id = $1`,
    [roomId, userId],
  );
  const r = rows[0];
  if (!r) throw new HTTPException(404, { message: "Room not found or you're not in it." });
  const s = r.state as GameState;
  return {
    room: { id: r.id, code: r.code, isPublic: r.is_public },
    view: engine.toPublicView(s),
    hand: s.hands[userId] ?? [],
    submitted: s.submissions[userId] ?? [],
  };
}

/** Leave whatever room the user is currently in (one room at a time). */
async function leaveAll(user: AuthUser, exceptRoomId?: string) {
  const { rows } = await pool.query("SELECT room_id FROM room_members WHERE user_id = $1", [user.id]);
  for (const r of rows) if (r.room_id !== exceptRoomId) await leaveRoom(r.room_id, user);
}

export async function createRoom(user: AuthUser, body: { isPublic?: boolean; settings?: Partial<GameSettings> }) {
  await leaveAll(user);
  const settings = { ...body.settings };
  const s = engine.createGame(user.id);
  asGameError(() => engine.updateSettings(s, user.id, settings));
  // validate packs are visible to this user
  const packs = await loadPackData(s.settings.packIds, user.id);
  if (packs.length === 0) throw new HTTPException(400, { message: "Pick at least one pack." });
  s.settings.packIds = packs.map((p) => p.id);

  return tx(async (c) => {
    const prof = await profileOf(c, user);
    engine.addPlayer(s, { id: user.id, name: prof.name, isBot: false, avatar: prof.avatar, photo: prof.photo, cardPoints: prof.cardPoints });
    let roomId = "";
    let code = "";
    for (let attempt = 0; attempt < 8 && !roomId; attempt++) {
      code = makeCode();
      const { rows } = await c.query(
        `INSERT INTO rooms (code, host_id, is_public, state, version, player_count, max_players, pack_names)
         VALUES ($1, $2, $3, $4, $5, 1, $6, $7) ON CONFLICT (code) DO NOTHING RETURNING id`,
        [code, user.id, !!body.isPublic, JSON.stringify(s), s.version, s.settings.maxPlayers, await packNames(c, s.settings.packIds)],
      );
      roomId = rows[0]?.id ?? "";
    }
    if (!roomId) throw new HTTPException(500, { message: "Could not allocate a room code." });
    await c.query("INSERT INTO room_members (room_id, user_id) VALUES ($1, $2)", [roomId, user.id]);
    await persist(c, roomId, s);
    return roomId;
  });
}

export async function joinRoom(user: AuthUser, roomId: string) {
  await leaveAll(user, roomId);
  await mutate(
    roomId,
    user.id,
    async (s, c) => {
      const prof = await profileOf(c, user);
      const existing = engine.getPlayer(s, user.id);
      if (!existing) {
        const used = new Set(s.players.map((p) => p.avatar));
        let avatar = prof.avatar;
        while (used.has(avatar)) avatar = (avatar + 1) % 12;
        asGameError(() => engine.addPlayer(s, { id: user.id, name: prof.name, isBot: false, avatar, photo: prof.photo, cardPoints: prof.cardPoints }));
      } else {
        existing.name = prof.name;
        existing.photo = prof.photo;
      }
      await c.query(
        `INSERT INTO room_members (room_id, user_id) VALUES ($1, $2)
         ON CONFLICT (room_id, user_id) DO UPDATE SET last_seen = now()`,
        [roomId, user.id],
      );
      engine.setConnected(s, user.id, true);
    },
    { requireMember: false },
  );
  return roomId;
}

export async function roomIdForCode(code: string) {
  const { rows } = await pool.query("SELECT id FROM rooms WHERE code = $1", [code.trim().toUpperCase()]);
  if (!rows[0]) throw new HTTPException(404, { message: "No room with that code." });
  return rows[0].id as string;
}

export async function leaveRoom(roomId: string, user: AuthUser) {
  let empty = false;
  await mutate(
    roomId,
    null,
    async (s, c) => {
      engine.removePlayer(s, user.id);
      await c.query("DELETE FROM room_members WHERE room_id = $1 AND user_id = $2", [roomId, user.id]);
      await c.query("DELETE FROM room_hands WHERE room_id = $1 AND user_id = $2", [roomId, user.id]);
      empty = !s.players.some((p) => !p.isBot);
    },
    { requireMember: false },
  ).catch((e) => {
    if (!(e instanceof HTTPException && e.status === 404)) throw e;
  });
  if (empty) await pool.query("DELETE FROM rooms WHERE id = $1", [roomId]);
}

export async function kick(roomId: string, user: AuthUser, targetId: string) {
  await mutate(roomId, user.id, async (s, c) => {
    if (s.hostId !== user.id) throw new HTTPException(403, { message: "Only the host can remove players." });
    if (targetId === user.id) throw new HTTPException(400, { message: "Use Leave instead." });
    engine.removePlayer(s, targetId);
    await c.query("DELETE FROM room_members WHERE room_id = $1 AND user_id::text = $2", [roomId, targetId]);
    await c.query("DELETE FROM room_hands WHERE room_id = $1 AND user_id::text = $2", [roomId, targetId]);
  });
}

/** The room's packs, each loaded with the right permission: shared packs as the player who
 *  shared them (so private packs work), everything else as the host. Keeps the room's order. */
async function roomPacks(s: GameState, hostId: string) {
  const sharer = new Map((s.sharedPacks ?? []).map((p) => [p.id, p.sharedBy]));
  const byUser = new Map<string, string[]>();
  for (const id of s.settings.packIds) {
    const u = sharer.get(id) ?? hostId;
    byUser.set(u, [...(byUser.get(u) ?? []), id]);
  }
  const loaded = (await Promise.all([...byUser].map(([u, ids]) => loadPackData(ids, u)))).flat();
  return s.settings.packIds.map((id) => loaded.find((p) => p.id === id)).filter((p): p is PackData => !!p);
}

export async function start(roomId: string, user: AuthUser) {
  await mutate(roomId, user.id, async (s, c) => {
    if (s.hostId !== user.id) throw new HTTPException(403, { message: "Only the host can start the game." });
    const packs = await roomPacks(s, user.id);
    asGameError(() => engine.startGame(s, user.id, packs));
    await c.query("UPDATE packs SET play_count = play_count + 1 WHERE id = ANY($1::text[])", [packs.map((p) => p.id)]);
  });
}

export async function updateSettings(roomId: string, user: AuthUser, patch: Partial<GameSettings> & { isPublic?: boolean }) {
  await mutate(roomId, user.id, async (s, c) => {
    const { isPublic, ...rest } = patch;
    asGameError(() => engine.updateSettings(s, user.id, rest));
    if (rest.packIds) {
      const packs = await roomPacks(s, user.id);
      if (!packs.length) throw new HTTPException(400, { message: "Pick at least one pack." });
      s.settings.packIds = packs.map((p) => p.id);
      await c.query("UPDATE rooms SET pack_names = $2 WHERE id = $1", [roomId, packs.map((p) => p.name)]);
    }
    if (typeof isPublic === "boolean") await c.query("UPDATE rooms SET is_public = $2 WHERE id = $1", [roomId, isPublic]);
  });
}

export const actions = {
  submit: (roomId: string, user: AuthUser, cardIds: string[]) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.submit(s, user.id, cardIds))),
  judge: (roomId: string, user: AuthUser, index: number) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.judge(s, user.id, Number(index)))),
  choosePrompt: (roomId: string, user: AuthUser, index: number) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.choosePrompt(s, user.id, Number(index)))),
  writeCard: (roomId: string, user: AuthUser, kind: string, text: string) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.writeCard(s, user.id, kind === "prompt" ? "prompt" : "response", text))),
  sharePack: (roomId: string, user: AuthUser, packId: string) =>
    mutate(roomId, user.id, async (s, c) => {
      const { rows } = await c.query(
        `SELECT id, name, is_public, owner_id, prompt_count, response_count FROM packs WHERE id = $1 AND (is_public OR owner_id = $2)`,
        [packId, user.id],
      );
      const p = rows[0];
      if (!p) throw new HTTPException(404, { message: "That pack doesn't exist or isn't yours to share." });
      asGameError(() =>
        engine.sharePack(s, user.id, { id: p.id, name: p.name, isPublic: p.is_public, promptCount: p.prompt_count, responseCount: p.response_count }),
      );
      await c.query("UPDATE rooms SET pack_names = $2 WHERE id = $1", [roomId, (await roomPacks(s, s.hostId)).map((x) => x.name)]);
    }),
  unsharePack: (roomId: string, user: AuthUser, packId: string) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.unsharePack(s, user.id, packId))),
  addBot: (roomId: string, user: AuthUser) =>
    mutate(roomId, user.id, (s) => {
      if (s.hostId !== user.id) throw new HTTPException(403, { message: "Only the host can add bots." });
      asGameError(() => engine.addPlayer(s, engine.makeBot(s)));
    }),
  react: (roomId: string, user: AuthUser, index: number, emoji: string | null) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.react(s, user.id, Number(index), emoji))),
  favourite: (roomId: string, user: AuthUser, index: number) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.favourite(s, user.id, Number(index)))),
  tick: (roomId: string, user: AuthUser) => mutate(roomId, user.id, () => {}),
};

export async function listPublicRooms(): Promise<RoomInfo[]> {
  const { rows } = await pool.query(
    `SELECT r.id, r.code, r.is_public, r.host_id, r.player_count, r.max_players, r.status, r.pack_names,
            coalesce(p.name, 'Someone') AS host_name
     FROM rooms r LEFT JOIN profiles p ON p.user_id = r.host_id
     WHERE r.is_public AND r.updated_at > now() - interval '30 minutes' AND r.player_count < r.max_players
     ORDER BY (r.status = 'lobby') DESC, r.updated_at DESC LIMIT 50`,
  );
  return rows.map((r) => ({
    id: r.id,
    code: r.code,
    isPublic: r.is_public,
    hostId: r.host_id,
    hostName: r.host_name,
    playerCount: r.player_count,
    maxPlayers: r.max_players,
    status: r.status,
    packNames: r.pack_names,
  }));
}

export async function quickMatch(user: AuthUser) {
  const { rows } = await pool.query(
    `SELECT id FROM rooms WHERE is_public AND status = 'lobby' AND player_count < max_players
       AND updated_at > now() - interval '10 minutes'
     ORDER BY player_count DESC, updated_at DESC LIMIT 1`,
  );
  if (rows[0]) return joinRoom(user, rows[0].id);
  return createRoom(user, { isPublic: true, settings: { packIds: ["base"] } });
}

export async function currentRoom(user: AuthUser): Promise<string | null> {
  const { rows } = await pool.query(
    "SELECT room_id FROM room_members WHERE user_id = $1 ORDER BY joined_at DESC LIMIT 1",
    [user.id],
  );
  return rows[0]?.room_id ?? null;
}

/** Seal the per-user live query: public room view + this user's hand, gated on membership. */
export async function sealLive(roomId: string, user: AuthUser) {
  const r = realtime();
  if (!r) return null;
  const query = rawSql<{ version: number; view: PublicView; cards: ResponseCard[] | null; submitted: ResponseCard[] | null }>(
    `SELECT v.version, v.view, h.cards, h.submitted
       FROM room_views v
       JOIN room_members m ON m.room_id = v.room_id AND m.user_id = $2::uuid
       LEFT JOIN room_hands h ON h.room_id = v.room_id AND h.user_id = $2::uuid
      WHERE v.room_id = $1::uuid`,
    [roomId, user.id],
  );
  return r.seal({ query });
}

export async function cleanupStaleRooms() {
  await pool.query("DELETE FROM rooms WHERE updated_at < now() - interval '6 hours'");
}
