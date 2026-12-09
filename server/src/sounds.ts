// Sound packs: music packs (a private room's music: uploaded tracks, or a YouTube playlist) and
// soundboard packs (short clips anyone at the table can play for Card Points). Shared like card
// packs: private to their maker, or public for everyone, and reportable.
// Files go straight from the player's browser to object storage with a signed link (storage.ts);
// the server checks each one once it has arrived.
import type { Context, Hono } from "hono";
import { HTTPException } from "hono/http-exception";
import { randomUUID } from "node:crypto";
import { SOUND_LIMITS, SOUND_TYPES, type BoardSound, type SoundFile, type SoundPack, type SoundPackKind, type SoundPackSummary } from "../../shared/types";
import { parseYouTube, type RoomMusic } from "../../shared/youtube";
import * as auth from "./auth";
import { pool, tx } from "./db";
import { deleteObject, headObject, presign, publicUrl, storageKeys } from "./storage";

const REPORTS_TO_HIDE = 3;
const cols = `p.id, p.kind, p.name, p.description, p.owner_id, p.owner_name, p.is_public, p.is_official, p.youtube, p.file_count, p.play_count, p.updated_at`;

const toSummary = (r: Record<string, any>): SoundPackSummary => ({
  id: r.id,
  kind: r.kind,
  name: r.name,
  description: r.description,
  ownerId: r.owner_id,
  ownerName: r.owner_name,
  isPublic: r.is_public,
  isOfficial: r.is_official,
  youtube: r.youtube ?? null,
  fileCount: r.file_count,
  playCount: r.play_count,
  updatedAt: new Date(r.updated_at).toISOString(),
});
const toFile = (r: Record<string, any>): SoundFile => ({ id: Number(r.id), name: r.name, url: publicUrl(r.object_key), duration: Number(r.duration), bytes: r.bytes });

async function json<T>(c: Context): Promise<T> {
  try {
    return (await c.req.json()) as T;
  } catch {
    throw new HTTPException(400, { message: "Invalid JSON body." });
  }
}
const text = (v: unknown, max: number) => (typeof v === "string" ? v.replace(/\s+/g, " ").trim().slice(0, max) : "");
const maybeUser = (c: Context) => auth.requireUser(c).catch(() => null);
const kindOf = (v: unknown): SoundPackKind => (v === "board" ? "board" : v === "music" ? "music" : (() => {
  throw new HTTPException(400, { message: "Pick music or soundboard." });
})());

/** A pack the user may see: public (and not hidden), official, or their own. */
async function loadPack(id: string, userId: string | null, opts: { mine?: boolean } = {}) {
  const { rows } = await pool.query(`SELECT ${cols}, p.hidden FROM sound_packs p WHERE p.id = $1`, [id]);
  const r = rows[0];
  const mine = !!r && !!userId && r.owner_id === userId;
  if (!r || (opts.mine ? !mine : !(mine || r.is_official || (r.is_public && !r.hidden)))) throw new HTTPException(404, { message: "Sound pack not found." });
  return { row: r, mine };
}

async function filesOf(packId: string): Promise<SoundFile[]> {
  const { rows } = await pool.query("SELECT id, name, object_key, duration, bytes FROM sound_files WHERE pack_id = $1 AND ready ORDER BY position, id", [packId]);
  return rows.map(toFile);
}

/** Recount a pack's ready files (after one is added or removed). */
const recount = (packId: string) =>
  pool.query(
    `UPDATE sound_packs SET file_count = (SELECT count(*) FROM sound_files WHERE pack_id = $1 AND ready),
       bytes = (SELECT coalesce(sum(bytes), 0) FROM sound_files WHERE pack_id = $1), updated_at = now() WHERE id = $1`,
    [packId],
  );

