// Chaos: perks players hold and table events that bend a classic round (docs/chaos-plan.md).
// The engine calls in here at a round's turning points; with the setting off none of it runs.

import type { GameState, Player, PromptCard, PublicView, ResponseCard } from "./types";
import { GameError, getPlayer, kit, ownerOf, shuffle, submit } from "./engine";

type S = GameState;

export type ChaosLevel = "some" | "lots";

export const PERKS = {
  pickpocket: { name: "Pickpocket", icon: "🫳", lots: false, text: "Swap a card from your hand with a random face-down answer on the table." },
  double: { name: "Double or Nothing", icon: "🎲", lots: false, text: "A gold chip on your pile: 2 points if it wins, lose 1 if it doesn't." },
  veto: { name: "Veto", icon: "✋", lots: false, text: "Throw out the judge's prompt. They pick again from 2 new ones." },
  peek: { name: "Peek", icon: "👀", lots: false, text: "See one random answer that's been played (not whose it is)." },
  bribe: { name: "Bribe", icon: "💰", lots: false, text: "Pin 1–3 Card Points to your pile. If it wins, the judge keeps them." },
  puppet: { name: "Puppet Master", icon: "🎭", lots: true, text: "See 3 of a player's cards and choose which one they play." },
  object: { name: "I Object!", icon: "⚖️", lots: false, text: "Lost a round? Call a vote between the winner and your card." },
  armour: { name: "Plot Armour", icon: "🛡️", lots: false, text: "Blocks the next Pickpocket, Puppet Master or Bankrupt aimed at you." },
} as const;
export type PerkId = keyof typeof PERKS;

export const CHAOS_EVENTS = {
  doublePoints: { name: "Double Points", icon: "✌️", text: "This round is worth 2." },
  hotPotato: { name: "Hot Potato", icon: "💣", text: "15 seconds to play. The last card played scores nothing." },
  blackout: { name: "Blackout", icon: "🌑", text: "Play blind: your hand is face down." },
  overrule: { name: "Audience Overrule", icon: "📣", text: "If ⅔ of the audience backs another card, the point flips to it." },
  bankrupt: { name: "Bankrupt", icon: "💸", text: "The leader puts a point in the pot. The round's winner takes it." },
  mutiny: { name: "Mutiny", icon: "🏴‍☠️", text: "No judge. Everyone plays, then votes (not for their own card)." },
  rollover: { name: "Rollover", icon: "🎰", text: "The point only counts if the winner also has the most favourites." },
  suddenDeath: { name: "Sudden Death", icon: "☠️", text: "Only the players on match point play. The winner takes the game." },
} as const;
export type ChaosEventId = keyof typeof CHAOS_EVENTS;

export const MAX_PERKS = 2;
export const DRAFT_SIZE = 3;
export const PERK_COST = 5;
/** With never two in a row, these fire about every 4th round on Some and every other round on Lots. */
export const EVENT_CHANCE: Record<ChaosLevel, number> = { some: 1 / 3, lots: 0.9 };
export const FIRST_EVENT_ROUND = 3;
export const HOT_POTATO_SECONDS = 15;
export const VETO_SECONDS = 10;
/** The event's title card on the TV: the choosing clock gets this much longer. */
export const FLIP_MS = 3000;
export const VOTE_SECONDS = { overrule: 6, corrupt: 6, appeal: 8, mutiny: 12 } as const;
export const PUPPET_SECONDS = 20;
export const ROYALTIES = 2;
const BOT_PERK_CHANCE = 0.3;
const BOT_CHOOSE_MS = 2200;

export type VoteKind = keyof typeof VOTE_SECONDS;

export interface ChaosVote {
  kind: VoteKind;
  /** Pile keys, or "corrupt" / "fair". */
  options: string[];
  /** The option that stands if the vote doesn't change it (the judge's pick). */
  pick: number | null;
  by: string | null;
  voters: string[];
  ballots: Record<string, number>;
  crowd: Record<string, number>;
  ends: number;
}

type NoteBody =
  | { kind: "event"; event: ChaosEventId }
  | { kind: "perk"; perk: PerkId; by: string | null }
  | { kind: "blocked"; playerId: string; perk: PerkId | "bankrupt" }
  | { kind: "steal" }
  | { kind: "bankrupt"; playerId: string }
  | { kind: "earned"; playerId: string; how: "streak" | "catchUp" | "shop" }
  | { kind: "verdict"; vote: VoteKind; flipped: boolean }
  | { kind: "triumph_round"; playerId: string }
  | { kind: "triumph_game"; playerId: string };
/** What happened, newest last. `seq` only grows, so clients play each sting once. */
export type ChaosNote = NoteBody & { seq: number; at: number };

export interface ChaosState {
  held: Record<string, PerkId[]>;
  draft: Record<string, PerkId[]>;
  drafted: string[];
  judged: string[];
  catchUp: boolean;
  streaks: Record<string, number>;
  objected: string[];
  puppetTargets: Record<string, string[]>;
  /** Prompts played this game: Sudden Death reuses them if the deck runs out on a tie. */
  spent: PromptCard[];
  lastEventRound: number;
  pot: number;
  tieBreak: string[] | null;
  suddenDeath: string[] | null;
  event: ChaosEventId | null;
  used: Record<string, PerkId[]>;
  stakes: string[];
  bribes: Record<string, number>;
  peeks: Record<string, ResponseCard[]>;
  peeked: string[];
  stolen: { by: string; from: string; card: ResponseCard; planted: ResponseCard }[];
  /** Puppet Master, by target. */
  puppets: Record<string, { by: string; cards: ResponseCard[]; until: number; done?: boolean }>;
  vetoBy: string | null;
  bankrupt: string | null;
  potato: string | null;
  scored: number;
  rolled: number;
  /** Pile key -> points it won or lost at the reveal. */
  results: Record<string, number>;
  vote: ChaosVote | null;
  verdict: { kind: VoteKind; options: string[]; counts: number[]; flipped: boolean } | null;
  /** Bots' scheduled ballots and objections this phase. */
  botAt: Record<string, number>;
  botTried: Record<string, string>;
  feed: ChaosNote[];
  seq: number;
}

