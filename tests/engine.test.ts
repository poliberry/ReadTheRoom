import { describe, expect, it } from "vitest";
import * as E from "../shared/engine";
import base from "../shared/packs/base.json";
import { cleanRoomMusic } from "../shared/roomMusic";
import { EFFECTS, PURCHASES, REWARDS, SOUNDBOARD_COST, type GameState, type PackData } from "../shared/types";

const PACKS = [base as PackData];
const human = (id: string, cardPoints = 0) => ({ id, name: id.toUpperCase(), isBot: false, avatar: 0, photo: null, cardPoints });

/** A started game: humans "me" and "you", plus bots, no timers. */
function game(opts: { bots?: number; points?: number; settings?: Record<string, unknown> } = {}) {
  const s = E.createGame("me", { submitSeconds: 0, judgeSeconds: 0, smartBots: false, pointsToWin: 50, choosePrompt: false, ...opts.settings });
  E.addPlayer(s, human("me", opts.points ?? 0));
  E.addPlayer(s, human("you", opts.points ?? 0));
  for (let i = 0; i < (opts.bots ?? 2); i++) E.addPlayer(s, E.makeBot(s));
  E.startGame(s, "me", PACKS, 1_000);
  return s;
}

const pick = (s: GameState) => s.prompt?.pick ?? 1;
const cardsOf = (s: GameState, id: string) => s.hands[id].slice(0, pick(s)).map((c) => c.id);
const pointsOf = (s: GameState, id: string) => s.players.find((p) => p.id === id)!.cardPoints ?? 0;

/** Every human who isn't judging plays; bots play when their timers fire. */
function playRound(s: GameState, now: number) {
  for (const id of ["me", "you"]) {
    const p = E.getPlayer(s, id);
    if (s.phase === "submitting" && p && !p.waiting && s.czarId !== id && !s.submissions[id]) E.submit(s, id, cardsOf(s, id), now);
  }
  E.tick(s, now + 60_000);
}

/** Advance until `cond` holds (or give up). */
function until(s: GameState, cond: () => boolean, start = 10_000) {
  let now = start;
  for (let i = 0; i < 400 && !cond(); i++) {
    now += 5_000;
    if (s.phase === "choosing" && (s.czarId === "me" || s.czarId === "you")) E.choosePrompt(s, s.czarId, 0, now);
    if (s.phase === "submitting") playRound(s, now);
    else if (s.phase === "judging" && (s.czarId === "me" || s.czarId === "you")) E.judge(s, s.czarId, 0, now);
    else E.tick(s, now + 60_000);
  }
  return now;
}

describe("a whole game", () => {
  it("plays to a winner with every rule in place", () => {
    const s = E.createGame("me", { submitSeconds: 30, judgeSeconds: 30, smartBots: false, pointsToWin: 3 });
    E.addPlayer(s, human("me"));
    for (let i = 0; i < 3; i++) E.addPlayer(s, E.makeBot(s));
    E.startGame(s, "me", PACKS, 0);
    let now = 0;
    for (let i = 0; i < 2000 && s.phase !== "gameOver"; i++) {
      now += 1_000;
      E.tick(s, now);
    }
    expect(s.phase).toBe("gameOver");
    expect(s.gameWinnerId).toBeTruthy();
    expect(s.history!.length).toBeGreaterThan(0);
    const v = E.toPublicView(s);
    expect(v.history.at(-1)!.winnerName).toBeTruthy();
    expect(JSON.stringify(v)).not.toContain('"hands"');
  });
});

