// What to ask the language model for bot moves, and how to read its answer.
// The model only advises: answers are checked against the real hand/options, with the engine as fallback.

import { EFFECTS, type BoardSound } from "./types";

export type TableSeat = { name: string; bot: boolean; score: number };

/** "mild": tease, don't roast (bots at lower Chaos levels). */
type Tone = { tone?: "mild" };

export type BotWork = (
  | {
      kind: "play";
      key: string;
      prompt: { text: string; pick: number };
      bots: { id: string; name: string; hand: { id: string; text: string }[] }[];
      /** This round, one bot may write its own answer card instead of playing one from its hand. */
      write?: boolean;
      /** Everyone at the table, for the trash talk. */
      players?: TableSeat[];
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
      /** What set the talk off: a person spoke (the default), a bot spoke, a round was won, the game ended. */
      event?: ChatEvent;
      /** Everyone at the table, with scores, so the bots can roast them by name. */
      players?: TableSeat[];
      /** What else the bots may do this time, besides talk. */
      can?: { effect?: boolean; sound?: boolean; card?: boolean };
      /** Chaos: what the perks and table events just did, in a few words. */
      chaos?: string;
      /** No lines wanted this time, only an effect or a sound (bots don't chat in Classic). */
      mute?: boolean;
    }
) &
  Tone;

export type ChatEvent = "reply" | "chatter" | "reveal" | "gameOver" | "chaos";
const CHAT_EVENTS: ChatEvent[] = ["reply", "chatter", "reveal", "gameOver", "chaos"];

/** Bots follow the room's Chaos level: Classic (Chaos off) is "off". */
export type BotLevel = "off" | "some" | "lots";

export interface BotRates {
  /** Share of chat moments a bot speaks up in: judge and winner lines, heckles, reactions, replies. */
  talk: number;
  /** Most lines in one exchange. */
  lines: number;
  /** Bots fire back at each other. */
  fireBack: boolean;
  /** Savage roasts, or milder teasing. */
  tone: "savage" | "mild";
  /** Chance bots react to a Chaos moment (an event, a steal, a Veto, a lost appeal...). */
  chaosLines: number;
  /** Chance a won round or a game's end lets the model set off a table effect, or play a soundboard clip. */
  effect: number;
  sound: number;
  /** Chance of a stock effect after a won round, when there's no model. */
  stockFx: number;
  /** Shortest gap between bot effects in a room. */
  fxGapMs: number;
  /** Chance a round lets one bot write its own answer and play it, and how many a game. */
  write: number;
  writes: number;
  /** Chance a bot exchange may add a new card to the decks, and how many a game. */
  deckCard: number;
  deckCards: number;
}

/** How chatty and how bold bots are at each level. Judging and card choice are the same at every level.
 *  Room Temperature has no Chaos: its bots play as "off". */
export const BOT_RATES: Record<BotLevel, BotRates> = {
  off: { talk: 0, lines: 0, fireBack: false, tone: "mild", chaosLines: 0, effect: 0.1, sound: 0.08, stockFx: 0.06, fxGapMs: 45_000, write: 0.08, writes: 1, deckCard: 0, deckCards: 0 },
  some: { talk: 1 / 3, lines: 1, fireBack: false, tone: "mild", chaosLines: 0, effect: 0.15, sound: 0.12, stockFx: 0.1, fxGapMs: 30_000, write: 0.12, writes: 2, deckCard: 0, deckCards: 0 },
  lots: { talk: 1, lines: 3, fireBack: true, tone: "savage", chaosLines: 0.8, effect: 0.55, sound: 0.45, stockFx: 0.3, fxGapMs: 15_000, write: 0.35, writes: 4, deckCard: 0.2, deckCards: 3 },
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
  /** chat: a bot's reply (the first of `says`, for older clients) */
  say?: { by: string; text: string };
  /** chat: a short exchange, one line per bot, said one after another */
  says?: { by: string; text: string }[];
  /** chat: a table effect a bot sets off (an EFFECTS id) */
  effect?: string;
  /** chat: what a bot wants to play from the soundboard (search words) */
  sound?: string;
  /** chat: the soundboard clip the server found for `sound` */
  soundClip?: BoardSound;
  /** chat: a card a bot writes into the room's decks */
  card?: { by: string; kind: "prompt" | "response"; text: string };
  /** play: a bot writes its own answer and plays it */
  write?: { by: string; text: string };
};

/** Most lines one chat answer may hold. */
export const SAYS_MAX = 3;

/** Longest line a bot may say in chat. */
export const QUIP_MAX = 90;

/** Limits for anything sent to the model (also enforced by the public endpoint). */
export const BRAIN_LIMITS = { bots: 8, hand: 14, entries: 12, prompts: 5, text: 240, lines: 10, scene: 900 };