export interface PileChaos {
  chip?: true;
  bribe?: number;
  /** The vetoer's id: their name shows on their own pile. */
  grudge?: string;
  stolenFrom?: string;
  puppetBy?: string;
  burnt?: true;
  points?: number;
}

export interface VoteOptionView {
  pile: number | null;
  label: string;
}

export interface ChaosVoteView {
  kind: VoteKind;
  options: VoteOptionView[];
  pick: number | null;
  by: string | null;
  ends: number;
  voters: string[];
  voted: string[];
  crowd: number;
}

export interface ChaosView {
  level: ChaosLevel;
  event: ChaosEventId | null;
  /** What the round's win is worth before stakes and the pot. */
  worth: number;
  matchPoint: string[];
  suddenDeath: string[] | null;
  /** How many perks each player holds (not which). */
  held: Record<string, number>;
  armour: string[];
  drafting: string[];
  vetoBy: string | null;
  bankrupt: string | null;
  pot: number;
  vote: ChaosVoteView | null;
  verdict: { kind: VoteKind; options: VoteOptionView[]; counts: number[]; flipped: boolean } | null;
  feed: ChaosNote[];
  /** Lots: what a perk costs in Card Points. */
  shop: number | null;
}

/** A player's own Chaos (their snapshot only). */
export interface ChaosMine {
  perks: PerkId[];
  draft: PerkId[] | null;
  used: PerkId[];
  peek: ResponseCard[] | null;
  peeked: boolean;
  blind: boolean;
  puppet: { target: string; cards: ResponseCard[]; until: number } | null;
  puppetedBy: string | null;
  ballot: number | null;
  canVote: boolean;
  objected: boolean;
}

export type PerkRequest =
  | { draft: PerkId }
  | { use: PerkId; card?: string; target?: string; amount?: number }
  | { puppet: string }
  | { buy: true };

export const isChaosLevel = (x: unknown): x is ChaosLevel => x === "some" || x === "lots";
export const chaosOn = (s: S) => !!s.chaos && isChaosLevel(s.settings.chaos) && s.settings.mode !== "temperature";
const ch = (s: S) => s.chaos as ChaosState;
const rand = <T>(arr: readonly T[]): T => arr[Math.floor(Math.random() * arr.length)];
const isPerk = (p: unknown): p is PerkId => typeof p === "string" && Object.hasOwn(PERKS, p);

export const isMutiny = (s: S) => chaosOn(s) && ch(s).event === "mutiny";
export const isBenched = (s: S, id: string) => chaosOn(s) && !!ch(s).suddenDeath && !ch(s).suddenDeath!.includes(id);
export const judgeSits = (s: S, id: string) => id === s.czarId && !isMutiny(s);
export const isBlind = (s: S) => chaosOn(s) && ch(s).event === "blackout" && (s.phase === "choosing" || s.phase === "submitting");
export const puppetHold = (s: S, id: string) => chaosOn(s) && !!ch(s).puppets[id] && !ch(s).puppets[id].done;
const plays = (s: S, id: string) => {
  const p = getPlayer(s, id);
  return !!p && !p.waiting && !judgeSits(s, id) && !isBenched(s, id);
};

function roundFields(): Pick<
  ChaosState,
  "event" | "used" | "stakes" | "bribes" | "peeks" | "peeked" | "stolen" | "puppets" | "vetoBy" | "bankrupt" | "potato" | "scored" | "rolled" | "results" | "vote" | "verdict" | "botAt"
> {
  return { event: null, used: {}, stakes: [], bribes: {}, peeks: {}, peeked: [], stolen: [], puppets: {}, vetoBy: null, bankrupt: null, potato: null, scored: 0, rolled: 0, results: {}, vote: null, verdict: null, botAt: {} };
}

function note(s: S, body: NoteBody, now: number) {
  const c = ch(s);
  c.seq += 1;
  c.feed = [...c.feed, { ...body, seq: c.seq, at: now }].slice(-12);
}

function pool(s: S): PerkId[] {
  return (Object.keys(PERKS) as PerkId[]).filter((k) => s.settings.chaos === "lots" || !PERKS[k].lots);
}

function give(s: S, id: string, perk: PerkId): boolean {
  const held = (ch(s).held[id] ??= []);
  if (held.length >= MAX_PERKS) return false;
  held.push(perk);
  return true;
}

/** A random perk the player doesn't already hold. */
function gift(s: S, id: string): PerkId | null {
  const held = ch(s).held[id] ?? [];
  if (held.length >= MAX_PERKS) return null;
  const options = pool(s).filter((k) => !held.includes(k));
  const perk = options.length ? rand(options) : null;
  return perk && give(s, id, perk) ? perk : null;
}

function offerDraft(s: S, p: Player) {
  const c = ch(s);
  c.drafted.push(p.id);
  const offer = shuffle(pool(s)).slice(0, DRAFT_SIZE);
  if (p.isBot) give(s, p.id, rand(offer));
  else c.draft[p.id] = offer;
}

export function chaosStartGame(s: S) {
  if (!isChaosLevel(s.settings.chaos) || s.settings.mode === "temperature") {
    delete s.chaos;
    return;
  }
  s.chaos = {
    held: {},
    draft: {},
    drafted: [],
    judged: [],
    catchUp: false,
    streaks: {},
    objected: [],
    puppetTargets: {},
    spent: [],
    lastEventRound: -1,
    pot: 0,
    tieBreak: null,
    suddenDeath: null,
    botTried: {},
    feed: [],
    // keeps counting across games so clients never replay or miss a sting
    seq: s.chaos?.seq ?? 0,
    ...roundFields(),
  };
  for (const p of s.players) offerDraft(s, p);
}

const hasArmour = (s: S, id: string) => (ch(s).held[id] ?? []).includes("armour");
function breakArmour(s: S, id: string, perk: PerkId | "bankrupt", now: number) {
  const held = ch(s).held[id] ?? [];
  held.splice(held.indexOf("armour"), 1);
  note(s, { kind: "blocked", playerId: id, perk }, now);
}

function lead(s: S): { id: string | null; by: number } {
  const sorted = [...s.players].sort((a, b) => b.score - a.score);
  if (!sorted.length) return { id: null, by: 0 };
  return { id: sorted[0].id, by: sorted[0].score - (sorted[1]?.score ?? 0) };
}

