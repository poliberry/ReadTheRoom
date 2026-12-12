// Auth proxy: Wildmouth game services (see below), or Neon Auth (Managed Better Auth) before it.
//
// Desktop webviews (tauri://localhost) cannot reliably hold the third-party HttpOnly session
// cookie that Neon Auth uses, so the client never talks to Neon Auth directly. Instead this
// function signs users in server-side, hands the client the opaque session token to keep, and
// exchanges it for short-lived (15 min) JWTs that all game endpoints verify.

import type { Context } from "hono";
import { HTTPException } from "hono/http-exception";
import { createRemoteJWKSet, decodeJwt, jwtVerify } from "jose";
import { pool } from "./db";

const AUTH_BASE = process.env.NEON_AUTH_BASE_URL ?? "";
const COOKIE = "__Secure-neon-auth.session_token";

let jwks: ReturnType<typeof createRemoteJWKSet> | null = null;

export interface AuthUser {
  id: string;
  name: string;
  email: string;
}

function authOrigin(req?: Request) {
  // Must be a trusted domain in Neon Auth. Defaults to this function's own origin.
  if (process.env.AUTH_PROXY_ORIGIN) return process.env.AUTH_PROXY_ORIGIN;
  if (req) return new URL(req.url).origin.replace(/^http:/, "https:");
  return "";
}

async function upstream(path: string, init: RequestInit & { session?: string; origin: string }) {
  const h = new Headers(init.headers);
  h.set("Origin", init.origin);
  h.set("x-neon-auth-middleware", "true");
  if (init.body) h.set("Content-Type", "application/json");
  if (init.session) h.set("Cookie", `${COOKIE}=${init.session}`);
  return fetch(`${AUTH_BASE}${path}`, { ...init, headers: h });
}

function sessionFromSetCookie(res: Response): string | undefined {
  for (const sc of res.headers.getSetCookie()) {
    const [pair] = sc.split(";");
    const i = pair.indexOf("=");
    const name = pair.slice(0, i).trim();
    if (name === COOKIE || name.endsWith("neon-auth.session_token")) return pair.slice(i + 1);
  }
  return undefined;
}

async function jwtFor(session: string, origin: string) {
  const r = await upstream("/get-session", { session, origin });
  if (!r.ok) return null;
  const body = (await r.json().catch(() => null)) as { user?: { id: string; name: string; email: string } } | null;
  if (!body?.user) return null;
  let jwt = r.headers.get("set-auth-jwt");
  if (!jwt) {
    const t = await upstream("/token", { session, origin });
    if (t.ok) jwt = ((await t.json()) as { token?: string }).token ?? null;
  }
  if (!jwt) return null;
  return { jwt, user: { id: body.user.id, name: body.user.name, email: body.user.email } };
}

async function errorFrom(r: Response): Promise<never> {
  const body = (await r.json().catch(() => ({}))) as { message?: string; code?: string };
  const msg = body.message || body.code || `Auth error (${r.status})`;
  throw new HTTPException((r.status >= 400 && r.status < 600 ? r.status : 500) as 400, { message: msg });
}

async function neonSignUp(c: Context, email: string, password: string, name: string) {
  const origin = authOrigin(c.req.raw);
  const r = await upstream("/sign-up/email", { method: "POST", origin, body: JSON.stringify({ email, password, name }) });
  if (!r.ok) await errorFrom(r);
  let session = sessionFromSetCookie(r);
  if (!session) {
    // e.g. email verification required: try signing in right away
    return neonSignIn(c, email, password);
  }
  const t = await jwtFor(session, origin);
  if (!t) throw new HTTPException(500, { message: "Could not create session" });
  return { session, ...t };
}

async function neonSignIn(c: Context, email: string, password: string) {
  const origin = authOrigin(c.req.raw);
  const r = await upstream("/sign-in/email", { method: "POST", origin, body: JSON.stringify({ email, password, rememberMe: true }) });
  if (!r.ok) await errorFrom(r);
  const session = sessionFromSetCookie(r);
  if (!session) throw new HTTPException(500, { message: "Sign-in returned no session" });
  const t = await jwtFor(session, origin);
  if (!t) throw new HTTPException(500, { message: "Could not create session" });
  return { session, ...t };
}

async function neonRefresh(c: Context, session: string) {
  const t = await jwtFor(session, authOrigin(c.req.raw));
  if (!t) throw new HTTPException(401, { message: "Session expired. Please sign in again." });
  return t;
}

async function neonSignOut(c: Context, session: string) {
  await upstream("/sign-out", { method: "POST", body: "{}", session, origin: authOrigin(c.req.raw) }).catch(() => {});
}

// ---------------------------------------------------------------- Wildmouth Account (game services)
//
// Wildmouth game services now holds every Wildmouth Account (the same user ids, password hashes
// and sessions, copied from Neon Auth). When the setting GAME_SERVICES_URL is set (environment, or
// private.settings so it can be flipped from the Neon console without a redeploy), the /auth/
// routes forward to game services and its JWTs are accepted. Clients don't change: they keep one
// opaque session token and swap it for 15-minute JWTs at /auth/token, as before.
//   INSERT INTO private.settings (name, value) VALUES ('GAME_SERVICES_URL', 'https://api.wildmouth.games')
//   ON CONFLICT (name) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
// Removing the row (or setting it empty) points sign-in back at Neon Auth. Neon Auth's JWTs stay
// accepted either way, so nobody is signed out mid-switch.

