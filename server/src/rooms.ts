import type pg from "pg";
import { getSound, searchSounds, soundboardEnabled } from "./freesound";
import { packClip, packMusic } from "./sounds";
import { HTTPException } from "hono/http-exception";
import { createRealtime, rawSql } from "@neon/realtime/server";
import { waitUntil } from "@neon/functions";
import type { BotPlan, BotWork } from "../../shared/bots";
import { brainEnabled, think } from "./brain";
import * as engine from "../../shared/engine";
import * as temperature from "../../shared/temperature";
import type { GameMode, GameSettings, GameState, PackData, PublicView, Purchase, ResponseCard, RoomInfo, Tally, TempMine, TempReaction } from "../../shared/types";
import { createHash, randomBytes } from "node:crypto";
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
  /** Room Temperature: your own secret prediction and tap this round. */
  temp?: TempMine;
}

/** The mode a request asked for (anything else is classic). */
export const modeOf = (m: unknown): GameMode => (m === "temperature" ? "temperature" : "classic");

/** The private parts of a snapshot: your hand, what you played, and (Room Temperature) your picks. */
function mine(s: GameState, userId: string) {
  const temp = temperature.tempMine(s, userId);
  return { hand: s.hands[userId] ?? [], submitted: engine.playedBy(s, userId), ...(temp ? { temp } : {}) };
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
      JSON.stringify(humans.map((p) => ({ id: p.id, cards: s.hands[p.id] ?? [], submitted: engine.playedBy(s, p.id) }))),
    ],
  );
}

async function recordGameOver(c: pg.PoolClient, s: GameState) {
  const humans = s.players.filter((p) => !p.isBot);
  await c.query(
    `UPDATE profiles SET games_played = games_played + 1, games_won = games_won + (user_id IS NOT DISTINCT FROM $2::uuid)::int, updated_at = now()
     WHERE user_id = ANY($1::uuid[])`,
    [humans.map((p) => p.id), s.gameWinnerId && humans.some((p) => p.id === s.gameWinnerId) ? s.gameWinnerId : null],
  );
}

/** Profile columns for each per-game count (see Tally). */
const STAT_COLUMNS: Record<keyof Tally, string> = {
  roundsWon: "rounds_won",
  favsReceived: "favs_received",
  favsGiven: "favs_given",
  backed: "backed_winners",
  reactionsReceived: "reactions_received",
  crowdWins: "crowd_wins",
  cardsWritten: "cards_written",
  purchases: "purchases",
};

type Before = { tally: Record<string, Tally>; playMs: Record<string, number>; history: number };
const statsBefore = (s: GameState): Before => ({
  tally: structuredClone(s.tally ?? {}),
  playMs: Object.fromEntries(Object.entries(s.playTime ?? {}).map(([id, t]) => [id, t.ms])),
  history: s.history?.at(-1)?.round ?? -1,
});
const HOUR = 3_600_000;

