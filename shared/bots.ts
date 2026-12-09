// Smarter bots: what to ask a language model, and how to read its answer.
// Pure functions, shared by the server (online rooms) and the client (offline games).
// The model only advises: every answer is checked against the bot's real hand or the real
// options, and anything missing or invalid falls back to the engine's normal bot moves.

export type BotWork =
  | {
      kind: "play";
      key: string;
      prompt: { text: string; pick: number };
      bots: { id: string; name: string; hand: { id: string; text: string }[] }[];
    }
  | { kind: "judge"; key: string; judge: string; prompt: { text: string; pick: number }; entries: string[][] }
  | { kind: "choose"; key: string; judge: string; prompts: { text: string; pick: number }[] }
  | {
      /** Table talk: a person said something in chat; maybe one bot answers. */
      kind: "chat";
      key: string;
      bots: { id: string; name: string }[];
      /** What's going on at the table, in a few words. */
      scene: string;
      /** The last few chat lines, oldest first. */
      lines: { name: string; text: string; bot?: boolean }[];
    };

export type BotPlan = {
  plays?: Record<string, string[]>;
  index?: number;
  /** play: what each bot says if its card wins (bot id -> line) */
  quips?: Record<string, string>;
  /** judge: what the judge says about the winner; choose: what the judge says about the prompt */
  quip?: string;
  /** play: one bot's trash talk, said as the cards go down */
  banter?: { by: string; text: string };
  /** chat: a bot's reply */
  say?: { by: string; text: string };
};

/** Longest line a bot may say in chat. */
export const QUIP_MAX = 90;

/** Limits for anything sent to the model (also enforced by the public endpoint). */
export const BRAIN_LIMITS = { bots: 8, hand: 14, entries: 12, prompts: 5, text: 240, lines: 10 };

// A light personality per bot name, so they don't all play alike.
const PERSONAS: Record<string, string> = {
  "Botany Bay": "a plant nerd: wholesome on the surface, quietly unhinged",
  "Sir Chips-a-Lot": "a pompous aristocrat who loves crude jokes delivered with dignity",
  "Glitchy Ritchie": "chaotic and random, loves absurd non sequiturs",
  "Unit 404": "deadpan and literal, goes for dry, dark understatement",
  Clanky: "a lovable dad-joke machine who still picks the dirtiest option when it fits",
  "Byte Me": "a sarcastic troll who plays the most savage card",
  RoboRita: "a party animal who goes for the most outrageous, NSFW combination",
  "Deep Blush": "easily embarrassed, but has a secret taste for innuendo",
  "Toaster Prime": "dramatic and over the top, picks for maximum shock",
  "Captain Captcha": "a pedant who loves clever wordplay and callbacks",
  "Data Dan": "plays the percentages: picks what the judge will most likely laugh at",
  "Wi-Fiona": "very online, loves cringe, memes and painfully relatable answers",
};
export const personaFor = (name: string) => PERSONAS[name] ?? "a funny, quick-witted card player";

const clip = (t: string) => t.replace(/\s+/g, " ").trim().slice(0, BRAIN_LIMITS.text);
const blanks = (pick: number) => (pick === 1 ? "1 answer" : `${pick} answers, in order`);

const SYSTEM =
  "You are playing a fill-in-the-blank party card game for adults. A prompt card has blanks (shown as _) " +
  "and players fill them with answer cards; the judge picks the funniest result. Crude, dark and edgy humour " +
  "is part of the game (all cards are pre-written). Be genuinely funny: favour surprising, specific, " +
  "well-matched combinations over safe ones. Reply with JSON only, no other text.";

