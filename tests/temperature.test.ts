import { describe, expect, it } from "vitest";
import * as E from "../shared/engine";
import * as T from "../shared/temperature";
import base from "../shared/packs/base.json";
import { TEMP_POINTS_TO_WIN, type GameState, type PackData, type TempReaction } from "../shared/types";

const PACKS = [base as PackData];
const human = (id: string) => ({ id, name: id.toUpperCase(), isBot: false, avatar: 0, photo: null, cardPoints: 0 });

/** A started Room Temperature game: the humans given, plus bots. */
function game(opts: { humans?: string[]; bots?: number; points?: number } = {}) {
  const humans = opts.humans ?? ["me", "you", "them"];
  const s = E.createGame(humans[0], { mode: "temperature", smartBots: false, ...(opts.points ? { pointsToWin: opts.points } : {}) });
  for (const h of humans) E.addPlayer(s, human(h));
  for (let i = 0; i < (opts.bots ?? 0); i++) E.addPlayer(s, E.makeBot(s));
  E.startGame(s, humans[0], PACKS, 1_000);
  return s;
}

/** The spotlight (a human) pitches the first prompt with the first cards in their hand. */
function pitchFirst(s: GameState, now: number) {
  const id = s.czarId!;
  const prompt = s.promptChoices![0];
  T.pitch(s, id, 0, s.hands[id].slice(0, prompt.pick).map((c) => c.id), now);
}

const score = (s: GameState, id: string) => E.getPlayer(s, id)!.score;

describe("Room Temperature scoring", () => {
  const room = ["a", "b", "c", "d", "e", "f"];

  it("pays round(3 × the share of the rest of the room that reacted as you predicted)", () => {
    // the plan's example: predict Laugh when 4 of the other 5 laughed → 2.4 → 2
    const reactions: Record<string, TempReaction> = { b: "laugh", c: "laugh", d: "laugh", e: "laugh", f: "groan", a: "gasp" };
    const { results, counts } = T.scoreRound(room, null, { a: "laugh" }, reactions);
    expect(results.find((r) => r.id === "a")!.points).toBe(2);
    expect(counts).toEqual({ laugh: 4, groan: 1, gasp: 1, silence: 0 });
  });

  it("never scores you on your own reaction", () => {
    // a predicts gasp and gasps; nobody else does
    const { results } = T.scoreRound(room, null, { a: "gasp" }, { a: "gasp" });
    expect(results.find((r) => r.id === "a")!.points).toBe(0);
  });

  it("doubles the spotlight's points", () => {
    const all: Record<string, TempReaction> = Object.fromEntries(room.map((id) => [id, "laugh"]));
    const { results } = T.scoreRound(room, "a", { a: "laugh", b: "laugh" }, all);
    expect(results.find((r) => r.id === "a")!.points).toBe(6);
    expect(results.find((r) => r.id === "b")!.points).toBe(3);
  });

  it("counts no tap as Silence, so a dead line can be read", () => {
    const { results, counts } = T.scoreRound(room, null, { a: "silence", b: "laugh" }, {});
    expect(counts.silence).toBe(6);
    const a = results.find((r) => r.id === "a")!;
    expect(a.points).toBe(3);
    expect(a.clean).toBe(true);
    expect(a.reacted).toBe("silence");
    expect(results.find((r) => r.id === "b")!.points).toBe(0);
  });

  it("gives nothing for no prediction", () => {
    const { results } = T.scoreRound(room, "a", {}, {});
    for (const r of results) {
      expect(r.points).toBe(0);
      expect(r.predicted).toBeNull();
      expect(r.clean).toBe(false);
    }
  });

  it("marks a clean read only when the whole rest of the room matched", () => {
    const { results } = T.scoreRound(["a", "b", "c"], null, { a: "groan", b: "groan" }, { a: "laugh", b: "groan", c: "groan" });
    expect(results.find((r) => r.id === "a")!.clean).toBe(true);
    expect(results.find((r) => r.id === "b")!.clean).toBe(false); // a laughed
  });
});