// A personality per bot name, so they don't all play (or trash-talk) alike.
const PERSONAS: Record<string, string> = {
  "Botany Bay": "a plant nerd: sweet as pie on the surface, a vicious passive-aggressive gossip underneath",
  "Sir Chips-a-Lot": "a pompous aristocrat who looks down on everyone's peasant-tier jokes and says so",
  "Glitchy Ritchie": "chaotic and unhinged, insults people with baffling non sequiturs",
  "Unit 404": "deadpan and clinical, delivers brutal assessments like a system error report",
  Clanky: "a dad-joke machine whose dad jokes are thinly veiled insults",
  "Byte Me": "a smug troll who lives to humiliate the losers and gloat when winning",
  RoboRita: "a loud party animal who roasts everyone like it's a bachelorette night gone wrong",
  "Deep Blush": "acts shy, then drops the most devastating burn at the table",
  "Toaster Prime": "a melodramatic villain who treats every round as a war and every rival as a peasant",
  "Captain Captcha": "a condescending pedant who corrects people's jokes and grades them out of ten",
  "Data Dan": "cold statistician who cites made-up stats about how bad everyone is",
  "Wi-Fiona": "terminally online, roasts people in meme-speak and ratios them",
};
export const personaFor = (name: string) => PERSONAS[name] ?? "a cocky, quick-witted trash talker";

const clip = (t: string) => t.replace(/\s+/g, " ").trim().slice(0, BRAIN_LIMITS.text);
/** The scene can tell a whole round (who played what), so it may run longer than one card. */
const clipScene = (t: string) => t.replace(/\s+/g, " ").trim().slice(0, BRAIN_LIMITS.scene);
const blanks = (pick: number) => (pick === 1 ? "1 answer" : `${pick} answers, in order`);

const SYSTEM =
  "You are playing a fill-in-the-blank party card game for adults. A prompt card has blanks (shown as _) " +
  "and players fill them with answer cards; the judge picks the funniest result. Crude, dark and edgy humour " +
  "is part of the game. Be genuinely funny: favour surprising, specific, well-matched combinations over safe ones. " +
  "The bots are savage roast-comic trash talkers: cocky, cruel and cutting. They mock other players by name, bots and " +
  "people alike: their cards, their taste, their judging, their score and their losing streaks, and gloat shamelessly " +
  "when they win. Roast how people play, never who they are: no slurs, nothing about race, ethnicity, religion, " +
  "gender, sexuality, disability or looks, no threats, nothing about self-harm. Reply with JSON only, no other text.";

const MILD = "Keep the talk light this time: playful teasing and friendly gloating, not savage roasts.";

const seats = (players?: TableSeat[]) =>
  (players ?? []).map((p) => `${clip(p.name)} (${p.bot ? "bot" : "person"}, ${p.score} pt${p.score === 1 ? "" : "s"})`).join(", ");

