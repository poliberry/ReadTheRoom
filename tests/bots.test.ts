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
    expect(parseBrainReply(work, `{"by": "B2", "text": "Not me, sweetie."}`)).toEqual({ say: { by: bot.id, text: "Not me, sweetie." } });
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