describe("Room Temperature rounds", () => {
  it("starts in the pitch with the spotlight holding three prompts", () => {
    const s = game();
    expect(s.phase).toBe("pitch");
    expect(s.settings.pointsToWin).toBe(TEMP_POINTS_TO_WIN);
    expect(s.promptChoices).toHaveLength(3);
    const v = E.toPublicView(s);
    expect(v.temperature?.spotlightId).toBe(s.czarId);
    expect(v.temperature?.line).toBeNull(); // nobody sees the line yet
    // only the spotlight is shown the prompts
    expect(v.promptChoices).toEqual([]);
    expect(T.tempMine(s, s.czarId!)?.choices).toHaveLength(3);
    expect(T.tempMine(s, s.players.find((p) => p.id !== s.czarId)!.id)?.choices).toBeUndefined();
  });

  it("only lets the spotlight pitch, with the right number of cards", () => {
    const s = game();
    const other = s.players.find((p) => p.id !== s.czarId)!.id;
    expect(() => T.pitch(s, other, 0, s.hands[other].slice(0, 1).map((c) => c.id), 2_000)).toThrow(/spotlight/);
    const pick = s.promptChoices![0].pick;
    const spot = s.czarId!;
    expect(() => T.pitch(s, spot, 0, s.hands[spot].slice(0, pick + 1).map((c) => c.id), 2_000)).toThrow(/exactly/);
  });

  it("plays a round: pitch, secret predictions, taps, then the Read pays out", () => {
    const s = game();
    const spot = s.czarId!;
    pitchFirst(s, 2_000);
    expect(s.phase).toBe("predict");
    let v = E.toPublicView(s);
    expect(v.temperature?.line?.cards.length).toBeGreaterThan(0); // everyone sees the line now

    const ids = s.players.map((p) => p.id);
    T.predict(s, ids[0], "laugh", 3_000);
    v = E.toPublicView(s);
    expect(v.temperature?.predicted).toEqual([ids[0]]);
    expect(JSON.stringify(v)).not.toContain('"laugh"'); // who, not what
    expect(T.tempMine(s, ids[0])).toEqual({ predicted: "laugh", reacted: null });

    T.predict(s, ids[1], "groan", 3_100);
    T.predict(s, ids[2], "laugh", 3_200); // the last one in moves things on
    expect(s.phase).toBe("react");

    for (const id of ids) T.tempReact(s, id, "laugh", 4_000);
    T.tempReact(s, ids[1], "groan", 4_500); // a tap can change
    expect(E.toPublicView(s).temperature?.counts).toBeNull(); // totals hidden until the Read

    E.tick(s, s.deadline! + T.REACT_GRACE_MS);
    expect(s.phase).toBe("read");
    v = E.toPublicView(s);
    expect(v.temperature?.counts).toEqual({ laugh: 2, groan: 1, gasp: 0, silence: 0 });
    // ids[0] predicted laugh: of the other two, one laughed (ids[2]) → round(1.5) = 2, doubled if spotlight
    const first = v.temperature!.results!.find((r) => r.id === ids[0])!;
    expect(first.points).toBe(ids[0] === spot ? 4 : 2);
    expect(score(s, ids[0])).toBe(first.points);

    // the Read ends and the spotlight moves on
    E.tick(s, s.deadline!);
    expect(s.phase).toBe("pitch");
    expect(s.czarId).not.toBe(spot);
    expect(s.round).toBe(2);
  });

  it("moves on without predictions when the clock runs out", () => {
    const s = game();
    pitchFirst(s, 2_000);
    E.tick(s, s.deadline!);
    expect(s.phase).toBe("react");
  });

  it("pitches for a spotlight who runs out of time", () => {
    const s = game();
    E.tick(s, s.deadline!);
    expect(s.phase).toBe("predict");
    expect(s.temp?.line).toBeTruthy();
  });

  it("counts taps that land within the grace after the timer", () => {
    const s = game();
    pitchFirst(s, 2_000);
    E.tick(s, s.deadline!);
    const id = s.players[0].id;
    T.tempReact(s, id, "gasp", s.deadline! + 200);
    E.tick(s, s.deadline! + 250);
    expect(s.phase).toBe("react");
    E.tick(s, s.deadline! + T.REACT_GRACE_MS);
    expect(s.temp!.results!.find((r) => r.id === id)!.reacted).toBe("gasp");
    expect(() => T.tempReact(s, id, "laugh", s.deadline! + 1_000)).toThrow();
  });

  it("pays a Card Point for a clean read of the whole room", () => {
    const s = game();
    pitchFirst(s, 2_000);
    const [a, b, c] = s.players.map((p) => p.id);
    T.predict(s, a, "gasp", 3_000);
    E.tick(s, s.deadline!);
    T.tempReact(s, b, "gasp", 4_000);
    T.tempReact(s, c, "gasp", 4_000);
    E.tick(s, s.deadline! + T.REACT_GRACE_MS);
    expect(E.getPlayer(s, a)!.cardPoints).toBe(1);
    expect(s.lastAward?.reason).toBe("read");
  });

  it("keeps the audience's taps apart: shown at the Read, never scored", () => {
    const s = game();
    pitchFirst(s, 2_000);
    E.tick(s, s.deadline!);
    T.crowdReact(s, "watcher-1", "gasp");
    T.crowdReact(s, "watcher-2", "gasp");
    expect(() => T.crowdReact(s, s.players[0].id, "gasp")).toThrow(/seat/);
    E.tick(s, s.deadline! + T.REACT_GRACE_MS);
    const v = E.toPublicView(s).temperature!;
    expect(v.crowdCounts?.gasp).toBe(2);
    expect(v.counts?.gasp).toBe(0);
  });

  it("turns away moves at the wrong time", () => {
    const s = game();
    expect(() => T.predict(s, s.players[0].id, "laugh", 2_000)).toThrow(/predict/);
    expect(() => T.tempReact(s, s.players[0].id, "laugh", 2_000)).toThrow(/react/);
    pitchFirst(s, 2_000);
    expect(() => T.predict(s, s.players[0].id, "shrug" as TempReaction, 2_500)).toThrow(/reaction/);
  });
});