export function eligibleEvents(s: S): ChaosEventId[] {
  const out: ChaosEventId[] = ["doublePoints", "blackout", "rollover"];
  if (s.settings.submitSeconds > 0) out.push("hotPotato");
  if ((s.audienceCount ?? 0) >= 3) out.push("overrule");
  if (s.settings.chaos === "lots" && lead(s).by >= 2) out.push("bankrupt");
  if (s.players.filter((p) => !p.waiting).length >= 4) out.push("mutiny");
  return out;
}

function rollEvent(s: S): ChaosEventId | null {
  const c = ch(s);
  if (s.round < FIRST_EVENT_ROUND || c.lastEventRound === s.round - 1) return null;
  if (Math.random() >= EVENT_CHANCE[s.settings.chaos as ChaosLevel]) return null;
  return rand(eligibleEvents(s));
}

/** The deck ran out: on a tie at the top, the spent prompts come back for Sudden Death. */
export function chaosDeckOut(s: S): boolean {
  if (!chaosOn(s)) return false;
  const c = ch(s);
  const top = Math.max(...s.players.map((p) => p.score));
  const tied = s.players.filter((p) => p.score === top).map((p) => p.id);
  if (tied.length < 2) return false;
  if (s.prompt) c.spent.push(s.prompt);
  s.prompt = null;
  s.promptDeck = shuffle(c.spent);
  c.spent = [];
  c.tieBreak = tied;
  return s.promptDeck.length > 0;
}

/** Picks the judge's seat: in Sudden Death the judge is someone who isn't contending. */
export function chaosJudgeSeat(s: S, idx: number): number {
  if (!chaosOn(s)) return idx;
  const c = ch(s);
  const target = s.settings.pointsToWin;
  const ids = c.tieBreak ?? s.players.filter((p) => p.score >= target - 1).map((p) => p.id);
  c.tieBreak = null;
  c.suddenDeath = null;
  if (ids.length < 2) return idx;
  const n = s.players.length;
  for (let k = 0; k < n; k++) {
    const j = (idx + k) % n;
    if (!ids.includes(s.players[j].id)) {
      c.suddenDeath = ids;
      return j;
    }
  }
  // everyone is on match point: the rotation's judge sits this one out
  c.suddenDeath = ids.filter((id) => id !== s.players[idx].id);
  return idx;
}

/** A new round: drafts, catch-up perk, and the event. Returns extra ms for the choosing clock. */
export function chaosRoundStart(s: S, now: number): number {
  if (!chaosOn(s)) return 0;
  const c = ch(s);
  if (s.prompt) c.spent.push(s.prompt);
  // open drafts close after the round they were offered in
  if (s.round > 1)
    for (const [id, offer] of Object.entries(c.draft)) {
      if (getPlayer(s, id)) give(s, id, rand(offer));
      delete c.draft[id];
    }
  for (const p of s.players) if (!c.drafted.includes(p.id)) offerDraft(s, p);
  if (s.settings.chaos === "lots" && !c.catchUp && s.players.every((p) => c.judged.includes(p.id))) {
    c.catchUp = true;
    const low = Math.min(...s.players.map((p) => p.score));
    const high = Math.max(...s.players.map((p) => p.score));
    if (low < high) for (const p of s.players) if (p.score === low && gift(s, p.id)) note(s, { kind: "earned", playerId: p.id, how: "catchUp" }, now);
  }
  if (s.czarId && !c.judged.includes(s.czarId)) c.judged.push(s.czarId);
  Object.assign(c, roundFields());
  c.event = c.suddenDeath ? "suddenDeath" : rollEvent(s);
  if (!c.event) return 0;
  if (c.event !== "suddenDeath") c.lastEventRound = s.round;
  note(s, { kind: "event", event: c.event }, now);
  if (c.event === "bankrupt") {
    const leader = lead(s).id;
    const p = leader ? getPlayer(s, leader) : undefined;
    if (p && hasArmour(s, p.id)) breakArmour(s, p.id, "bankrupt", now);
    else if (p && p.score > 0) {
      p.score -= 1;
      c.pot += 1;
      c.bankrupt = p.id;
      note(s, { kind: "bankrupt", playerId: p.id }, now);
    }
  }
  return FLIP_MS;
}

/** Hot Potato shortens the clock for playing cards. */
export function chaosSubmitting(s: S, now: number) {
  if (!chaosOn(s) || ch(s).event !== "hotPotato" || s.settings.submitSeconds <= 0) return;
  s.deadline = now + Math.min(s.settings.submitSeconds, HOT_POTATO_SECONDS) * 1000;
}

export function chaosSubmitted(s: S, key: string) {
  if (chaosOn(s) && ch(s).event === "hotPotato") ch(s).potato = key;
}

/** Turn positions ("blind:3") from a Blackout hand back into card ids. */
export function unblind(s: S, id: string, cardIds: string[]): string[] {
  if (!chaosOn(s)) return cardIds;
  const hand = s.hands[id] ?? [];
  return cardIds.map((c) => {
    const m = /^blind:(\d+)$/.exec(String(c));
    return m && hand[Number(m[1])] ? hand[Number(m[1])].id : c;
  });
}

/** The hand a player is sent: face down during a Blackout. */
export function handFor(s: S, id: string): ResponseCard[] {
  const hand = s.hands[id] ?? [];
  return isBlind(s) ? hand.map((_, i) => ({ id: `blind:${i}`, text: "" })) : hand;
}

/** What a player is shown of their own piles: face down in a Blackout, and a pickpocket's victim
 *  still sees the card they played until the reveal. */
export function playedFor(s: S, id: string, played: ResponseCard[]): ResponseCard[] {
  if (!chaosOn(s) || s.phase !== "submitting") return played;
  if (isBlind(s)) return played.map((_, i) => ({ id: `blind:played:${i}`, text: "" }));
  const swaps = ch(s).stolen.filter((x) => x.from === id);
  return played.map((c) => swaps.find((x) => x.planted.id === c.id)?.card ?? c);
}

// ---------------------------------------------------------------- perks