/** Chat messages for one decision. */
export function brainMessages(w: BotWork): { role: "system" | "user"; content: string }[] {
  let user: string;
  if (w.kind === "play") {
    const lines = [`Prompt card (needs ${blanks(w.prompt.pick)}): "${clip(w.prompt.text)}"`, "", "Players and their hands:"];
    w.bots.forEach((b, i) => {
      lines.push(`B${i + 1} = ${b.name}, ${personaFor(b.name)}:`);
      b.hand.forEach((c, j) => lines.push(`  ${j + 1}) ${clip(c.text)}`));
    });
    const example = Object.fromEntries(w.bots.map((_, i) => [`B${i + 1}`, w.prompt.pick === 1 ? [1] : Array.from({ length: w.prompt.pick }, (_, k) => k + 1)]));
    const quips = Object.fromEntries(w.bots.map((_, i) => [`B${i + 1}`, "<short line>"]));
    lines.push(
      "",
      `For each player, pick ${w.prompt.pick === 1 ? "the one card" : `exactly ${w.prompt.pick} different cards, in blank order,`} from their own hand that makes the funniest completed card, in their own style. Players should not all go for the same joke.`,
      `Also write, for each player, one short in-character line (under 12 words, no hashtags) they'd say in the chat if their card wins.`,
      `And pick one player to trash-talk the table as they play (under 12 words, in character, without giving their card away) as "banter".`,
      `Answer as JSON mapping player to card numbers, plus "quips" and "banter", e.g. ${JSON.stringify({ ...example, quips, banter: { by: "B1", text: "<short line>" } })}`,
    );
    user = lines.join("\n");
  } else if (w.kind === "judge") {
    user = [
      `You are ${w.judge}, ${personaFor(w.judge)}, judging this round.`,
      `Prompt: "${clip(w.prompt.text)}"`,
      "Completed cards:",
      ...w.entries.map((e, i) => `${i + 1}) ${clip(fill(w.prompt.text, e))}`),
      "",
      "Pick the funniest one, by your own taste, and write one short in-character line (under 12 words) about your pick for the chat.",
      'Answer as JSON: {"pick": <number>, "quip": "<short line>"}',
    ].join("\n");
  } else if (w.kind === "choose") {
    user = [
      `You are ${w.judge}, ${personaFor(w.judge)}, choosing this round's prompt card for the other players to answer.`,
      ...w.prompts.map((p, i) => `${i + 1}) ${clip(p.text)}`),
      "",
      "Pick the one with the most comic potential, and write one short in-character line (under 12 words) announcing it to the table.",
      'Answer as JSON: {"pick": <number>, "quip": "<short line>"}',
    ].join("\n");
  } else {
    const who = w.bots.map((b, i) => `B${i + 1} = ${b.name}, ${personaFor(b.name)}`);
    user = [
      `You voice the bot players at this table. ${clip(w.scene)}`,
      "Bots:",
      ...who,
      "",
      "Recent chat (oldest first):",
      ...w.lines.map((l) => `${clip(l.name)}${l.bot ? " (bot)" : ""}: ${clip(l.text)}`),
      "",
      "If a bot is addressed by name, that bot answers. Otherwise reply about half the time, when there's something fun to say.",
      "Replies are one short in-character line (under 15 words): banter, teasing, playful trash talk. Never repeat what was just said.",
      'Answer as JSON: {"by": "B<number>", "text": "<line>"} or {"skip": true}',
    ].join("\n");
  }
  return [
    { role: "system", content: SYSTEM },
    { role: "user", content: user },
  ];
}

function fill(prompt: string, answers: string[]) {
  const clean = answers.map((a) => a.replace(/\.$/, ""));
  if (!prompt.includes("_")) return `${prompt} ${answers.join(" ")}`;
  let i = 0;
  return prompt.replace(/_+/g, () => clean[i++] ?? "____");
}

/** The last {...} object in a reply (models sometimes wrap JSON in prose or code fences). */
function extractJson(text: string): unknown {
  const cleaned = text.replace(/<think>[\s\S]*?<\/think>/g, "");
  const matches = cleaned.match(/\{[\s\S]*\}/g);
  if (!matches) return null;
  for (const m of matches.reverse()) {
    try {
      return JSON.parse(m);
    } catch {
      /* try the next one */
    }
  }
  return null;
}

const asIndex = (v: unknown, n: number) => {
  const i = typeof v === "string" ? Number.parseInt(v, 10) : typeof v === "number" ? Math.round(v) : NaN;
  return i >= 1 && i <= n ? i - 1 : null;
};

