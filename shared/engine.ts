// Game rules shared by the offline mode and the online server.
// Mutating functions work in place, bump `version` and throw GameError on illegal moves.

import {
  DEFAULT_SETTINGS,
  type CardPointAward,
  type GameSettings,
  type GameState,
  type PackData,
  type Player,
  type PromptCard,
  type SharedPack,
  type CustomCard,
  CARD_COST,
  type PublicView,
  type ResponseCard,
  type ChatMessage,
  type Purchase,
  type Tally,
  EMOTES,
  PURCHASES,
  EFFECTS,
  SOUNDBOARD_COST,
  SOUNDBOARD_MAX_SECONDS,
  type BoardSound,
  type TableEffect,
  type EffectId,
  REACTIONS,
  REWARDS,
} from "./types";
import { BOT_RATES, SAYS_MAX, type BotLevel, type BotPlan, type BotRates, type BotWork, type ChatEvent, type TableSeat } from "./bots";
import { cleanRoomMusic, type RoomMusic } from "./roomMusic";
import { isTemperature, tempPlayerLeft, tempStartGame, tempTick, tempTimers, tempView } from "./temperature";
import { TEMP_POINTS_TO_WIN } from "./types";
import {
  CHAOS_EVENTS,
  PERKS,
  type ChaosNote,
  chaosBotTurn,
  chaosChampion,
  chaosCrowned,
  chaosDeckOut,
  chaosGameOver,
  chaosJudgeSeat,
  chaosJudgingStarts,
  chaosOn,
  chaosRoundStart,
  chaosStartGame,
  chaosSubmitted,
  chaosSubmitting,
  chaosTick,
  chaosTimers,
  chaosView,
  isBenched,
  isBlind,
  isChaosLevel,
  judgeSits,
  pileChaos,
  puppetHold,
  scoreRound,
  unblind,
} from "./chaos";

export class GameError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "GameError";
  }
}

export const MIN_PLAYERS = 3;
const BOT_SUBMIT_MIN_MS = 1500;
const BOT_SUBMIT_MAX_MS = 6000;
const BOT_JUDGE_MS = 4500;