function need(s: S): ChaosState {
  if (!chaosOn(s)) throw new GameError("Chaos is off in this room.");
  return ch(s);
}

export function draftPerk(s: S, by: string, perk: PerkId) {
  const c = need(s);
  const offer = c.draft[by];
  if (!offer) throw new GameError("There's no draft for you to pick from.");
  if (!offer.includes(perk)) throw new GameError("Pick one of the three perks.");
  delete c.draft[by];
  give(s, by, perk);
  kit.bump(s);
}

export function buyPerk(s: S, by: string, now = Date.now()) {
  const c = need(s);
  const p = getPlayer(s, by);
  if (!p || p.isBot) throw new GameError("You're not in this game.");
  if (s.settings.chaos !== "lots") throw new GameError("Perks are for sale with Chaos on Lots.");
  if (s.phase !== "choosing" && s.phase !== "submitting") throw new GameError("That's for during a round.");
  if (c.suddenDeath) throw new GameError("No perks in Sudden Death.");
  if ((c.held[by] ?? []).length >= MAX_PERKS) throw new GameError(`You can hold ${MAX_PERKS} perks at most.`);
  if ((p.cardPoints ?? 0) < PERK_COST) throw new GameError(`You need ${PERK_COST} Card Points for that.`);
  if (!gift(s, by)) throw new GameError("There's no perk left to buy.");
  p.cardPoints = (p.cardPoints ?? 0) - PERK_COST;
  kit.count(s, by, "purchases");
  note(s, { kind: "earned", playerId: by, how: "shop" }, now);
  kit.bump(s);
}

const othersPiles = (s: S, by: string) => Object.keys(s.submissions).filter((k) => ownerOf(k) !== by);

function pileOf(s: S, id: string): string | null {
  const keys = s.revealOrder.filter((k) => ownerOf(k) === id);
  return keys[0] ?? null;
}

/** Throws a GameError if `by` can't use `perk` (with `arg`) right now. */
function check(s: S, by: string, perk: PerkId, arg: { card?: string; target?: string; amount?: number }) {
  const c = need(s);
  const p = getPlayer(s, by);
  if (!p) throw new GameError("You're not in this game.");
  if (!isPerk(perk)) throw new GameError("Unknown perk.");
  if (!(c.held[by] ?? []).includes(perk)) throw new GameError("You don't have that perk.");
  if (c.suddenDeath) throw new GameError("No perks in Sudden Death.");
  if (p.waiting) throw new GameError("You're dealt in next round.");
  if ((c.used[by] ?? []).includes(perk)) throw new GameError("You've used that one this round.");
  const playing = () => {
    if (s.phase !== "submitting") throw new GameError("That's for while cards are being played.");
    if (!plays(s, by)) throw new GameError("You're not playing a card this round.");
  };
  switch (perk) {
    case "armour":
      throw new GameError("Plot Armour works by itself: it blocks the next attack on you.");
    case "double":
      playing();
      if (c.stakes.includes(by)) throw new GameError("Your chip is already down.");
      return;
    case "bribe": {
      playing();
      const n = Number(arg.amount);
      if (!Number.isInteger(n) || n < 1 || n > 3) throw new GameError("A bribe is 1 to 3 Card Points.");
      if ((p.cardPoints ?? 0) < n) throw new GameError(`You need ${n} Card Point${n === 1 ? "" : "s"} for that.`);
      if (c.bribes[by]) throw new GameError("Your pile already has a bribe on it.");
      return;
    }
    case "peek":
      playing();
      if (c.peeks[by]) throw new GameError("You've already peeked this round.");
      if (!othersPiles(s, by).length) throw new GameError("Nothing's been played to peek at yet.");
      return;
    case "pickpocket": {
      playing();
      if (!othersPiles(s, by).length) throw new GameError("Nothing's been played to pick from yet.");
      const hand = s.hands[by] ?? [];
      if (!hand.length) throw new GameError("You've no card to swap.");
      if (arg.card != null && !hand.some((h) => h.id === unblind(s, by, [arg.card!])[0])) throw new GameError("You don't have that card.");
      return;
    }
    case "veto":
      if (s.phase !== "submitting") throw new GameError("Veto the prompt once it's on the table.");
      if (by === s.czarId) throw new GameError("It's your own prompt.");
      if (c.vetoBy) throw new GameError("This prompt has already been vetoed.");
      if (!s.promptDeck.length) throw new GameError("There are no prompts left to swap in.");
      return;
    case "puppet": {
      playing();
      const t = arg.target;
      if (!t || t === by || !plays(s, t)) throw new GameError("Pick another player who's playing this round.");
      if ((s.prompt?.pick ?? 1) !== 1) throw new GameError("Puppets only work on one-card prompts.");
      if (s.submissions[t]) throw new GameError("They've already played.");
      if (c.puppets[t]) throw new GameError("Someone's already pulling their strings.");
      if ((c.puppetTargets[by] ?? []).includes(t)) throw new GameError("You've already puppeted them this game.");
      if (!(s.hands[t] ?? []).length) throw new GameError("They've no cards.");
      return;
    }
    case "object": {
      if (s.phase !== "reveal") throw new GameError("Object once the winner's revealed.");
      if (c.objected.includes(by)) throw new GameError("You've already objected this game.");
      if (c.verdict) throw new GameError("This round's already been put to a vote.");
      const mine = pileOf(s, by);
      if (!mine || !s.winningKey || ownerOf(s.winningKey) === by) throw new GameError("You can only object to a round you lost.");
      return;
    }
  }
}

export function canUsePerk(s: S, by: string, perk: PerkId, arg: { card?: string; target?: string; amount?: number } = {}): boolean {
  try {
    check(s, by, perk, arg);
    return true;
  } catch {
    return false;
  }
}

function take(s: S, by: string, perk: PerkId) {
  const c = ch(s);
  const held = c.held[by];
  held.splice(held.indexOf(perk), 1);
  (c.used[by] ??= []).push(perk);
}

