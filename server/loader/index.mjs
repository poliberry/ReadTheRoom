// Read The Room — Neon Function loader.
//
// The real game server bundle is stored in Postgres (table server_bundles) and loaded at
// runtime. New versions are uploaded to POST /__deploy with `Authorization: Bearer $DEPLOY_TOKEN`
// (see server/deploy.mjs and .github/workflows/deploy-server.yml). This keeps the deployed
// function tiny and lets CI ship server updates without the Neon API.
//
// Zero dependencies: queries go over Neon's HTTP SQL endpoint with fetch.
import { createHash, timingSafeEqual } from "node:crypto";
import { writeFile, mkdir } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const DB_URL = process.env.DATABASE_URL_UNPOOLED || process.env.DATABASE_URL || "";
const SQL_ENDPOINT = (() => {
  try {
    return `https://${new URL(DB_URL).hostname.replace(/^[^.]+\./, "api.")}/sql`;
  } catch {
    return "";
  }
})();
const CHECK_EVERY_MS = 20000;

async function sql(query, params = []) {
  const r = await fetch(SQL_ENDPOINT, {
    method: "POST",
    headers: { "Neon-Connection-String": DB_URL, "Content-Type": "application/json" },
    body: JSON.stringify({ query, params }),
  });
  const body = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`sql ${r.status}: ${body.message ?? JSON.stringify(body)}`);
  return body.rows ?? [];
}

let ready = null;
async function ensureTable() {
  ready ??= sql(
    `CREATE TABLE IF NOT EXISTS server_bundles (id bigserial PRIMARY KEY, sha256 text NOT NULL UNIQUE, code text NOT NULL, created_at timestamptz NOT NULL DEFAULT now())`,
  ).catch((e) => {
    ready = null;
    throw e;
  });
  return ready;
}

let loaded = null; // { sha, handler }
let lastCheck = 0;
let loading = null;

async function load() {
  await ensureTable();
  const [latest] = await sql(`SELECT sha256 FROM server_bundles ORDER BY id DESC LIMIT 1`);
  lastCheck = Date.now();
  if (!latest) return null;
  if (loaded?.sha === latest.sha256) return loaded.handler;
  const [row] = await sql(`SELECT code FROM server_bundles WHERE sha256 = $1`, [latest.sha256]);
  const dir = join(tmpdir(), "rtr");
  await mkdir(dir, { recursive: true });
  const file = join(dir, `server-${latest.sha256.slice(0, 16)}.mjs`);
  await writeFile(file, row.code);
  const mod = await import(pathToFileURL(file).href);
  const handler = mod.default;
  loaded = { sha: latest.sha256, handler };
  return handler;
}

async function getHandler() {
  if (loaded && Date.now() - lastCheck < CHECK_EVERY_MS) return loaded.handler;
  loading ??= load().finally(() => (loading = null));
  try {
    return await loading;
  } catch (e) {
    if (loaded) return loaded.handler; // keep serving the last good version
    throw e;
  }
}

function authorized(req) {
  const token = process.env.DEPLOY_TOKEN || "";
  const h = req.headers.get("authorization") || "";
  if (!token || !h.startsWith("Bearer ")) return false;
  const a = Buffer.from(h.slice(7));
  const b = Buffer.from(token);
  return a.length === b.length && timingSafeEqual(a, b);
}

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json", "access-control-allow-origin": "*" } });

export default {
  async fetch(req) {
    const url = new URL(req.url);
    if (url.pathname === "/__deploy" && req.method === "POST") {
      if (!authorized(req)) return json({ error: "unauthorized" }, 401);
      const code = await req.text();
      if (code.length < 100) return json({ error: "empty bundle" }, 400);
      const sha = createHash("sha256").update(code).digest("hex");
      await ensureTable();
      await sql(`INSERT INTO server_bundles (sha256, code) VALUES ($1, $2) ON CONFLICT (sha256) DO NOTHING`, [sha, code]);
      await sql(`DELETE FROM server_bundles WHERE id NOT IN (SELECT id FROM server_bundles ORDER BY id DESC LIMIT 5)`);
      lastCheck = 0;
      await getHandler();
      return json({ ok: true, sha256: sha });
    }
    if (url.pathname === "/__version") {
      lastCheck = 0;
      await getHandler().catch(() => null);
      return json({ sha256: loaded?.sha ?? null });
    }
    let handler;
    try {
      handler = await getHandler();
    } catch (e) {
      console.error(e);
      return json({ error: "Server is starting, try again shortly." }, 503);
    }
    if (!handler) return json({ error: "No server bundle deployed yet." }, 503);
    return handler.fetch(req);
  },
};
