import { describe, expect, it } from "vitest";
import { brainMessages, cleanQuip, parseBrainReply, sanitizeWork, QUIP_MAX, type BotWork } from "../shared/bots";
import * as E from "../shared/engine";
import base from "../shared/packs/base.json";
import type { PackData } from "../shared/types";

const play: BotWork = {
  kind: "play",
  key: "1:submitting",
  prompt: { text: "Why is there _ in my soup?", pick: 1 },
  bots: [
    { id: "b1", name: "Clanky", hand: [{ id: "c1", text: "A goose" }, { id: "c2", text: "Regret" }] },
    { id: "b2", name: "Unit 404", hand: [{ id: "c3", text: "Taxes" }, { id: "c4", text: "A ghost" }] },
  ],
};
const judge: BotWork = { kind: "judge", key: "1:judging", judge: "Clanky", prompt: { text: "_ ruined dinner.", pick: 1 }, entries: [["A goose"], ["Taxes"]] };

describe("bot brain prompts", () => {
  it("asks for quips", () => {
    const [, user] = brainMessages(play);
    expect(user.content).toContain("quips");
    expect(brainMessages(judge)[1].content).toContain('"quip"');
  });
});

describe("parseBrainReply", () => {
  it("reads plays and quips, 1-based, ignoring junk", () => {
    const plan = parseBrainReply(play, '<think>hmm</think> ```json\n{"B1":[2],"B2":[9],"quips":{"B1":"Nailed it!","B2":"<short line>"}}\n```');
    expect(plan).toEqual({ plays: { b1: ["c2"] }, quips: { b1: "Nailed it!" } });
  });

  it("works without quips", () => {
    expect(parseBrainReply(play, '{"B1":[1],"B2":[2]}')).toEqual({ plays: { b1: ["c1"], b2: ["c4"] } });
  });

  it("reads a judge's pick and line", () => {
    expect(parseBrainReply(judge, '{"pick": 2, "quip": "Taxes always win."}')).toEqual({ index: 1, quip: "Taxes always win." });
    expect(parseBrainReply(judge, '{"pick": 7}')).toBeNull();
    expect(parseBrainReply(judge, "no json")).toBeNull();
  });
});

describe("cleanQuip", () => {
  it("keeps one plain, short line", () => {
    expect(cleanQuip('  "**Boom.**\nGoodnight"  ')).toBe("Boom. Goodnight");
    expect(cleanQuip("x".repeat(200))!.length).toBe(QUIP_MAX);
    expect(cleanQuip(42)).toBeUndefined();
    expect(cleanQuip("")).toBeUndefined();
  });
});

describe("sanitizeWork", () => {
  it("accepts valid work and rejects bad input", () => {
    expect(sanitizeWork(play)).toEqual(play);
    expect(sanitizeWork({ ...play, bots: [] })).toBeNull();
    expect(sanitizeWork({ kind: "nope", key: "x" })).toBeNull();
    expect(sanitizeWork(null)).toBeNull();
  });
});

describe("plans in the engine", () => {
  it("bots wait for the plan, play it, and the winner's quip lands in chat", () => {
    const s = E.createGame("me", { smartBots: true, choosePrompt: false, submitSeconds: 0, judgeSeconds: 0, pointsToWin: 50 });
    E.addPlayer(s, { id: "me", name: "Me", isBot: false, avatar: 0 });
    for (let i = 0; i < 3; i++) E.addPlayer(s, E.makeBot(s));
    E.startGame(s, "me", [base as PackData], 0);
    // make me the judge so every bot plays
    let now = 0;
    for (let i = 0; i < 50 && !(s.phase === "submitting" && s.czarId === "me"); i++) {
      now += 100_000;
      if (s.phase === "judging" && s.czarId === "me") E.judge(s, "me", 0, now);
      if (s.phase === "submitting" && s.czarId !== "me" && !s.submissions.me) E.submit(s, "me", s.hands.me.slice(0, s.prompt!.pick).map((c) => c.id), now);
      if (s.botBrain && !s.botBrain.plan) E.botBrainFailed(s, s.botBrain.key, now);
      E.tick(s, now);
    }
    expect(s.czarId).toBe("me");
    const work = E.claimBotWork(s, now);
    expect(work?.kind).toBe("play");
    if (work?.kind !== "play") return;
    E.tick(s, now + 7_000);
    expect(Object.keys(s.submissions)).toHaveLength(0); // waiting for the model
    const plays = Object.fromEntries(work.bots.map((b) => [b.id, b.hand.slice(0, work.prompt.pick).map((c) => c.id)]));
    const quips = Object.fromEntries(work.bots.map((b) => [b.id, `${b.name} wins!`]));
    expect(E.applyBotPlan(s, work.key, { plays, quips }, now + 7_100)).toBe(true);
    expect(s.phase).toBe("judging");
    E.judge(s, "me", 0, now + 8_000);
    const winner = E.getPlayer(s, s.roundWinnerId!)!;
    expect(s.chat!.some((m) => m.by === winner.id && m.text === `${winner.name} wins!` && m.bot)).toBe(true);
  });
});