const GS_TTL_MS = 15_000;
let gsCached: { url: string | null; at: number } = { url: null, at: 0 };
async function gsUrl(): Promise<string | null> {
  const env = process.env.GAME_SERVICES_URL?.trim();
  if (env) return env.replace(/\/$/, "");
  if (Date.now() - gsCached.at < GS_TTL_MS) return gsCached.url;
  try {
    const { rows } = await pool.query("SELECT value FROM private.settings WHERE name = 'GAME_SERVICES_URL'");
    const v = (rows[0]?.value as string | undefined)?.trim() || null;
    gsCached = { url: v ? v.replace(/\/$/, "") : null, at: Date.now() };
  } catch {
    gsCached = { url: gsCached.url, at: Date.now() };
  }
  return gsCached.url;
}

// Issuers game services may sign with: its configured address, and its public address.
function gsIssuers(base: string) {
  const extra = (process.env.GAME_SERVICES_ISSUERS ?? "").split(",").map((s) => s.trim()).filter(Boolean);
  return [...new Set([new URL(base).origin, "https://api.wildmouth.games", ...extra])];
}

// A session token handed out by Neon Auth is a signed cookie value ("token.signature", maybe
// URL-encoded). Game services signs with its own secret, so send it the bare token.
function bareToken(session: string) {
  let s = session.trim();
  try {
    s = decodeURIComponent(s);
  } catch {}
  return s.split(".")[0];
}

async function gs(base: string, path: string, init: { method?: string; body?: unknown; session?: string } = {}) {
  const h = new Headers({ Origin: new URL(base).origin });
  if (init.body !== undefined) h.set("Content-Type", "application/json");
  if (init.session) h.set("Authorization", `Bearer ${bareToken(init.session)}`);
  return fetch(`${base}/v1/auth${path}`, {
    method: init.method ?? (init.body !== undefined ? "POST" : "GET"),
    headers: h,
    body: init.body !== undefined ? JSON.stringify(init.body) : undefined,
  });
}

async function gsJwtFor(base: string, session: string) {
  const r = await gs(base, "/get-session", { session });
  if (!r.ok) return null;
  const body = (await r.json().catch(() => null)) as { user?: { id: string; name: string; email: string } } | null;
  if (!body?.user) return null;
  let jwt = r.headers.get("set-auth-jwt");
  if (!jwt) {
    const t = await gs(base, "/token", { session });
    if (t.ok) jwt = ((await t.json()) as { token?: string }).token ?? null;
  }
  if (!jwt) return null;
  return { jwt, user: { id: body.user.id, name: body.user.name, email: body.user.email } };
}

async function gsSignedIn(base: string, r: Response) {
  if (!r.ok) await errorFrom(r);
  const body = (await r.json().catch(() => null)) as { token?: string } | null;
  const session = body?.token;
  if (!session) throw new HTTPException(500, { message: "Sign-in returned no session" });
  const t = await gsJwtFor(base, session);
  if (!t) throw new HTTPException(500, { message: "Could not create session" });
  return { session, ...t };
}

// ---------------------------------------------------------------- the /auth/ routes

export async function signUp(c: Context, email: string, password: string, name: string) {
  const base = await gsUrl();
  if (!base) return neonSignUp(c, email, password, name);
  return gsSignedIn(base, await gs(base, "/sign-up/email", { body: { email, password, name } }));
}

export async function signIn(c: Context, email: string, password: string) {
  const base = await gsUrl();
  if (!base) return neonSignIn(c, email, password);
  return gsSignedIn(base, await gs(base, "/sign-in/email", { body: { email, password, rememberMe: true } }));
}

export async function refresh(c: Context, session: string) {
  const base = await gsUrl();
  if (!base) return neonRefresh(c, session);
  const t = await gsJwtFor(base, session);
  if (t) return t;
  // A Neon Auth session made after the accounts were copied: let it carry on there.
  if (session.includes(".") || session.includes("%")) {
    const n = await jwtFor(session, authOrigin(c.req.raw)).catch(() => null);
    if (n) {
      console.warn("auth: session refreshed on Neon Auth (not yet in game services)");
      return n;
    }
  }
  throw new HTTPException(401, { message: "Session expired. Please sign in again." });
}

export async function signOut(c: Context, session: string) {
  const base = await gsUrl();
  if (!base) return neonSignOut(c, session);
  await gs(base, "/sign-out", { method: "POST", body: {}, session }).catch(() => {});
}

const gsJwks = new Map<string, ReturnType<typeof createRemoteJWKSet>>();

export async function requireUser(c: Context): Promise<AuthUser> {
  const h = c.req.header("authorization");
  if (!h?.toLowerCase().startsWith("bearer ")) throw new HTTPException(401, { message: "Sign in required." });
  const token = h.slice(7).trim();
  let iss = "";
  try {
    iss = String(decodeJwt(token).iss ?? "");
  } catch {
    throw new HTTPException(401, { message: "Session expired." });
  }
  try {
    const neonIss = AUTH_BASE ? new URL(AUTH_BASE).origin : "";
    let payload;
    if (iss && iss === neonIss) {
      jwks ??= createRemoteJWKSet(new URL(process.env.NEON_AUTH_JWKS_URL ?? `${AUTH_BASE}/.well-known/jwks.json`));
      ({ payload } = await jwtVerify(token, jwks, { issuer: neonIss, audience: neonIss }));
    } else {
      const base = await gsUrl();
      if (!base || !gsIssuers(base).includes(iss)) throw new Error("unknown issuer");
      let set = gsJwks.get(base);
      if (!set) gsJwks.set(base, (set = createRemoteJWKSet(new URL(`${base}/v1/auth/jwks`))));
      ({ payload } = await jwtVerify(token, set, { issuer: iss, audience: iss }));
    }
    if (!payload.sub) throw new Error("no sub");
    return { id: payload.sub, name: String(payload.name ?? "Player"), email: String(payload.email ?? "") };
  } catch {
    throw new HTTPException(401, { message: "Session expired." });
  }
}