export function soundRoutes(app: Hono) {
  /** Packs to browse ("public": official and public ones) or the user's own ("mine"). */
  app.get("/sound-packs", async (c) => {
    const scope = c.req.query("scope") === "mine" ? "mine" : "public";
    const kind = c.req.query("kind");
    const q = text(c.req.query("q"), 60);
    const params: unknown[] = [];
    const where: string[] = [];
    if (scope === "mine") {
      const u = await auth.requireUser(c);
      params.push(u.id);
      where.push(`p.owner_id = $${params.length}`);
    } else where.push("(p.is_official OR (p.is_public AND NOT p.hidden))");
    if (kind === "music" || kind === "board") {
      params.push(kind);
      where.push(`p.kind = $${params.length}`);
    }
    if (q) {
      params.push(`%${q.replace(/[%_\\]/g, (m) => "\\" + m)}%`);
      where.push(`(p.name ILIKE $${params.length} OR p.description ILIKE $${params.length})`);
    }
    // a pack with nothing in it isn't worth showing anyone but its maker
    if (scope === "public") where.push("(p.file_count > 0 OR p.youtube IS NOT NULL)");
    const { rows } = await pool.query(
      `SELECT ${cols} FROM sound_packs p WHERE ${where.join(" AND ")} ORDER BY p.is_official DESC, p.play_count DESC, p.updated_at DESC LIMIT 100`,
      params,
    );
    return c.json(rows.map(toSummary));
  });

  app.get("/sound-packs/:id", async (c) => {
    const u = await maybeUser(c);
    const { row } = await loadPack(c.req.param("id"), u?.id ?? null);
    const pack: SoundPack = { ...toSummary(row), files: await filesOf(row.id) };
    return c.json(pack);
  });

  app.post("/sound-packs", async (c) => {
    const u = await auth.requireUser(c);
    const b = await json<{ kind?: string; name?: string; description?: string; isPublic?: boolean; youtube?: string }>(c);
    const kind = kindOf(b.kind);
    const name = text(b.name, 60);
    if (!name) throw new HTTPException(400, { message: "Give your pack a name." });
    let youtube: RoomMusic | null = null;
    if (b.youtube?.trim()) {
      if (kind !== "music") throw new HTTPException(400, { message: "Only music packs can be a YouTube playlist." });
      youtube = parseYouTube(b.youtube);
      if (!youtube) throw new HTTPException(400, { message: "That's not a YouTube playlist or video link." });
    }
    const { rows: n } = await pool.query("SELECT count(*)::int AS n FROM sound_packs WHERE owner_id = $1", [u.id]);
    if (n[0].n >= SOUND_LIMITS.packs) throw new HTTPException(400, { message: `You can have up to ${SOUND_LIMITS.packs} sound packs. Delete one first.` });
    const id = `sp_${randomUUID().replace(/-/g, "").slice(0, 16)}`;
    const { rows } = await pool.query(
      `INSERT INTO sound_packs (id, kind, owner_id, owner_name, name, description, is_public, youtube)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING ${cols.replace(/p\./g, "")}`,
      [id, kind, u.id, u.name, name, text(b.description, 240), b.isPublic === true, youtube ? JSON.stringify(youtube) : null],
    );
    return c.json({ ...toSummary(rows[0]), files: [] } satisfies SoundPack);
  });

  app.patch("/sound-packs/:id", async (c) => {
    const u = await auth.requireUser(c);
    const { row } = await loadPack(c.req.param("id"), u.id, { mine: true });
    const b = await json<{ name?: string; description?: string; isPublic?: boolean; youtube?: string | null }>(c);
    const name = b.name !== undefined ? text(b.name, 60) : row.name;
    if (!name) throw new HTTPException(400, { message: "Give your pack a name." });
    let youtube = row.youtube;
    if (b.youtube !== undefined) {
      if (row.kind !== "music") throw new HTTPException(400, { message: "Only music packs can be a YouTube playlist." });
      youtube = b.youtube?.trim() ? parseYouTube(b.youtube) : null;
      if (b.youtube?.trim() && !youtube) throw new HTTPException(400, { message: "That's not a YouTube playlist or video link." });
    }
    const { rows } = await pool.query(
      `UPDATE sound_packs SET name = $2, description = $3, is_public = $4, youtube = $5, owner_name = $6, updated_at = now()
       WHERE id = $1 RETURNING ${cols.replace(/p\./g, "")}`,
      [row.id, name, b.description !== undefined ? text(b.description, 240) : row.description, b.isPublic ?? row.is_public, youtube ? JSON.stringify(youtube) : null, u.name],
    );
    return c.json({ ...toSummary(rows[0]), files: await filesOf(row.id) } satisfies SoundPack);
  });

  app.delete("/sound-packs/:id", async (c) => {
    const u = await auth.requireUser(c);
    const { row } = await loadPack(c.req.param("id"), u.id, { mine: true });
    const { rows } = await pool.query("DELETE FROM sound_files WHERE pack_id = $1 RETURNING object_key", [row.id]);
    await pool.query("DELETE FROM sound_packs WHERE id = $1", [row.id]);
    await Promise.all(rows.map((r) => deleteObject(r.object_key)));
    return c.json({ ok: true });
  });

  /** Start an upload: checks the limits, then hands back a signed link to send the file to. */
  app.post("/sound-packs/:id/files", async (c) => {
    const u = await auth.requireUser(c);
    const keys = await storageKeys();
    if (!keys) throw new HTTPException(503, { message: "Uploads aren't set up on this server yet." });
    const { row } = await loadPack(c.req.param("id"), u.id, { mine: true });
    if (row.youtube) throw new HTTPException(400, { message: "This pack plays a YouTube playlist. Make a new pack for your own tracks." });
    const b = await json<{ name?: string; type?: string; bytes?: number; duration?: number }>(c);
    const kind = row.kind as SoundPackKind;
    const limits = SOUND_LIMITS[kind];
    const type = String(b.type ?? "").toLowerCase();
    // MP3 only: it's the one format every player can play (the game converts other files first)
    const ext = SOUND_TYPES[type];
    if (ext !== "mp3") throw new HTTPException(400, { message: "Sound packs take MP3 files. Update the game and it converts other files for you." });
    const bytes = Math.round(Number(b.bytes));
    if (!(bytes > 0)) throw new HTTPException(400, { message: "That file is empty." });
    if (bytes > limits.fileBytes) throw new HTTPException(413, { message: `Files can be up to ${Math.round(limits.fileBytes / 1024 / 1024)} MB${kind === "board" ? " for the soundboard" : ""}.` });
    const duration = Number(b.duration);
    if (!(duration > 0)) throw new HTTPException(400, { message: "That file doesn't seem to play." });
    if (kind === "board" && duration > SOUND_LIMITS.board.seconds + 0.5)
      throw new HTTPException(400, { message: `Soundboard clips can be up to ${SOUND_LIMITS.board.seconds} seconds.` });
    // uploads that never finished (an hour on) don't count
    const stale = await pool.query("DELETE FROM sound_files WHERE pack_id = $1 AND NOT ready AND created_at < now() - interval '1 hour' RETURNING object_key", [row.id]);
    await Promise.all(stale.rows.map((r) => deleteObject(r.object_key)));
    const { rows: counts } = await pool.query(
      `SELECT (SELECT count(*)::int FROM sound_files WHERE pack_id = $1) AS files,
              (SELECT coalesce(sum(f.bytes), 0)::bigint FROM sound_files f JOIN sound_packs p ON p.id = f.pack_id WHERE p.owner_id = $2) AS used`,
      [row.id, u.id],
    );
    if (counts[0].files >= limits.files) throw new HTTPException(400, { message: `A ${kind === "music" ? "music" : "soundboard"} pack holds up to ${limits.files} files.` });
    if (Number(counts[0].used) + bytes > SOUND_LIMITS.userBytes)
      throw new HTTPException(400, { message: `Your uploads can take up to ${SOUND_LIMITS.userBytes / 1024 / 1024} MB in all. Delete something first.` });
    const name = text(b.name, 80).replace(/\.[a-z0-9]{2,5}$/i, "") || "Sound";
    const key = `${kind}/${row.id}/${randomUUID()}.${ext}`;
    const { rows } = await pool.query(
      `INSERT INTO sound_files (pack_id, name, object_key, mime, bytes, duration, position)
       VALUES ($1, $2, $3, $4, $5, $6, (SELECT coalesce(max(position), 0) + 1 FROM sound_files WHERE pack_id = $1)) RETURNING id`,
      [row.id, name, key, type, bytes, Math.round(duration * 10) / 10],
    );
    const upload = presign(keys, "PUT", key, { expires: 15 * 60, headers: { "content-type": type } });
    return c.json({ fileId: Number(rows[0].id), upload });
  });

  /** The upload finished: check the file really is there, the size we agreed, then it's in. */
  app.post("/sound-packs/:id/files/:fid/done", async (c) => {
    const u = await auth.requireUser(c);
    const { row } = await loadPack(c.req.param("id"), u.id, { mine: true });
    const { rows } = await pool.query("SELECT id, object_key, bytes, mime, ready FROM sound_files WHERE id = $1 AND pack_id = $2", [Number(c.req.param("fid")), row.id]);
    const f = rows[0];
    if (!f) throw new HTTPException(404, { message: "Upload not found." });
    if (!f.ready) {
      const head = await headObject(f.object_key);
      if (!head) throw new HTTPException(400, { message: "The file didn't arrive. Try again." });
      if (head.bytes !== f.bytes) {
        await deleteObject(f.object_key);
        await pool.query("DELETE FROM sound_files WHERE id = $1", [f.id]);
        throw new HTTPException(400, { message: "That upload didn't match the file. Try again." });
      }
      await pool.query("UPDATE sound_files SET ready = true WHERE id = $1", [f.id]);
      await recount(row.id);
    }
    return c.json({ ...toSummary((await loadPack(row.id, u.id)).row), files: await filesOf(row.id) } satisfies SoundPack);
  });

  app.patch("/sound-packs/:id/files/:fid", async (c) => {
    const u = await auth.requireUser(c);
    const { row } = await loadPack(c.req.param("id"), u.id, { mine: true });
    const b = await json<{ name?: string }>(c);
    const name = text(b.name, 80);
    if (!name) throw new HTTPException(400, { message: "Give it a name." });
    await pool.query("UPDATE sound_files SET name = $3 WHERE id = $1 AND pack_id = $2", [Number(c.req.param("fid")), row.id, name]);
    return c.json({ ...toSummary(row), files: await filesOf(row.id) } satisfies SoundPack);
  });

  app.delete("/sound-packs/:id/files/:fid", async (c) => {
    const u = await auth.requireUser(c);
    const { row } = await loadPack(c.req.param("id"), u.id, { mine: true });
    const { rows } = await pool.query("DELETE FROM sound_files WHERE id = $1 AND pack_id = $2 RETURNING object_key", [Number(c.req.param("fid")), row.id]);
    if (rows[0]) await deleteObject(rows[0].object_key);
    await recount(row.id);
    return c.json({ ...toSummary((await loadPack(row.id, u.id)).row), files: await filesOf(row.id) } satisfies SoundPack);
  });

  app.post("/sound-packs/:id/report", async (c) => {
    const u = await auth.requireUser(c);
    const id = c.req.param("id");
    const b = await json<{ reason?: string }>(c);
    const { rows } = await pool.query("SELECT owner_id, is_official FROM sound_packs WHERE id = $1", [id]);
    if (!rows[0]) throw new HTTPException(404, { message: "Sound pack not found." });
    if (rows[0].is_official) throw new HTTPException(400, { message: "Official packs can't be reported." });
    if (rows[0].owner_id === u.id) throw new HTTPException(400, { message: "That's your own pack." });
    await tx(async (cl) => {
      await cl.query(`INSERT INTO reports (kind, target, reporter, reason) VALUES ('sound', $1, $2, $3) ON CONFLICT DO NOTHING`, [id, u.id, text(b.reason, 200)]);
      await cl.query(`UPDATE sound_packs SET hidden = true WHERE id = $1 AND (SELECT count(*) FROM reports WHERE kind = 'sound' AND target = $1) >= $2`, [id, REPORTS_TO_HIDE]);
    });
    return c.json({ ok: true });
  });
}

