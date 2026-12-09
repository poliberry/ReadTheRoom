// Authoritative, framework-free game rules. Used by the offline (vs. bots) mode in the
// client and by the online game server, so both behave identically.
//
// All mutating functions operate in place on a GameState and bump `version`.
// They throw GameError for illegal moves.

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
  REACTIONS,
  REWARDS,
} from "./types";
import type { BotPlan, BotWork } from "./bots";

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
  if (!Array.isArray(next.packIds) || next.packIds.length === 0) throw new GameError("Pick at least one pack.");
  next.packIds = [...new Set(next.packIds.map(String))].slice(0, 30);
  s.settings = next;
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

// ---------------------------------------------------------------- time played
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

// ---------------------------------------------------------------- reactions and favourites
const canReactNow = (s: S) => s.phase === "judging" || s.phase === "reveal" || s.phase === "gameOver";

function authorAt(s: S, index: number) {
  if (!canReactNow(s)) throw new GameError("Cards can't be reacted to right now.");
  const author = s.revealOrder[Math.floor(index)];
  if (!author || !s.submissions[author]) throw new GameError("No such card.");
  return author;
}

/** React to a played card with one of REACTIONS (the same emoji again, or null, takes it back). */
export function react(s: S, byId: string, index: number, emoji: string | null, now = Date.now()) {
  if (!getPlayer(s, byId)) throw new GameError("You're not in this game.");
  const author = authorAt(s, index);
  if (author === byId) throw new GameError("That's your own card.");
  if (emoji != null && !(REACTIONS as readonly string[]).includes(emoji)) throw new GameError("Unknown reaction.");
  const mine = ((s.reactions ??= {})[author] ??= {});
  if (emoji == null || mine[byId] === emoji) delete mine[byId];
  else mine[byId] = emoji;
  playedAt(s, byId, now);
  bump(s);
}

/**
 * Favourite a played card: one per player per round, worth a Card Point to whoever played it.
 * While the judge is still deciding, authors are secret, so the point is paid at the reveal
 * (and the favourite can still be moved or taken back until then).
 */
export function favourite(s: S, byId: string, index: number, now = Date.now()) {
  if (!getPlayer(s, byId)) throw new GameError("You're not in this game.");
  const author = authorAt(s, index);
  if (author === byId) throw new GameError("You can't favourite your own card.");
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
function payBackers(s: S, winnerId: string) {
  for (const [by, f] of Object.entries(s.favourites ?? {})) {
    if (f.paid || f.author !== winnerId || by === s.czarId) continue;
    const p = getPlayer(s, by);
    if (p) award(s, p, REWARDS.backedWinner, "backed");
  }
}

function payFavourites(s: S) {
  for (const f of Object.values(s.favourites ?? {})) {
    if (f.paid) continue;
    f.paid = true;
    const p = getPlayer(s, f.author);
    if (p) award(s, p, REWARDS.favourite, "favourite");
  }
}

/** Bots have opinions too: a few reactions (and the odd favourite) when the winner is revealed. */
function botReactions(s: S) {
  const authors = s.revealOrder;
  for (const b of s.players) {
    if (!b.isBot) continue;
    const others = authors.filter((a) => a !== b.id);
    if (!others.length) continue;
    const pickOne = () => (Math.random() < 0.5 && s.roundWinnerId && s.roundWinnerId !== b.id ? s.roundWinnerId : others[Math.floor(Math.random() * others.length)]);
    if (Math.random() < 0.45) ((s.reactions ??= {})[pickOne()] ??= {})[b.id] = REACTIONS[Math.floor(Math.random() * REACTIONS.length)];
    if (Math.random() < 0.2 && !s.favourites?.[b.id]) (s.favourites ??= {})[b.id] = { author: pickOne(), paid: false };
  }
}

/** Spend Card Points on a card of your own. In the lobby (or after a game) it's added to the
 *  room's decks for the next game; during a game it's shuffled into the live deck. Either way
 *  it stays in the room for later games. */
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
  const card: CustomCard = { kind, text, pick: Math.max(1, blanks), by: byId, byName: p.name };
  p.cardPoints = (p.cardPoints ?? 0) - cost;
  list.push(card);
  const id = `custom:${list.length}:${Math.random().toString(36).slice(2, 8)}`;
  // Mid-game, the card joins the live decks right away, shuffled into the top third
  // (decks are drawn from the end) so it turns up this game for whoever draws it.
  const inGame = s.phase !== "lobby" && s.phase !== "gameOver";
  if (inGame && kind === "response") insertNearTop(s, s.responseDeck, { id, text, packId: "custom" });
  if (inGame && kind === "prompt") insertNearTop(s, s.promptDeck, { id, text, pick: card.pick, packId: "custom" }, 1);
  bump(s);
}