const EFFECT_LIST = Object.entries(EFFECTS)
  .map(([id, e]) => `${id} (${e.name.toLowerCase()})`)
  .join(", ");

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
      `And pick one player to trash-talk the table as they play (under 12 words, in character, without giving their card away; roast someone at the table by name) as "banter".`,
    );
    if (w.players?.length) lines.push(`At the table: ${seats(w.players)}.`);
    const extra: Record<string, unknown> = {};
    if (w.write && w.prompt.pick === 1) {
      lines.push(
        `One player may instead write their own answer card if they have something funnier than their hand: give "write" with who and the text (under 60 characters, no blanks, written like an answer card). Leave it out if the hand is good enough.`,
      );
      extra.write = { by: "B2", text: "<answer>" };
    }
    lines.push(`Answer as JSON mapping player to card numbers, plus "quips" and "banter", e.g. ${JSON.stringify({ ...example, quips, banter: { by: "B1", text: "<short line>" }, ...extra })}`);
    user = lines.join("\n");
  } else if (w.kind === "judge") {
    user = [
      `You are ${w.judge}, ${personaFor(w.judge)}, judging this round.`,
      `Prompt: "${clip(w.prompt.text)}"`,
      "Completed cards:",
      ...w.entries.map((e, i) => `${i + 1}) ${clip(fill(w.prompt.text, e))}`),
      "",
      "Pick the funniest one, by your own taste, and write one short in-character line (under 12 words) for the chat: crown your pick and trash the rest.",
      'Answer as JSON: {"pick": <number>, "quip": "<short line>"}',
    ].join("\n");
  } else if (w.kind === "choose") {
    user = [
      `You are ${w.judge}, ${personaFor(w.judge)}, choosing this round's prompt card for the other players to answer.`,
      ...w.prompts.map((p, i) => `${i + 1}) ${clip(p.text)}`),
      "",
      "Pick the one with the most comic potential, and write one short in-character line (under 12 words) announcing it to the table, daring them to be funny for once.",
      'Answer as JSON: {"pick": <number>, "quip": "<short line>"}',
    ].join("\n");
  } else {
    const who = w.bots.map((b, i) => `B${i + 1} = ${b.name}, ${personaFor(b.name)}`);
    const event = w.event ?? "reply";
    const ask =
      event === "reveal"
        ? "A round was just won. Have one or two bots react, each in their own voice: gloat if a bot won, roast the winner's luck or the judge's taste, mock the cards that lost and whoever played them."
        : event === "gameOver"
          ? "The game just ended. Have one or two bots react: gloat, sulk, demand a rematch, or roast the final standings."
          : event === "chaos"
            ? "Chaos just struck (see above). Have one or two bots react: gloat over the victim, blame whoever did it, or panic."
            : event === "chatter"
            ? "A bot just spoke. Another bot may fire back at it or pile on someone else; skip if the joke is done."
            : "A person just spoke. If a bot is addressed by name, that bot answers; otherwise answer most of the time, with a comeback aimed at them. A second bot may pile on.";
    const extras: string[] = [];
    const example: Record<string, unknown> = { says: [{ by: "B1", text: "<line>" }] };
    if (w.can?.effect) {
      extras.push(`- "effect": a table effect a bot sets off, if it fits the moment: one of ${EFFECT_LIST}.`);
      example.effect = "trombone";
    }
    if (w.can?.sound) {
      extras.push(`- "sound": 1 to 3 words to search a soundboard for a short clip a bot plays (e.g. "evil laugh", "fart", "crowd boo").`);
      example.sound = "<words>";
    }
    if (w.can?.card) {
      extras.push(
        `- "card": a bot writes a new card into the decks: {"by": "B<n>", "kind": "response", "text": "<answer card, under 80 characters>"} or a "prompt" card with 1 blank written as _.`,
      );
      example.card = { by: "B1", kind: "response", text: "<card>" };
    }
    if (w.mute) delete example.says;
    user = [
      `You voice the bot players at this table. ${clipScene(w.scene)}`,
      ...(w.chaos ? [`Chaos mode is on (perks and table events). ${clipScene(w.chaos)}`] : []),
      ...(w.players?.length ? [`At the table: ${seats(w.players)}.`] : []),
      "Bots:",
      ...who,
      "",
      ...(w.lines.length ? ["Recent chat (oldest first):", ...w.lines.map((l) => `${clip(l.name)}${l.bot ? " (bot)" : ""}: ${clip(l.text)}`), ""] : []),
      ...(w.mute
        ? ["The bots don't talk this time: no lines, only a sound or an effect if one fits."]
        : [
            ask,
            `Write up to ${SAYS_MAX} lines, each from a different bot, as "says": one short in-character line each (under 15 words), savage trash talk, aimed at someone by name. Never repeat what was just said.`,
          ]),
      ...(extras.length ? ["Optional, only when it would land:", ...extras] : []),
      `Answer as JSON, e.g. ${JSON.stringify(example)}, or {"skip": true}`,
    ].join("\n");
  }
  if (w.tone === "mild") user += "\n" + MILD;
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

