// Room Temperature: the second online mode. You don't score for being funny, you score for knowing
// how your friends will react.
//
// A round: the spotlight player builds a line (Pitch), everyone sees it and privately predicts the
// room's reaction (Predict), everyone taps their real reaction (React), and the split is shown with
// points (Read). The spotlight rotates like the judge in classic (it lives in `czarId`).
//
// The engine hands off to this module by mode: startGame, tick, removePlayer and toPublicView call in
// here for Room Temperature rooms, and the moves below are the mode's own.

import {
  TEMP_REACTIONS,
  type GameState,
  type Player,
  type PromptCard,
  type TempMine,
  type TempReaction,
  type TempResult,
  type TempState,
  type TempView,
} from "./types";
import { GameError, MIN_PLAYERS, PROMPT_CHOICES, getPlayer, kit, shuffle } from "./engine";

type S = GameState;

/** Phase lengths, in seconds. */
export const TEMP_SECONDS = { pitch: 30, predict: 15, react: 8, read: 6 } as const;
/** Taps that arrive this soon after the React timer still count (they were in flight). */
export const REACT_GRACE_MS = 300;
/** Most points a prediction can earn (the spotlight's count double). */
export const MAX_READ_POINTS = 3;

export const isTemperature = (s: GameState) => s.settings.mode === "temperature";

const isReaction = (r: unknown): r is TempReaction => typeof r === "string" && (TEMP_REACTIONS as readonly string[]).includes(r);

const zero = (): Record<TempReaction, number> => ({ laugh: 0, groan: 0, gasp: 0, silence: 0 });

function fresh(): TempState {
  return { line: null, predictions: {}, reactions: {}, crowd: {}, botAt: {} };
}

/** Everyone playing this round (not those who joined mid-round). */
function active(s: S): Player[] {
  return s.players.filter((p) => !p.waiting);
}

// ---------------------------------------------------------------- rounds

/** Deal the first round of a new game (decks are already built and shuffled). */
export function tempStartGame(s: S, now: number) {
  const first = Math.floor(Math.random() * s.players.length);
  startRound(s, now, first);
}

/** The next player takes the spotlight and picks a line from three prompts and their hand. */
function startRound(s: S, now: number, spotIndex?: number) {
  const prompts = s.promptDeck.length;
  if (prompts === 0) return kit.endGame(s, kit.leader(s), now);
  // last round's line goes to the discard pile
  if (s.temp?.line) s.responseDiscard.push(...s.temp.line.cards);
  s.temp = fresh();
  s.round += 1;
  for (const p of s.players) p.waiting = false;
  const n = s.players.length;
  const idx = spotIndex !== undefined ? ((spotIndex % n) + n) % n : (s.players.findIndex((p) => p.id === s.czarId) + 1) % n;
  s.czarId = s.players[idx].id;
  for (const p of s.players) kit.refill(s, p.id);
  s.prompt = null;
  s.promptChoices = s.promptDeck.splice(-Math.min(PROMPT_CHOICES, prompts)).reverse();
  s.phase = "pitch";
  s.deadline = now + TEMP_SECONDS.pitch * 1000;
  const spot = getPlayer(s, s.czarId);
  if (spot?.isBot) s.temp.botAt[spot.id] = now + kit.between([2500, 6000]);
  s.lastEvent = { type: "roundStart", round: s.round, czarId: s.czarId };
}