/** Put a custom card where it'll be drawn soon (within the next couple of rounds). */
function insertNearTop<T>(s: S, deck: T[], card: T, spread = 4) {
  const span = Math.max(1, Math.min(deck.length, s.players.length * spread));
  deck.splice(deck.length - Math.floor(Math.random() * span), 0, card);
}

const MAX_SHARED_PER_PLAYER = 10;

/** Any player can bring their own packs (public or private) into the lobby. Sharing a pack
 *  also switches it on; the host can still switch it off. */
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
  // Joining mid-game: deal a hand so they can play from this round onward.
  if (s.phase !== "lobby" && s.phase !== "gameOver") {
    s.hands[p.id] = [];
    refill(s, p.id);
    if (p.isBot && s.phase === "submitting") scheduleBot(s, p.id, now);
  }
  bump(s);
  return p;
}

export function removePlayer(s: S, id: string, now = Date.now()) {
  const idx = s.players.findIndex((p) => p.id === id);
  if (idx < 0) return;
  const wasCzar = s.czarId === id;
  s.players.splice(idx, 1);
  const hand = s.hands[id];
  if (hand) s.responseDiscard.push(...hand);
  delete s.hands[id];
  const sub = s.submissions[id];
  if (sub) s.responseDiscard.push(...sub);
  delete s.submissions[id];
  s.revealOrder = s.revealOrder.filter((p) => p !== id);
  if (s.botTimers) delete s.botTimers[id];
  // packs they shared leave with them
  for (const sp of (s.sharedPacks ?? []).filter((p) => p.sharedBy === id)) dropShared(s, sp.id);
  s.lastEvent = { type: "playerLeft", playerId: id };

  if (s.hostId === id) {
    const nextHost = s.players.find((p) => !p.isBot) ?? s.players[0];
    s.hostId = nextHost?.id ?? "";
  }

  if (s.phase !== "lobby" && s.phase !== "gameOver") {
    if (s.players.length < MIN_PLAYERS) {
      backToLobby(s);
    } else if (wasCzar && (s.phase === "choosing" || s.phase === "submitting" || s.phase === "judging")) {
      // Void the round: return played cards to their owners and start over.
      for (const [pid, cards] of Object.entries(s.submissions)) s.hands[pid]?.push(...cards);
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
  for (const [pid, cards] of Object.entries(s.submissions)) s.hands[pid]?.push(...cards);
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
  for (const p of s.players) p.score = 0;
}

export function startGame(s: S, byId: string, packs: PackData[], now = Date.now()) {
  if (byId !== s.hostId) throw new GameError("Only the host can start the game.");
  if (s.phase !== "lobby" && s.phase !== "gameOver") throw new GameError("The game has already started.");
  if (s.players.length < MIN_PLAYERS) throw new GameError(`You need at least ${MIN_PLAYERS} players (add some bots!).`);
  const { prompts, responses } = buildDecks(packs);

  const needed = s.players.length * s.settings.handSize + 20;
  if (prompts.length < 5) throw new GameError("The selected packs need at least 5 prompt cards.");
  if (responses.length < needed)
    throw new GameError(`The selected packs need at least ${needed} response cards for ${s.players.length} players.`);

  s.promptDeck = shuffle(prompts);
  s.responseDeck = shuffle(responses);
  s.packNames = { ...Object.fromEntries(packs.map((p) => [p.id, p.name])), custom: "Custom" };
  // Cards players wrote with Card Points: mixed into the opening hands and early prompts,
  // so they actually come up this game.
  (s.customCards ?? []).forEach((c, i) => {
    if (c.kind === "prompt") insertNearTop(s, s.promptDeck, { id: `custom:p${i}`, text: c.text, pick: c.pick, packId: "custom" }, 2);
    else insertNearTop(s, s.responseDeck, { id: `custom:r${i}`, text: c.text, packId: "custom" }, s.settings.handSize + 3);
  });
  s.responseDiscard = [];
  s.hands = {};
  s.submissions = {};
  s.gameWinnerId = null;
  s.roundWinnerId = null;
  s.round = 0;
  s.czarId = null;
  for (const p of s.players) {
    p.score = 0;
    s.hands[p.id] = [];
  }
  // Random first judge.
  const first = Math.floor(Math.random() * s.players.length);
  startRound(s, now, first);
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

/** Begin a new round. `czarIndex` forces the judge seat, otherwise rotate.
 *  The judge first picks the prompt from three (unless the room turned that off). */
function startRound(s: S, now: number, czarIndex?: number) {
  if (s.promptDeck.length === 0) {
    endGame(s, leader(s));
    return;
  }
  // discard previous submissions
  for (const cards of Object.values(s.submissions)) s.responseDiscard.push(...cards);
  s.submissions = {};
  s.revealOrder = [];
  s.roundWinnerId = null;
  s.botActAt = null;
  s.botTimers = {};
  s.reactions = {};
  s.favourites = {};
  s.round += 1;

  let idx: number;
  if (czarIndex !== undefined) idx = ((czarIndex % s.players.length) + s.players.length) % s.players.length;
  else {
    const cur = s.players.findIndex((p) => p.id === s.czarId);
    idx = (cur + 1) % s.players.length;
  }
  s.czarId = s.players[idx].id;
  for (const p of s.players) refill(s, p.id);
  s.lastEvent = { type: "roundStart", round: s.round, czarId: s.czarId };

  const choose = s.settings.choosePrompt !== false && s.promptDeck.length >= 2;
  if (!choose) return beginSubmitting(s, s.promptDeck.pop()!, now);
  s.phase = "choosing";
  s.prompt = null;
  s.promptChoices = s.promptDeck.splice(-Math.min(PROMPT_CHOICES, s.promptDeck.length)).reverse();
  // Always timed, so an away judge can't stall the room (longer when the room has no timers).
  // Offline games run the clock only for bots; the local player is never rushed there.
  s.deadline = s.settings.judgeSeconds > 0 ? now + CHOOSE_SECONDS * 1000 : s.settings.submitSeconds > 0 ? now + 60_000 : null;
  const czar = getPlayer(s, s.czarId);
  s.botActAt = czar?.isBot ? now + BOT_CHOOSE_MS : null;
}

/** The judge picks this round's prompt; the other choices go to the bottom of the deck. */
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
    if (prompt.pick >= 3 && p.id !== s.czarId) {
      for (let i = 0; i < prompt.pick - 1; i++) {
        const c = drawResponse(s);
        if (c) s.hands[p.id].push(c);
      }
    }
  }
  s.deadline = s.settings.submitSeconds > 0 ? now + s.settings.submitSeconds * 1000 : null;
  for (const p of s.players) if (p.isBot && p.id !== s.czarId) scheduleBot(s, p.id, now);
}

function leader(s: S): string | null {
  let best: Player | null = null;
  for (const p of s.players) if (!best || p.score > best.score) best = p;
  return best?.id ?? null;
}

function endGame(s: S, winnerId: string | null) {
  // Card Points: winning the game always pays out 1-3
  const w = winnerId ? getPlayer(s, winnerId) : undefined;
  if (w && s.phase !== "gameOver") award(s, w, between(REWARDS.gameWin), "game");
  s.phase = "gameOver";
  s.gameWinnerId = winnerId;
  s.deadline = null;
  s.botActAt = null;
  s.botTimers = {};
  if (winnerId) s.lastEvent = { type: "gameWon", playerId: winnerId };
}

/** `auto`: played for the player by a timer (bots, or the clock running out), not by them. */
export function submit(s: S, playerId: string, cardIds: string[], now = Date.now(), auto = false) {
  if (s.phase !== "submitting") throw new GameError("It's not time to play cards.");
  if (playerId === s.czarId) throw new GameError("The judge doesn't play this round.");
  if (!getPlayer(s, playerId)) throw new GameError("You're not in this game.");
  if (s.submissions[playerId]) throw new GameError("You've already played this round.");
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
  s.submissions[playerId] = played;
  if (s.botTimers) delete s.botTimers[playerId];
  if (!auto) playedAt(s, playerId, now);
  s.lastEvent = { type: "submitted", playerId };
  maybeStartJudging(s, now);
  bump(s);
}

function activeSubmitters(s: S): Player[] {
  return s.players.filter((p) => p.id !== s.czarId);
}

function maybeStartJudging(s: S, now: number) {
  if (s.phase !== "submitting") return;
  const waiting = activeSubmitters(s).filter((p) => !s.submissions[p.id] && p.connected);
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
}

export function judge(s: S, czarId: string, index: number, now = Date.now(), auto = false) {
  if (s.phase !== "judging") throw new GameError("It's not time to judge.");
  if (czarId !== s.czarId) throw new GameError("Only the judge can pick the winner.");
  const winnerId = s.revealOrder[index];
  if (!winnerId) throw new GameError("No such submission.");
  const winner = getPlayer(s, winnerId);
  if (winner) winner.score += 1;
  // Card Points: your card winning the round pays 1-3
  if (winner) award(s, winner, between(REWARDS.cardWin), "round");
  s.roundWinnerId = winnerId;
  s.phase = "reveal";
  s.botActAt = null;
  s.deadline = now + s.settings.revealSeconds * 1000;
  if (!auto) playedAt(s, czarId, now);
  s.lastEvent = { type: "roundWon", playerId: winnerId, index };
  payBackers(s, winnerId);
  botReactions(s);
  payFavourites(s);
  bump(s);
}

function randomPick<T>(arr: T[], n: number): T[] {
  return shuffle([...arr]).slice(0, n);
}

/** How long bots wait for the model's answer before playing on their own. */
export const BRAIN_GRACE_MS = 12_000;

const brainKey = (s: S) => `${s.round}:${s.phase}`;

/** The model's answer for the current decision, or "wait" while it is still thinking. */
function brainFor(s: S, now: number): BotPlan | "wait" | null {
  const b = s.botBrain;
  if (!b || b.key !== brainKey(s) || b.failed) return null;
  if (b.plan) return b.plan;
  return now < b.askedAt + BRAIN_GRACE_MS ? "wait" : null;
}

/**
 * Smarter bots: if bots are about to decide something the model hasn't been asked about yet,
 * claim it (once per round and phase) and return what to ask. The caller asks the model and
 * reports back with `applyBotPlan` or `botBrainFailed`; until then (at most BRAIN_GRACE_MS)
 * bots hold their move. Nobody claiming means bots play as before.
 */
export function claimBotWork(s: S, now = Date.now()): BotWork | null {
  if (s.settings.smartBots === false) return null;
  const key = brainKey(s);
  if (s.botBrain?.key === key) return null;
  const czar = s.czarId ? getPlayer(s, s.czarId) : undefined;
  let work: BotWork | null = null;
  if (s.phase === "choosing" && czar?.isBot && s.promptChoices?.length) {
    work = { kind: "choose", key, judge: czar.name, prompts: s.promptChoices.map((p) => ({ text: p.text, pick: p.pick })) };
  } else if (s.phase === "submitting" && s.prompt) {
    const pick = s.prompt.pick;
    const bots = s.players
      .filter((p) => p.isBot && p.id !== s.czarId && !s.submissions[p.id] && (s.hands[p.id]?.length ?? 0) >= pick)
      .map((p) => ({ id: p.id, name: p.name, hand: s.hands[p.id].map((c) => ({ id: c.id, text: c.text })) }));
    if (bots.length) work = { kind: "play", key, prompt: { text: s.prompt.text, pick }, bots };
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
  s.botBrain = { key, askedAt: now };
  bump(s);
  return work;
}

/** The model answered: remember the plan, then let any bots that were waiting on it act. */
export function applyBotPlan(s: S, key: string, plan: BotPlan, now = Date.now()): boolean {
  if (s.botBrain?.key !== key || s.botBrain.plan || s.botBrain.failed) return false;
  s.botBrain.plan = plan;
  bump(s);
  tick(s, now);
  return true;
}

/** The model couldn't answer: bots stop waiting and play as usual. */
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

/** A bot's planned cards, if they are still all in its hand. */
function plannedCards(s: S, plan: BotPlan | "wait" | null, id: string, pick: number): string[] | null {
  const ids = plan && plan !== "wait" ? plan.plays?.[id] : undefined;
  if (!ids || ids.length !== pick || new Set(ids).size !== pick) return null;
  const hand = s.hands[id] ?? [];
  return ids.every((c) => hand.some((h) => h.id === c)) ? ids : null;
}

/** Advance timers: bot moves, AFK auto-play, phase transitions. Returns true if state changed. */
export function tick(s: S, now = Date.now()): boolean {
  const before = s.version;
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
    // bots
    for (const [id, at] of Object.entries(s.botTimers ?? {})) {
      if (now >= at && s.phase === "submitting" && !s.submissions[id] && s.hands[id]) {
        const planned = plannedCards(s, brain, id, pick);
        if (!planned && brain === "wait") continue;
        submit(s, id, planned ?? randomPick(s.hands[id], pick).map((c) => c.id), now, true);
      }
    }
    // timeout: auto-play for everyone who hasn't played
    if (s.phase === "submitting" && s.deadline && now >= s.deadline) {
      for (const p of activeSubmitters(s)) {
        if (s.phase !== "submitting") break;
        if (!s.submissions[p.id] && (s.hands[p.id]?.length ?? 0) >= pick) {
          const planned = p.isBot ? plannedCards(s, brain, p.id, pick) : null;
          submit(s, p.id, planned ?? randomPick(s.hands[p.id], pick).map((c) => c.id), now, true);
        }
      }
      if (s.phase === "submitting") {
        // still stuck (e.g. disconnected players without cards) – force judging
        for (const p of activeSubmitters(s)) p.connected = !!s.submissions[p.id] && p.connected;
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
      const w = s.roundWinnerId ? getPlayer(s, s.roundWinnerId) : undefined;
      if (w && w.score >= s.settings.pointsToWin) endGame(s, w.id);
      else startRound(s, now);
      bump(s);
    }
  }
  return s.version !== before;
}

/** Earliest time at which `tick` could change something (or null). */
export function nextTimerAt(s: S, now = Date.now()): number | null {
  const times: number[] = [];
  if (s.deadline) times.push(s.deadline);
  // while bots wait for the model, their moves can't happen before the answer or the grace ends
  const waitUntil = brainFor(s, now) === "wait" ? s.botBrain!.askedAt + BRAIN_GRACE_MS : 0;
  if (s.botActAt) times.push(Math.max(s.botActAt, waitUntil));
  for (const t of Object.values(s.botTimers ?? {})) times.push(Math.max(t, waitUntil));
  return times.length ? Math.min(...times) : null;
}

/** Reactions and favourites on one player's card, as the view shows them. */
function feedback(s: S, author: string) {
  const reactions: Record<string, string[]> = {};
  for (const [by, emoji] of Object.entries(s.reactions?.[author] ?? {})) (reactions[emoji] ??= []).push(by);
  const favouritedBy = Object.entries(s.favourites ?? {})
    .filter(([, f]) => f.author === author)
    .map(([by]) => by);
  return { reactions, favouritedBy };
}

export function toPublicView(s: S): PublicView {
  const showCards = s.phase === "judging" || s.phase === "reveal" || s.phase === "gameOver";
  const showAuthors = s.phase === "reveal" || s.phase === "gameOver";
  const order = s.phase === "submitting" ? Object.keys(s.submissions) : s.revealOrder;
  return {
    version: s.version,
    phase: s.phase,
    round: s.round,
    hostId: s.hostId,
    players: s.players.map((p) => ({ ...p, submitted: !!s.submissions[p.id] })),
    czarId: s.czarId,
    prompt: s.prompt,
    promptChoices: s.phase === "choosing" ? (s.promptChoices ?? []) : [],
    sharedPacks: s.sharedPacks ?? [],
    customCards: s.customCards ?? [],
    lastAward: s.lastAward ?? null,
    awards: s.awards ?? [],
    packNames: s.packNames ?? {},
    submissions: order.map((pid, index) => ({
      index,
      cards: showCards ? (s.submissions[pid] ?? []) : null,
      playerId: showAuthors ? pid : null,
      ...(showCards ? feedback(s, pid) : { reactions: {}, favouritedBy: [] }),
    })),
    roundWinnerId: s.phase === "reveal" || s.phase === "gameOver" ? s.roundWinnerId : null,
    winningIndex: s.roundWinnerId && showAuthors ? s.revealOrder.indexOf(s.roundWinnerId) : null,
    gameWinnerId: s.gameWinnerId,
    deadline: s.deadline,
    settings: s.settings,
    promptsLeft: s.promptDeck.length,
    responsesLeft: s.responseDeck.length,
    lastEvent: s.lastEvent,
    nextTimerAt: nextTimerAt(s),
  };
}

export function handOf(s: GameState, playerId: string): ResponseCard[] {
  return s.hands[playerId] ?? [];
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

/** Fill the blanks of a prompt with responses, for display. */
export function fillPrompt(prompt: string, answers: string[]): string {
  const clean = answers.map((a) => a.replace(/\.$/, ""));
  if (countBlanks(prompt) === 0) return `${prompt} ${answers.join(" ")}`;
  let i = 0;
  return prompt.replace(/_/g, () => clean[i++] ?? "____");
}
