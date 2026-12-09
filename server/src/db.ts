import pg from "pg";
import { attachDatabasePool } from "@neon/functions";
import base from "../../shared/packs/base.json";
import office from "../../shared/packs/office.json";
import afterdark from "../../shared/packs/afterdark.json";
import hangover from "../../shared/packs/hangover.json";
import type { PackData } from "../../shared/types";

export const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 5 });
attachDatabasePool(pool);

export const OFFICIAL_PACKS: PackData[] = [base as PackData, office as PackData, afterdark as PackData, hangover as PackData];

export async function tx<T>(fn: (c: pg.PoolClient) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const out = await fn(client);
    await client.query("COMMIT");
    return out;
  } catch (e) {
    await client.query("ROLLBACK").catch(() => {});
    throw e;
  } finally {
    client.release();
  }
}

let seeded: Promise<void> | null = null;

/** Insert/refresh the official packs once per isolate (cheap no-op when unchanged). */
export function ensureSeeded() {
  seeded ??= seedOfficial().catch((e) => {
    seeded = null;
    throw e;
  });
  return seeded;
}

async function seedOfficial() {
  for (const p of OFFICIAL_PACKS) {
    const { rows } = await pool.query(
      "SELECT prompt_count, response_count, name, description, nsfw FROM packs WHERE id = $1",
      [p.id],
    );
    const cur = rows[0];
    if (
      cur &&
      cur.prompt_count === p.prompts.length &&
      cur.response_count === p.responses.length &&
      cur.name === p.name &&
      cur.description === p.description &&
      cur.nsfw === !!p.nsfw
    )
      continue;
    await tx(async (c) => {
      await c.query(
        `INSERT INTO packs (id, owner_id, owner_name, name, description, is_public, is_official, prompt_count, response_count, nsfw)
         VALUES ($1, NULL, 'Read The Room', $2, $3, true, true, $4, $5, $6)
         ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, description = EXCLUDED.description,
           prompt_count = EXCLUDED.prompt_count, response_count = EXCLUDED.response_count, nsfw = EXCLUDED.nsfw, updated_at = now()`,
        [p.id, p.name, p.description, p.prompts.length, p.responses.length, !!p.nsfw],
      );
      await replaceCards(c, p.id, p.prompts, p.responses);
    });
  }
}

export async function replaceCards(
  c: pg.PoolClient,
  packId: string,
  prompts: { text: string; pick: number }[],
  responses: string[],
) {
  await c.query("DELETE FROM pack_cards WHERE pack_id = $1", [packId]);
  if (prompts.length)
    await c.query(
      `INSERT INTO pack_cards (pack_id, kind, text, pick, position)
       SELECT $1, 'prompt', t, p, ord - 1 FROM unnest($2::text[], $3::smallint[]) WITH ORDINALITY AS u(t, p, ord)`,
      [packId, prompts.map((p) => p.text), prompts.map((p) => p.pick)],
    );
  if (responses.length)
    await c.query(
      `INSERT INTO pack_cards (pack_id, kind, text, pick, position)
       SELECT $1, 'response', t, 1, ord - 1 FROM unnest($2::text[]) WITH ORDINALITY AS u(t, ord)`,
      [packId, responses],
    );
}

export async function loadPackData(ids: string[], userId: string | null): Promise<PackData[]> {
  const { rows: packs } = await pool.query(
    `SELECT id, name, description, nsfw FROM packs WHERE id = ANY($1::text[])
       AND ((is_public AND NOT hidden) OR owner_id = $2::uuid)`,
    [ids, userId],
  );
  if (packs.length === 0) return [];
  const { rows: cards } = await pool.query(
    `SELECT pack_id, kind, text, pick FROM pack_cards WHERE pack_id = ANY($1::text[]) ORDER BY pack_id, kind, position`,
    [packs.map((p) => p.id)],
  );
  return packs.map((p) => ({
    id: p.id,
    name: p.name,
    description: p.description,
    nsfw: p.nsfw,
    prompts: cards.filter((c) => c.pack_id === p.id && c.kind === "prompt").map((c) => ({ text: c.text, pick: c.pick })),
    responses: cards.filter((c) => c.pack_id === p.id && c.kind === "response").map((c) => c.text),
  }));
}