export function shuffle<T>(arr: T[], rand: () => number = Math.random): T[] {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(rand() * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

export function countBlanks(text: string): number {
  return (text.match(/_/g) ?? []).length;
}

/** Turn pack data into playable cards with ids unique within a game. */
export function buildDecks(packs: PackData[]): { prompts: PromptCard[]; responses: ResponseCard[] } {
  const prompts: PromptCard[] = [];
  const responses: ResponseCard[] = [];
  const seenR = new Set<string>();
  const seenP = new Set<string>();
  for (const pack of packs) {
    pack.prompts.forEach((p, i) => {
      const key = p.text.trim().toLowerCase();
      if (!key || seenP.has(key)) return;
      seenP.add(key);
      prompts.push({
        id: `${pack.id}:p${i}`,
        text: p.text.trim(),
        pick: Math.max(1, Math.min(3, p.pick || countBlanks(p.text) || 1)),
        packId: pack.id,
      });
    });
    pack.responses.forEach((r, i) => {
      const key = r.trim().toLowerCase();
      if (!key || seenR.has(key)) return;
      seenR.add(key);
      responses.push({ id: `${pack.id}:r${i}`, text: r.trim(), packId: pack.id });
    });
  }
  return { prompts, responses };
}

export function createGame(hostId: string, settings: Partial<GameSettings> = {}): GameState {
  // Room Temperature rounds pay up to 6 points, so it plays to more than classic
  if (settings.mode === "temperature" && settings.pointsToWin === undefined) settings = { ...settings, pointsToWin: TEMP_POINTS_TO_WIN };
  if (settings.chaos !== undefined && (!isChaosLevel(settings.chaos) || settings.mode === "temperature")) {
    settings = { ...settings };
    delete settings.chaos;
  }
  return {
    version: 1,
    phase: "lobby",
    round: 0,
    hostId,
    players: [],
    czarId: null,
    prompt: null,
    hands: {},
    submissions: {},
    revealOrder: [],
    roundWinnerId: null,
    gameWinnerId: null,
    deadline: null,
    botActAt: null,
    promptDeck: [],
    responseDeck: [],
    responseDiscard: [],
    settings: { ...DEFAULT_SETTINGS, ...settings },
    lastEvent: null,
    botTimers: {},
  };
}

type S = GameState;

function bump(s: S) {
  s.version += 1;
}

export function getPlayer(s: GameState, id: string): Player | undefined {
  return s.players.find((p) => p.id === id);
}

export function updateSettings(s: S, byId: string, patch: Partial<GameSettings>) {
  if (byId !== s.hostId) throw new GameError("Only the host can change settings.");
  if (s.phase !== "lobby" && s.phase !== "gameOver") throw new GameError("Settings are locked during a game.");
  const next = { ...s.settings, ...patch };
  next.pointsToWin = clamp(Math.round(next.pointsToWin), 1, 50);
  next.handSize = clamp(Math.round(next.handSize), 5, 15);
  next.submitSeconds = clamp(Math.round(next.submitSeconds), 0, 600);
  next.judgeSeconds = clamp(Math.round(next.judgeSeconds), 0, 600);
  next.revealSeconds = clamp(Math.round(next.revealSeconds), 2, 30);
  next.maxPlayers = clamp(Math.round(next.maxPlayers), MIN_PLAYERS, 12);
  next.choosePrompt = next.choosePrompt !== false;
  next.smartBots = next.smartBots !== false;
  next.allowNsfw = !!next.allowNsfw;
  next.music = s.settings.music ?? null; // changed with setRoomMusic only (private rooms)
  next.mode = s.settings.mode; // fixed when the room was made
  if (!next.mode) delete next.mode;
  if (!isChaosLevel(next.chaos) || next.mode === "temperature") delete next.chaos;
  if (!Array.isArray(next.packIds) || next.packIds.length === 0) throw new GameError("Pick at least one pack.");
  next.packIds = [...new Set(next.packIds.map(String))].slice(0, 30);
  s.settings = next;
  bump(s);
}

// private rooms only; the server checks that
export function setRoomMusic(s: S, byId: string, music: RoomMusic | null) {
  if (byId !== s.hostId) throw new GameError("Only the host can pick the room's music.");
  s.settings.music = music ? cleanRoomMusic(music) : null;
  if (music && !s.settings.music) throw new GameError("That music pack can't be played.");
  bump(s);
}

const MAX_CUSTOM_CARDS = 200;

function award(s: S, p: Player, amount: number, reason: CardPointAward["reason"]) {
  if (p.isBot || amount <= 0) return;
  p.cardPoints = (p.cardPoints ?? 0) + amount;
  s.lastAward = { playerId: p.id, amount, reason, seq: (s.lastAward?.seq ?? 0) + 1 };
  s.awards = [...(s.awards ?? []), s.lastAward].slice(-12);
}

const between = ([lo, hi]: readonly [number, number]) => lo + Math.floor(Math.random() * (hi - lo + 1));

// A player's answer is stored under their id; a second answer they bought under `id#2`.
export const ownerOf = (key: string) => key.split("#")[0];
const secondKey = (id: string) => `${id}#2`;

function owes(s: S, p: Player): number {
  if (judgeSits(s, p.id) || p.waiting || isBenched(s, p.id)) return 0;
  const extra = s.doubles?.[p.id] ? 1 : 0;
  if (!s.submissions[p.id]) return 1 + extra;
  return extra && !s.submissions[secondKey(p.id)] ? 1 : 0;
}

const NEW_TALLY: Tally = { roundsWon: 0, favsReceived: 0, favsGiven: 0, backed: 0, reactionsReceived: 0, crowdWins: 0, cardsWritten: 0, purchases: 0 };

function count(s: S, id: string, k: keyof Tally, n = 1) {
  const p = getPlayer(s, id);
  if (!p || p.isBot || n <= 0) return;
  const t = ((s.tally ??= {})[id] ??= { ...NEW_TALLY });
  t[k] = (t[k] ?? 0) + n;
}

const MAX_CHAT = 60;
const CHAT_GAP_MS = 600;
const EMOTE_GAP_MS = 1500;
const EMOTE_TTL_MS = 8000;

function pushChat(s: S, m: Omit<ChatMessage, "seq">) {
  s.seq = (s.seq ?? 0) + 1;
  s.chat = [...(s.chat ?? []), { ...m, seq: s.seq }].slice(-MAX_CHAT);
}

export function say(s: S, byId: string, raw: string, now = Date.now()) {
  const p = getPlayer(s, byId);
  if (!p) throw new GameError("You're not in this room.");
  const text = String(raw ?? "")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 200);
  if (!text) throw new GameError("Type a message first.");
  const last = [...(s.chat ?? [])].reverse().find((m) => m.by === byId);
  if (last && now - last.at < CHAT_GAP_MS) throw new GameError("Slow down a little.");
  pushChat(s, { by: byId, name: p.name, text, at: now });
  bump(s);
}

export function emote(s: S, byId: string, e: string, now = Date.now()) {
  const p = getPlayer(s, byId);
  if (!p) throw new GameError("You're not in this room.");
  if (!(EMOTES as readonly string[]).includes(e)) throw new GameError("Unknown emote.");
  sendEmote(s, byId, e, now);
  bump(s);
}

function sendEmote(s: S, byId: string, e: string, now: number) {
  const mine = (s.emotes ?? []).filter((x) => x.by === byId);
  if (mine.length && now - mine[mine.length - 1].at < EMOTE_GAP_MS) throw new GameError("Slow down a little.");
  s.seq = (s.seq ?? 0) + 1;
  s.emotes = [...(s.emotes ?? []).filter((x) => now - x.at < EMOTE_TTL_MS), { seq: s.seq, by: byId, emote: e, at: now }].slice(-8);
}

const EFFECT_GAP_MS = 4000; // per player
const EFFECT_TTL_MS = 6000;

export function playEffect(s: S, byId: string, effect: string, now = Date.now()) {
  if (!Object.hasOwn(EFFECTS, effect)) throw new GameError("Unknown effect.");
  pushEffect(s, byId, effect, EFFECTS[effect as EffectId].cost, now);
}

export function playSound(s: S, byId: string, sound: BoardSound, now = Date.now()) {
  const clean = cleanSound(sound);
  if (!clean) throw new GameError("That sound can't be played.");
  pushEffect(s, byId, "soundboard", SOUNDBOARD_COST, now, clean);
}

function cleanSound(x: BoardSound): BoardSound | null {
  if (!x || !Number.isInteger(x.id) || x.id <= 0 || typeof x.preview !== "string" || !/^https?:\/\/[^\s"'<>]+$/.test(x.preview)) return null;
  const duration = Number(x.duration);
  if (!(duration > 0 && duration <= SOUNDBOARD_MAX_SECONDS + 0.5)) return null;
  const text = (v: unknown, max: number) => String(v ?? "").replace(/\s+/g, " ").trim().slice(0, max);
  const out: BoardSound = { id: x.id, name: text(x.name, 80) || "Sound", user: text(x.user, 40), license: text(x.license, 16), preview: x.preview, duration };
  const pack = text(x.pack, 80);
  if (pack) out.pack = pack;
  return out;
}

function pushEffect(s: S, byId: string, effect: string, cost: number, now: number, sound?: BoardSound) {
  const p = getPlayer(s, byId);
  if (!p || p.isBot) throw new GameError("You're not in this game.");
  if ((p.cardPoints ?? 0) < cost) throw new GameError(`You need ${cost} Card Point${cost === 1 ? "" : "s"} for that.`);
  const mine = (s.effects ?? []).filter((x) => x.by === byId);
  if (mine.length && now - mine[mine.length - 1].at < EFFECT_GAP_MS) throw new GameError("Give the last one a moment.");
  addEffect(s, byId, effect, now, sound);
  p.cardPoints = (p.cardPoints ?? 0) - cost;
  count(s, byId, "purchases");
  bump(s);
}

function addEffect(s: S, byId: string, effect: string, now: number, sound?: BoardSound) {
  s.seq = (s.seq ?? 0) + 1;
  const e: TableEffect = { seq: s.seq, by: byId, effect, at: now };
  if (sound) e.sound = sound;
  s.effects = [...(s.effects ?? []).filter((x) => now - x.at < EFFECT_TTL_MS), e].slice(-6);
}

/** How bots behave in this room: Classic is "off", and Room Temperature has no Chaos. */
export function botLevel(s: GameState): BotLevel {
  if (s.settings.mode === "temperature") return "off";
  return isChaosLevel(s.settings.chaos) ? s.settings.chaos : "off";
}
const rates = (s: S): BotRates => BOT_RATES[botLevel(s)];
/** Does a bot speak up this time? */
const talks = (s: S) => Math.random() < rates(s).talk;

/** Bots set off effects for free, but only one at a time per room. */
function botFx(s: S, botId: string, effect: string, now: number, sound?: BoardSound): boolean {
  const p = getPlayer(s, botId);
  if (!p?.isBot || now - (s.botFxAt ?? 0) < rates(s).fxGapMs) return false;
  let clip: BoardSound | null | undefined;
  if (effect === "soundboard") {
    clip = sound && cleanSound(sound);
    if (!clip) return false;
  } else if (!Object.hasOwn(EFFECTS, effect)) return false;
  addEffect(s, botId, effect, now, clip ?? undefined);
  s.botFxAt = now;
  return true;
}

function botEmote(s: S, botId: string, e: string, now: number) {
  try {
    sendEmote(s, botId, e, now);
  } catch {
    /* too soon */
  }
}

const HOUR = 3_600_000;
/** Gaps longer than this between a player's moves don't count as play (they stepped away). */
const MAX_IDLE_MS = 5 * 60_000;

/** A player did something: count the time since their last move, and pay out each full hour. */
function playedAt(s: S, playerId: string, now: number) {
  const p = getPlayer(s, playerId);
  if (!p || p.isBot) return;
  const clock = (s.playTime ??= {});
  const t = (clock[playerId] ??= { ms: 0, at: now });
  t.ms += Math.max(0, Math.min(now - t.at, MAX_IDLE_MS));
  t.at = now;
  while (t.ms >= HOUR) {
    t.ms -= HOUR;
    award(s, p, REWARDS.perHour, "time");
  }
}

const canReactNow = (s: S) => s.phase === "judging" || s.phase === "vote" || s.phase === "reveal" || s.phase === "gameOver";

function authorAt(s: S, index: number) {
  if (!canReactNow(s)) throw new GameError("Cards can't be reacted to right now.");
  const author = s.revealOrder[Math.floor(index)];
  if (!author || !s.submissions[author]) throw new GameError("No such card.");
  return author; // a pile key: the player's id, or `id#2` for their second answer
}

/** React to a played card with one of REACTIONS (the same emoji again, or null, takes it back). */
export function react(s: S, byId: string, index: number, emoji: string | null, now = Date.now()) {
  if (!getPlayer(s, byId)) throw new GameError("You're not in this game.");
  const author = authorAt(s, index);
  if (ownerOf(author) === byId) throw new GameError("That's your own card.");
  if (emoji != null && !(REACTIONS as readonly string[]).includes(emoji)) throw new GameError("Unknown reaction.");
  const mine = ((s.reactions ??= {})[author] ??= {});
  if (emoji == null || mine[byId] === emoji) delete mine[byId];
  else mine[byId] = emoji;
  playedAt(s, byId, now);
  bump(s);
}

/** One favourite per player per round. While authors are secret it is paid at the reveal. */
export function favourite(s: S, byId: string, index: number, now = Date.now()) {
  if (!getPlayer(s, byId)) throw new GameError("You're not in this game.");
  const author = authorAt(s, index);
  if (ownerOf(author) === byId) throw new GameError("You can't favourite your own card.");
  const favs = (s.favourites ??= {});
  const cur = favs[byId];
  if (cur?.paid) throw new GameError("You've already given this round's favourite.");
  if (cur?.author === author) delete favs[byId];
  else favs[byId] = { author, paid: false };
  if (s.phase !== "judging") payFavourites(s);
  playedAt(s, byId, now);
  bump(s);
}

/** Favourites given before the judge picked (so still unpaid) that went to the winning card:
 *  +1 for the player who backed it. The judge doesn't count, since they chose the winner. */
function payBackers(s: S, winningKey: string) {
  for (const [by, f] of Object.entries(s.favourites ?? {})) {
    if (f.paid || f.author !== winningKey || by === s.czarId) continue;
    const p = getPlayer(s, by);
    if (p) award(s, p, REWARDS.backedWinner, "backed");
    count(s, by, "backed");
  }
}

function payFavourites(s: S) {
  for (const [by, f] of Object.entries(s.favourites ?? {})) {
    if (f.paid) continue;
    f.paid = true;
    const p = getPlayer(s, ownerOf(f.author));
    if (p) award(s, p, REWARDS.favourite, "favourite");
    count(s, ownerOf(f.author), "favsReceived");
    count(s, by, "favsGiven");
  }
}

function payCrowd(s: S) {
  const votes = crowdVotes(s);
  const top = Math.max(0, ...votes);
  if (top < 1) return;
  votes.forEach((n, i) => {
    if (n !== top) return;
    const id = ownerOf(s.revealOrder[i]);
    const p = getPlayer(s, id);
    if (p) award(s, p, REWARDS.crowd, "crowd");
    count(s, id, "crowdWins");
  });
}

function crowdVotes(s: S): number[] {
  const votes = s.revealOrder.map(() => 0);
  for (const i of Object.values(s.crowd ?? {})) if (i >= 0 && i < votes.length) votes[i] += 1;
  return votes;
}

export function crowdVote(s: S, audienceId: string, index: number) {
  if (s.phase !== "judging") throw new GameError("Voting opens when the answers are on the table.");
  const i = Math.floor(Number(index));
  if (!s.revealOrder[i]) throw new GameError("No such card.");
  const crowd = (s.crowd ??= {});
  if (crowd[audienceId] === i) delete crowd[audienceId];
  else crowd[audienceId] = i;
  bump(s);
}

function botReactions(s: S) {
  const authors = s.revealOrder;
  const win = s.winningKey ?? s.roundWinnerId;
  for (const b of s.players) {
    if (!b.isBot) continue;
    const others = authors.filter((a) => ownerOf(a) !== b.id);
    if (!others.length) continue;
    const pickOne = () => (Math.random() < 0.5 && win && ownerOf(win) !== b.id ? win : others[Math.floor(Math.random() * others.length)]);
    if (Math.random() < 0.45) ((s.reactions ??= {})[pickOne()] ??= {})[b.id] = REACTIONS[Math.floor(Math.random() * REACTIONS.length)];
    if (Math.random() < 0.2 && !s.favourites?.[b.id]) (s.favourites ??= {})[b.id] = { author: pickOne(), paid: false };
  }
}

export function writeCard(s: S, byId: string, kind: "prompt" | "response", rawText: string) {
  const p = getPlayer(s, byId);
  if (!p || p.isBot) throw new GameError("You're not in this game.");
  const text = String(rawText ?? "").replace(/\s+/g, " ").trim().replace(/_+/g, "_");
  if (text.length < 2 || text.length > 140) throw new GameError("Cards need 2 to 140 characters.");
  const blanks = (text.match(/_/g) ?? []).length;
  if (kind === "prompt" && blanks > 3) throw new GameError("A prompt can have at most 3 blanks.");
  if (kind === "response" && blanks > 0) throw new GameError("Answers can't have blanks.");
  const cost = CARD_COST[kind];
  if ((p.cardPoints ?? 0) < cost) throw new GameError(`You need ${cost} Card Point${cost > 1 ? "s" : ""} for that.`);
  const list = (s.customCards ??= []);
  if (list.length >= MAX_CUSTOM_CARDS) throw new GameError("This room has all the custom cards it can hold.");
  p.cardPoints = (p.cardPoints ?? 0) - cost;
  addCustomCard(s, { kind, text, pick: Math.max(1, blanks), by: byId, byName: p.name });
  count(s, byId, "cardsWritten");
  bump(s);
}

function addCustomCard(s: S, card: CustomCard) {
  const list = (s.customCards ??= []);
  list.push(card);
  const id = `custom:${list.length}:${Math.random().toString(36).slice(2, 8)}`;
  // mid-game: shuffled into the top third (decks draw from the end)
  const inGame = s.phase !== "lobby" && s.phase !== "gameOver";
  if (inGame && card.kind === "response") insertNearTop(s, s.responseDeck, { id, text: card.text, packId: "custom" });
  if (inGame && card.kind === "prompt") insertNearTop(s, s.promptDeck, { id, text: card.text, pick: card.pick, packId: "custom" }, 1);
}

function botWriteCard(s: S, botId: string, kind: "prompt" | "response", raw: string, now: number): boolean {
  const p = getPlayer(s, botId);
  const writes = (s.botWrites ??= { blank: 0, deck: 0 });
  if (!p?.isBot || writes.deck >= rates(s).deckCards || (s.customCards?.length ?? 0) >= MAX_CUSTOM_CARDS) return false;
  const text = String(raw ?? "").replace(/\s+/g, " ").trim().replace(/_+/g, "_");
  const blanks = (text.match(/_/g) ?? []).length;
  if (text.length < 2 || text.length > 140 || (kind === "prompt" ? blanks < 1 || blanks > 3 : blanks > 0)) return false;
  addCustomCard(s, { kind, text, pick: Math.max(1, blanks), by: botId, byName: p.name });
  writes.deck += 1;
  pushChat(s, { by: null, name: "Room", text: `${p.name} wrote a new ${kind === "prompt" ? "prompt" : "answer"} card: "${text}"`, at: now });
  return true;
}

export function buy(s: S, byId: string, item: Purchase, rawText = "", now = Date.now()) {
  const p = getPlayer(s, byId);
  if (!p || p.isBot) throw new GameError("You're not in this game.");
  if (!Object.hasOwn(PURCHASES, item)) throw new GameError("That's not for sale.");
  const cost = PURCHASES[item];
  if ((p.cardPoints ?? 0) < cost) throw new GameError(`You need ${cost} Card Points for that.`);
  if (p.waiting) throw new GameError("You're dealt in next round.");
  const inRound = s.phase === "choosing" || s.phase === "submitting";
  if (!inRound) throw new GameError("That's for during a round.");
  const hand = (s.hands[p.id] ??= []);
  if (item === "swap") {
    if (s.submissions[p.id]) throw new GameError("You've already played this round.");
    const fresh: ResponseCard[] = [];
    for (let i = 0; i < Math.max(hand.length, s.settings.handSize); i++) {
      const c = drawResponse(s);
      if (c) fresh.push(c);
    }
    if (!fresh.length) throw new GameError("The deck is empty.");
    s.responseDiscard.push(...hand);
    s.hands[p.id] = fresh;
  } else if (item === "double") {
    if (s.phase !== "submitting") throw new GameError("Buy a second answer once the prompt is on the table.");
    if (judgeSits(s, p.id)) throw new GameError("The judge doesn't play this round.");
    if (s.doubles?.[p.id]) throw new GameError("You already have a second answer this round.");
    const pick = s.prompt?.pick ?? 1;
    const spare = hand.length - (s.submissions[p.id] ? 0 : pick);
    if (spare < pick) throw new GameError("You don't have enough cards left.");
    (s.doubles ??= {})[p.id] = true;
  } else {
    const text = String(rawText ?? "")
      .replace(/\s+/g, " ")
      .trim()
      .replace(/_+/g, "");
    if (text.length < 2 || text.length > 140) throw new GameError("Cards need 2 to 140 characters.");
    s.seq = (s.seq ?? 0) + 1;
    hand.push({ id: `blank:${s.seq}:${Math.random().toString(36).slice(2, 6)}`, text, packId: "blank" });
    (s.packNames ??= {}).blank = "Blank card";
    count(s, byId, "cardsWritten");
  }
  p.cardPoints = (p.cardPoints ?? 0) - cost;
  count(s, byId, "purchases");
  playedAt(s, byId, now);
  bump(s);
}

const isPlayerCard = (c: { packId?: string }) => c.packId === "custom" || c.packId === "blank";
/** Reports needed (from different players) before a card leaves the room; the host's report is enough. */
export const REPORTS_TO_REMOVE = 2;

/** Returns true if the card was removed (host report, or REPORTS_TO_REMOVE players). */
export function reportCard(s: S, byId: string, rawText: string): boolean {
  if (!getPlayer(s, byId)) throw new GameError("You're not in this room.");
  const text = String(rawText ?? "").trim();
  const key = text.toLowerCase();
  const known =
    (s.customCards ?? []).some((c) => c.text.toLowerCase() === key) ||
    Object.values(s.submissions).some((cards) => cards.some((c) => isPlayerCard(c) && c.text.toLowerCase() === key));
  if (!key || !known) throw new GameError("Only cards written by players can be reported here.");
  const reports = ((s.reports ??= {})[key] ??= []);
  if (!reports.includes(byId)) reports.push(byId);
  const remove = byId === s.hostId || reports.length >= REPORTS_TO_REMOVE;
  if (remove) removePlayerCard(s, key);
  bump(s);
  return remove;
}

function removePlayerCard(s: S, key: string) {
  const isIt = (c: { text: string; packId?: string }) => isPlayerCard(c) && c.text.toLowerCase() === key;
  s.customCards = (s.customCards ?? []).filter((c) => c.text.toLowerCase() !== key);
  s.responseDeck = s.responseDeck.filter((c) => !isIt(c));
  s.responseDiscard = s.responseDiscard.filter((c) => !isIt(c));
  s.promptDeck = s.promptDeck.filter((c) => !isIt(c));
  const live = s.phase !== "lobby" && s.phase !== "gameOver";
  for (const [id, hand] of Object.entries(s.hands)) {
    const kept = hand.filter((c) => !isIt(c));
    if (kept.length === hand.length) continue;
    s.hands[id] = kept;
    if (live) refill(s, id);
  }
  for (const cards of Object.values(s.submissions)) for (const c of cards) if (isIt(c)) c.text = "(removed)";
  if (s.prompt && isIt(s.prompt)) s.prompt = { ...s.prompt, text: "(removed) _" };
  pushChat(s, { by: null, name: "Room", text: "A reported card was removed.", at: Date.now() });
}

function insertNearTop<T>(s: S, deck: T[], card: T, spread = 4) {
  const span = Math.max(1, Math.min(deck.length, s.players.length * spread));
  deck.splice(deck.length - Math.floor(Math.random() * span), 0, card);
}

const MAX_SHARED_PER_PLAYER = 10;

export function sharePack(s: S, byId: string, pack: Omit<SharedPack, "sharedBy" | "sharedByName">) {
  if (s.phase !== "lobby" && s.phase !== "gameOver") throw new GameError("Packs are locked during a game.");
  const p = getPlayer(s, byId);
  if (!p) throw new GameError("You're not in this room.");
  const list = (s.sharedPacks ??= []);
  const existing = list.find((x) => x.id === pack.id);
  if (existing && existing.sharedBy !== byId) throw new GameError(`${existing.sharedByName} already shared that pack.`);
  if (!existing && list.filter((x) => x.sharedBy === byId).length >= MAX_SHARED_PER_PLAYER)
    throw new GameError(`You can share up to ${MAX_SHARED_PER_PLAYER} packs.`);
  const entry: SharedPack = { ...pack, sharedBy: byId, sharedByName: p.name };
  if (existing) Object.assign(existing, entry);
  else list.push(entry);
  if (!s.settings.packIds.includes(pack.id)) s.settings.packIds = [...s.settings.packIds, pack.id].slice(0, 30);
  bump(s);
}

export function unsharePack(s: S, byId: string, packId: string) {
  if (s.phase !== "lobby" && s.phase !== "gameOver") throw new GameError("Packs are locked during a game.");
  const sp = (s.sharedPacks ?? []).find((x) => x.id === packId);
  if (!sp) return;
  if (sp.sharedBy !== byId && s.hostId !== byId) throw new GameError("Only the host or whoever shared it can remove that pack.");
  dropShared(s, packId);
  bump(s);
}

function dropShared(s: S, packId: string) {
  s.sharedPacks = (s.sharedPacks ?? []).filter((x) => x.id !== packId);
  s.settings.packIds = s.settings.packIds.filter((id) => id !== packId);
  if (s.settings.packIds.length === 0) s.settings.packIds = ["base"];
}

function clamp(n: number, lo: number, hi: number) {
  if (!Number.isFinite(n)) return lo;
  return Math.min(hi, Math.max(lo, n));
}

export function addPlayer(s: S, player: Omit<Player, "score" | "connected"> & Partial<Player>, now = Date.now()) {
  const existing = getPlayer(s, player.id);
  if (existing) {
    existing.connected = true;
    existing.name = player.name || existing.name;
    if (player.photo !== undefined) existing.photo = player.photo;
    bump(s);
    return existing;
  }
  if (s.players.length >= s.settings.maxPlayers) throw new GameError("This room is full.");
  const p: Player = {
    id: player.id,
    name: player.name.slice(0, 24) || "Player",
    isBot: !!player.isBot,
    avatar: player.avatar ?? s.players.length,
    photo: player.photo ?? null,
    cardPoints: player.isBot ? 0 : Math.max(0, Math.floor(player.cardPoints ?? 0)),
    score: 0,
    connected: true,
  };
  s.players.push(p);
  s.lastEvent = { type: "playerJoined", playerId: p.id };
  if (s.phase !== "lobby" && s.phase !== "gameOver") {
    p.waiting = true;
    s.hands[p.id] = [];
  }
  if (!p.isBot) pushChat(s, { by: null, name: "Room", text: `${p.name} joined${p.waiting ? " and plays from next round" : ""}.`, at: now });
  bump(s);
  return p;
}

export function removePlayer(s: S, id: string, now = Date.now()) {
  const idx = s.players.findIndex((p) => p.id === id);
  if (idx < 0) return;
  const wasCzar = s.czarId === id;
  const [gone] = s.players.splice(idx, 1);
  const hand = s.hands[id];
  if (hand) s.responseDiscard.push(...hand);
  delete s.hands[id];
  for (const key of [id, secondKey(id)]) {
    const sub = s.submissions[key];
    if (sub) s.responseDiscard.push(...sub);
    delete s.submissions[key];
  }
  s.revealOrder = s.revealOrder.filter((k) => ownerOf(k) !== id);
  if (s.botTimers) delete s.botTimers[id];
  if (s.doubles) delete s.doubles[id];
  s.rematch = (s.rematch ?? []).filter((x) => x !== id);
  if (!gone.isBot) pushChat(s, { by: null, name: "Room", text: `${gone.name} left.`, at: now });
  for (const sp of (s.sharedPacks ?? []).filter((p) => p.sharedBy === id)) dropShared(s, sp.id);
  s.lastEvent = { type: "playerLeft", playerId: id };

  if (s.hostId === id) {
    const nextHost = s.players.find((p) => !p.isBot) ?? s.players[0];
    s.hostId = nextHost?.id ?? "";
  }

  if (s.phase !== "lobby" && s.phase !== "gameOver" && isTemperature(s)) {
    tempPlayerLeft(s, id, wasCzar, idx, now);
  } else if (s.phase !== "lobby" && s.phase !== "gameOver") {
    if (s.players.length < MIN_PLAYERS) {
      backToLobby(s);
    } else if (wasCzar && (s.phase === "choosing" || s.phase === "submitting" || s.phase === "judging")) {
      // Void the round: return played cards to their owners and start over.
      for (const [key, cards] of Object.entries(s.submissions)) s.hands[ownerOf(key)]?.push(...cards);
      s.submissions = {};
      if (s.prompt) s.promptDeck.push(s.prompt);
      for (const p of s.promptChoices ?? []) s.promptDeck.push(p);
      s.promptChoices = [];
      startRound(s, now, idx);
    } else if (s.phase === "submitting") {
      maybeStartJudging(s, now);
    } else if (s.phase === "judging" && s.revealOrder.length === 0) {
      startRound(s, now);
    }
  }
  bump(s);
}

export function setConnected(s: S, id: string, connected: boolean) {
  const p = getPlayer(s, id);
  if (p && p.connected !== connected) {
    p.connected = connected;
    bump(s);
  }
}

function backToLobby(s: S) {
  for (const [key, cards] of Object.entries(s.submissions)) s.hands[ownerOf(key)]?.push(...cards);
  s.phase = "lobby";
  s.round = 0;
  s.czarId = null;
  s.prompt = null;
  s.promptChoices = [];
  s.hands = {};
  s.submissions = {};
  s.revealOrder = [];
  s.roundWinnerId = null;
  s.deadline = null;
  s.botActAt = null;
  s.botTimers = {};
  s.promptDeck = [];
  s.responseDeck = [];
  s.responseDiscard = [];
  s.doubles = {};
  s.winningKey = null;
  delete s.temp;
  delete s.chaos;
  for (const p of s.players) {
    p.score = 0;
    p.waiting = false;
  }
}

export function startGame(s: S, byId: string, packs: PackData[], now = Date.now()) {
  if (byId !== s.hostId) throw new GameError("Only the host can start the game.");
  if (s.phase !== "lobby" && s.phase !== "gameOver") throw new GameError("The game has already started.");
  if (isTemperature(s)) while (s.players.length < MIN_PLAYERS) addPlayer(s, makeBot(s), now);
  if (s.players.length < MIN_PLAYERS) throw new GameError(`You need at least ${MIN_PLAYERS} players (add some bots!).`);
  const { prompts, responses } = buildDecks(packs);

  const needed = s.players.length * s.settings.handSize + 20;
  if (prompts.length < 5) throw new GameError("The selected packs need at least 5 prompt cards.");
  if (responses.length < needed)
    throw new GameError(`The selected packs need at least ${needed} response cards for ${s.players.length} players.`);

  s.promptDeck = shuffle(prompts);
  s.responseDeck = shuffle(responses);
  s.packNames = { ...Object.fromEntries(packs.map((p) => [p.id, p.name])), custom: "Custom" };
  (s.customCards ?? []).forEach((c, i) => {
    if (c.kind === "prompt") insertNearTop(s, s.promptDeck, { id: `custom:p${i}`, text: c.text, pick: c.pick, packId: "custom" }, 2);
    else insertNearTop(s, s.responseDeck, { id: `custom:r${i}`, text: c.text, packId: "custom" }, s.settings.handSize + 3);
  });
  s.responseDiscard = [];
  s.hands = {};
  s.submissions = {};
  s.gameWinnerId = null;
  s.endedEarly = false;
  s.roundWinnerId = null;
  s.round = 0;
  s.czarId = null;
  s.history = [];
  s.rematch = [];
  s.botWrites = { blank: 0, deck: 0 };
  s.arenaRestartAt = null;
  if (s.botChat) (delete s.botChat.round, delete s.botChat.over);
  for (const p of s.players) {
    p.score = 0;
    p.waiting = false;
    s.hands[p.id] = [];
  }
  delete s.temp;
  chaosStartGame(s);
  if (isTemperature(s)) tempStartGame(s, now);
  else startRound(s, now, Math.floor(Math.random() * s.players.length)); // random first judge
  bump(s);
}

function drawResponse(s: S): ResponseCard | undefined {
  if (s.responseDeck.length === 0 && s.responseDiscard.length > 0) {
    s.responseDeck = shuffle(s.responseDiscard);
    s.responseDiscard = [];
  }
  return s.responseDeck.pop();
}

function refill(s: S, playerId: string) {
  const hand = (s.hands[playerId] ??= []);
  while (hand.length < s.settings.handSize) {
    const c = drawResponse(s);
    if (!c) break;
    hand.push(c);
  }
}

function scheduleBot(s: S, id: string, now: number) {
  s.botTimers ??= {};
  s.botTimers[id] = now + BOT_SUBMIT_MIN_MS + Math.random() * (BOT_SUBMIT_MAX_MS - BOT_SUBMIT_MIN_MS);
}

export const PROMPT_CHOICES = 3;
const CHOOSE_SECONDS = 25;
const BOT_CHOOSE_MS = 2200;

/** `czarIndex` forces the judge seat, otherwise rotate. */
function startRound(s: S, now: number, czarIndex?: number) {
  if (s.promptDeck.length === 0 && !chaosDeckOut(s)) {
    endGame(s, leader(s));
    return;
  }
  for (const cards of Object.values(s.submissions)) s.responseDiscard.push(...cards);
  s.submissions = {};
  s.revealOrder = [];
  s.roundWinnerId = null;
  s.botActAt = null;
  s.botTimers = {};
  s.reactions = {};
  s.favourites = {};
  s.doubles = {};
  s.crowd = {};
  s.botQuips = {};
  s.winningKey = null;
  s.round += 1;
  for (const p of s.players) p.waiting = false; // anyone who joined last round is dealt in now

  let idx: number;
  if (czarIndex !== undefined) idx = ((czarIndex % s.players.length) + s.players.length) % s.players.length;
  else {
    const cur = s.players.findIndex((p) => p.id === s.czarId);
    idx = (cur + 1) % s.players.length;
  }
  idx = chaosJudgeSeat(s, idx);
  s.czarId = s.players[idx].id;
  for (const p of s.players) refill(s, p.id);
  s.lastEvent = { type: "roundStart", round: s.round, czarId: s.czarId };
  const flip = chaosRoundStart(s, now);

  const choose = s.settings.choosePrompt !== false && s.promptDeck.length >= 2;
  if (!choose) return beginSubmitting(s, s.promptDeck.pop()!, now);
  s.phase = "choosing";
  s.prompt = null;
  s.promptChoices = s.promptDeck.splice(-Math.min(PROMPT_CHOICES, s.promptDeck.length)).reverse();
  // Always timed, so an away judge can't stall the room (longer when the room has no timers).
  // Offline games run the clock only for bots; the local player is never rushed there.
  s.deadline = s.settings.judgeSeconds > 0 ? now + CHOOSE_SECONDS * 1000 : s.settings.submitSeconds > 0 ? now + 60_000 : null;
  if (s.deadline) s.deadline += flip;
  const czar = getPlayer(s, s.czarId);
  s.botActAt = czar?.isBot ? now + BOT_CHOOSE_MS + flip : null;
}

export function choosePrompt(s: S, czarId: string, index: number, now = Date.now(), auto = false) {
  if (s.phase !== "choosing") throw new GameError("It's not time to pick a prompt.");
  if (czarId !== s.czarId) throw new GameError("Only the judge picks the prompt.");
  const choices = s.promptChoices ?? [];
  const prompt = choices[index];
  if (!prompt) throw new GameError("No such prompt.");
  s.promptDeck.unshift(...choices.filter((_, i) => i !== index));
  s.promptChoices = [];
  beginSubmitting(s, prompt, now);
  if (!auto) playedAt(s, czarId, now);
  s.lastEvent = { type: "promptChosen", round: s.round };
  bump(s);
}

function beginSubmitting(s: S, prompt: PromptCard, now: number) {
  s.prompt = prompt;
  s.promptChoices = [];
  s.phase = "submitting";
  s.botActAt = null;

  // Extra cards for pick-3 prompts (classic house rule: draw pick-1 extra).
  for (const p of s.players) {
    if (prompt.pick >= 3 && !judgeSits(s, p.id)) {
      for (let i = 0; i < prompt.pick - 1; i++) {
        const c = drawResponse(s);
        if (c) s.hands[p.id].push(c);
      }
    }
  }
  s.deadline = s.settings.submitSeconds > 0 ? now + s.settings.submitSeconds * 1000 : null;
  chaosSubmitting(s, now);
  for (const p of s.players) if (p.isBot && !judgeSits(s, p.id) && !isBenched(s, p.id)) scheduleBot(s, p.id, now);
}

function leader(s: S): string | null {
  let best: Player | null = null;
  for (const p of s.players) if (!best || p.score > best.score) best = p;
  return best?.id ?? null;
}

function endGame(s: S, winnerId: string | null, now = Date.now()) {
  const w = winnerId ? getPlayer(s, winnerId) : undefined;
  if (w && s.phase !== "gameOver") award(s, w, between(REWARDS.gameWin), "game");
  if (s.phase !== "gameOver") {
    s.rematch = [];
    for (const b of s.players) if (b.isBot && Math.random() < 0.5) botEmote(s, b.id, "GG", now);
  }
  s.phase = "gameOver";
  s.gameWinnerId = winnerId;
  s.deadline = null;
  s.botActAt = null;
  s.botTimers = {};
  if (winnerId) s.lastEvent = { type: "gameWon", playerId: winnerId };
  chaosGameOver(s, winnerId, now);
}

export function endEarly(s: S, byId: string, now = Date.now()) {
  if (byId !== s.hostId) throw new GameError("Only the host can end the game.");
  if (s.phase === "lobby" || s.phase === "gameOver") throw new GameError("There's no game to end.");
  s.endedEarly = true;
  s.roundWinnerId = null;
  endGame(s, null, now);
  bump(s);
}

/** `auto`: played for the player by a timer (bots, or the clock running out), not by them. */
export function submit(s: S, playerId: string, cardIds: string[], now = Date.now(), auto = false) {
  if (s.phase !== "submitting") throw new GameError("It's not time to play cards.");
  if (judgeSits(s, playerId)) throw new GameError("The judge doesn't play this round.");
  const player = getPlayer(s, playerId);
  if (!player) throw new GameError("You're not in this game.");
  if (player.waiting) throw new GameError("You're dealt in next round.");
  if (isBenched(s, playerId)) throw new GameError("Only the players on match point play this round.");
  if (puppetHold(s, playerId)) throw new GameError("Someone's pulling your strings this round.");
  cardIds = unblind(s, playerId, cardIds);
  if (owes(s, player) === 0) throw new GameError("You've already played this round.");
  const key = s.submissions[playerId] ? secondKey(playerId) : playerId;
  const pick = s.prompt?.pick ?? 1;
  if (!Array.isArray(cardIds) || cardIds.length !== pick) throw new GameError(`Play exactly ${pick} card(s).`);
  if (new Set(cardIds).size !== cardIds.length) throw new GameError("Duplicate cards.");
  const hand = s.hands[playerId] ?? [];
  const played: ResponseCard[] = [];
  for (const id of cardIds) {
    const c = hand.find((h) => h.id === id);
    if (!c) throw new GameError("You don't have that card.");
    played.push(c);
  }
  s.hands[playerId] = hand.filter((h) => !cardIds.includes(h.id));
  s.submissions[key] = played;
  chaosSubmitted(s, key);
  if (s.botTimers) delete s.botTimers[playerId];
  if (!auto) playedAt(s, playerId, now);
  s.lastEvent = { type: "submitted", playerId };
  maybeStartJudging(s, now);
  bump(s);
}

function activeSubmitters(s: S): Player[] {
  return s.players.filter((p) => !judgeSits(s, p.id) && !p.waiting && !isBenched(s, p.id));
}

function maybeStartJudging(s: S, now: number) {
  if (s.phase !== "submitting") return;
  const waiting = activeSubmitters(s).filter((p) => owes(s, p) > 0 && p.connected);
  if (waiting.length > 0) return;
  const submitted = Object.keys(s.submissions);
  if (submitted.length === 0) {
    // nobody played (everyone disconnected) – new round
    startRound(s, now);
    return;
  }
  s.phase = "judging";
  s.revealOrder = shuffle(submitted);
  s.deadline = s.settings.judgeSeconds > 0 ? now + s.settings.judgeSeconds * 1000 : null;
  const czar = s.czarId ? getPlayer(s, s.czarId) : undefined;
  s.botActAt = czar?.isBot ? now + BOT_JUDGE_MS + submitted.length * 600 : null;
  s.botTimers = {};
  s.lastEvent = { type: "judgingStart" };
  chaosJudgingStarts(s, now);
}

export function judge(s: S, czarId: string, index: number, now = Date.now(), auto = false) {
  if (s.phase !== "judging") throw new GameError("It's not time to judge.");
  if (czarId !== s.czarId) throw new GameError("Only the judge can pick the winner.");
  const key = s.revealOrder[index];
  if (!key) throw new GameError("No such submission.");
  crown(s, key, index, now);
  if (!auto) playedAt(s, czarId, now);
  bump(s);
}

/** A pile wins the round: score it and move to the reveal (Chaos may hold a vote first). */
function crown(s: S, key: string, index: number, now: number) {
  const winnerId = ownerOf(key);
  const winner = getPlayer(s, winnerId);
  if (winner) scoreRound(s, key, now);
  if (winner) award(s, winner, between(REWARDS.cardWin), "round");
  count(s, winnerId, "roundsWon");
  s.roundWinnerId = winnerId;
  s.winningKey = key;
  s.phase = "reveal";
  s.botActAt = null;
  s.deadline = now + s.settings.revealSeconds * 1000;
  s.lastEvent = { type: "roundWon", playerId: winnerId, index };
  payBackers(s, key);
  payCrowd(s);
  botReactions(s);
  payFavourites(s);
  botBanter(s, now);
  chaosCrowned(s, key, now);
}

const JUDGE_LINES = [
  "This one. The rest of you should log off.",
  "I laughed. Against my will. The others? Not even a smirk.",
  "Winner. Everyone else, see me after class.",
  "Easy pick. The rest of you should be ashamed.",
  "That's the one. The other cards made me sad for humanity.",
  "Picked in one second. Took longer to feel sorry for the losers.",
  "Read the room, and only this one could read.",
  "My circuits are blushing. Everyone else, my circuits are yawning.",
];
/** Stock trash talk when the model isn't around: {w} is the round's winner, {j} the judge. */
const ROAST_LINES = [
  "{w} winning? The bar was on the floor and {w} limbo'd under it.",
  "Rigged. {j} has the taste of a damp sock.",
  "Congrats {w}, first funny thing you've done all game.",
  "{j} picked that? Uninstall yourself.",
  "Lucky draw, {w}. Enjoy it, it won't happen again.",
  "My toaster writes better punchlines than {w}.",
  "{w}, even your win was mid.",
  "I've read funnier terms and conditions than that winner.",
  "{j}, your judging licence is revoked.",
];
const GLOAT_LINES = [
  "Bow, peasants.",
  "Another one. Try harder, meatbags.",
  "Was there ever any doubt? No. Next.",
  "I'd say good effort to the rest of you, but I don't lie.",
  "Write that down: {w} is unstoppable.",
];
/** Chaos Some: the same, toned down. */
const MILD_JUDGE_LINES = [
  "This one. Close call, honestly.",
  "Winner! The rest of you were nearly there.",
  "I laughed. Out loud. Don't tell anyone.",
  "Picked it. No regrets.",
];
const MILD_ROAST_LINES = [
  "Nice one, {w}. Don't let it go to your head.",
  "{j}, bold pick. I respect it. I don't agree with it.",
  "Fine, {w}, that was funny. A bit.",
  "{w} with the lucky draw. Enjoy it while it lasts.",
  "Hmm. {j} and I have different senses of humour.",
];
const MILD_GLOAT_LINES = ["Thank you, thank you.", "I'll take that.", "Called it.", "{w} strikes again."];
/** Chaos Lots: stock reactions to what the perks and table events do. {p} is who it hit, or who did it. */
export const CHAOS_LINES: Record<string, string[]> = {
  bankrupt: ["Bankrupt. Couldn't happen to a nicer guy, {p}.", "{p} paying taxes for once. Beautiful.", "The pot thanks you for your donation, {p}."],
  steal: ["Somebody's got sticky fingers. Check your pockets.", "A thief at the table. Classy.", "Hands where I can see them, everyone."],
  veto: ["{p} vetoed the prompt. Scared of a little blank?", "Veto? Coward's move, {p}. I love it.", "{p} hit the big red button. Drama."],
  object: ["Objection, {p}? This isn't a courtroom.", "{p} lawyering up. Bold."],
  appealLost: ["Appeal denied. Sit down, {p}.", "{p} took it to court and lost a point. Iconic.", "Case closed, {p}. Cry quietly."],
  appealWon: ["The appeal holds! The judge has been judged.", "{p} won in court. Somebody check the jury."],
  blocked: ["{p}'s Plot Armour holds. Annoying.", "Bounced right off {p}. Lucky."],
  corrupt: ["Corrupt! I knew it.", "Bribery busted. Shame."],
  overrule: ["The crowd has spoken. Judge, you've been overruled.", "Overruled! Democracy wins."],
  doublePoints: ["Double points. Try not to waste it.", "Twice the points, half the talent at this table."],
  hotPotato: ["Hot Potato! Last one in gets nothing.", "Tick tock. Play something, anything."],
  blackout: ["Lights out. Your cards were bad anyway.", "Blackout. Finally, a fair fight."],
  mutiny: ["Mutiny! Nobody's judging. Anarchy.", "No judge? Finally, democracy."],
  rollover: ["Rollover. Win it properly or don't win it.", "Favourites count this round. Be likeable for once."],
  overruleEvent: ["The audience gets a say. Play to the crowd.", "Audience Overrule. They're watching you, judge."],
  suddenDeath: ["Sudden Death. Somebody's going home.", "Sudden Death! I'm not nervous. You're nervous."],
};
const pickLine = (lines: string[]) => lines[Math.floor(Math.random() * lines.length)];
const fillLine = (line: string, w: string, j: string) => line.replace(/\{w\}/g, w).replace(/\{j\}/g, j);

function botBanter(s: S, now: number) {
  const r = rates(s);
  const mild = r.tone === "mild";
  const czar = s.czarId ? getPlayer(s, s.czarId) : undefined;
  const brain = s.botBrain?.key === `${s.round}:judging` ? s.botBrain.plan : undefined;
  if (czar?.isBot && talks(s)) pushChat(s, { by: czar.id, name: czar.name, text: brain?.quip ?? pickLine(mild ? MILD_JUDGE_LINES : JUDGE_LINES), at: now, bot: true });
  const w = s.roundWinnerId ? getPlayer(s, s.roundWinnerId) : undefined;
  const line = w?.isBot && talks(s) ? s.botQuips?.[w.id] : undefined;
  if (w && line) pushChat(s, { by: w.id, name: w.name, text: line, at: now + 1, bot: true });
  if (w?.isBot && Math.random() < 0.3) botEmote(s, w.id, "😂", now);
  // No model this round: stock trash talk, and sometimes some noise.
  const modelOn = !!s.botBrain?.plan && s.botBrain.key.startsWith(`${s.round}:`);
  if (modelOn || !w) return;
  const bots = s.players.filter((p) => p.isBot && p.id !== czar?.id);
  const judgeName = czar?.name ?? "the judge";
  if (w.isBot && !line && Math.random() < 0.6 && talks(s))
    pushChat(s, { by: w.id, name: w.name, text: fillLine(pickLine(mild ? MILD_GLOAT_LINES : GLOAT_LINES), w.name, judgeName), at: now + 1, bot: true });
  const hecklers = bots.filter((b) => b.id !== w.id);
  const heckler = hecklers[Math.floor(Math.random() * hecklers.length)];
  if (heckler && Math.random() < 0.55 && talks(s)) {
    (s.botLines ??= []).push({ by: heckler.id, text: fillLine(pickLine(mild ? MILD_ROAST_LINES : ROAST_LINES), w.name, judgeName), at: now + between([1800, 3200]) });
  }
  if (Math.random() < r.stockFx) {
    const fx = w.isBot ? pickLine(["airhorn", "confetti", "fireworks", "money"]) : pickLine(["trombone", "crickets", "tomatoes"]);
    const by = w.isBot ? w : heckler;
    if (by) botFx(s, by.id, fx, now);
  }
}

function recordRound(s: S) {
  const key = s.winningKey ?? s.roundWinnerId;
  if (!key || !s.prompt) return;
  const w = getPlayer(s, ownerOf(key));
  const judgeP = s.czarId ? getPlayer(s, s.czarId) : undefined;
  let reactions = 0;
  for (const k of s.revealOrder) {
    const n = Object.keys(s.reactions?.[k] ?? {}).length;
    count(s, ownerOf(k), "reactionsReceived", n);
    if (k === key) reactions = n;
  }
  const fb = feedback(s, key);
  s.history = [
    ...(s.history ?? []),
    {
      round: s.round,
      prompt: s.prompt.text,
      answers: (s.submissions[key] ?? []).map((c) => c.text),
      winnerId: ownerOf(key),
      winnerName: w?.name ?? "Someone",
      winnerBot: !!w?.isBot,
      judgeName: judgeP?.name ?? "The judge",
      favourites: fb.favouritedBy.length,
      reactions,
      crowd: crowdVotes(s)[s.revealOrder.indexOf(key)] ?? 0,
      packId: s.prompt.packId,
    },
  ].slice(-40);
}

export function voteRematch(s: S, byId: string) {
  if (s.phase !== "gameOver") throw new GameError("The game isn't over yet.");
  if (!getPlayer(s, byId)) throw new GameError("You're not in this room.");
  const votes = (s.rematch ??= []);
  s.rematch = votes.includes(byId) ? votes.filter((x) => x !== byId) : [...votes, byId];
  bump(s);
}

export function rematchReady(s: GameState): boolean {
  const people = s.players.filter((p) => !p.isBot && p.connected);
  return s.phase === "gameOver" && people.length > 0 && people.every((p) => s.rematch?.includes(p.id));
}

function randomPick<T>(arr: T[], n: number): T[] {
  return shuffle([...arr]).slice(0, n);
}

/** How long bots wait for the model's answer before playing on their own. */
export const BRAIN_GRACE_MS = 12_000;

const brainKey = (s: S) => `${s.round}:${s.phase}`;

function brainFor(s: S, now: number): BotPlan | "wait" | null {
  const b = s.botBrain;
  if (!b || b.key !== brainKey(s) || b.failed) return null;
  if (b.plan) return b.plan;
  return now < b.askedAt + BRAIN_GRACE_MS ? "wait" : null;
}

/** Claims an undecided bot decision (once per round and phase) and returns what to ask the model; the caller reports back with `applyBotPlan` or `botBrainFailed`. */
export function claimBotWork(s: S, now = Date.now()): BotWork | null {
  if (s.settings.smartBots === false) return null;
  const key = brainKey(s);
  if (s.botBrain?.key === key) return null;
  const czar = s.czarId ? getPlayer(s, s.czarId) : undefined;
  let work: BotWork | null = null;
  if (s.phase === "choosing" && czar?.isBot && s.promptChoices?.length) {
    work = { kind: "choose", key, judge: czar.name, prompts: s.promptChoices.map((p) => ({ text: p.text, pick: p.pick })) };
  } else if (s.phase === "submitting" && s.prompt && !isBlind(s)) {
    const pick = s.prompt.pick;
    const bots = s.players
      .filter((p) => p.isBot && !p.waiting && p.id !== s.czarId && !isBenched(s, p.id) && !s.submissions[p.id] && (s.hands[p.id]?.length ?? 0) >= pick)
      .map((p) => ({ id: p.id, name: p.name, hand: s.hands[p.id].map((c) => ({ id: c.id, text: c.text })) }));
    if (bots.length) {
      work = { kind: "play", key, prompt: { text: s.prompt.text, pick }, bots, players: seatsFor(s) };
      // now and then, a bot may write its own answer instead of playing one
      const r = rates(s);
      if (pick === 1 && (s.botWrites?.blank ?? 0) < r.writes && Math.random() < r.write) work.write = true;
    }
  } else if (s.phase === "judging" && czar?.isBot && s.prompt && s.revealOrder.length) {
    work = {
      kind: "judge",
      key,
      judge: czar.name,
      prompt: { text: s.prompt.text, pick: s.prompt.pick },
      entries: s.revealOrder.map((id) => (s.submissions[id] ?? []).map((c) => c.text)),
    };
  }
  if (!work) return null;
  if (rates(s).tone === "mild") work.tone = "mild";
  s.botBrain = { key, askedAt: now };
  bump(s);
  return work;
}

/** Bots answer people in chat at most this often per room. */
export const BOT_CHAT_GAP_MS = 8_000;
/** Bot lines in a row (with nobody else speaking) before the bots wait for something new. */
const BOT_CHAIN_MAX = 4;
/** How long before a bot fires back at another bot, if it does. */
const CHATTER_MS: [number, number] = [6_000, 12_000];
/** Gap between the lines of one exchange. */
const LINE_GAP_MS: [number, number] = [2_200, 4_000];

const seatsFor = (s: S): TableSeat[] => s.players.map((p) => ({ name: p.name, bot: !!p.isBot, score: p.score }));

/** How many bot lines end the chat, back to the last line from anyone else. */
function botRun(chat: ChatMessage[]): number {
  let n = 0;
  for (let i = chat.length - 1; i >= 0 && chat[i].bot; i--) n++;
  return n;
}

function releaseBotLines(s: S, now: number) {
  const lines = s.botLines ?? [];
  if (!lines.length) return;
  const due = lines.filter((l) => l.at <= now);
  if (!due.length) return;
  s.botLines = lines.filter((l) => l.at > now);
  if (!s.botLines.length) delete s.botLines;
  for (const l of due) {
    const p = getPlayer(s, l.by);
    if (p) pushChat(s, { by: p.id, name: p.name, text: l.text, at: Math.max(l.at, now - 1000), bot: true });
  }
  bump(s);
}

function revealScene(s: S): string {
  const name = (id: string | null | undefined) => (id ? (getPlayer(s, id)?.name ?? "someone") : "someone");
  const prompt = s.prompt?.text ?? "";
  const card = (key: string) => `"${fillPrompt(prompt, (s.submissions[key] ?? []).map((c) => c.text))}"`;
  const win = s.winningKey ?? s.roundWinnerId ?? "";
  const losers = s.revealOrder.filter((k) => k !== win).slice(0, 6);
  return [
    `Round ${s.round}: ${name(s.czarId)} judged and picked ${name(s.roundWinnerId)}'s ${card(win)}.`,
    losers.length ? `Losing cards: ${losers.map((k) => `${name(ownerOf(k))}: ${card(k)}`).join("; ")}.` : "",
  ]
    .filter(Boolean)
    .join(" ");
}

/** A Chaos moment the bots can react to: which stock lines fit, who it's about, and what happened in words. */
type Moment = { kind: string; who?: string | null; text: string };

function chaosMoment(s: S, n: ChaosNote): Moment | null {
  const name = (id?: string | null) => (id ? (getPlayer(s, id)?.name ?? "someone") : "someone");
  switch (n.kind) {
    case "event": {
      if (n.event === "bankrupt") return null; // the bankrupt note says who paid
      const e = CHAOS_EVENTS[n.event];
      return { kind: n.event === "overrule" ? "overruleEvent" : n.event, text: `${e.name} this round: ${e.text}` };
    }
    case "bankrupt":
      return { kind: "bankrupt", who: n.playerId, text: `Bankrupt: ${name(n.playerId)}, the leader, lost a point to the pot.` };
    case "steal":
      return { kind: "steal", text: "Someone used Pickpocket and swapped a card into someone else's face-down answer." };
    case "perk":
      if (n.perk === "veto" && n.by) return { kind: "veto", who: n.by, text: `${name(n.by)} used Veto and threw out the judge's prompt.` };
      if (n.perk === "object" && n.by) return { kind: "object", who: n.by, text: `${name(n.by)} objected to the judge's pick and called a vote.` };
      return null;
    case "blocked":
      return { kind: "blocked", who: n.playerId, text: `${name(n.playerId)}'s Plot Armour blocked a ${n.perk === "bankrupt" ? "Bankrupt" : PERKS[n.perk].name}.` };
    case "verdict": {
      if (n.vote === "appeal") {
        const by = [...(s.chaos?.feed ?? [])].reverse().find((x) => x.seq < n.seq && x.kind === "perk" && x.perk === "object");
        const who = by?.kind === "perk" ? by.by : null;
        return n.flipped
          ? { kind: "appealWon", who, text: `${name(who)} won the appeal: the point moved to their card.` }
          : { kind: "appealLost", who, text: `${name(who)} lost the appeal and a point.` };
      }
      if (n.vote === "corrupt" && n.flipped) return { kind: "corrupt", text: "The table voted the bribed win Corrupt! and took the point back." };
      if (n.vote === "overrule" && n.flipped) return { kind: "overrule", who: s.czarId, text: `The audience overruled ${name(s.czarId)}'s pick.` };
      return null;
    }
  }
  return null;
}

/** Chaos notes the bots haven't looked at yet (Lots only), with the fresh ones they could react to. */
function chaosPending(s: S, now: number): { last: number; moments: { m: Moment; at: number }[] } | null {
  const feed = s.chaos?.feed;
  if (!feed?.length || rates(s).chaosLines <= 0) return null;
  let seen = s.botChat?.chaosSeq ?? 0;
  if (seen > feed[feed.length - 1].seq) seen = 0; // the feed started over
  const fresh = feed.filter((n) => n.seq > seen);
  if (!fresh.length) return null;
  const moments = fresh
    .filter((n) => now - n.at < 20_000)
    .map((n) => ({ m: chaosMoment(s, n), at: n.at }))
    .filter((x): x is { m: Moment; at: number } => !!x.m);
  return { last: fresh[fresh.length - 1].seq, moments };
}

/** Without the model, a bot reacts to a Chaos moment from stock lines, a moment after it happens. */
const CHAOS_STOCK_MS = 1500;

function chaosStockDue(s: S, now: number): number | null {
  const p = chaosPending(s, now);
  if (!p) return null;
  return p.moments.length ? Math.max(...p.moments.map((x) => x.at)) + CHAOS_STOCK_MS : now;
}

function chaosBanter(s: S, now: number) {
  const due = chaosStockDue(s, now);
  if (due == null || now < due) return;
  const p = chaosPending(s, now)!;
  s.botChat = { asked: 0, at: Number.NEGATIVE_INFINITY, ...s.botChat, chaosSeq: p.last };
  const m = p.moments[p.moments.length - 1]?.m;
  const lines = m && CHAOS_LINES[m.kind];
  if (lines && Math.random() < rates(s).chaosLines) {
    const bots = s.players.filter((b) => b.isBot);
    const others = bots.filter((b) => b.id !== m.who);
    const pool = others.length ? others : bots;
    const by = pool[Math.floor(Math.random() * pool.length)];
    const who = m.who ? (getPlayer(s, m.who)?.name ?? "you") : "you";
    if (by) pushChat(s, { by: by.id, name: by.name, text: pickLine(lines).replace(/\{p\}/g, who), at: now, bot: true });
  }
  bump(s);
}

/** What Chaos is doing at the table, for the model. */
function chaosContext(s: S, moments: { m: Moment }[]): string | undefined {
  if (!chaosOn(s)) return undefined;
  const out = moments.map((x) => x.m.text);
  const ev = s.chaos?.event;
  if (ev && !moments.some((x) => x.m.kind === ev)) out.unshift(`This round's table event: ${CHAOS_EVENTS[ev].name} (${CHAOS_EVENTS[ev].text})`);
  return out.length ? out.join(" ") : undefined;
}

/** Claims bot table talk for the model: react to the round or game end or a Chaos moment, answer a person, or fire back
 *  at a bot. How often, and how hard, follows the room's level (`BOT_RATES`). Returns what to ask, or null; report back with `applyBotChat`. */
export function claimBotChat(s: S, now = Date.now()): BotWork | null {
  if (s.settings.smartBots === false) return null;
  const bots = s.players.filter((p) => p.isBot);
  if (!bots.length || s.botLines?.length) return null;
  const r = rates(s);
  const chat = s.chat ?? [];
  const last = chat[chat.length - 1];
  const talk = s.botChat ?? { asked: 0, at: Number.NEGATIVE_INFINITY };
  const fresh = !!last && last.seq > talk.asked && now - last.at < 40_000;
  const pending = chaosPending(s, now);
  let event: ChatEvent | null = null;
  if (s.phase === "reveal" && s.roundWinnerId && talk.round !== s.round) event = "reveal";
  else if (s.phase === "gameOver" && talk.over !== s.round) event = "gameOver";
  else if (pending?.moments.length) event = "chaos";
  else if (r.talk > 0 && fresh && !last.bot && s.players.some((p) => p.id === last.by && !p.isBot) && now - talk.at >= BOT_CHAT_GAP_MS) event = "reply";
  else if (r.fireBack && fresh && last.bot && talk.chatterAt && now >= talk.chatterAt && botRun(chat) < BOT_CHAIN_MAX) event = "chatter";
  if (!event) {
    // a bot was going to fire back, but the moment passed (someone else spoke, or enough was said)
    if (talk.chatterAt && now >= talk.chatterAt && s.botChat) {
      delete s.botChat.chatterAt;
      bump(s);
    }
    return null;
  }
  const reacting = event === "reveal" || event === "gameOver";
  const speak = Math.random() < (event === "chaos" ? r.chaosLines : r.talk);
  const fxFree = now - (s.botFxAt ?? 0) >= r.fxGapMs;
  const writes = s.botWrites ?? { blank: 0, deck: 0 };
  const can = {
    effect: reacting && fxFree && Math.random() < r.effect,
    sound: reacting && fxFree && Math.random() < r.sound,
    card: speak && event !== "reply" && writes.deck < r.deckCards && (s.customCards?.length ?? 0) < MAX_CUSTOM_CARDS && Math.random() < r.deckCard,
  };
  s.botChat = { ...talk, asked: last?.seq ?? talk.asked, at: now };
  delete s.botChat.chatterAt;
  if (event === "reveal") s.botChat.round = s.round;
  if (event === "gameOver") s.botChat.over = s.round;
  if (pending) s.botChat.chaosSeq = pending.last;
  bump(s);
  if (!speak && !can.effect && !can.sound) return null;
  const n = (talk.n ?? 0) + 1;
  s.botChat.n = n;
  s.botChat.mute = !speak;
  const scores = s.players.map((p) => `${p.name} ${p.score}`).join(", ");
  const winner = s.gameWinnerId ? getPlayer(s, s.gameWinnerId)?.name : undefined;
  const scene =
    s.phase === "lobby"
      ? "Everyone is in the lobby, waiting for the game to start."
      : s.phase === "gameOver"
        ? `The game just ended${winner ? `: ${winner} won` : ""}. Final scores: ${scores}.`
        : event === "reveal"
          ? `${revealScene(s)} Scores: ${scores}.`
          : `Round ${s.round}. ${s.czarId ? `${getPlayer(s, s.czarId)?.name ?? "Someone"} is judging. ` : ""}${s.prompt ? `The prompt is "${s.prompt.text}". ` : ""}Scores: ${scores}.`;
  const work: BotWork = {
    kind: "chat",
    key: `chat:${n}`,
    bots: bots.map((b) => ({ id: b.id, name: b.name })),
    scene,
    lines: chat.slice(-8).map((m) => ({ name: m.name, text: m.text, bot: !!m.bot })),
    event,
    players: seatsFor(s),
  };
  if (can.effect || can.sound || can.card) work.can = can;
  const context = r.chaosLines > 0 ? chaosContext(s, pending?.moments ?? []) : undefined;
  if (context) work.chaos = context;
  if (!speak) work.mute = true;
  if (r.tone === "mild") work.tone = "mild";
  return work;
}

/** The model's answer to the table talk: the first line now, the rest a few seconds apart, plus
 *  any effect, soundboard clip or card a bot wanted. Ignored if a newer claim went out since. */
export function applyBotChat(s: S, key: string, plan: BotPlan | null, now = Date.now()): boolean {
  const talk = s.botChat;
  if (!plan || !talk || key !== `chat:${talk.n ?? 0}` || talk.done === talk.n) return false;
  talk.done = talk.n;
  const r = rates(s);
  const says = talk.mute ? [] : (plan.says ?? (plan.say ? [plan.say] : [])).filter((l) => getPlayer(s, l.by)?.isBot).slice(0, Math.min(SAYS_MAX, r.lines));
  let changed = false;
  let at = now;
  says.forEach((l, i) => {
    const bot = getPlayer(s, l.by)!;
    if (i === 0) pushChat(s, { by: bot.id, name: bot.name, text: l.text, at: now, bot: true });
    else (s.botLines ??= []).push({ by: bot.id, text: l.text, at: (at += between(LINE_GAP_MS)) });
  });
  if (says.length) {
    talk.at = now;
    if (r.fireBack && Math.random() < 0.6) talk.chatterAt = at + between(CHATTER_MS);
    changed = true;
  }
  const bots = s.players.filter((p) => p.isBot);
  const fxBy = says[0]?.by ?? bots[Math.floor(Math.random() * bots.length)]?.id;
  if (fxBy && plan.soundClip && botFx(s, fxBy, "soundboard", now, plan.soundClip)) changed = true;
  else if (fxBy && plan.effect && botFx(s, fxBy, plan.effect, now)) changed = true;
  if (!talk.mute && plan.card && botWriteCard(s, plan.card.by, plan.card.kind, plan.card.text, now + 1)) changed = true;
  if (changed) bump(s);
  return changed;
}

export function applyBotPlan(s: S, key: string, plan: BotPlan, now = Date.now()): boolean {
  if (s.botBrain?.key !== key || s.botBrain.plan || s.botBrain.failed) return false;
  plan = botWritesAnswer(s, plan);
  s.botBrain.plan = plan;
  if (plan.quips) s.botQuips = { ...s.botQuips, ...plan.quips };
  const czar = s.czarId ? getPlayer(s, s.czarId) : undefined;
  if (s.phase === "choosing" && czar?.isBot && plan.quip && talks(s)) pushChat(s, { by: czar.id, name: czar.name, text: plan.quip, at: now, bot: true });
  const talker = plan.banter && s.phase === "submitting" && talks(s) ? getPlayer(s, plan.banter.by) : undefined;
  if (talker?.isBot && plan.banter) pushChat(s, { by: talker.id, name: talker.name, text: plan.banter.text, at: now, bot: true });
  bump(s);
  tick(s, now);
  return true;
}

function botWritesAnswer(s: S, plan: BotPlan): BotPlan {
  const w = plan.write;
  if (!w || s.phase !== "submitting" || (s.prompt?.pick ?? 1) !== 1) return plan;
  const bot = getPlayer(s, w.by);
  const writes = (s.botWrites ??= { blank: 0, deck: 0 });
  const text = String(w.text ?? "").replace(/\s+/g, " ").replace(/_+/g, "").trim();
  if (!bot?.isBot || s.submissions[bot.id] || writes.blank >= rates(s).writes || text.length < 2 || text.length > 100) return plan;
  s.seq = (s.seq ?? 0) + 1;
  const card: ResponseCard = { id: `blank:${s.seq}:${Math.random().toString(36).slice(2, 6)}`, text, packId: "blank" };
  (s.hands[bot.id] ??= []).push(card);
  (s.packNames ??= {}).blank = "Blank card";
  writes.blank += 1;
  return { ...plan, plays: { ...plan.plays, [bot.id]: [card.id] } };
}

export function botBrainFailed(s: S, key: string, now = Date.now()): boolean {
  if (s.botBrain?.key !== key || s.botBrain.plan || s.botBrain.failed) return false;
  s.botBrain.failed = true;
  bump(s);
  tick(s, now);
  return true;
}

function planIndex(plan: BotPlan | "wait" | null, n: number): number | null {
  const i = plan && plan !== "wait" ? plan.index : undefined;
  return i != null && Number.isInteger(i) && i >= 0 && i < n ? i : null;
}

function plannedCards(s: S, plan: BotPlan | "wait" | null, id: string, pick: number): string[] | null {
  const ids = plan && plan !== "wait" ? plan.plays?.[id] : undefined;
  if (!ids || ids.length !== pick || new Set(ids).size !== pick) return null;
  const hand = s.hands[id] ?? [];
  return ids.every((c) => hand.some((h) => h.id === c)) ? ids : null;
}

export function tick(s: S, now = Date.now()): boolean {
  const before = s.version;
  releaseBotLines(s, now);
  if (isTemperature(s)) {
    tempTick(s, now);
    return s.version !== before;
  }
  chaosTick(s, now);
  if (s.phase === "choosing") {
    const brain = brainFor(s, now);
    const botDue = s.botActAt && now >= s.botActAt && brain !== "wait";
    const timedOut = s.deadline && now >= s.deadline;
    if ((botDue || timedOut) && s.czarId && s.promptChoices?.length) {
      const n = s.promptChoices.length;
      const czarIsBot = !!getPlayer(s, s.czarId)?.isBot;
      const planned = czarIsBot ? planIndex(brain, n) : null;
      choosePrompt(s, s.czarId, planned ?? Math.floor(Math.random() * n), now, true);
    }
  } else if (s.phase === "submitting") {
    const brain = brainFor(s, now);
    const pick = s.prompt?.pick ?? 1;
    for (const [id, at] of Object.entries(s.botTimers ?? {})) {
      if (now >= at && s.phase === "submitting" && !s.submissions[id] && s.hands[id] && !getPlayer(s, id)?.waiting) {
        if (chaosBotTurn(s, id, now) && s.phase !== "submitting") break;
        if (puppetHold(s, id) || s.submissions[id]) continue;
        const need = s.prompt?.pick ?? 1; // a Veto may have swapped the prompt
        const planned = plannedCards(s, brain, id, need);
        if (!planned && brain === "wait") continue;
        submit(s, id, planned ?? randomPick(s.hands[id], need).map((c) => c.id), now, true);
      }
    }
    if (s.phase === "submitting" && s.deadline && now >= s.deadline) {
      for (const p of activeSubmitters(s)) {
        while (s.phase === "submitting" && owes(s, p) > 0 && (s.hands[p.id]?.length ?? 0) >= pick) {
          const planned = p.isBot && !s.submissions[p.id] ? plannedCards(s, brain, p.id, pick) : null;
          submit(s, p.id, planned ?? randomPick(s.hands[p.id], pick).map((c) => c.id), now, true);
        }
      }
      if (s.phase === "submitting") {
        // still stuck (e.g. disconnected players without cards) – force judging
        for (const p of activeSubmitters(s)) p.connected = owes(s, p) === 0 && p.connected;
        maybeStartJudging(s, now);
        bump(s);
      }
    }
  } else if (s.phase === "judging") {
    const brain = brainFor(s, now);
    const botDue = s.botActAt && now >= s.botActAt && brain !== "wait";
    const timedOut = s.deadline && now >= s.deadline;
    if ((botDue || timedOut) && s.czarId && s.revealOrder.length > 0) {
      const n = s.revealOrder.length;
      const czarIsBot = !!getPlayer(s, s.czarId)?.isBot;
      const planned = czarIsBot ? planIndex(brain, n) : null;
      judge(s, s.czarId, planned ?? Math.floor(Math.random() * n), now, true);
    }
  } else if (s.phase === "reveal") {
    if (s.deadline && now >= s.deadline) {
      recordRound(s);
      const w = s.roundWinnerId ? getPlayer(s, s.roundWinnerId) : undefined;
      const champ = chaosOn(s) ? chaosChampion(s) : w && w.score >= s.settings.pointsToWin ? w.id : null;
      if (champ) endGame(s, champ, now);
      else startRound(s, now);
      bump(s);
    }
  }
  chaosBanter(s, now);
  return s.version !== before;
}

export function nextTimerAt(s: S, now = Date.now()): number | null {
  const times: number[] = [];
  if (s.deadline) times.push(s.deadline);
  // while bots wait for the model, their moves can't happen before the answer or the grace ends
  const waitUntil = brainFor(s, now) === "wait" ? s.botBrain!.askedAt + BRAIN_GRACE_MS : 0;
  if (s.botActAt) times.push(Math.max(s.botActAt, waitUntil));
  for (const t of Object.values(s.botTimers ?? {})) times.push(Math.max(t, waitUntil));
  if (isTemperature(s) && s.phase !== "lobby" && s.phase !== "gameOver") {
    times.push(...tempTimers(s));
    if (s.deadline) times.splice(times.indexOf(s.deadline), 1); // tempTimers has the real one (React runs into its grace)
  }
  times.push(...chaosTimers(s));
  for (const l of s.botLines ?? []) times.push(l.at);
  const stock = chaosStockDue(s, now);
  if (stock != null) times.push(stock);
  const chatter = s.botChat?.chatterAt;
  if (chatter && now - chatter < 4000 && (s.chat ?? []).at(-1)?.bot) times.push(chatter);
  if (s.arena && s.phase === "gameOver" && s.arenaRestartAt) times.push(s.arenaRestartAt);
  return times.length ? Math.min(...times) : null;
}

function feedback(s: S, author: string) {
  const reactions: Record<string, string[]> = {};
  for (const [by, emoji] of Object.entries(s.reactions?.[author] ?? {})) (reactions[emoji] ??= []).push(by);
  const favouritedBy = Object.entries(s.favourites ?? {})
    .filter(([, f]) => f.author === author)
    .map(([by]) => by);
  return { reactions, favouritedBy };
}

export function toPublicView(s: S): PublicView {
  const showCards = s.phase === "judging" || s.phase === "vote" || s.phase === "reveal" || s.phase === "gameOver";
  const showAuthors = s.phase === "reveal" || s.phase === "gameOver" || s.chaos?.vote?.kind === "appeal";
  const order = s.phase === "submitting" ? Object.keys(s.submissions) : s.revealOrder;
  const votes = crowdVotes(s);
  return {
    version: s.version,
    phase: s.phase,
    round: s.round,
    hostId: s.hostId,
    players: s.players.map((p) => ({ ...p, submitted: !!s.submissions[p.id] && owes(s, p) === 0 })),
    czarId: s.czarId,
    prompt: s.prompt,
    promptChoices: s.phase === "choosing" ? (s.promptChoices ?? []) : [],
    sharedPacks: s.sharedPacks ?? [],
    customCards: s.customCards ?? [],
    lastAward: s.lastAward ?? null,
    awards: s.awards ?? [],
    packNames: s.packNames ?? {},
    submissions: order.map((key, index) => ({
      index,
      cards: showCards ? (s.submissions[key] ?? []) : null,
      playerId: showAuthors ? ownerOf(key) : null,
      ...(showCards ? feedback(s, key) : { reactions: {}, favouritedBy: [] }),
      ...(showCards ? { crowd: votes[index] ?? 0, custom: (s.submissions[key] ?? []).some(isPlayerCard) } : {}),
      ...(pileChaos(s, key) ? { chaos: pileChaos(s, key) } : {}),
    })),
    roundWinnerId: s.phase === "reveal" || s.phase === "gameOver" ? s.roundWinnerId : null,
    winningIndex: s.roundWinnerId && showAuthors ? s.revealOrder.indexOf(s.winningKey ?? s.roundWinnerId) : null,
    gameWinnerId: s.gameWinnerId,
    ...(s.endedEarly ? { endedEarly: true } : {}),
    deadline: s.deadline,
    // rooms from before music was packs-only can still hold a YouTube link: it counts as none
    settings: s.settings.music && s.settings.music.kind !== "pack" ? { ...s.settings, music: null } : s.settings,
    promptsLeft: s.promptDeck.length,
    responsesLeft: s.responseDeck.length,
    lastEvent: s.lastEvent,
    nextTimerAt: nextTimerAt(s),
    chat: s.chat ?? [],
    emotes: s.emotes ?? [],
    effects: s.effects ?? [],
    rematch: s.rematch ?? [],
    audience: s.audienceCount ?? 0,
    history: s.history ?? [],
    doubles: Object.keys(s.doubles ?? {}),
    ...(s.arena ? { arena: true, arenaNextAt: s.phase === "gameOver" ? (s.arenaRestartAt ?? null) : null } : {}),
    ...(isTemperature(s) ? { temperature: tempView(s) } : {}),
    ...(chaosOn(s) ? { chaos: chaosView(s) } : {}),
  };
}

/** Engine internals the Room Temperature module (./temperature) shares. Not for anything else. */
export const kit = {
  bump,
  award,
  count,
  addEffect,
  beginSubmitting,
  crown,
  startRound,
  between,
  endGame,
  refill,
  leader,
  playedAt,
  backToLobby,
};

export function playedBy(s: GameState, playerId: string): ResponseCard[] {
  return [...(s.submissions[playerId] ?? []), ...(s.submissions[secondKey(playerId)] ?? [])];
}

const BOT_NAMES = [
  "Botany Bay",
  "Sir Chips-a-Lot",
  "Glitchy Ritchie",
  "Unit 404",
  "Clanky",
  "Byte Me",
  "RoboRita",
  "Deep Blush",
  "Toaster Prime",
  "Captain Captcha",
  "Data Dan",
  "Wi-Fiona",
];

export function makeBot(s: GameState): Omit<Player, "score" | "connected"> {
  const used = new Set(s.players.map((p) => p.name));
  const name = BOT_NAMES.find((n) => !used.has(n)) ?? `Bot ${s.players.length + 1}`;
  const usedAvatars = new Set(s.players.map((p) => p.avatar));
  let avatar = 0;
  while (usedAvatars.has(avatar) && avatar < 12) avatar++;
  return { id: `bot-${Math.random().toString(36).slice(2, 10)}`, name, isBot: true, avatar };
}

export function fillPrompt(prompt: string, answers: string[]): string {
  const clean = answers.map((a) => a.replace(/\.$/, ""));
  if (countBlanks(prompt) === 0) return `${prompt} ${answers.join(" ")}`;
  let i = 0;
  return prompt.replace(/_/g, () => clean[i++] ?? "____");
}