/** The spotlight's line: one of the three prompts, and as many answer cards from their hand as it asks for. */
export function pitch(s: S, byId: string, promptIndex: number, cardIds: string[], now = Date.now(), auto = false) {
  if (s.phase !== "pitch" || !s.temp) throw new GameError("It's not time to pitch.");
  if (byId !== s.czarId) throw new GameError("Only the player in the spotlight pitches.");
  const choices = s.promptChoices ?? [];
  const prompt = choices[promptIndex];
  if (!prompt) throw new GameError("No such prompt.");
  if (!Array.isArray(cardIds) || cardIds.length !== prompt.pick) throw new GameError(`Pick exactly ${prompt.pick} card(s).`);
  if (new Set(cardIds).size !== cardIds.length) throw new GameError("Duplicate cards.");
  const hand = s.hands[byId] ?? [];
  const cards = cardIds.map((id) => {
    const c = hand.find((h) => h.id === id);
    if (!c) throw new GameError("You don't have that card.");
    return c;
  });
  s.hands[byId] = hand.filter((h) => !cardIds.includes(h.id));
  s.promptDeck.unshift(...choices.filter((_, i) => i !== promptIndex));
  s.promptChoices = [];
  s.prompt = prompt;
  s.temp.line = { prompt, cards };
  if (!auto) kit.playedAt(s, byId, now);
  beginPredict(s, now);
  kit.bump(s);
}

function beginPredict(s: S, now: number) {
  const t = s.temp!;
  s.phase = "predict";
  s.deadline = now + TEMP_SECONDS.predict * 1000;
  t.botAt = {};
  for (const p of active(s)) if (p.isBot) t.botAt[p.id] = now + kit.between([2000, 9000]);
  s.lastEvent = { type: "promptChosen", round: s.round };
}

/** Lock in (or change) your prediction of how the room will react. Secret until the Read. */
export function predict(s: S, byId: string, reaction: TempReaction, now = Date.now(), auto = false) {
  if (s.phase !== "predict" || !s.temp) throw new GameError("It's not time to predict.");
  if (!isReaction(reaction)) throw new GameError("That's not a reaction.");
  const p = getPlayer(s, byId);
  if (!p) throw new GameError("You're not in this game.");
  if (p.waiting) throw new GameError("You're dealt in next round.");
  s.temp.predictions[byId] = reaction;
  delete s.temp.botAt[byId];
  if (!auto) kit.playedAt(s, byId, now);
  // everyone who's here has locked in: on to the React
  if (active(s).every((x) => s.temp!.predictions[x.id] || !x.connected)) beginReact(s, now);
  kit.bump(s);
}

function beginReact(s: S, now: number) {
  const t = s.temp!;
  s.phase = "react";
  s.deadline = now + TEMP_SECONDS.react * 1000;
  t.botAt = {};
  // bots tap a little after the line lands, like people do
  for (const p of active(s)) if (p.isBot) t.botAt[p.id] = now + kit.between([900, 5500]);
}

/** Tap your real reaction (changeable until the timer ends). Audience taps go to the crowd and never score. */
export function tempReact(s: S, byId: string, reaction: TempReaction, now = Date.now(), auto = false) {
  const t = s.temp;
  if (!t || s.phase !== "react") throw new GameError("It's not time to react.");
  if (!isReaction(reaction)) throw new GameError("That's not a reaction.");
  const p = getPlayer(s, byId);
  if (!p) throw new GameError("You're not in this game.");
  if (p.waiting) throw new GameError("You're dealt in next round.");
  t.reactions[byId] = reaction;
  delete t.botAt[byId];
  if (!auto) kit.playedAt(s, byId, now);
  kit.bump(s);
}

/** The audience taps along: their split shows at the Read as "the crowd". */
export function crowdReact(s: S, audienceId: string, reaction: TempReaction) {
  if (!s.temp || s.phase !== "react") throw new GameError("It's not time to react.");
  if (!isReaction(reaction)) throw new GameError("That's not a reaction.");
  if (getPlayer(s, audienceId)) throw new GameError("Players react from their seat.");
  s.temp.crowd[audienceId] = reaction;
  kit.bump(s);
}

// ---------------------------------------------------------------- scoring

/**
 * Score the round. Each player is scored against everyone else's reactions, never their own:
 * round(3 × the share of the rest of the room that reacted as they predicted). The spotlight's
 * points count double. No tap counts as Silence. Pure, so it can be tested on its own.
 */