describe("Card Point purchases", () => {
  it("swap gives a fresh hand and costs its price", () => {
    const s = game({ points: 20 });
    const id = s.czarId === "me" ? "you" : "me";
    const old = s.hands[id].map((c) => c.id);
    E.buy(s, id, "swap");
    expect(pointsOf(s, id)).toBe(20 - PURCHASES.swap);
    expect(s.hands[id]).toHaveLength(old.length);
    expect(s.hands[id].some((c) => old.includes(c.id))).toBe(false);
  });

  it("refuses when you can't afford it, or outside a round", () => {
    const s = game({ points: 1 });
    expect(() => E.buy(s, "me", "swap")).toThrow(/Card Points/);
    const t = E.createGame("me");
    E.addPlayer(t, human("me", 50));
    expect(() => E.buy(t, "me", "blank", "hello")).toThrow(/round/);
  });

  it("double play lets you play twice; the judge sees both; winning credits the owner", () => {
    const s = game({ points: 20 });
    const id = s.czarId === "me" ? "you" : "me";
    E.buy(s, id, "double");
    expect(E.toPublicView(s).doubles).toContain(id);
    E.submit(s, id, cardsOf(s, id), 2_000);
    expect(E.toPublicView(s).players.find((p) => p.id === id)!.submitted).toBe(false);
    E.submit(s, id, cardsOf(s, id), 2_100);
    expect(E.toPublicView(s).players.find((p) => p.id === id)!.submitted).toBe(true);
    expect(() => E.submit(s, id, cardsOf(s, id), 2_200)).toThrow(/already played/);
    expect(E.playedBy(s, id)).toHaveLength(pick(s) * 2);
    const other = id === "me" ? "you" : "me";
    if (s.czarId !== other) E.submit(s, other, cardsOf(s, other), 2_300);
    E.tick(s, 100_000); // bots play; a bot judge would only decide on a later tick
    expect(s.phase).toBe("judging");
    const second = s.revealOrder.indexOf(`${id}#2`);
    expect(second).toBeGreaterThanOrEqual(0);
    const v = E.toPublicView(s);
    expect(v.submissions[second].playerId).toBeNull();
    E.judge(s, s.czarId!, second, 200_000);
    expect(s.roundWinnerId).toBe(id);
    const after = E.toPublicView(s);
    expect(after.winningIndex).toBe(second);
    expect(after.submissions[second].playerId).toBe(id);
    expect(E.getPlayer(s, id)!.score).toBe(1);
  });

  it("a second answer is auto-played when time runs out", () => {
    const s = game({ points: 20, settings: { submitSeconds: 10 } });
    const id = s.czarId === "me" ? "you" : "me";
    E.buy(s, id, "double");
    E.tick(s, 1_000 + 11_000);
    expect(s.phase).toBe("judging");
    expect(E.playedBy(s, id)).toHaveLength(pick(s) * 2);
  });

  it("a blank card goes straight into your hand", () => {
    const s = game({ points: 10 });
    E.buy(s, "me", "blank", "  My   very own_ card ");
    const card = s.hands.me.at(-1)!;
    expect(card.text).toBe("My very own card");
    expect(card.packId).toBe("blank");
    expect(E.toPublicView(s).packNames.blank).toBe("Blank card");
    expect(() => E.buy(s, "me", "blank", "x")).toThrow();
  });
});

describe("spectators and rematches", () => {
  it("a player who joins mid-round waits, then is dealt in next round", () => {
    const s = game();
    E.addPlayer(s, human("late"));
    const late = E.getPlayer(s, "late")!;
    expect(late.waiting).toBe(true);
    expect(s.hands.late).toHaveLength(0);
    expect(() => E.buy(s, "late", "swap")).toThrow();
    const round = s.round;
    until(s, () => s.round > round);
    expect(E.getPlayer(s, "late")!.waiting).toBe(false);
    expect(s.hands.late.length).toBeGreaterThanOrEqual(s.settings.handSize);
  });

  it("a waiting player doesn't hold up the round", () => {
    const s = game();
    E.addPlayer(s, human("late"));
    playRound(s, 5_000);
    expect(["judging", "reveal", "choosing", "submitting"]).toContain(s.phase);
    expect(s.submissions.late).toBeUndefined();
  });

  it("rematch is ready once every connected person votes", () => {
    const s = game();
    until(s, () => false, 0); // no-op guard
    s.phase = "gameOver";
    expect(E.rematchReady(s)).toBe(false);
    E.voteRematch(s, "me");
    expect(E.rematchReady(s)).toBe(false);
    E.voteRematch(s, "you");
    expect(E.rematchReady(s)).toBe(true);
    E.voteRematch(s, "you");
    expect(E.rematchReady(s)).toBe(false);
    E.setConnected(s, "you", false);
    expect(E.rematchReady(s)).toBe(true);
    E.startGame(s, "me", PACKS, 99_000);
    expect(s.rematch).toEqual([]);
  });
});