/** Add what happened in this update to players' profile stats, and new winning rounds to the hall of fame. */
async function recordStats(c: pg.PoolClient, roomId: string, s: GameState, before: Before, nsfw: boolean) {
  for (const p of s.players) {
    if (p.isBot) continue;
    const now = s.tally?.[p.id];
    const was = before.tally[p.id];
    const sets: string[] = [];
    const vals: unknown[] = [p.id];
    if (now)
      for (const [k, col] of Object.entries(STAT_COLUMNS) as [keyof Tally, string][]) {
        const d = (now[k] ?? 0) - (was?.[k] ?? 0);
        if (d > 0) sets.push(`${col} = ${col} + $${vals.push(d)}`);
      }
    // play time: the engine keeps the part of the hour not yet paid out, so add what grew (or wrapped)
    const ms = s.playTime?.[p.id]?.ms;
    const prev = before.playMs[p.id];
    if (ms != null) {
      const d = prev == null ? ms : ms >= prev ? ms - prev : ms + HOUR - prev;
      if (d > 0) sets.push(`play_ms = play_ms + $${vals.push(Math.round(d))}`);
    }
    if (sets.length) await c.query(`UPDATE profiles SET ${sets.join(", ")} WHERE user_id = $1`, vals);
  }
  const fresh = (s.history ?? []).filter((h) => h.round > before.history);
  if (!fresh.length) return;
  const human = new Set(s.players.filter((p) => !p.isBot).map((p) => p.id));
  await c.query(
    `INSERT INTO hall_of_fame (room_id, round, prompt, answers, winner_id, winner_name, judge_name, favourites, reactions, crowd, nsfw)
     SELECT $1, h.round, h.prompt, h.answers, h.winner_id, h.winner_name, h.judge_name, h.favourites, h.reactions, h.crowd, $3
     FROM jsonb_to_recordset($2::jsonb) AS h(round int, prompt text, answers text[], winner_id uuid, winner_name text,
       judge_name text, favourites int, reactions int, crowd int)
     ON CONFLICT DO NOTHING`,
    [
      roomId,
      JSON.stringify(
        fresh.map((h) => ({
          round: h.round,
          prompt: h.prompt,
          answers: h.answers,
          winner_id: human.has(h.winnerId) ? h.winnerId : null,
          winner_name: h.winnerName,
          judge_name: h.judgeName,
          favourites: h.favourites,
          reactions: h.reactions,
          crowd: h.crowd,
        })),
      ),
      nsfw,
    ],
  );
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
  let talk: BotWork | null = null; // bot table talk, asked alongside
  const out = await tx(async (c) => {
    const { rows } = await c.query("SELECT state, code, is_public, nsfw FROM rooms WHERE id = $1 FOR UPDATE", [roomId]);
    if (!rows[0]) throw new HTTPException(404, { message: "That room no longer exists." });
    const s = rows[0].state as GameState;
    roomMeta.set(s, { id: roomId, code: rows[0].code, isPublic: rows[0].is_public });
    s.botTimers ??= {};
    const before = s.version;
    const prevPhase = s.phase;
    const stats = statsBefore(s);

    // presence, in one round trip: mark the caller as seen, and read who has gone quiet.
    // (The SELECT sees the table as it was before the UPDATE, so the caller counts as fresh via `touched`.)
    const { rows: members } = await c.query(
      `WITH touched AS (
         UPDATE room_members SET last_seen = now() WHERE room_id = $1 AND user_id = $2::uuid RETURNING user_id
       )
       SELECT m.user_id::text AS id, (t.user_id IS NOT NULL) AS me,
              (t.user_id IS NULL AND m.last_seen < now() - make_interval(secs => $3)) AS stale,
              (SELECT count(*)::int FROM room_audience a WHERE a.room_id = $1 AND a.last_seen > now() - interval '60 seconds') AS audience
       FROM room_members m LEFT JOIN touched t ON t.user_id = m.user_id
       WHERE m.room_id = $1`,
      [roomId, userId, STALE_SECONDS],
    );
    const audience = members[0]?.audience ?? s.audienceCount ?? 0;
    if (audience !== (s.audienceCount ?? 0)) {
      s.audienceCount = audience;
      s.version += 1;
    }
    if (userId) {
      const isMember = members.some((r) => r.me);
      if (opts.requireMember && !isMember) throw new HTTPException(403, { message: "You're not in this room." });
    }
    for (const r of members) engine.setConnected(s, r.id, !r.stale);

    const pointsBefore = new Map(s.players.filter((p) => !p.isBot).map((p) => [p.id, p.cardPoints ?? 0]));
    await fn(s, c);
    asGameError(() => engine.tick(s));
    if (await brainEnabled()) {
      work = engine.claimBotWork(s);
      talk = engine.claimBotChat(s);
    } else if (s.botChat?.chatterAt) {
      // no model to ask: a bot isn't going to fire back after all
      delete s.botChat.chatterAt;
      s.version += 1;
    }
    // Card Points live on the player's profile: apply what was won or spent here.
    for (const p of s.players) {
      const was = pointsBefore.get(p.id);
      const delta = (p.cardPoints ?? 0) - (was ?? 0);
      if (was !== undefined && delta !== 0)
        await c.query("UPDATE profiles SET card_points = GREATEST(0, card_points + $2) WHERE user_id = $1", [p.id, delta]);
    }

    if (s.version !== before) {
      await persist(c, roomId, s);
      await recordStats(c, roomId, s, stats, !!rows[0].nsfw);
      if (prevPhase !== "gameOver" && s.phase === "gameOver") await recordGameOver(c, s);
    }
    return s;
  });
  // ask the model after the claim is committed; the answer arrives as its own update
  if (work) waitUntil(askBrain(roomId, work));
  if (talk) waitUntil(askChat(roomId, talk));
  return out;
}