export function scoreRound(
  players: string[],
  spotlightId: string | null,
  predictions: Record<string, TempReaction>,
  reactions: Record<string, TempReaction>,
): { counts: Record<TempReaction, number>; results: TempResult[] } {
  const reacted = (id: string): TempReaction => reactions[id] ?? "silence";
  const counts = zero();
  for (const id of players) counts[reacted(id)] += 1;
  const results = players.map((id): TempResult => {
    const predicted = predictions[id] ?? null;
    const others = players.filter((o) => o !== id);
    const hits = predicted ? others.filter((o) => reacted(o) === predicted).length : 0;
    const share = others.length ? hits / others.length : 0;
    const base = Math.round(MAX_READ_POINTS * share);
    return {
      id,
      predicted,
      reacted: reacted(id),
      points: id === spotlightId ? base * 2 : base,
      clean: !!predicted && others.length > 0 && hits === others.length,
    };
  });
  return { counts, results };
}

function beginRead(s: S, now: number) {
  const t = s.temp!;
  const ids = active(s).map((p) => p.id);
  const { counts, results } = scoreRound(ids, s.czarId, t.predictions, t.reactions);
  t.counts = counts;
  t.results = results;
  const crowd = zero();
  for (const r of Object.values(t.crowd)) crowd[r] += 1;
  t.crowdCounts = crowd;
  for (const r of results) {
    const p = getPlayer(s, r.id);
    if (!p) continue;
    p.score += r.points;
    // a clean read of the whole room pays a Card Point
    if (r.clean) kit.award(s, p, 1, "read");
  }
  s.phase = "read";
  s.deadline = now + TEMP_SECONDS.read * 1000;
  t.botAt = {};
  const top = [...results].sort((a, b) => b.points - a.points)[0];
  if (top && top.points > 0) s.roundWinnerId = top.id;
}

/** After the Read: a game winner if one player alone has reached the target, otherwise the next round
 *  (a tie at the top keeps playing: sudden death). */
function afterRead(s: S, now: number) {
  const target = s.settings.pointsToWin;
  const best = Math.max(...s.players.map((p) => p.score));
  const leaders = s.players.filter((p) => p.score === best);
  s.roundWinnerId = null;
  if (best >= target && leaders.length === 1) return kit.endGame(s, leaders[0].id, now);
  startRound(s, now);
}

// ---------------------------------------------------------------- bots

/** How a bot reacts: mostly laughs, sometimes the others, with a lean from its name so each bot has a
 *  personality that holds through the game. */
function botReaction(botId: string): TempReaction {
  let h = 0;
  for (const ch of botId) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  const lean = TEMP_REACTIONS[h % TEMP_REACTIONS.length];
  const weights: Record<TempReaction, number> = { laugh: 4, groan: 2, gasp: 1.5, silence: 1 };
  weights[lean] += 3;
  const total = TEMP_REACTIONS.reduce((n, r) => n + weights[r], 0);
  let roll = Math.random() * total;
  for (const r of TEMP_REACTIONS) if ((roll -= weights[r]) < 0) return r;
  return "laugh";
}

/** A bot's prediction: most rooms laugh, so mostly that, with enough noise that bots aren't all alike. */
function botPrediction(): TempReaction {
  if (Math.random() < 0.35) return TEMP_REACTIONS[Math.floor(Math.random() * TEMP_REACTIONS.length)];
  return Math.random() < 0.7 ? "laugh" : "groan";
}

/** A bot in the spotlight: a random prompt, and random cards for it. */
function botPitch(s: S, now: number) {
  const id = s.czarId!;
  const choices = s.promptChoices ?? [];
  const hand = s.hands[id] ?? [];
  const usable = choices.map((p, i) => [p, i] as [PromptCard, number]).filter(([p]) => p.pick <= hand.length);
  if (!usable.length) return startRound(s, now);
  const [prompt, i] = usable[Math.floor(Math.random() * usable.length)];
  const cards = shuffle([...hand]).slice(0, prompt.pick).map((c) => c.id);
  pitch(s, id, i, cards, now, true);
}

// ---------------------------------------------------------------- clock