describe("chat and emotes", () => {
  it("keeps chat short, rate limited and capped", () => {
    const s = game();
    E.say(s, "me", "  hello   there ", 0);
    expect(s.chat!.at(-1)).toMatchObject({ by: "me", text: "hello there" });
    expect(() => E.say(s, "me", "again", 100)).toThrow(/Slow down/);
    expect(() => E.say(s, "me", "   ", 5_000)).toThrow();
    expect(() => E.say(s, "stranger", "hi", 5_000)).toThrow();
    for (let i = 0; i < 100; i++) E.say(s, "you", `m${i}`, 10_000 + i * 1000);
    expect(s.chat!.length).toBeLessThanOrEqual(60);
    expect(E.toPublicView(s).chat.at(-1)!.text).toBe("m99");
  });

  it("only known emotes, not too fast", () => {
    const s = game();
    E.emote(s, "me", "⏰", 0);
    expect(E.toPublicView(s).emotes.at(-1)).toMatchObject({ by: "me", emote: "⏰" });
    expect(() => E.emote(s, "me", "GG", 500)).toThrow();
    expect(() => E.emote(s, "you", "🍕", 500)).toThrow();
  });
});

describe("table effects", () => {
  it("cost Card Points, reach everyone's view and are rate limited", () => {
    const s = game({ points: 10 });
    E.playEffect(s, "me", "confetti", 20_000);
    expect(pointsOf(s, "me")).toBe(10 - EFFECTS.confetti.cost);
    const v = E.toPublicView(s);
    expect(v.effects?.map((e) => [e.by, e.effect])).toEqual([["me", "confetti"]]);
    // one at a time per player, but others can go
    expect(() => E.playEffect(s, "me", "airhorn", 21_000)).toThrow(/moment/);
    E.playEffect(s, "you", "airhorn", 21_000);
    E.playEffect(s, "me", "airhorn", 25_000);
    expect(pointsOf(s, "me")).toBe(10 - EFFECTS.confetti.cost - EFFECTS.airhorn.cost);
    // old ones drop off
    E.playEffect(s, "you", "crickets", 40_000);
    expect(s.effects!.map((e) => e.effect)).toEqual(["crickets"]);
  });

  it("refuses unknown effects, bots and players who can't pay", () => {
    const s = game({ points: 1 });
    expect(() => E.playEffect(s, "me", "nuke", 20_000)).toThrow(/Unknown/);
    expect(() => E.playEffect(s, "me", "fireworks", 20_000)).toThrow(/3 Card Points/);
    expect(pointsOf(s, "me")).toBe(1);
    const bot = s.players.find((p) => p.isBot)!;
    bot.cardPoints = 50;
    expect(() => E.playEffect(s, bot.id, "confetti", 20_000)).toThrow();
    E.playEffect(s, "me", "rimshot", 20_000);
    expect(pointsOf(s, "me")).toBe(0);
  });
});

describe("audience votes", () => {
  it("the crowd favourite earns its author a Card Point", () => {
    const s = game();
    until(s, () => s.phase === "judging" && s.czarId !== null && !E.getPlayer(s, s.czarId)!.isBot);
    expect(() => E.crowdVote(s, "aud1", 99)).toThrow();
    const target = s.revealOrder.findIndex((k) => !E.getPlayer(s, E.ownerOf(k))!.isBot);
    const owner = E.ownerOf(s.revealOrder[target]);
    E.crowdVote(s, "aud1", target);
    E.crowdVote(s, "aud2", target);
    expect(E.toPublicView(s).submissions[target].crowd).toBe(2);
    const before = pointsOf(s, owner);
    E.judge(s, s.czarId!, target === 0 ? 1 : 0, 900_000);
    expect(pointsOf(s, owner) - before).toBeGreaterThanOrEqual(REWARDS.crowd);
    expect(s.awards!.some((a) => a.reason === "crowd" && a.playerId === owner)).toBe(true);
    expect(s.tally![owner].crowdWins).toBe(1);
    expect(() => E.crowdVote(s, "aud1", 0)).toThrow(/Voting/);
  });
});