describe("Room Temperature games", () => {
  it("plays a whole game with bots to a single winner", () => {
    const s = game({ humans: ["me"], bots: 4 });
    let now = 1_000;
    for (let i = 0; i < 5_000 && s.phase !== "gameOver"; i++) {
      now += 500;
      E.tick(s, now);
    }
    expect(s.phase).toBe("gameOver");
    const winner = E.getPlayer(s, s.gameWinnerId!)!;
    expect(winner.score).toBeGreaterThanOrEqual(TEMP_POINTS_TO_WIN);
    expect(s.players.filter((p) => p.score === winner.score)).toHaveLength(1);
    expect(s.round).toBeGreaterThan(1);
  });

  it("goes to sudden death when the top is tied at the target", () => {
    const s = game({ points: 5 });
    const [a, b] = s.players;
    pitchFirst(s, 2_000);
    E.tick(s, s.deadline!);
    E.tick(s, s.deadline! + T.REACT_GRACE_MS); // the Read, nobody predicted
    a.score = 6;
    b.score = 6;
    E.tick(s, s.deadline!);
    expect(s.phase).toBe("pitch"); // tied: another round
    pitchFirst(s, s.deadline! - 1_000);
    E.tick(s, s.deadline!);
    E.tick(s, s.deadline! + T.REACT_GRACE_MS);
    a.score = 7;
    E.tick(s, s.deadline!);
    expect(s.phase).toBe("gameOver");
    expect(s.gameWinnerId).toBe(a.id);
  });

  it("gives the spotlight to the next player when the spotlight leaves during the pitch", () => {
    const s = game({ humans: ["me", "you", "them", "us"] });
    const spot = s.czarId!;
    const seat = s.players.findIndex((p) => p.id === spot);
    const next = s.players[(seat + 1) % s.players.length].id;
    E.removePlayer(s, spot, 2_000);
    expect(s.phase).toBe("pitch");
    expect(s.czarId).toBe(next);
    expect(s.promptChoices).toHaveLength(3);
  });

  it("goes back to the lobby when fewer than three are left", () => {
    const s = game();
    E.removePlayer(s, s.players.find((p) => p.id !== s.czarId)!.id, 2_000);
    expect(s.phase).toBe("lobby");
    expect(s.temp).toBeUndefined();
  });

  it("moves on to the React when the last one still predicting leaves", () => {
    const s = game({ humans: ["me", "you", "them", "us"] });
    pitchFirst(s, 2_000);
    const [a, b, c, d] = s.players.map((p) => p.id);
    T.predict(s, a, "laugh", 3_000);
    T.predict(s, b, "laugh", 3_000);
    T.predict(s, c, "laugh", 3_000);
    E.removePlayer(s, d, 3_500);
    expect(s.phase).toBe("react");
  });

  it("keeps the mode when the host changes settings", () => {
    const s = E.createGame("me", { mode: "temperature" });
    E.addPlayer(s, human("me"));
    E.updateSettings(s, "me", { mode: "classic", pointsToWin: 15 });
    expect(s.settings.mode).toBe("temperature");
    expect(s.settings.pointsToWin).toBe(15);
  });

  it("leaves classic rooms as they were", () => {
    const s = E.createGame("me", { smartBots: false });
    E.addPlayer(s, human("me"));
    for (let i = 0; i < 2; i++) E.addPlayer(s, E.makeBot(s));
    E.startGame(s, "me", PACKS, 0);
    expect(s.settings.mode).toBeUndefined();
    expect(s.settings.pointsToWin).toBe(7);
    expect(["choosing", "submitting"]).toContain(s.phase);
    expect(E.toPublicView(s).temperature).toBeUndefined();
  });
});

describe("Room Temperature: seats", () => {
  it("fills empty seats with bots on start", () => {
    const s = game({ humans: ["solo"] });
    expect(s.players.length).toBe(3);
    expect(s.players.filter((p) => p.isBot).length).toBe(2);
    expect(s.phase).toBe("pitch");
  });
  it("leaves classic's minimum alone", () => {
    const s = E.createGame("solo", { smartBots: false });
    E.addPlayer(s, human("solo"));
    expect(() => E.startGame(s, "solo", PACKS, 1_000)).toThrow(/at least 3/);
  });
});

describe("Room Temperature: ending early", () => {
  it("ends from any phase with nobody winning", () => {
    const s = E.createGame("me", { mode: "temperature", smartBots: false });
    E.addPlayer(s, { id: "me", name: "Me", isBot: false, avatar: 0, photo: null, cardPoints: 0 });
    E.startGame(s, "me", [base as PackData], 1_000);
    expect(s.phase).toBe("pitch");
    E.endEarly(s, "me", 2_000);
    expect(s.phase).toBe("gameOver");
    expect(s.gameWinnerId).toBeNull();
    E.tick(s, 600_000);
    expect(s.phase).toBe("gameOver");
  });
});