/** Bot moves and phase changes. The engine's tick calls this for Room Temperature rooms. */
export function tempTick(s: S, now: number) {
  const t = s.temp;
  if (!t) return;
  if (s.phase === "pitch") {
    const spot = s.czarId ? getPlayer(s, s.czarId) : undefined;
    const botDue = spot?.isBot && t.botAt[spot.id] && now >= t.botAt[spot.id];
    // the clock ran out (or a bot's turn came): pitch for them
    if (botDue || (s.deadline && now >= s.deadline)) {
      if (s.czarId && getPlayer(s, s.czarId)) botPitch(s, now);
      else startRound(s, now);
      kit.bump(s);
    }
  } else if (s.phase === "predict") {
    for (const [id, at] of Object.entries(t.botAt)) if (now >= at && s.phase === "predict") predict(s, id, botPrediction(), now, true);
    if (s.phase === "predict" && s.deadline && now >= s.deadline) {
      // no prediction, no points: on to the React
      beginReact(s, now);
      kit.bump(s);
    }
  } else if (s.phase === "react") {
    for (const [id, at] of Object.entries(t.botAt)) if (now >= at && s.phase === "react") tempReact(s, id, botReaction(id), now, true);
    if (s.deadline && now >= s.deadline + REACT_GRACE_MS) {
      t.reactEnd = s.deadline;
      beginRead(s, now);
      kit.bump(s);
    }
  } else if (s.phase === "read") {
    if (s.deadline && now >= s.deadline) {
      afterRead(s, now);
      kit.bump(s);
    }
  }
}

/** Earliest time the clock can move a Room Temperature round on. */
export function tempTimers(s: S): number[] {
  const t = s.temp;
  if (!t) return [];
  const times = Object.values(t.botAt);
  if (s.deadline) times.push(s.phase === "react" ? s.deadline + REACT_GRACE_MS : s.deadline);
  return times;
}

// ---------------------------------------------------------------- players leaving

/** Someone left mid-game (the engine has already taken them out of the seats). */
export function tempPlayerLeft(s: S, id: string, wasSpotlight: boolean, seat: number, now: number) {
  const t = s.temp;
  if (!t) return;
  delete t.predictions[id];
  delete t.reactions[id];
  delete t.botAt[id];
  if (s.players.length < MIN_PLAYERS) return kit.backToLobby(s);
  if (wasSpotlight && s.phase === "pitch") {
    // their prompts go back, and the next player takes the spotlight
    s.promptDeck.push(...(s.promptChoices ?? []));
    s.promptChoices = [];
    s.czarId = null;
    return startRound(s, now, seat);
  }
  if (s.phase === "predict" && active(s).every((x) => t.predictions[x.id] || !x.connected)) beginReact(s, now);
}

// ---------------------------------------------------------------- views

/** What everyone may see of the round: who's done, not what, until the Read. */
export function tempView(s: S): TempView | undefined {
  if (!isTemperature(s)) return undefined;
  const t = s.temp;
  const shown = s.phase === "read" || s.phase === "gameOver";
  return {
    spotlightId: s.czarId,
    line: t && s.phase !== "pitch" && s.phase !== "lobby" ? t.line : null,
    predicted: t ? Object.keys(t.predictions) : [],
    reacted: t ? Object.keys(t.reactions) : [],
    crowdTaps: t ? Object.keys(t.crowd).length : 0,
    counts: shown ? (t?.counts ?? null) : null,
    crowdCounts: shown ? (t?.crowdCounts ?? null) : null,
    results: shown ? (t?.results ?? null) : null,
  };
}

/** A player's own prediction and tap this round, for their snapshot only. */
export function tempMine(s: S, playerId: string): TempMine | undefined {
  if (!isTemperature(s) || !s.temp) return undefined;
  const mine: TempMine = { predicted: s.temp.predictions[playerId] ?? null, reacted: s.temp.reactions[playerId] ?? null };
  if (s.phase === "pitch" && s.czarId === playerId) mine.choices = s.promptChoices ?? [];
  return mine;
}