describe("stats, highlights and reports", () => {
  it("counts rounds won and favourites in the tally, and records each round", () => {
    const s = game();
    until(s, () => (s.history?.length ?? 0) >= 3);
    const rounds = Object.values(s.tally ?? {}).reduce((n, t) => n + t.roundsWon, 0);
    const humanWins = s.history!.filter((h) => !h.winnerBot).length;
    expect(rounds).toBeGreaterThanOrEqual(humanWins);
    expect(s.history![0]).toMatchObject({ round: 1 });
    expect(s.history![0].answers.length).toBeGreaterThan(0);
  });

  it("the host's report removes a custom card from the room", () => {
    const s = game({ points: 30 });
    E.writeCard(s, "you", "response", "A very bad card");
    expect(s.customCards).toHaveLength(1);
    expect(() => E.reportCard(s, "you", "not a card")).toThrow();
    expect(E.reportCard(s, "you", "a very bad card")).toBe(false); // not the host, first report
    expect(E.reportCard(s, "me", "A very bad card")).toBe(true);
    expect(s.customCards).toHaveLength(0);
    const all = [...s.responseDeck, ...Object.values(s.hands).flat()];
    expect(all.some((c) => c.text === "A very bad card")).toBe(false);
  });

  it("two players' reports are enough", () => {
    const s = game({ points: 30 });
    E.addPlayer(s, human("third"));
    E.writeCard(s, "me", "response", "Questionable");
    expect(E.reportCard(s, "you", "Questionable")).toBe(false);
    expect(E.reportCard(s, "third", "Questionable")).toBe(true);
  });
});

describe("leaving", () => {
  it("removes both of a player's answers", () => {
    const s = game({ points: 20, bots: 3 });
    const id = s.czarId === "me" ? "you" : "me";
    E.buy(s, id, "double");
    E.submit(s, id, cardsOf(s, id), 2_000);
    E.submit(s, id, cardsOf(s, id), 2_100);
    E.removePlayer(s, id, 3_000);
    expect(Object.keys(s.submissions).some((k) => E.ownerOf(k) === id)).toBe(false);
  });
});

