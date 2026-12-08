// Smarter bots, server side: ask a free OpenRouter model what the bots should do.
// Only free models are ever used: the model must be `openrouter/free` (a router that only picks
// free models) or a `:free` model, and every request also carries a $0 price cap, so OpenRouter
// refuses rather than bills if a paid model would ever be chosen.

import { brainMessages, parseBrainReply, type BotPlan, type BotWork } from "../../shared/bots";
import { pool } from "./db";

const ENDPOINT = "https://openrouter.ai/api/v1/chat/completions";
const DEFAULT_MODEL = "openrouter/free";
const TIMEOUT_MS = 11_000; // a little under the engine's BRAIN_GRACE_MS

const isFree = (m: string) => m === DEFAULT_MODEL || m.endsWith(":free");

function model(): string {
  const m = process.env.BOT_MODEL?.trim();
  if (m && isFree(m)) return m;
  if (m) console.warn(`BOT_MODEL "${m}" is not a free model; using ${DEFAULT_MODEL}`);
  return DEFAULT_MODEL;
}

// When OpenRouter's free-model quota runs out (429), stop asking until it resets, so bots go
// straight back to their normal moves instead of waiting on requests that will fail.
let pausedUntil = 0;
const COOLDOWN_MS = 15 * 60_000;

// The key comes from the OPENROUTER_API_KEY environment variable, or else from the database
// (private.settings), which can be set from the Neon console's SQL editor without a redeploy:
//   INSERT INTO private.settings (name, value) VALUES ('OPENROUTER_API_KEY', 'sk-or-...')
//   ON CONFLICT (name) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
const KEY_TTL_MS = 60_000;
let cachedKey: { value: string | null; at: number } = { value: null, at: 0 };
async function apiKey(): Promise<string | null> {
  if (process.env.OPENROUTER_API_KEY) return process.env.OPENROUTER_API_KEY;
  if (Date.now() - cachedKey.at < KEY_TTL_MS) return cachedKey.value;
  try {
    const { rows } = await pool.query("SELECT value FROM private.settings WHERE name = 'OPENROUTER_API_KEY'");
    cachedKey = { value: rows[0]?.value?.trim() || null, at: Date.now() };
  } catch {
    cachedKey = { value: null, at: Date.now() }; // table missing: same as no key
  }
  return cachedKey.value;
}

export const brainEnabled = async () => Date.now() >= pausedUntil && !!(await apiKey());

/** Ask the model; resolves to a validated plan, or null on any failure (bots then play as usual). */
export async function think(work: BotWork): Promise<BotPlan | null> {
  const key = await apiKey();
  if (!key) return null;
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), TIMEOUT_MS);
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
        model: model(),
        messages: brainMessages(work),
        temperature: 0.9,
        max_tokens: 400,
        reasoning: { enabled: false }, // thinking makes free models take 5-90s; without it they answer in ~1s
        provider: { max_price: { prompt: 0, completion: 0 }, allow_fallbacks: true },
      }),
    });
    if (res.status === 429) {
      const reset = Number(res.headers.get("x-ratelimit-reset"));
      pausedUntil = reset > Date.now() ? Math.min(reset, Date.now() + 24 * 3_600_000) : Date.now() + COOLDOWN_MS;
      console.warn(`bot brain: rate limited until ${new Date(pausedUntil).toISOString()}`);
    }
    if (!res.ok) {
      console.warn(`bot brain: HTTP ${res.status} ${(await res.text()).slice(0, 200)}`);
      return null;
    }
    const data = (await res.json()) as {
      model?: string;
      choices?: { message?: { content?: string | null } }[];
      usage?: { cost?: number };
    };
    if (data.usage?.cost) console.warn(`bot brain: ${data.model} reported a cost of ${data.usage.cost}`);
    const text = data.choices?.[0]?.message?.content ?? "";
    const plan = parseBrainReply(work, text);
    if (!plan) console.warn(`bot brain: unusable reply from ${data.model}: ${text.slice(0, 200)}`);
    return plan;
  } catch (e) {
    console.warn(`bot brain: ${(e as Error).name === "AbortError" ? "timed out" : (e as Error).message}`);
    return null;
  } finally {
    clearTimeout(timer);
  }
}