export function usePerk(s: S, by: string, perk: PerkId, arg: { card?: string; target?: string; amount?: number } = {}, now = Date.now()) {
  check(s, by, perk, arg);
  const c = ch(s);
  take(s, by, perk);
  switch (perk) {
    case "double":
      c.stakes.push(by);
      note(s, { kind: "perk", perk, by: null }, now);
      break;
    case "bribe": {
      const p = getPlayer(s, by)!;
      const n = Number(arg.amount);
      p.cardPoints = (p.cardPoints ?? 0) - n;
      c.bribes[by] = n;
      note(s, { kind: "perk", perk, by: null }, now);
      break;
    }
    case "peek": {
      const key = rand(othersPiles(s, by));
      c.peeks[by] = (s.submissions[key] ?? []).map((x) => ({ ...x }));
      if (!c.peeked.includes(ownerOf(key))) c.peeked.push(ownerOf(key));
      note(s, { kind: "perk", perk, by: null }, now);
      break;
    }
    case "pickpocket": {
      const key = rand(othersPiles(s, by));
      const victim = ownerOf(key);
      if (hasArmour(s, victim)) {
        breakArmour(s, victim, perk, now);
        break;
      }
      const hand = s.hands[by];
      const giveId = arg.card != null ? unblind(s, by, [arg.card])[0] : rand(hand).id;
      const hi = hand.findIndex((h) => h.id === giveId);
      const pile = s.submissions[key];
      const pj = Math.floor(Math.random() * pile.length);
      const stolen = pile[pj];
      const planted = hand[hi];
      pile[pj] = planted;
      hand[hi] = stolen;
      c.stolen.push({ by, from: victim, card: stolen, planted });
      note(s, { kind: "steal" }, now);
      break;
    }
    case "veto":
      veto(s, by, now);
      note(s, { kind: "perk", perk, by }, now);
      break;
    case "puppet": {
      const t = arg.target!;
      (c.puppetTargets[by] ??= []).push(t);
      note(s, { kind: "perk", perk, by: null }, now);
      if (hasArmour(s, t)) {
        breakArmour(s, t, perk, now);
        break;
      }
      c.puppets[t] = { by, cards: shuffle([...s.hands[t]]).slice(0, 3), until: now + PUPPET_SECONDS * 1000 };
      if (getPlayer(s, by)?.isBot) pullStrings(s, by, rand(c.puppets[t].cards).id, now);
      break;
    }
    case "object": {
      c.objected.push(by);
      note(s, { kind: "perk", perk, by }, now);
      const options = [s.winningKey!, pileOf(s, by)!];
      startVote(s, "appeal", options, 0, by, now);
      break;
    }
  }
  kit.bump(s);
}

function veto(s: S, by: string, now: number) {
  const c = ch(s);
  for (const [key, cards] of Object.entries(s.submissions)) s.hands[ownerOf(key)]?.push(...cards);
  s.submissions = {};
  c.potato = null;
  c.puppets = {};
  c.vetoBy = by;
  if (s.prompt) c.spent.push(s.prompt);
  s.prompt = null;
  s.botTimers = {};
  const czar = s.czarId ? getPlayer(s, s.czarId) : undefined;
  if (s.settings.choosePrompt !== false && s.promptDeck.length >= 2) {
    s.phase = "choosing";
    s.promptChoices = s.promptDeck.splice(-2).reverse();
    // rooms without timers (offline) never rush a person
    s.deadline = s.settings.submitSeconds > 0 || s.settings.judgeSeconds > 0 ? now + VETO_SECONDS * 1000 : null;
    s.botActAt = czar?.isBot ? now + BOT_CHOOSE_MS : null;
  } else kit.beginSubmitting(s, s.promptDeck.pop()!, now);
}

/** Puppet Master: the puppeteer picks which of the three cards their target plays. */
export function pullStrings(s: S, by: string, cardId: string, now = Date.now()) {
  const c = need(s);
  const entry = Object.entries(c.puppets).find(([, x]) => x.by === by && !x.done);
  if (!entry) throw new GameError("You're not pulling anyone's strings.");
  const [target, x] = entry;
  const card = x.cards.find((h) => h.id === cardId);
  if (!card) throw new GameError("Pick one of the three cards.");
  x.done = true;
  if (s.phase === "submitting" && !s.submissions[target] && s.hands[target]?.some((h) => h.id === card.id)) submit(s, target, [card.id], now, true);
  kit.bump(s);
}

export function applyPerk(s: S, by: string, req: PerkRequest, now = Date.now()) {
  if (!req || typeof req !== "object") throw new GameError("Unknown perk.");
  if ("draft" in req) return draftPerk(s, by, req.draft);
  if ("buy" in req) return buyPerk(s, by, now);
  if ("puppet" in req) return pullStrings(s, by, String(req.puppet), now);
  if ("use" in req) {
    const arg = {
      card: req.card == null ? undefined : String(req.card),
      target: req.target == null ? undefined : String(req.target),
      amount: req.amount == null ? undefined : Number(req.amount),
    };
    return usePerk(s, by, req.use, arg, now);
  }
  throw new GameError("Unknown perk.");
}

// ---------------------------------------------------------------- scoring

function favouriteTop(s: S, key: string): boolean {
  const n: Record<string, number> = {};
  for (const f of Object.values(s.favourites ?? {})) n[f.author] = (n[f.author] ?? 0) + 1;
  const mine = n[key] ?? 0;
  return mine > 0 && Object.values(n).every((x) => x <= mine);
}

/** Pays out the round's win. Classic: +1. Chaos: events, stakes, the pot and streaks. */
export function scoreRound(s: S, key: string, now = Date.now()) {
  const w = getPlayer(s, ownerOf(key));
  if (!w) return;
  if (!chaosOn(s)) {
    w.score += 1;
    return;
  }
  const c = ch(s);
  const burnt = c.event === "hotPotato" && c.potato === key;
  let pts = burnt ? 0 : c.event === "doublePoints" ? 2 : 1;
  if (c.stakes.includes(w.id)) pts *= 2;
  if (pts > 0 && c.event === "rollover" && !favouriteTop(s, key)) {
    c.pot += pts;
    c.rolled = pts;
    pts = 0;
  }
  if (pts > 0) {
    pts += c.pot;
    c.pot = 0;
  }
  w.score += pts;
  c.scored = pts;
  c.results[key] = pts;
  for (const id of c.stakes) {
    if (id === w.id) continue;
    const p = getPlayer(s, id);
    if (!p) continue;
    p.score = Math.max(0, p.score - 1);
    c.results[pileOf(s, id) ?? id] = -1;
  }
  for (const k of s.revealOrder) {
    const id = ownerOf(k);
    if (id !== w.id) c.streaks[id] = 0;
  }
  c.streaks[w.id] = pts > 0 ? (c.streaks[w.id] ?? 0) + 1 : 0;
  if (s.settings.chaos === "lots" && c.streaks[w.id] >= 2) {
    c.streaks[w.id] = 0;
    if (gift(s, w.id)) note(s, { kind: "earned", playerId: w.id, how: "streak" }, now);
  }
}