describe("room music", () => {
  const pack = { kind: "pack" as const, id: "sp_0123456789abcdef", name: "Road trip", tracks: [{ name: "One", url: "https://x.example/sounds/a.mp3" }] };
  it("only the host sets it, it reaches the view, and junk is refused", () => {
    const s = E.createGame("me", {});
    E.addPlayer(s, human("me", 0));
    E.addPlayer(s, human("you", 0));
    expect(() => E.setRoomMusic(s, "you", pack)).toThrow(/host/);
    E.setRoomMusic(s, "me", pack);
    expect(E.toPublicView(s).settings.music).toEqual(pack);
    // other settings changes keep it, and can't sneak a different one in
    E.updateSettings(s, "me", { pointsToWin: 7, music: { ...pack, id: "sp_aaaaaaaaaaaaaaaa" } } as never);
    expect(s.settings.music).toEqual(pack);
    expect(() => E.setRoomMusic(s, "me", { kind: "video", id: "dQw4w9WgXcQ" } as never)).toThrow(/can't be played/);
    E.setRoomMusic(s, "me", null);
    expect(s.settings.music).toBeNull();
  });
  it("a YouTube link left in an older room counts as no music", () => {
    const s = E.createGame("me", {});
    E.addPlayer(s, human("me", 0));
    (s.settings as { music: unknown }).music = { kind: "playlist", id: "PL7aKM3QWuS4VJXHaotCLrEBpGwuKwSaRQ" };
    expect(E.toPublicView(s).settings.music).toBeNull();
  });
});

describe("soundboard", () => {
  const clip = { id: 4242, name: "  big\nbruh ", user: "someone", license: "CC0", preview: "https://cdn.freesound.org/previews/4/4242_1-hq.mp3", duration: 1.4 };
  it("costs Card Points, shares the effect spacing, and reaches the view tidied up", () => {
    const s = game({ points: 5 });
    E.playSound(s, "me", clip, 20_000);
    expect(pointsOf(s, "me")).toBe(5 - SOUNDBOARD_COST);
    const e = E.toPublicView(s).effects!.at(-1)!;
    expect(e.effect).toBe("soundboard");
    expect(e.sound).toEqual({ ...clip, name: "big bruh" });
    expect(() => E.playEffect(s, "me", "airhorn", 21_000)).toThrow(/moment/);
    E.playSound(s, "me", clip, 25_000);
    expect(() => E.playSound(s, "me", clip, 30_000)).toThrow(/Card Point/);
  });
  it("refuses clips that aren't clips", () => {
    const s = game({ points: 50 });
    for (const bad of [{ ...clip, preview: "javascript:alert(1)" }, { ...clip, duration: 60 }, { ...clip, id: -1 }, { ...clip, preview: 'https://x.io/"><b>' }])
      expect(() => E.playSound(s, "me", bad, 20_000)).toThrow(/can't be played/);
    expect(pointsOf(s, "me")).toBe(50);
  });
  it("plays clips from uploaded packs with the pack's name, no licence needed", () => {
    const s = game({ points: 5 });
    const packed = { id: 17, name: "honk", user: "maker", license: "", preview: "https://br.storage.example/sounds/sp_abc/17.mp3", duration: 2, pack: "  Farm\nnoises " };
    E.playSound(s, "me", packed, 20_000);
    expect(E.toPublicView(s).effects!.at(-1)!.sound).toEqual({ ...packed, pack: "Farm noises" });
  });
});

describe("music packs", () => {
  const pack = { kind: "pack", id: "sp_0123456789abcdef", name: "Road trip", tracks: [{ name: "One", url: "https://x.example/sounds/a.mp3" }] };
  it("keeps a tidy pack", () => {
    expect(cleanRoomMusic(pack)).toEqual(pack);
    // YouTube links aren't room music any more
    expect(cleanRoomMusic({ kind: "playlist", id: "PL7aKM3QWuS4VJXHaotCLrEBpGwuKwSaRQ", name: "Party Mix" })).toBeNull();
    expect(cleanRoomMusic({ kind: "video", id: "dQw4w9WgXcQ" })).toBeNull();
  });
  it("drops tracks that aren't web links, and packs with none left or a forged id", () => {
    const mixed = cleanRoomMusic({ ...pack, tracks: [...pack.tracks, { name: "bad", url: "javascript:alert(1)" }, { url: 'https://x.io/"><b>' }] });
    expect(mixed && mixed.kind === "pack" && mixed.tracks).toHaveLength(1);
    expect(cleanRoomMusic({ ...pack, tracks: [{ name: "bad", url: "file:///etc/passwd" }] })).toBeNull();
    expect(cleanRoomMusic({ ...pack, id: "../../etc" })).toBeNull();
    expect(cleanRoomMusic({ ...pack, tracks: "nope" })).toBeNull();
  });
  it("caps a pack at 25 tracks", () => {
    const many = Array.from({ length: 40 }, (_, i) => ({ name: `T${i}`, url: `https://x.example/${i}.mp3` }));
    const m = cleanRoomMusic({ ...pack, tracks: many });
    expect(m && m.kind === "pack" && m.tracks.length).toBe(25);
  });
});

describe("ending a game early", () => {
  it("lets the host end it: nobody wins, nobody's paid for winning, and it can be played again", () => {
    const s = game({ points: 0 });
    until(s, () => s.players.some((p) => p.score > 0));
    expect(() => E.endEarly(s, "you")).toThrow(/Only the host/);
    const points = s.players.map((p) => p.cardPoints ?? 0);
    const version = s.version;
    E.endEarly(s, "me", 500_000);
    expect(s.phase).toBe("gameOver");
    expect(s.gameWinnerId).toBeNull();
    expect(s.version).toBeGreaterThan(version);
    expect(s.players.map((p) => p.cardPoints ?? 0)).toEqual(points);
    expect(E.toPublicView(s).endedEarly).toBe(true);
    expect(() => E.endEarly(s, "me")).toThrow(/no game to end/);
    E.startGame(s, "me", PACKS, 600_000);
    expect(s.endedEarly).toBe(false);
    expect(E.toPublicView(s).endedEarly).toBeUndefined();
  });

  it("can't end a game that hasn't started", () => {
    const s = E.createGame("me", {});
    E.addPlayer(s, human("me"));
    expect(() => E.endEarly(s, "me")).toThrow(/no game to end/);
  });
});
