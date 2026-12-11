// Smarter bots, server side: ask an OpenRouter model what the bots should do and say.
//
// The bots use DeepSeek V4.1 Flash (a paid model, a fraction of a cent per decision). Spending is
// bounded three ways: only models listed in PRICE_CAPS (or free ones) are ever used; every request
// carries a price cap, so OpenRouter refuses rather than bills more if only a pricier provider is
// up; and paid requests stop for the day after BOT_DAILY_PAID_CALLS (per server instance). After
// that, or when a paid request fails (no credit, say), the bots ask the free router instead, and
// when that runs out too, they play on their own.
//
// The model can be changed with BOT_MODEL (environment, or private.settings) to another listed
// or free model.

import { brainMessages, parseBrainReply, type BotPlan, type BotWork } from "../../shared/bots";
import { pool } from "./db";

// OPENROUTER_API_BASE points the bots at a stand-in server, for local tests.
const ENDPOINT = `${(process.env.OPENROUTER_API_BASE || "https://openrouter.ai/api/v1").replace(/\/$/, "")}/chat/completions`;
const FREE_MODEL = "openrouter/free";
const DEFAULT_MODEL = "deepseek/deepseek-v4.1-flash";
/** Highest price accepted per model, in dollars per million tokens (a little above the list price). */
const PRICE_CAPS: Record<string, { prompt: number; completion: number }> = {
  "deepseek/deepseek-v4.1-flash": { prompt: 0.15, completion: 0.6 },
};
const TIMEOUT_MS = 11_000; // a little under the engine's BRAIN_GRACE_MS
const DAILY_PAID_CALLS = Math.max(0, Number(process.env.BOT_DAILY_PAID_CALLS ?? 3000)) || 3000;

const isFree = (m: string) => m === FREE_MODEL || m.endsWith(":free");

// The OpenRouter key (and optionally BOT_MODEL) come from the environment, or else from the
// database (private.settings), which can be set from the Neon console's SQL editor without a redeploy:
//   INSERT INTO private.settings (name, value) VALUES ('OPENROUTER_API_KEY', 'sk-or-...')
//   ON CONFLICT (name) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
const SETTINGS_TTL_MS = 60_000;
let cached: { key: string | null; model: string | null; at: number } = { key: null, model: null, at: 0 };
async function settings() {
  if (Date.now() - cached.at < SETTINGS_TTL_MS) return cached;
  try {
    const { rows } = await pool.query("SELECT name, value FROM private.settings WHERE name IN ('OPENROUTER_API_KEY', 'BOT_MODEL')");
    const get = (n: string) => (rows.find((r) => r.name === n)?.value as string | undefined)?.trim() || null;
    cached = { key: get("OPENROUTER_API_KEY"), model: get("BOT_MODEL"), at: Date.now() };
  } catch {
    cached = { key: null, model: null, at: Date.now() }; // table missing: same as no key
  }
  return cached;
}
async function apiKey(): Promise<string | null> {
  return process.env.OPENROUTER_API_KEY?.trim() || (await settings()).key;
}
async function chosenModel(): Promise<string> {
  const m = process.env.BOT_MODEL?.trim() || (await settings()).model;
  if (!m) return DEFAULT_MODEL;
  if (isFree(m) || PRICE_CAPS[m]) return m;
  console.warn(`BOT_MODEL "${m}" has no price cap set; using ${DEFAULT_MODEL}`);
  return DEFAULT_MODEL;
}

// When a model's quota runs out (429), or the account can't pay (402), stop asking it for a while.
const paused: Record<"paid" | "free", number> = { paid: 0, free: 0 };
const COOLDOWN_MS = 15 * 60_000;
let day = "";
let paidToday = 0;
function paidAllowed() {
  const today = new Date().toISOString().slice(0, 10);
  if (today !== day) (day = today), (paidToday = 0);
  return paidToday < DAILY_PAID_CALLS && Date.now() >= paused.paid;
}

export const brainEnabled = async () => !!(await apiKey()) && (paidAllowed() || Date.now() >= paused.free);

/** Ask the model; resolves to a validated plan, or null on any failure (bots then play as usual). */
export async function think(work: BotWork): Promise<BotPlan | null> {
  const key = await apiKey();
  if (!key) return null;
  const started = Date.now();
  const primary = await chosenModel();
  const tries = [isFree(primary) ? null : paidAllowed() ? primary : null, Date.now() >= paused.free ? FREE_MODEL : null].filter(
    (m, i, all): m is string => !!m && all.indexOf(m) === i,
  );
  for (const m of tries) {
    const left = TIMEOUT_MS - (Date.now() - started);
    if (left < 1500) break;
    if (!isFree(m)) paidToday++;
    const plan = await ask(key, m, work, left);
    if (plan) return plan;
  }
  return null;
}

async function ask(key: string, model: string, work: BotWork, timeoutMs: number): Promise<BotPlan | null> {
  const free = isFree(model);
  const cap = free ? { prompt: 0, completion: 0 } : PRICE_CAPS[model];
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), timeoutMs);
  try {
    const res = await fetch(ENDPOINT, {
      method: "POST",
      signal: ctl.signal,
      headers: {
        authorization: `Bearer ${key}`,
        "content-type": "application/json",
        "x-title": "Read The Room",
      },
      body: JSON.stringify({
        model,
        messages: brainMessages(work),
        temperature: 0.9,
        max_tokens: 600,
        reasoning: { enabled: false }, // thinking makes models take 5-90s; without it they answer in ~1s
        provider: { max_price: cap, allow_fallbacks: true },
      }),
    });
    if (res.status === 429 || res.status === 402) {
      const reset = Number(res.headers.get("x-ratelimit-reset"));
      const until = reset > Date.now() ? Math.min(reset, Date.now() + 24 * 3_600_000) : Date.now() + (res.status === 402 ? 4 * COOLDOWN_MS : COOLDOWN_MS);
      paused[free ? "free" : "paid"] = until;
      console.warn(`bot brain: ${model} ${res.status === 402 ? "needs credit" : "rate limited"}; paused until ${new Date(until).toISOString()}`);
    }
    if (!res.ok) {
      console.warn(`bot brain: ${model} HTTP ${res.status} ${(await res.text()).slice(0, 200)}`);
      return null;
    }
    const data = (await res.json()) as {
      model?: string;
      choices?: { message?: { content?: string | null } }[];
      usage?: { cost?: number };
    };
    if (free && data.usage?.cost) console.warn(`bot brain: free model ${data.model} reported a cost of ${data.usage.cost}`);
    const text = data.choices?.[0]?.message?.content ?? "";
    const plan = parseBrainReply(work, text);
    if (!plan) console.warn(`bot brain: unusable reply from ${data.model}: ${text.slice(0, 200)}`);
    return plan;
  } catch (e) {
    console.warn(`bot brain: ${model} ${(e as Error).name === "AbortError" ? "timed out" : (e as Error).message}`);
    return null;
  } finally {
    clearTimeout(timer);
  }
}