/** The judge (or a mutiny) has crowned a pile and it's been scored: bribes, royalties, and any vote. */
export function chaosCrowned(s: S, key: string, now: number) {
  if (!chaosOn(s)) return;
  const c = ch(s);
  const winner = ownerOf(key);
  for (const x of c.stolen) {
    const victim = getPlayer(s, x.from);
    if (victim && (s.submissions[key] ?? []).some((card) => card.id === x.card.id)) kit.award(s, victim, ROYALTIES, "royalties");
  }
  for (const [id, n] of Object.entries(c.bribes)) {
    const p = getPlayer(s, id);
    if (p && (id !== winner || isMutiny(s))) kit.award(s, p, n, "refund");
  }
  note(s, { kind: "triumph_round", playerId: winner }, now);
  if (isMutiny(s)) return;
  if (c.bribes[winner]) {
    const voters = votersFor(s, "corrupt", null);
    if (voters.length || (s.audienceCount ?? 0) > 0) startVote(s, "corrupt", ["corrupt", "fair"], 1, winner, now);
    else payBribe(s);
  } else if (c.event === "overrule" && (s.audienceCount ?? 0) > 0) {
    startVote(s, "overrule", [...s.revealOrder], s.revealOrder.indexOf(key), null, now);
  } else botObjections(s, now);
}

function payBribe(s: S) {
  const c = ch(s);
  const n = s.winningKey ? c.bribes[ownerOf(s.winningKey)] : 0;
  const judge = s.czarId ? getPlayer(s, s.czarId) : undefined;
  if (n && judge) kit.award(s, judge, n, "bribe");
}

/** The round's points move to another pile (an overrule or an appeal). Stakes stay as they were settled. */
function moveWin(s: S, toKey: string, now: number) {
  const c = ch(s);
  const fromKey = s.winningKey!;
  const from = getPlayer(s, ownerOf(fromKey));
  const to = getPlayer(s, ownerOf(toKey));
  if (!to) return;
  if (from) from.score = Math.max(0, from.score - c.scored);
  to.score += c.scored;
  c.results[fromKey] = (c.results[fromKey] ?? 0) - c.scored;
  c.results[toKey] = (c.results[toKey] ?? 0) + c.scored;
  s.roundWinnerId = to.id;
  s.winningKey = toKey;
  s.lastEvent = { type: "roundWon", playerId: to.id, index: s.revealOrder.indexOf(toKey) };
  note(s, { kind: "triumph_round", playerId: to.id }, now);
}

// ---------------------------------------------------------------- votes

function votersFor(s: S, kind: VoteKind, by: string | null): string[] {
  const active = s.players.filter((p) => !p.waiting).map((p) => p.id);
  const winner = s.winningKey ? ownerOf(s.winningKey) : null;
  switch (kind) {
    case "overrule":
      return [];
    case "corrupt":
      return active.filter((id) => id !== s.czarId && id !== winner);
    case "appeal":
      return active.filter((id) => id !== s.czarId && id !== winner && id !== by);
    case "mutiny":
      return active.filter((id) => s.revealOrder.some((k) => ownerOf(k) === id));
  }
}

function startVote(s: S, kind: VoteKind, options: string[], pick: number | null, by: string | null, now: number) {
  const c = ch(s);
  const secs = VOTE_SECONDS[kind];
  const voters = votersFor(s, kind, by);
  c.vote = { kind, options, pick, by, voters, ballots: {}, crowd: {}, ends: now + secs * 1000 };
  c.botAt = {};
  for (const id of voters) if (getPlayer(s, id)?.isBot) c.botAt[id] = now + kit.between([1500, secs * 1000 - 1500]);
  s.phase = "vote";
  s.deadline = c.vote.ends;
  s.botActAt = null;
  s.botTimers = {};
}

function checkBallot(v: ChaosVote, option: number): number {
  const i = Math.floor(Number(option));
  if (!(i >= 0 && i < v.options.length)) throw new GameError("No such choice.");
  return i;
}

export function chaosVote(s: S, by: string, option: number) {
  const v = chaosOn(s) && s.phase === "vote" ? ch(s).vote : null;
  if (!v) throw new GameError("There's no vote on.");
  if (!v.voters.includes(by)) throw new GameError("You don't have a say in this one.");
  const i = checkBallot(v, option);
  if (v.kind === "mutiny" && ownerOf(v.options[i]) === by) throw new GameError("You can't vote for your own card.");
  v.ballots[by] = i;
  kit.bump(s);
}

export function chaosCrowdVote(s: S, audienceId: string, option: number) {
  const v = chaosOn(s) && s.phase === "vote" ? ch(s).vote : null;
  if (!v) throw new GameError("There's no vote on.");
  if (v.kind === "mutiny") throw new GameError("Only the players vote in a mutiny.");
  v.crowd[audienceId] = checkBallot(v, option);
  kit.bump(s);
}

function botBallot(id: string, v: ChaosVote) {
  const options = v.options.map((_, i) => i).filter((i) => v.kind !== "mutiny" || ownerOf(v.options[i]) !== id);
  if (options.length) v.ballots[id] = rand(options);
}