/** Ask the model whether a bot answers the chat, and post the answer if so. */
async function askChat(roomId: string, work: BotWork) {
  const plan = await think(work);
  if (!plan || (!plan.says?.length && !plan.effect && !plan.sound && !plan.card)) return;
  await findBotSound(plan, `bots:${roomId}`);
  try {
    await mutate(roomId, null, (s) => void engine.applyBotChat(s, work.key, plan), { requireMember: false });
  } catch (e) {
    console.warn(`bot chat: couldn't post the reply: ${(e as Error).message}`);
  }
}

/** A bot wants to play something from the soundboard: look the words up on Freesound and pick one of
 *  the best few matches (into `plan.soundClip`). Best-effort: no soundboard, no clip. */
export async function findBotSound(plan: BotPlan, who: string) {
  if (!plan.sound) return;
  try {
    if (!(await soundboardEnabled())) return;
    const found = (await searchSounds(who, plan.sound)).filter((x) => x.duration <= 6);
    const pick = found.slice(0, 4)[Math.floor(Math.random() * Math.min(4, found.length))];
    if (pick) plan.soundClip = pick;
  } catch (e) {
    console.warn(`bot sound: couldn't find "${plan.sound}": ${(e as Error).message}`);
  }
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
  return { room, view: engine.toPublicView(s), ...mine(s, userId) };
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
    ...mine(s, userId),
  };
}

/** Leave whatever room the user is currently in (one room at a time). */
async function leaveAll(user: AuthUser, exceptRoomId?: string) {
  const { rows } = await pool.query("SELECT room_id FROM room_members WHERE user_id = $1", [user.id]);
  for (const r of rows) if (r.room_id !== exceptRoomId) await leaveRoom(r.room_id, user);
}

