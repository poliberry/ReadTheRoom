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