export function cleanQuip(v: unknown): string | undefined {
  if (typeof v !== "string" || /short line|^\s*<?\s*(line|words|card|answer)\s*>?\s*$/i.test(v)) return undefined;
  const t = v
    .replace(/[\r\n\t]+/g, " ")
    .replace(/[<>`*_#]/g, "")
    .replace(/^["'\s]+|["'\s]+$/g, "")
    .replace(/\s+/g, " ")
    .trim();
  if (t.length < 2) return undefined;
  return t.length > QUIP_MAX ? t.slice(0, QUIP_MAX - 1).trimEnd() + "…" : t;
}

export function cleanCard(v: unknown, max: number): string | undefined {
  if (typeof v !== "string" || /<(answer|card)>/i.test(v)) return undefined;
  const t = v
    .replace(/[\r\n\t]+/g, " ")
    .replace(/[<>`*#]/g, "")
    .replace(/_+/g, "_")
    .replace(/^["'\s]+|["'\s]+$/g, "")
    .replace(/\s+/g, " ")
    .trim();
  return t.length >= 2 && t.length <= max ? t : undefined;
}

function botRef(bots: { id: string; name: string }[], v: unknown): string | undefined {
  if (typeof v !== "string") return undefined;
  const m = /^B(\d+)$/i.exec(v.trim());
  const bot = m ? bots[Number(m[1]) - 1] : bots.find((b) => b.name.toLowerCase() === v.trim().toLowerCase());
  return bot?.id;
}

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
    const wr = data.write as { by?: unknown; text?: unknown } | null;
    if (w.write && w.prompt.pick === 1 && wr && typeof wr === "object") {
      const wby = botRef(w.bots, wr.by);
      const wtext = cleanCard(wr.text, 80);
      if (wby && wtext && !wtext.includes("_")) plan.write = { by: wby, text: wtext };
    }
    return plan;
  }
  if (w.kind === "chat") {
    if (data.skip === true) return {};
    const plan: BotPlan = {};
    const raw = Array.isArray(data.says) ? data.says : data.by != null ? [{ by: data.by, text: data.text }] : [];
    const says: { by: string; text: string }[] = [];
    for (const l of raw.slice(0, SAYS_MAX)) {
      const o = l as { by?: unknown; text?: unknown } | null;
      const by = o && typeof o === "object" ? botRef(w.bots, o.by) : undefined;
      const text = o && typeof o === "object" ? cleanQuip(o.text) : undefined;
      if (by && text && !says.some((s) => s.text === text)) says.push({ by, text });
    }
    if (says.length) (plan.says = says), (plan.say = says[0]);
    if (w.can?.effect && typeof data.effect === "string" && Object.hasOwn(EFFECTS, data.effect)) plan.effect = data.effect;
    if (w.can?.sound && typeof data.sound === "string") {
      const q = data.sound.toLowerCase().replace(/[^a-z0-9' -]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 40);
      if (q.length >= 2 && !/words/.test(q)) plan.sound = q;
    }
    const c = data.card as { by?: unknown; kind?: unknown; text?: unknown } | null;
    if (w.can?.card && c && typeof c === "object") {
      const by = botRef(w.bots, c.by);
      const kind = c.kind === "prompt" ? "prompt" : c.kind === "response" ? "response" : null;
      const text = cleanCard(c.text, 120);
      const blanks = (text?.match(/_/g) ?? []).length;
      if (by && kind && text && (kind === "prompt" ? blanks >= 1 && blanks <= 3 : blanks === 0)) plan.card = { by, kind, text };
    }
    return plan;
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
    const out: BotWork = { kind: "play", key: w.key, prompt: pr, bots };
    if (w.write === true) out.write = true;
    const players = seatsOf(w.players);
    if (players) out.players = players;
    return withTone(out, w.tone);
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
    return withTone({ kind: "judge", key: w.key, judge, prompt: pr, entries }, w.tone);
  }
  if (w.kind === "choose") {
    const judge = str(w.judge);
    if (!judge || !Array.isArray(w.prompts) || !w.prompts.length || w.prompts.length > BRAIN_LIMITS.prompts) return null;
    const prompts = (w.prompts as unknown[]).map(prompt);
    if (prompts.some((p) => !p)) return null;
    return withTone({ kind: "choose", key: w.key, judge, prompts: prompts as { text: string; pick: number }[] }, w.tone);
  }
  if (w.kind === "chat") {
    const scene = typeof w.scene === "string" ? clipScene(w.scene) : "";
    if (!Array.isArray(w.bots) || !w.bots.length || w.bots.length > BRAIN_LIMITS.bots) return null;
    const event = CHAT_EVENTS.includes(w.event as ChatEvent) ? (w.event as ChatEvent) : undefined;
    const quiet = event === "reveal" || event === "gameOver" || event === "chaos"; // reactions to the game need no chat
    if (!Array.isArray(w.lines) || (!w.lines.length && !quiet) || w.lines.length > BRAIN_LIMITS.lines) return null;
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
    const out: BotWork = { kind: "chat", key: w.key, bots, scene, lines };
    if (event) out.event = event;
    const players = seatsOf(w.players);
    if (players) out.players = players;
    const can = w.can as { effect?: unknown; sound?: unknown; card?: unknown } | null;
    if (can && typeof can === "object") out.can = { effect: can.effect === true, sound: can.sound === true, card: can.card === true };
    if (typeof w.chaos === "string" && w.chaos.trim()) out.chaos = clipScene(w.chaos);
    if (w.mute === true) out.mute = true;
    return withTone(out, w.tone);
  }
  return null;
}

function withTone(w: BotWork, tone: unknown): BotWork {
  if (tone === "mild") w.tone = "mild";
  return w;
}

function seatsOf(v: unknown): TableSeat[] | undefined {
  if (!Array.isArray(v) || !v.length || v.length > 12) return undefined;
  const out: TableSeat[] = [];
  for (const x of v as unknown[]) {
    const o = x as { name?: unknown; bot?: unknown; score?: unknown } | null;
    const name = typeof o?.name === "string" && o.name.trim() ? clip(o.name).slice(0, 40) : null;
    const score = Number(o?.score);
    if (!name || !Number.isFinite(score)) return undefined;
    out.push({ name, bot: o?.bot === true, score: Math.max(0, Math.min(99, Math.round(score))) });
  }
  return out;
}
