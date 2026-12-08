// Auth proxy for Neon Auth (Managed Better Auth).
//
// Desktop webviews (tauri://localhost) cannot reliably hold the third-party HttpOnly session
// cookie that Neon Auth uses, so the client never talks to Neon Auth directly. Instead this
// function signs users in server-side, hands the client the opaque session token to keep, and
// exchanges it for short-lived (15 min) JWTs that all game endpoints verify.

import type { Context } from "hono";
import { HTTPException } from "hono/http-exception";
import { createRemoteJWKSet, jwtVerify } from "jose";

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

export async function signUp(c: Context, email: string, password: string, name: string) {
  const origin = authOrigin(c.req.raw);
  const r = await upstream("/sign-up/email", { method: "POST", origin, body: JSON.stringify({ email, password, name }) });
  if (!r.ok) await errorFrom(r);
  let session = sessionFromSetCookie(r);
  if (!session) {
    // e.g. email verification required: try signing in right away
    return signIn(c, email, password);
  }
  const t = await jwtFor(session, origin);
  if (!t) throw new HTTPException(500, { message: "Could not create session" });
  return { session, ...t };
}

export async function signIn(c: Context, email: string, password: string) {
  const origin = authOrigin(c.req.raw);
  const r = await upstream("/sign-in/email", { method: "POST", origin, body: JSON.stringify({ email, password, rememberMe: true }) });
  if (!r.ok) await errorFrom(r);
  const session = sessionFromSetCookie(r);
  if (!session) throw new HTTPException(500, { message: "Sign-in returned no session" });
  const t = await jwtFor(session, origin);
  if (!t) throw new HTTPException(500, { message: "Could not create session" });
  return { session, ...t };
}

export async function refresh(c: Context, session: string) {
  const t = await jwtFor(session, authOrigin(c.req.raw));
  if (!t) throw new HTTPException(401, { message: "Session expired. Please sign in again." });
  return t;
}

export async function signOut(c: Context, session: string) {
  await upstream("/sign-out", { method: "POST", body: "{}", session, origin: authOrigin(c.req.raw) }).catch(() => {});
}

export async function requireUser(c: Context): Promise<AuthUser> {
  const h = c.req.header("authorization");
  if (!h?.toLowerCase().startsWith("bearer ")) throw new HTTPException(401, { message: "Sign in required." });
  jwks ??= createRemoteJWKSet(new URL(process.env.NEON_AUTH_JWKS_URL ?? `${AUTH_BASE}/.well-known/jwks.json`));
  const iss = new URL(AUTH_BASE).origin;
  try {
    const { payload } = await jwtVerify(h.slice(7), jwks, { issuer: iss, audience: iss });
    if (!payload.sub) throw new Error("no sub");
    return { id: payload.sub, name: String(payload.name ?? "Player"), email: String(payload.email ?? "") };
  } catch {
    throw new HTTPException(401, { message: "Session expired." });
  }
}