describe("bot table talk", () => {
  const lobby = () => {
    const s = E.createGame("me", { smartBots: true });
    E.addPlayer(s, { id: "me", name: "Me", isBot: false, avatar: 0 });
    for (let i = 0; i < 2; i++) E.addPlayer(s, E.makeBot(s));
    return s;
  };
  it("answers what a person says, once, and not too often", () => {
    const s = lobby();
    expect(E.claimBotChat(s, 1_000)).toBeNull(); // nothing said yet
    E.say(s, "me", "who's ready to lose?", 1_000);
    const work = E.claimBotChat(s, 1_100);
    expect(work?.kind).toBe("chat");
    if (work?.kind !== "chat") return;
    expect(work.lines.at(-1)).toEqual({ name: "Me", text: "who's ready to lose?", bot: false });
    expect(work.bots).toHaveLength(2);
    expect(E.claimBotChat(s, 1_200)).toBeNull(); // already asked
    const bot = work.bots[1];
    expect(parseBrainReply(work, `{"by": "B2", "text": "Not me, sweetie."}`)).toEqual({
      say: { by: bot.id, text: "Not me, sweetie." },
      says: [{ by: bot.id, text: "Not me, sweetie." }],
    });
    expect(parseBrainReply(work, `{"skip": true}`)).toEqual({});
    expect(E.applyBotChat(s, work.key, { say: { by: bot.id, text: "Not me, sweetie." } }, 2_000)).toBe(true);
    expect(s.chat!.at(-1)).toMatchObject({ by: bot.id, text: "Not me, sweetie.", bot: true });
    expect(E.applyBotChat(s, work.key, { say: { by: bot.id, text: "again" } }, 2_100)).toBe(false);
    // the next line from a person waits for the gap
    E.say(s, "me", "rude", 3_000);
    expect(E.claimBotChat(s, 3_100)).toBeNull();
    expect(E.claimBotChat(s, 2_000 + E.BOT_CHAT_GAP_MS + 1)?.kind).toBe("chat");
  });
  it("ignores replies from players who aren't bots, and stays quiet with smart bots off", () => {
    const s = lobby();
    E.say(s, "me", "hello", 1_000);
    const work = E.claimBotChat(s, 1_000)!;
    expect(E.applyBotChat(s, work.key, { say: { by: "me", text: "fake" } }, 1_500)).toBe(false);
    const quiet = E.createGame("me", { smartBots: false });
    E.addPlayer(quiet, { id: "me", name: "Me", isBot: false, avatar: 0 });
    E.addPlayer(quiet, E.makeBot(quiet));
    E.say(quiet, "me", "hello", 1_000);
    expect(E.claimBotChat(quiet, 1_000)).toBeNull();
  });
  it("sanitizes chat work from offline games", () => {
    const w = sanitizeWork({ kind: "chat", key: "chat:3", scene: "Lobby.", bots: [{ id: "b", name: "Clanky" }], lines: [{ name: "Me", text: "hi" }] });
    expect(w).toEqual({ kind: "chat", key: "chat:3", scene: "Lobby.", bots: [{ id: "b", name: "Clanky" }], lines: [{ name: "Me", text: "hi", bot: false }] });
    expect(sanitizeWork({ kind: "chat", key: "k", bots: [], lines: [] })).toBeNull();
  });
  it("reads trash talk from a play answer", () => {
    const plan = parseBrainReply(play, `{"B1":[1],"B2":[2],"banter":{"by":"B2","text":"Prepare to be destroyed."}}`);
    expect(plan?.banter).toEqual({ by: "b2", text: "Prepare to be destroyed." });
  });
  it("a bot judge always says something about the card it picks", () => {
    const s = E.createGame("me", { smartBots: false, choosePrompt: false, submitSeconds: 0, judgeSeconds: 0, pointsToWin: 50 });
    E.addPlayer(s, { id: "me", name: "Me", isBot: false, avatar: 0 });
    for (let i = 0; i < 3; i++) E.addPlayer(s, E.makeBot(s));
    E.startGame(s, "me", [base as PackData], 0);
    let now = 0;
    for (let i = 0; i < 40 && !(s.chat ?? []).some((m) => m.by === s.czarId && m.bot); i++) {
      now += 100_000;
      if (s.phase === "submitting" && s.czarId !== "me" && !s.submissions.me) E.submit(s, "me", s.hands.me.slice(0, s.prompt!.pick).map((c) => c.id), now);
      if (s.phase === "judging" && s.czarId === "me") E.judge(s, "me", 0, now);
      E.tick(s, now);
    }
    const judged = (s.chat ?? []).filter((m) => m.bot && s.players.find((p) => p.id === m.by)?.isBot);
    expect(judged.length).toBeGreaterThan(0);
  });
});