function resolveVote(s: S, now: number) {
  const c = ch(s);
  const v = c.vote!;
  const counts = v.options.map(() => 0);
  if (v.kind !== "overrule") for (const i of Object.values(v.ballots)) counts[i] += 1;
  for (const i of Object.values(v.crowd)) counts[i] += 1;
  let flipped = false;
  c.vote = null;
  c.botAt = {};
  if (v.kind === "mutiny") {
    const live = v.options.map((_, i) => i).filter((i) => s.revealOrder.includes(v.options[i]));
    if (!live.length) return kit.startRound(s, now);
    const top = Math.max(...live.map((i) => counts[i]));
    const key = v.options[rand(live.filter((i) => counts[i] === top))];
    c.verdict = { kind: v.kind, options: v.options, counts, flipped };
    kit.crown(s, key, s.revealOrder.indexOf(key), now);
  } else {
    const live = s.winningKey && s.revealOrder.includes(s.winningKey);
    if (v.kind === "overrule") {
      const total = counts.reduce((a, b) => a + b, 0);
      const best = counts.indexOf(Math.max(...counts));
      if (live && total >= 2 && best !== v.pick && counts[best] * 3 >= total * 2 && s.revealOrder.includes(v.options[best])) {
        moveWin(s, v.options[best], now);
        flipped = true;
      }
    } else if (v.kind === "corrupt") {
      if (counts[0] > counts[1]) {
        const w = s.winningKey ? getPlayer(s, ownerOf(s.winningKey)) : undefined;
        if (w) w.score = Math.max(0, w.score - c.scored);
        if (s.winningKey) c.results[s.winningKey] = (c.results[s.winningKey] ?? 0) - c.scored;
        flipped = true;
      } else payBribe(s);
    } else if (v.kind === "appeal") {
      if (live && counts[1] > counts[0] && s.revealOrder.includes(v.options[1])) {
        moveWin(s, v.options[1], now);
        flipped = true;
      } else {
        const p = v.by ? getPlayer(s, v.by) : undefined;
        if (p) {
          p.score = Math.max(0, p.score - 1);
          const k = pileOf(s, p.id);
          if (k) c.results[k] = (c.results[k] ?? 0) - 1;
          kit.addEffect(s, p.id, "trombone", now);
        }
      }
    }
    c.verdict = { kind: v.kind, options: v.options, counts, flipped };
    s.phase = "reveal";
    s.deadline = now + s.settings.revealSeconds * 1000;
  }
  note(s, { kind: "verdict", vote: v.kind, flipped }, now);
}

function botObjections(s: S, now: number) {
  const c = ch(s);
  for (const p of s.players)
    if (p.isBot && canUsePerk(s, p.id, "object") && Math.random() < BOT_PERK_CHANCE)
      c.botAt[p.id] = now + kit.between([1200, Math.max(1500, s.settings.revealSeconds * 1000 - 1500)]);
}

/** Cards are on the table: Mutiny goes straight to the players' vote; Rollover bots favourite now. */
export function chaosJudgingStarts(s: S, now: number) {
  if (!chaosOn(s)) return;
  const c = ch(s);
  if (c.event === "rollover")
    for (const b of s.players) {
      const others = s.revealOrder.filter((k) => ownerOf(k) !== b.id);
      if (b.isBot && b.id !== s.czarId && others.length && Math.random() < 0.7) (s.favourites ??= {})[b.id] = { author: rand(others), paid: false };
    }
  if (isMutiny(s)) startVote(s, "mutiny", [...s.revealOrder], null, null, now);
}

// ---------------------------------------------------------------- clock and bots

/** A bot is about to play: about 30% of the time it uses a perk it can. True if it did. */
export function chaosBotTurn(s: S, id: string, now: number): boolean {
  if (!chaosOn(s)) return false;
  const c = ch(s);
  const key = `${s.round}:${s.phase}:${s.prompt?.id ?? ""}`;
  if (c.botTried[id] === key) return false;
  c.botTried[id] = key;
  const options: { perk: PerkId; arg: { target?: string } }[] = [];
  for (const perk of new Set(c.held[id] ?? [])) {
    if (perk === "puppet") {
      const targets = s.players.filter((p) => canUsePerk(s, id, perk, { target: p.id }));
      if (targets.length) options.push({ perk, arg: { target: rand(targets).id } });
    } else if (canUsePerk(s, id, perk)) options.push({ perk, arg: {} });
  }
  if (!options.length || Math.random() >= BOT_PERK_CHANCE) return false;
  const o = rand(options);
  usePerk(s, id, o.perk, o.arg, now);
  return true;
}

export function chaosTick(s: S, now: number) {
  if (!chaosOn(s)) return;
  const c = ch(s);
  if (s.phase === "submitting")
    for (const x of Object.values(c.puppets))
      if (!x.done && (now >= x.until || (s.deadline && now >= s.deadline)) && s.phase === "submitting") pullStrings(s, x.by, rand(x.cards).id, now);
  if (s.phase === "vote" && c.vote) {
    const v = c.vote;
    for (const [id, at] of Object.entries(c.botAt))
      if (now >= at) {
        delete c.botAt[id];
        botBallot(id, v);
        kit.bump(s);
      }
    const allIn = (s.audienceCount ?? 0) === 0 && v.voters.every((id) => v.ballots[id] !== undefined || !getPlayer(s, id));
    if (now >= v.ends || allIn) {
      resolveVote(s, now);
      kit.bump(s);
    }
  }
  if (s.phase === "reveal")
    for (const [id, at] of Object.entries(c.botAt))
      if (now >= at) {
        delete c.botAt[id];
        if (canUsePerk(s, id, "object")) usePerk(s, id, "object", {}, now);
        else kit.bump(s);
      }
}

export function chaosTimers(s: S): number[] {
  if (!chaosOn(s)) return [];
  const c = ch(s);
  const out = Object.values(c.botAt);
  if (s.phase === "submitting") for (const x of Object.values(c.puppets)) if (!x.done) out.push(x.until);
  return out;
}

/** Who has won the game after a reveal, if anyone (Sudden Death: the round's winner). */
export function chaosChampion(s: S): string | null {
  const c = ch(s);
  if (c.suddenDeath) return s.roundWinnerId && getPlayer(s, s.roundWinnerId) ? s.roundWinnerId : null;
  const target = s.settings.pointsToWin;
  const w = s.roundWinnerId ? getPlayer(s, s.roundWinnerId) : undefined;
  if (w && w.score >= target) return w.id;
  const top = [...s.players].sort((a, b) => b.score - a.score)[0];
  return top && top.score >= target ? top.id : null;
}