/** A music pack as room music, for the host (their own packs, official or public ones). */
export async function packMusic(packId: string, userId: string): Promise<RoomMusic> {
  const { row } = await loadPack(packId, userId);
  if (row.kind !== "music") throw new HTTPException(400, { message: "That's a soundboard pack, not music." });
  await pool.query("UPDATE sound_packs SET play_count = play_count + 1 WHERE id = $1", [row.id]);
  if (row.youtube) return { ...(row.youtube as RoomMusic), name: row.name } as RoomMusic;
  const files = await filesOf(row.id);
  if (!files.length) throw new HTTPException(400, { message: "That pack has no tracks yet." });
  return { kind: "pack", id: row.id, name: row.name, tracks: files.map((f) => ({ name: f.name, url: f.url })) };
}

/** A clip from a soundboard pack the player may use (their own, official or public). */
export async function packClip(fileId: number, userId: string): Promise<BoardSound> {
  if (!Number.isInteger(fileId) || fileId <= 0) throw new HTTPException(400, { message: "Pick a sound." });
  const { rows } = await pool.query(
    `SELECT f.id, f.name, f.object_key, f.duration, p.id AS pack_id, p.name AS pack_name, p.owner_name, p.owner_id, p.is_public, p.is_official, p.hidden
     FROM sound_files f JOIN sound_packs p ON p.id = f.pack_id WHERE f.id = $1 AND f.ready AND p.kind = 'board'`,
    [fileId],
  );
  const r = rows[0];
  if (!r || !(r.owner_id === userId || r.is_official || (r.is_public && !r.hidden))) throw new HTTPException(404, { message: "That sound isn't available." });
  pool.query("UPDATE sound_packs SET play_count = play_count + 1 WHERE id = $1", [r.pack_id]).catch(() => {});
  return {
    id: Number(r.id),
    name: r.name,
    user: r.owner_name ?? "",
    license: "",
    preview: publicUrl(r.object_key),
    duration: Math.min(Number(r.duration) || SOUND_LIMITS.board.seconds, SOUND_LIMITS.board.seconds),
    pack: r.pack_name,
  };
}