describe("savage bots", () => {
  /** A game with one person and three bots, played until a round is won (the person judges, so it's quick). */
  const toReveal = (opts: Partial<import("../shared/types").GameSettings> = {}, keepLines = false) => {
    const s = E.createGame("me", { smartBots: true, choosePrompt: false, submitSeconds: 0, judgeSeconds: 0, pointsToWin: 50, ...opts });
    E.addPlayer(s, { id: "me", name: "Me", isBot: false, avatar: 0 });
    for (let i = 0; i < 3; i++) E.addPlayer(s, E.makeBot(s));
    E.startGame(s, "me", [base as PackData], 0);
    let now = 0;
    for (let i = 0; i < 60 && s.phase !== "reveal"; i++) {
      now += 20_000;
      E.claimBotWork(s, now); // claimed, never answered: bots play on their own after the grace
      if (s.phase === "submitting" && s.czarId !== "me" && !s.submissions.me) E.submit(s, "me", s.hands.me.slice(0, s.prompt!.pick).map((c) => c.id), now);
      if (s.phase === "judging" && s.czarId === "me") E.judge(s, "me", 0, now);
      E.tick(s, now);
    }
    // with no model, bots heckle from stock lines first (said a moment later); the model's turn waits for them
    if (!keepLines) delete s.botLines;
    return { s, now };
  };

  it("react to a won round once, with the round's cards and everyone at the table", () => {
    const { s, now } = toReveal();
    expect(s.phase).toBe("reveal");
    const work = E.claimBotChat(s, now + 10);
    expect(work?.kind).toBe("chat");
    if (work?.kind !== "chat") return;
    expect(work.event).toBe("reveal");
    expect(work.scene).toMatch(/picked/);
    expect(work.players?.map((p) => p.name)).toContain("Me");
    expect(brainMessages(work)[1].content).toContain("At the table:");
    expect(E.claimBotChat(s, now + 20)).toBeNull(); // once per round
  });

  it("say an exchange one line at a time, then sometimes fire back", () => {
    const { s, now } = toReveal();
    const work = E.claimBotChat(s, now + 10)!;
    if (work.kind !== "chat") throw new Error("expected chat");
    const [a, b] = work.bots;
    const plan = parseBrainReply(work, JSON.stringify({ says: [{ by: "B1", text: "Rigged." }, { by: "B2", text: "You're rigged." }, { by: "B1", text: "Rigged." }] }));
    expect(plan?.says).toEqual([
      { by: a.id, text: "Rigged." },
      { by: b.id, text: "You're rigged." },
    ]);
    const before = (s.chat ?? []).length;
    expect(E.applyBotChat(s, work.key, plan, now + 100)).toBe(true);
    expect((s.chat ?? []).length).toBe(before + 1);
    expect(s.botLines).toHaveLength(1);
    const due = s.botLines![0].at;
    expect(E.nextTimerAt(s, now + 200)).toBeLessThanOrEqual(due);
    E.tick(s, due);
    expect(s.chat!.at(-1)).toMatchObject({ by: b.id, text: "You're rigged.", bot: true });
    expect(s.botLines).toBeUndefined();
    // a stale answer (another claim went out since) is dropped
    expect(E.applyBotChat(s, "chat:0", plan, due + 1)).toBe(false);
    // chatter: if a bot is due to fire back, it gets its turn, unless enough bot lines went by in a row
    if (s.botChat?.chatterAt) {
      const chat = s.chat ?? [];
      let run = 0;
      for (let i = chat.length - 1; i >= 0 && chat[i].bot; i--) run++;
      const again = E.claimBotChat(s, Math.max(s.botChat.chatterAt, due + E.BOT_CHAT_GAP_MS));
      if (run < 4) expect(again?.kind === "chat" && again.event).toBe("chatter");
      else expect(again).toBeNull();
    }
  });

  it("set off effects and write cards, a few at most", () => {
    const { s, now } = toReveal();
    const work = E.claimBotChat(s, now + 10)!;
    const bot = work.kind === "chat" ? work.bots[0] : null;
    const decks = s.promptDeck.length;
    delete s.botFxAt; // stock noise from the reveal, with no model
    const plan = { says: [{ by: bot!.id, text: "Cry about it." }], effect: "trombone", card: { by: bot!.id, kind: "prompt" as const, text: "My therapist says I need more _." } };
    expect(E.applyBotChat(s, work.key, plan, now + 100)).toBe(true);
    expect(s.effects!.at(-1)).toMatchObject({ by: bot!.id, effect: "trombone" });
    expect(s.customCards!.at(-1)).toMatchObject({ kind: "prompt", text: "My therapist says I need more _.", by: bot!.id, pick: 1 });
    expect(s.promptDeck.length).toBe(decks + 1);
    expect(s.chat!.some((m) => m.by === null && m.text.includes("wrote a new prompt card"))).toBe(true);
    // a bad card, or a second effect too soon, is ignored
    s.botChat!.n = 99;
    expect(E.applyBotChat(s, "chat:99", { effect: "airhorn", card: { by: bot!.id, kind: "response", text: "no _ blanks" } }, now + 200)).toBe(false);
    // a person can't be made to play an effect
    s.botChat!.n = 100;
    expect(E.applyBotChat(s, "chat:100", { effect: "airhorn", says: [{ by: "me", text: "fake" }] }, now + 100_000)).toBe(true);
    expect(s.effects!.at(-1)!.by).not.toBe("me");
  });

  it("a bot can write its own answer and play it", () => {
    let s = E.createGame("me");
    let work: BotWork | null = null;
    for (let i = 0; i < 40 && !(work?.kind === "play" && work.prompt.pick === 1); i++) {
      s = E.createGame("me", { smartBots: true, choosePrompt: false, pointsToWin: 50 });
      E.addPlayer(s, { id: "me", name: "Me", isBot: false, avatar: 0 });
      for (let j = 0; j < 3; j++) E.addPlayer(s, E.makeBot(s));
      E.startGame(s, "me", [base as PackData], 0);
      work = E.claimBotWork(s, 1);
    }
    if (work?.kind !== "play") throw new Error("no play work");
    work.write = true;
    expect(brainMessages(work)[1].content).toContain('"write"');
    const writer = work.bots[0];
    const plan = parseBrainReply(work, JSON.stringify({ B1: [1], B2: [1], B3: [1], write: { by: "B1", text: "My own **brilliant** answer" } }));
    expect(plan?.write).toEqual({ by: writer.id, text: "My own brilliant answer" });
    E.applyBotPlan(s, work.key, plan!, 2);
    E.tick(s, 1_000_000);
    const played = s.submissions[writer.id] ?? [];
    expect(played.map((c) => c.text)).toEqual(["My own brilliant answer"]);
    expect(played[0].packId).toBe("blank");
  });

  it("stock trash talk when there's no model", () => {
    let talked = false;
    for (let i = 0; i < 30 && !talked; i++) {
      const { s, now } = toReveal({ smartBots: false }, true);
      E.tick(s, now + 5_000);
      talked = (s.chat ?? []).some((m) => m.bot) || (s.effects ?? []).length > 0;
    }
    expect(talked).toBe(true);
  });

  it("sanitizes the new chat fields from offline games", () => {
    const w = sanitizeWork({
      kind: "chat",
      key: "chat:4",
      scene: "Round 2: Me judged and picked Clanky's card. ".repeat(10),
      bots: [{ id: "b", name: "Clanky" }],
      lines: [],
      event: "reveal",
      players: [{ name: "Me", bot: false, score: 2 }],
      can: { effect: true, sound: "yes", card: false },
    });
    expect(w).toMatchObject({ event: "reveal", players: [{ name: "Me", bot: false, score: 2 }], can: { effect: true, sound: false, card: false } });
    expect(w?.kind === "chat" && w.scene.length).toBeGreaterThan(240);
    expect(sanitizeWork({ kind: "chat", key: "k", scene: "", bots: [{ id: "b", name: "C" }], lines: [], event: "reply" })).toBeNull();
    const plan = parseBrainReply(w!, JSON.stringify({ says: [{ by: "B1", text: "Ha." }], effect: "nuke", sound: "Evil  LAUGH!!" }));
    expect(plan).toEqual({ says: [{ by: "b", text: "Ha." }], say: { by: "b", text: "Ha." } }); // sound wasn't allowed, nuke isn't an effect
  });

  it("the arena's next game counts as a timer", () => {
    const s = E.createGame("x");
    s.arena = true;
    s.phase = "gameOver";
    s.arenaRestartAt = 5_000;
    expect(E.nextTimerAt(s, 0)).toBe(5_000);
    expect(E.toPublicView(s).arena).toBe(true);
  });
});