export function chaosGameOver(s: S, winnerId: string | null, now: number) {
  if (!chaosOn(s)) return;
  const c = ch(s);
  c.vote = null;
  c.puppets = {};
  c.botAt = {};
  c.draft = {};
  if (winnerId) note(s, { kind: "triumph_game", playerId: winnerId }, now);
}

// ---------------------------------------------------------------- views

function optionViews(s: S, options: string[], kind: VoteKind): VoteOptionView[] {
  if (kind === "corrupt") return [{ pile: null, label: "Corrupt!" }, { pile: null, label: "Fair" }];
  return options.map((k) => {
    const pile = s.revealOrder.indexOf(k);
    return { pile: pile >= 0 ? pile : null, label: pile >= 0 ? `Card ${pile + 1}` : "Gone" };
  });
}

export function chaosView(s: S): ChaosView | undefined {
  if (!chaosOn(s)) return undefined;
  const c = ch(s);
  const inGame = s.phase !== "lobby" && s.phase !== "gameOver";
  const v = c.vote;
  return {
    level: s.settings.chaos as ChaosLevel,
    event: c.event,
    worth: c.event === "doublePoints" ? 2 : 1,
    matchPoint: inGame && !c.suddenDeath ? s.players.filter((p) => p.score === s.settings.pointsToWin - 1).map((p) => p.id) : [],
    suddenDeath: c.suddenDeath,
    held: Object.fromEntries(s.players.map((p) => [p.id, (c.held[p.id] ?? []).length])),
    armour: s.players.filter((p) => hasArmour(s, p.id)).map((p) => p.id),
    drafting: Object.keys(c.draft),
    vetoBy: c.vetoBy,
    bankrupt: c.bankrupt,
    pot: c.pot,
    vote: v
      ? {
          kind: v.kind,
          options: optionViews(s, v.options, v.kind),
          pick: v.pick,
          by: v.by,
          ends: v.ends,
          voters: v.voters,
          voted: Object.keys(v.ballots),
          crowd: Object.keys(v.crowd).length,
        }
      : null,
    verdict: c.verdict ? { kind: c.verdict.kind, options: optionViews(s, c.verdict.options, c.verdict.kind), counts: c.verdict.counts, flipped: c.verdict.flipped } : null,
    feed: c.feed,
    shop: s.settings.chaos === "lots" ? PERK_COST : null,
  };
}

/** Stamps and chips on one pile, as everyone sees them. Nothing shows until the cards are face up. */
export function pileChaos(s: S, key: string): PileChaos | undefined {
  if (!chaosOn(s)) return undefined;
  const c = ch(s);
  const up = s.phase === "judging" || s.phase === "vote" || s.phase === "reveal" || s.phase === "gameOver";
  if (!up) return undefined;
  const revealed = s.phase === "reveal" || s.phase === "gameOver" || c.vote?.kind === "appeal";
  const owner = ownerOf(key);
  const first = key === owner || !s.submissions[owner];
  const out: PileChaos = {};
  if (first && c.stakes.includes(owner)) out.chip = true;
  if (first && c.bribes[owner]) out.bribe = c.bribes[owner];
  if (first && c.vetoBy === owner) out.grudge = owner;
  if (revealed) {
    const cards = s.submissions[key] ?? [];
    const stolen = c.stolen.find((x) => cards.some((card) => card.id === x.card.id));
    if (stolen) out.stolenFrom = stolen.from;
    const strings = c.puppets[owner];
    if (strings?.done && first) out.puppetBy = strings.by;
    if (c.event === "hotPotato" && c.potato === key) out.burnt = true;
    if (c.results[key] !== undefined) out.points = c.results[key];
  }
  return Object.keys(out).length ? out : undefined;
}

export function chaosMine(s: S, id: string): ChaosMine | undefined {
  if (!chaosOn(s)) return undefined;
  const c = ch(s);
  const pulling = Object.entries(c.puppets).find(([, x]) => x.by === id && !x.done);
  const v = c.vote;
  return {
    perks: [...(c.held[id] ?? [])],
    draft: c.draft[id] ?? null,
    used: c.used[id] ?? [],
    peek: c.peeks[id] ?? null,
    peeked: c.peeked.includes(id),
    blind: isBlind(s),
    puppet: pulling ? { target: pulling[0], cards: pulling[1].cards, until: pulling[1].until } : null,
    puppetedBy: c.puppets[id]?.by ?? null,
    ballot: v?.ballots[id] ?? null,
    canVote: !!v?.voters.includes(id),
    objected: c.objected.includes(id),
  };
}

// ---------------------------------------------------------------- music

export type MusicCue = "calm" | "building" | "tense" | "hot_potato" | "blackout" | "vote" | "match_point" | "sudden_death" | "results";
/** One-shot stings, from the view's chaos feed (`ChaosNote.kind`). */
export const STINGS = ["event", "steal", "bankrupt", "triumph_round", "triumph_game"] as const;
export type Sting = (typeof STINGS)[number];

/** The music state for a view, so every client plays the same thing. */
export function musicCue(v: PublicView | null | undefined): MusicCue {
  if (!v || v.phase === "lobby") return "calm";
  if (v.phase === "gameOver") return "results";
  if (v.phase === "vote") return "vote";
  const c = v.chaos;
  if (c?.suddenDeath) return "sudden_death";
  if (v.phase === "submitting" && c?.event === "hotPotato") return "hot_potato";
  if ((v.phase === "choosing" || v.phase === "submitting") && c?.event === "blackout") return "blackout";
  if (v.phase === "judging" || v.phase === "react") return "tense";
  if (c?.matchPoint.length) return "match_point";
  if (v.phase === "submitting" || v.phase === "predict") return "building";
  return "calm";
}

/** Stings that arrived between two views (oldest first). */
export function newStings(prev: PublicView | null | undefined, next: PublicView): ChaosNote[] {
  const seen = prev?.chaos?.feed.at(-1)?.seq ?? 0;
  return (next.chaos?.feed ?? []).filter((n) => n.seq > seen && (STINGS as readonly string[]).includes(n.kind));
}