export async function createRoom(user: AuthUser, body: { isPublic?: boolean; settings?: Partial<GameSettings> }) {
  await leaveAll(user);
  const { mode: asked, ...settings } = { ...body.settings };
  const mode = modeOf(asked);
  // the mode is fixed here, when the room is made (Room Temperature also plays to more points)
  const s = engine.createGame(user.id, mode === "temperature" ? { mode } : {});
  asGameError(() => engine.updateSettings(s, user.id, settings));
  // validate packs are visible to this user
  let packs = await loadPackData(s.settings.packIds, user.id);
  if (body.isPublic && !s.settings.allowNsfw) packs = packs.filter((p) => !p.nsfw);
  if (packs.length === 0) packs = await loadPackData(["base"], user.id);
  s.settings.packIds = packs.map((p) => p.id);

  return tx(async (c) => {
    const prof = await profileOf(c, user);
    engine.addPlayer(s, { id: user.id, name: prof.name, isBot: false, avatar: prof.avatar, photo: prof.photo, cardPoints: prof.cardPoints });
    let roomId = "";
    let code = "";
    for (let attempt = 0; attempt < 8 && !roomId; attempt++) {
      code = makeCode();
      const { rows } = await c.query(
        `INSERT INTO rooms (code, host_id, is_public, state, version, player_count, max_players, pack_names, nsfw)
         VALUES ($1, $2, $3, $4, $5, 1, $6, $7, $8) ON CONFLICT (code) DO NOTHING RETURNING id`,
        [code, user.id, !!body.isPublic, JSON.stringify(s), s.version, s.settings.maxPlayers, await packNames(c, s.settings.packIds), packs.some((p) => p.nsfw)],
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
  if (s.arena) return loadPackData(s.settings.packIds, null); // bots only: public packs
  const sharer = new Map((s.sharedPacks ?? []).map((p) => [p.id, p.sharedBy]));
  const byUser = new Map<string, string[]>();
  for (const id of s.settings.packIds) {
    const u = sharer.get(id) ?? hostId;
    byUser.set(u, [...(byUser.get(u) ?? []), id]);
  }
  const loaded = (await Promise.all([...byUser].map(([u, ids]) => loadPackData(ids, u)))).flat();
  return s.settings.packIds.map((id) => loaded.find((p) => p.id === id)).filter((p): p is PackData => !!p);
}

async function startWithPacks(s: GameState, c: pg.PoolClient) {
  const packs = await roomPacks(s, s.hostId);
  asGameError(() => engine.startGame(s, s.hostId, packs));
  // the bot arena plays around the clock: it doesn't count toward a pack's plays
  if (!s.arena) await c.query("UPDATE packs SET play_count = play_count + 1 WHERE id = ANY($1::text[])", [packs.map((p) => p.id)]);
}

export async function start(roomId: string, user: AuthUser) {
  await mutate(roomId, user.id, async (s, c) => {
    if (s.hostId !== user.id) throw new HTTPException(403, { message: "Only the host can start the game." });
    await startWithPacks(s, c);
  });
}

/**
 * Keep the room's packs and listing in step: public rooms leave 18+ packs out unless the host
 * turned them on. `asked` is the pack list the host just asked for, to explain a refusal.
 */
async function syncRoomPacks(c: pg.PoolClient, roomId: string, s: GameState, asked?: string[]) {
  const { rows } = await c.query("SELECT is_public FROM rooms WHERE id = $1", [roomId]);
  const isPublic = !!rows[0]?.is_public;
  let packs = await roomPacks(s, s.hostId);
  if (isPublic && !s.settings.allowNsfw) {
    const adult = packs.filter((p) => p.nsfw);
    if (adult.length && asked?.some((id) => adult.some((p) => p.id === id)))
      throw new HTTPException(400, { message: "18+ packs are off in public rooms. Turn on 18+ packs in the room settings first." });
    packs = packs.filter((p) => !p.nsfw);
    if (adult.length) {
      for (const p of adult) s.sharedPacks = (s.sharedPacks ?? []).filter((x) => x.id !== p.id);
      s.settings.packIds = packs.map((p) => p.id);
      if (!s.settings.packIds.length) s.settings.packIds = ["base"];
      s.version += 1;
    }
  }
  if (!packs.length) throw new HTTPException(400, { message: "Pick at least one pack." });
  await c.query("UPDATE rooms SET pack_names = $2, nsfw = $3 WHERE id = $1", [roomId, packs.map((p) => p.name), packs.some((p) => p.nsfw)]);
}

export async function updateSettings(roomId: string, user: AuthUser, patch: Partial<GameSettings> & { isPublic?: boolean }) {
  await mutate(roomId, user.id, async (s, c) => {
    const { isPublic, ...rest } = patch;
    asGameError(() => engine.updateSettings(s, user.id, rest));
    if (typeof isPublic === "boolean") await c.query("UPDATE rooms SET is_public = $2 WHERE id = $1", [roomId, isPublic]);
    if (isPublic === true) s.settings.music = null; // room music is for private rooms only
    if (rest.packIds || typeof isPublic === "boolean" || rest.allowNsfw !== undefined) {
      if (rest.packIds) {
        const packs = await roomPacks(s, user.id);
        if (!packs.length) throw new HTTPException(400, { message: "Pick at least one pack." });
        s.settings.packIds = packs.map((p) => p.id);
      }
      await syncRoomPacks(c, roomId, s, rest.packIds);
    }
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
        `SELECT id, name, is_public, owner_id, prompt_count, response_count, nsfw FROM packs WHERE id = $1 AND (is_public OR owner_id = $2)`,
        [packId, user.id],
      );
      const p = rows[0];
      if (!p) throw new HTTPException(404, { message: "That pack doesn't exist or isn't yours to share." });
      asGameError(() =>
        engine.sharePack(s, user.id, {
          id: p.id,
          name: p.name,
          isPublic: p.is_public,
          promptCount: p.prompt_count,
          responseCount: p.response_count,
          nsfw: p.nsfw,
        }),
      );
      await syncRoomPacks(c, roomId, s, [p.id]);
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
  // Room Temperature
  pitch: (roomId: string, user: AuthUser, promptIndex: number, cardIds: string[]) =>
    mutate(roomId, user.id, (s) => asGameError(() => temperature.pitch(s, user.id, Number(promptIndex), cardIds))),
  predict: (roomId: string, user: AuthUser, reaction: string) =>
    mutate(roomId, user.id, (s) => asGameError(() => temperature.predict(s, user.id, reaction as TempReaction))),
  tap: (roomId: string, user: AuthUser, reaction: string) =>
    mutate(roomId, user.id, (s) => asGameError(() => temperature.tempReact(s, user.id, reaction as TempReaction))),
  tick: (roomId: string, user: AuthUser) => mutate(roomId, user.id, () => {}),
  say: (roomId: string, user: AuthUser, text: string) => mutate(roomId, user.id, (s) => asGameError(() => engine.say(s, user.id, text))),
  emote: (roomId: string, user: AuthUser, e: string) => mutate(roomId, user.id, (s) => asGameError(() => engine.emote(s, user.id, e))),
  /** Back to the built-in music. (`input` was once a YouTube link; only "" is left: clear.) */
  music: (roomId: string, user: AuthUser, input: string) =>
    mutate(roomId, user.id, (s) => {
      if (input.trim()) throw new HTTPException(400, { message: "Room music comes from music packs now. Pick one under Packs." });
      asGameError(() => engine.setRoomMusic(s, user.id, null));
    }),
  effect: (roomId: string, user: AuthUser, e: string) => mutate(roomId, user.id, (s) => asGameError(() => engine.playEffect(s, user.id, e))),
  /** A music pack as the room's music: private rooms only. */
  musicPack: (roomId: string, user: AuthUser, packId: string) =>
    mutate(roomId, user.id, async (s, c) => {
      if (s.hostId !== user.id) throw new HTTPException(403, { message: "Only the host can pick the room's music." });
      const { rows } = await c.query("SELECT is_public FROM rooms WHERE id = $1", [roomId]);
      if (rows[0]?.is_public) throw new HTTPException(400, { message: "Room music is only for private rooms." });
      const music = await packMusic(packId, user.id);
      asGameError(() => engine.setRoomMusic(s, user.id, music));
    }),
  /** A soundboard clip (Freesound, or a soundboard pack): looked up first, outside the room's transaction. */
  sound: async (roomId: string, user: AuthUser, ref: { id?: number; clip?: number }) => {
    const sound = ref.clip ? await packClip(ref.clip, user.id) : await getSound(Number(ref.id));
    return mutate(roomId, user.id, (s) => asGameError(() => engine.playSound(s, user.id, sound)));
  },
  buy: (roomId: string, user: AuthUser, item: string, text: string) =>
    mutate(roomId, user.id, (s) => asGameError(() => engine.buy(s, user.id, item as Purchase, text))),
  /** Vote for a rematch; once everyone still here has, the next game starts. */
  /** The host ends the game from the pause menu (nobody wins). */
  end: (roomId: string, user: AuthUser) => mutate(roomId, user.id, (s) => asGameError(() => engine.endEarly(s, user.id))),
  rematch: (roomId: string, user: AuthUser) =>
    mutate(roomId, user.id, async (s, c) => {
      asGameError(() => engine.voteRematch(s, user.id));
      if (engine.rematchReady(s)) await startWithPacks(s, c);
    }),
  report: (roomId: string, user: AuthUser, text: string, reason: string) =>
    mutate(roomId, user.id, async (s, c) => {
      asGameError(() => engine.reportCard(s, user.id, text));
      await c.query(
        `INSERT INTO reports (kind, target, room_id, reporter, reason) VALUES ('card', $1, $2, $3, $4) ON CONFLICT DO NOTHING`,
        [text.trim().slice(0, 200), roomId, user.id, reason.slice(0, 200)],
      );
    }),
};

export async function listPublicRooms(): Promise<RoomInfo[]> {
  const { rows } = await pool.query(
    `SELECT r.id, r.code, r.is_public, r.host_id, r.player_count, r.max_players, r.status, r.pack_names, r.nsfw,
            coalesce(p.name, 'Someone') AS host_name
            , coalesce(r.state->'settings'->>'mode', 'classic') AS mode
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
    nsfw: r.nsfw,
    mode: modeOf(r.mode),
  }));
}

/** Join an open public room of the mode asked for, or open one. You only ever land in the kind of game you picked. */
export async function quickMatch(user: AuthUser, mode: GameMode = "classic") {
  const { rows } = await pool.query(
    `SELECT id FROM rooms WHERE is_public AND NOT nsfw AND status = 'lobby' AND player_count < max_players
       AND updated_at > now() - interval '10 minutes' AND coalesce(state->'settings'->>'mode', 'classic') = $1
     ORDER BY player_count DESC, updated_at DESC LIMIT 1`,
    [mode],
  );
  if (rows[0]) return joinRoom(user, rows[0].id);
  return createRoom(user, { isPublic: true, settings: { packIds: ["base"], mode } });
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

// ---------------------------------------------------------------- audience
// People watching by link (phones, mostly): no account, no seat. They get the public view and
// can vote for their favourite answer. Each gets an id and a random token; only its hash is stored.

const hashToken = (t: string) => createHash("sha256").update(t).digest("hex");

export async function watchRoom(code: string) {
  const roomId = await roomIdForCode(code);
  const token = randomBytes(24).toString("base64url");
  const { rows } = await pool.query("INSERT INTO room_audience (room_id, token_hash) VALUES ($1, $2) RETURNING id", [roomId, hashToken(token)]);
  const audienceId = rows[0].id as string;
  // refresh the room's audience count
  await mutate(roomId, null, () => {}, { requireMember: false }).catch(() => {});
  return { roomId, audienceId, token: `${audienceId}.${token}` };
}

/** Check an audience credential (`<id>.<token>`) for a room and mark it seen. Returns the audience id. */
export async function audienceOf(roomId: string, credential: string | undefined): Promise<string> {
  const [id, token] = String(credential ?? "").split(".");
  if (!/^[0-9a-f-]{36}$/i.test(id ?? "") || !token || !/^[0-9a-f-]{36}$/i.test(roomId))
    throw new HTTPException(401, { message: "Join the audience again." });
  const { rowCount } = await pool.query(
    "UPDATE room_audience SET last_seen = now() WHERE room_id = $1 AND id = $2 AND token_hash = $3",
    [roomId, id, hashToken(token)],
  );
  if (!rowCount) throw new HTTPException(401, { message: "Join the audience again." });
  return id;
}

export async function audienceView(roomId: string): Promise<{ room: { id: string; code: string }; view: PublicView }> {
  const { rows } = await pool.query(
    "SELECT r.code, v.view FROM rooms r JOIN room_views v ON v.room_id = r.id WHERE r.id = $1",
    [roomId],
  );
  if (!rows[0]) throw new HTTPException(404, { message: "That game has ended." });
  return { room: { id: roomId, code: rows[0].code }, view: rows[0].view };
}

export const crowdVote = (roomId: string, audienceId: string, index: number) =>
  mutate(roomId, null, (s) => asGameError(() => engine.crowdVote(s, audienceId, index)), { requireMember: false });

/** Room Temperature: the audience taps a reaction (shown at the Read as the crowd, never scored). */
export const crowdTap = (roomId: string, audienceId: string, reaction: string) =>
  mutate(roomId, null, (s) => asGameError(() => temperature.crowdReact(s, audienceId, reaction as TempReaction)), { requireMember: false });

export async function sealAudience(roomId: string, audienceId: string) {
  const r = realtime();
  if (!r) return null;
  const query = rawSql<{ version: number; view: PublicView }>(
    `SELECT v.version, v.view FROM room_views v
       JOIN room_audience a ON a.room_id = v.room_id AND a.id = $2::uuid
      WHERE v.room_id = $1::uuid`,
    [roomId, audienceId],
  );
  return r.seal({ query });
}

// ---------------------------------------------------------------- bot arena
// A room where only bots play, around the clock, for anyone to watch (a debug mode, and a show).
// It runs only while someone watches: the watchers' clients ask for a tick when the room's next
// timer is due, like players' clients do. After each game it starts the next one by itself.

/** No person hosts the arena: its rooms row carries this id. */
const ARENA_HOST = "00000000-0000-0000-0000-000000000000";
const ARENA_BOTS = 6;
const ARENA_RESTART_MS = 20_000;
const ARENA_SETTINGS: Partial<GameSettings> = { packIds: ["base"], pointsToWin: 5, maxPlayers: 8, smartBots: true, allowNsfw: false };

/** The arena's room code: the current arena, or a new one (with its first game already dealt). */
export async function arenaCode(): Promise<string> {
  const find = async (q: pg.PoolClient | typeof pool) =>
    (
      await q.query(
        `SELECT code FROM rooms WHERE host_id = $1::uuid AND (state->>'arena')::boolean IS TRUE
           AND updated_at > now() - interval '5 hours' ORDER BY created_at DESC LIMIT 1`,
        [ARENA_HOST],
      )
    ).rows[0]?.code as string | undefined;
  const found = await find(pool);
  if (found) return found;
  return tx(async (c) => {
    await c.query("SELECT pg_advisory_xact_lock(hashtext('readtheroom:arena'))");
    const again = await find(c);
    if (again) return again;
    const s = engine.createGame("arena", ARENA_SETTINGS);
    s.arena = true;
    for (let i = 0; i < ARENA_BOTS; i++) engine.addPlayer(s, engine.makeBot(s));
    s.hostId = s.players[0].id;
    const packs = await loadPackData(s.settings.packIds, null);
    asGameError(() => engine.startGame(s, s.hostId, packs));
    for (let attempt = 0; attempt < 8; attempt++) {
      const code = makeCode();
      const { rows } = await c.query(
        `INSERT INTO rooms (code, host_id, is_public, state, version, player_count, max_players, pack_names, nsfw)
         VALUES ($1, $2, false, $3, $4, $5, $6, $7, false) ON CONFLICT (code) DO NOTHING RETURNING id`,
        [code, ARENA_HOST, JSON.stringify(s), s.version, s.players.length, s.settings.maxPlayers, packs.map((p) => p.name)],
      );
      if (rows[0]) {
        await persist(c, rows[0].id, s);
        return code;
      }
    }
    throw new HTTPException(500, { message: "Could not open the bot arena." });
  });
}

const arenaTicks = new Map<string, number>();

/** A watcher's tick: move the arena's game on (bots' moves, timers, the next game). Other rooms are
 *  left alone: their players' clients tick them. */
export async function watchTick(roomId: string) {
  const last = arenaTicks.get(roomId) ?? 0;
  if (Date.now() - last < 500) return;
  arenaTicks.set(roomId, Date.now());
  if (arenaTicks.size > 200) arenaTicks.clear();
  const { rows } = await pool.query("SELECT (state->>'arena')::boolean AS arena FROM rooms WHERE id = $1", [roomId]);
  if (!rows[0]?.arena) return;
  await mutate(
    roomId,
    null,
    async (s, c) => {
      if (s.phase !== "gameOver") return;
      const now = Date.now();
      if (!s.arenaRestartAt) {
        s.arenaRestartAt = now + ARENA_RESTART_MS;
        s.version += 1;
      } else if (now >= s.arenaRestartAt) await startWithPacks(s, c);
    },
    { requireMember: false },
  );
}