/** A chat line from the model: one line, no markup, not too long. */
export function cleanQuip(v: unknown): string | undefined {
  if (typeof v !== "string" || /short line/i.test(v)) return undefined;
  const t = v
    .replace(/[\r\n\t]+/g, " ")
    .replace(/[<>`*_#]/g, "")
    .replace(/^["'\s]+|["'\s]+$/g, "")
    .replace(/\s+/g, " ")
    .trim();
  if (t.length < 2) return undefined;
  return t.length > QUIP_MAX ? t.slice(0, QUIP_MAX - 1).trimEnd() + "…" : t;
}

/** "B2" (or a bot's name) -> that bot's id. */
function botRef(bots: { id: string; name: string }[], v: unknown): string | undefined {
  if (typeof v !== "string") return undefined;
  const m = /^B(\d+)$/i.exec(v.trim());
  const bot = m ? bots[Number(m[1]) - 1] : bots.find((b) => b.name.toLowerCase() === v.trim().toLowerCase());
  return bot?.id;
}

/** Turn a model reply into a plan, keeping only valid choices. Returns null if nothing usable. */
export function parseBrainReply(w: BotWork, text: string): BotPlan | null {
  const data = extractJson(text) as Record<string, unknown> | null;
  if (!data || typeof data !== "object") return null;
  if (w.kind === "play") {
    const plays: Record<string, string[]> = {};
    w.bots.forEach((b, i) => {
      const raw = data[`B${i + 1}`] ?? data[b.name];
      const list = Array.isArray(raw) ? raw : raw != null ? [raw] : [];
      const ids: string[] = [];
      for (const v of list) {
        const j = asIndex(v, b.hand.length);
        if (j != null && !ids.includes(b.hand[j].id)) ids.push(b.hand[j].id);
      }
      if (ids.length === w.prompt.pick) plays[b.id] = ids;
    });
    if (!Object.keys(plays).length) return null;
    const raw = (data.quips ?? {}) as Record<string, unknown>;
    const quips: Record<string, string> = {};
    w.bots.forEach((b, i) => {
      const q = cleanQuip(raw && typeof raw === "object" ? (raw[`B${i + 1}`] ?? raw[b.name]) : undefined);
      if (q && plays[b.id]) quips[b.id] = q;
    });
    const plan: BotPlan = { plays };
    if (Object.keys(quips).length) plan.quips = quips;
    const b = data.banter as { by?: unknown; text?: unknown } | null;
    const by = b && typeof b === "object" ? botRef(w.bots, b.by) : undefined;
    const text = b && typeof b === "object" ? cleanQuip(b.text) : undefined;
    if (by && text) plan.banter = { by, text };
    return plan;
  }
  if (w.kind === "chat") {
    if (data.skip === true) return {};
    const by = botRef(w.bots, data.by);
    const text = cleanQuip(data.text);
    return by && text ? { say: { by, text } } : {};
  }
  const n = w.kind === "judge" ? w.entries.length : w.prompts.length;
  const index = asIndex(data.pick ?? data.index ?? data.choice, n);
  if (index == null) return null;
  const quip = cleanQuip(data.quip);
  return quip ? { index, quip } : { index };
}

/** Validate a request from an untrusted client (the public endpoint for offline games). */
export function sanitizeWork(input: unknown): BotWork | null {
  const w = input as Partial<BotWork> & Record<string, unknown>;
  if (!w || typeof w !== "object" || typeof w.key !== "string" || w.key.length > 40) return null;
  const str = (v: unknown) => (typeof v === "string" && v.trim() ? clip(v) : null);
  const prompt = (p: unknown) => {
    const o = p as { text?: unknown; pick?: unknown } | null;
    const text = str(o?.text);
    const pick = Number(o?.pick);
    return text && pick >= 1 && pick <= 3 ? { text, pick } : null;
  };
  if (w.kind === "play") {
    const pr = prompt(w.prompt);
    if (!pr || !Array.isArray(w.bots) || !w.bots.length || w.bots.length > BRAIN_LIMITS.bots) return null;
    const bots = [];
    for (const b of w.bots as unknown[]) {
      const o = b as { id?: unknown; name?: unknown; hand?: unknown };
      const id = str(o?.id);
      const name = str(o?.name);
      if (!id || !name || !Array.isArray(o.hand) || o.hand.length < pr.pick || o.hand.length > BRAIN_LIMITS.hand) return null;
      const hand = [];
      for (const c of o.hand as unknown[]) {
        const co = c as { id?: unknown; text?: unknown };
        const cid = str(co?.id);
        const text = str(co?.text);
        if (!cid || !text) return null;
        hand.push({ id: cid, text });
      }
      bots.push({ id, name, hand });
    }
    return { kind: "play", key: w.key, prompt: pr, bots };
  }
  if (w.kind === "judge") {
    const pr = prompt(w.prompt);
    const judge = str(w.judge);
    if (!pr || !judge || !Array.isArray(w.entries) || !w.entries.length || w.entries.length > BRAIN_LIMITS.entries) return null;
    const entries: string[][] = [];
    for (const e of w.entries as unknown[]) {
      if (!Array.isArray(e) || !e.length || e.length > 3) return null;
      const texts = e.map(str);
      if (texts.some((t) => !t)) return null;
      entries.push(texts as string[]);
    }
    return { kind: "judge", key: w.key, judge, prompt: pr, entries };
  }
  if (w.kind === "choose") {
    const judge = str(w.judge);
    if (!judge || !Array.isArray(w.prompts) || !w.prompts.length || w.prompts.length > BRAIN_LIMITS.prompts) return null;
    const prompts = (w.prompts as unknown[]).map(prompt);
    if (prompts.some((p) => !p)) return null;
    return { kind: "choose", key: w.key, judge, prompts: prompts as { text: string; pick: number }[] };
  }
  if (w.kind === "chat") {
    const scene = str(w.scene) ?? "";
    if (!Array.isArray(w.bots) || !w.bots.length || w.bots.length > BRAIN_LIMITS.bots) return null;
    if (!Array.isArray(w.lines) || !w.lines.length || w.lines.length > BRAIN_LIMITS.lines) return null;
    const bots = [];
    for (const b of w.bots as unknown[]) {
      const o = b as { id?: unknown; name?: unknown };
      const id = str(o?.id);
      const name = str(o?.name);
      if (!id || !name) return null;
      bots.push({ id, name });
    }
    const lines = [];
    for (const l of w.lines as unknown[]) {
      const o = l as { name?: unknown; text?: unknown; bot?: unknown };
      const name = str(o?.name);
      const text = str(o?.text);
      if (!name || !text) return null;
      lines.push({ name, text, bot: o.bot === true });
    }
    return { kind: "chat", key: w.key, bots, scene, lines };
  }
  return null;
}
