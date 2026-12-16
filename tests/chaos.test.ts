import { afterEach, describe, expect, it, vi } from "vitest";
import * as E from "../shared/engine";
import * as X from "../shared/chaos";
import base from "../shared/packs/base.json";
import type { GameSettings, GameState, PackData, PublicView } from "../shared/types";

const PACKS = [base as PackData];
const IDS = ["a", "b", "c", "d"];

function game(opts: { settings?: Partial<GameSettings>; humans?: number; bots?: number; points?: number } = {}) {
  const s = E.createGame("a", { submitSeconds: 0, judgeSeconds: 0, smartBots: false, pointsToWin: 50, choosePrompt: true, chaos: "lots", ...opts.settings });
  for (const id of IDS.slice(0, opts.humans ?? 4)) E.addPlayer(s, { id, name: id.toUpperCase(), isBot: false, avatar: 0, cardPoints: opts.points ?? 0 }, 0);
  for (let i = 0; i < (opts.bots ?? 0); i++) E.addPlayer(s, E.makeBot(s), 0);
  E.startGame(s, "a", PACKS, 1_000);
  if (s.chaos) {
    for (const [id, offer] of Object.entries(s.chaos.draft)) X.draftPerk(s, id, offer[0]);
    for (const id of Object.keys(s.chaos.held)) s.chaos.held[id] = [];
  }
  return s;
}

const C = (s: GameState) => s.chaos!;
const czar = (s: GameState) => s.czarId!;
const players = (s: GameState) => s.players.filter((p) => p.id !== s.czarId).map((p) => p.id);
const score = (s: GameState, id: string) => E.getPlayer(s, id)!.score;
const play = (s: GameState, id: string, now = 2_000) => E.submit(s, id, s.hands[id].slice(0, s.prompt!.pick).map((c) => c.id), now);

/** Round 1 with this event, prompt picked, cards ready to play. */
function round(s: GameState, event: X.ChaosEventId | null = null, now = 2_000) {
  C(s).event = event;
  if (s.phase === "choosing") E.choosePrompt(s, czar(s), s.promptChoices!.findIndex((p) => p.pick === 1) === -1 ? 0 : s.promptChoices!.findIndex((p) => p.pick === 1), now);
  if (s.prompt!.pick !== 1) s.prompt = { ...s.prompt!, pick: 1 };
  return s;
}

function playAll(s: GameState, except: string[] = [], now = 2_000) {
  for (const id of players(s)) if (!except.includes(id) && !s.submissions[id]) play(s, id, now);
}

const pileIndex = (s: GameState, id: string) => s.revealOrder.indexOf(id);

afterEach(() => vi.restoreAllMocks());

describe("setting", () => {
  it("is off by default, and only some or lots turn it on", () => {
    const s = E.createGame("a");
    expect(s.settings.chaos).toBeUndefined();
    E.addPlayer(s, { id: "a", name: "A", isBot: false, avatar: 0 });
    E.updateSettings(s, "a", { chaos: "lots" });
    expect(s.settings.chaos).toBe("lots");
    E.updateSettings(s, "a", { chaos: "off" as never });
    expect("chaos" in s.settings).toBe(false);
    expect("chaos" in E.createGame("a", { chaos: "nope" as never }).settings).toBe(false);
    expect("chaos" in E.createGame("a", { chaos: "lots", mode: "temperature" }).settings).toBe(false);
  });

  it("leaves classic rooms without any chaos state or view", () => {
    const s = game({ settings: { chaos: undefined } });
    expect(s.chaos).toBeUndefined();
    const v = E.toPublicView(s);
    expect(v.chaos).toBeUndefined();
    expect(() => X.usePerk(s, "b", "double")).toThrow(/off/);
  });

  it("plays the same game with chaos off as without the setting", () => {
    const run = (chaos?: string) => {
      let x = 7;
      vi.spyOn(Math, "random").mockImplementation(() => (x = (x * 1103515245 + 12345) % 2147483648) / 2147483648);
      const s = E.createGame("a", { submitSeconds: 30, judgeSeconds: 30, smartBots: false, pointsToWin: 4, ...(chaos ? { chaos: chaos as never } : {}) });
      E.addPlayer(s, { id: "a", name: "A", isBot: false, avatar: 0 }, 0);
      for (let i = 0; i < 4; i++) E.addPlayer(s, { id: `b${i}`, name: `B${i}`, isBot: true, avatar: i }, 0);
      E.startGame(s, "a", PACKS, 0);
      const views: PublicView[] = [];
      for (let now = 0; now < 2_000_000 && s.phase !== "gameOver"; now += 700) {
        E.tick(s, now);
        views.push(E.toPublicView(s));
      }
      vi.restoreAllMocks();
      return JSON.stringify(views);
    };
    const plain = run();
    expect(plain).not.toContain("chaos");
    expect(run("off")).toBe(plain);
  });
});

describe("draft", () => {
  it("offers people 3 different perks and gives bots one straight away", () => {
    const s = E.createGame("a", { chaos: "some", smartBots: false });
    E.addPlayer(s, { id: "a", name: "A", isBot: false, avatar: 0 });
    for (let i = 0; i < 3; i++) E.addPlayer(s, E.makeBot(s));
    E.startGame(s, "a", PACKS);
    const offer = C(s).draft.a;
    expect(new Set(offer).size).toBe(3);
    expect(offer).not.toContain("puppet"); // Lots only
    for (const b of s.players.filter((p) => p.isBot)) expect(C(s).held[b.id]).toHaveLength(1);
    expect(E.toPublicView(s).chaos!.drafting).toEqual(["a"]);
    expect(() => X.draftPerk(s, "a", (["pickpocket", "double", "veto", "peek", "bribe", "object", "armour"] as const).find((p) => !offer.includes(p))!)).toThrow();
    X.draftPerk(s, "a", offer[1]);
    expect(C(s).held.a).toEqual([offer[1]]);
    expect(() => X.draftPerk(s, "a", offer[0])).toThrow();
  });

  it("picks for anyone who hasn't by the second round", () => {
    const s = E.createGame("a", { chaos: "lots", smartBots: false, choosePrompt: false });
    for (const id of IDS.slice(0, 3)) E.addPlayer(s, { id, name: id, isBot: false, avatar: 0 });
    E.startGame(s, "a", PACKS, 0);
    playAll(s);
    E.judge(s, czar(s), 0, 3_000);
    E.tick(s, 60_000);
    expect(s.round).toBe(2);
    for (const id of IDS.slice(0, 3)) expect(C(s).held[id]).toHaveLength(1);
    expect(C(s).draft).toEqual({});
  });
});

describe("scoring", () => {
  it("is +1 in classic", () => {
    const s = game({ settings: { chaos: undefined } });
    E.choosePrompt(s, czar(s), 0);
    playAll(s);
    const w = E.ownerOf(s.revealOrder[0]);
    E.judge(s, czar(s), 0);
    expect(score(s, w)).toBe(1);
  });

  it("doubles on Double Points, and Double or Nothing doubles again", () => {
    const s = round(game(), "doublePoints");
    const [p1, p2, p3] = players(s);
    C(s).held[p1] = ["double"];
    C(s).held[p2] = ["double"];
    X.usePerk(s, p1, "double");
    X.usePerk(s, p2, "double");
    playAll(s);
    expect(E.toPublicView(s).submissions[pileIndex(s, p1)].chaos?.chip).toBe(true);
    E.judge(s, czar(s), pileIndex(s, p1));
    expect(score(s, p1)).toBe(4);
    expect(score(s, p2)).toBe(0); // never below 0
    expect(score(s, p3)).toBe(0);
    const v = E.toPublicView(s);
    expect(v.submissions[pileIndex(s, p1)].chaos?.points).toBe(4);
    expect(v.submissions[pileIndex(s, p2)].chaos?.points).toBe(-1);
  });

  it("takes a point off a losing Double or Nothing", () => {
    const s = round(game());
    const [p1, p2] = players(s);
    E.getPlayer(s, p1)!.score = 3;
    C(s).held[p1] = ["double"];
    X.usePerk(s, p1, "double");
    playAll(s);
    E.judge(s, czar(s), pileIndex(s, p2));
    expect(score(s, p1)).toBe(2);
    expect(score(s, p2)).toBe(1);
  });

  it("gives a perk for two wins in a row on Lots only", () => {
    for (const level of ["lots", "some"] as const) {
      const s = game({ settings: { chaos: level, choosePrompt: false } });
      const w = players(s)[0];
      C(s).streaks[w] = 1;
      playAll(s);
      E.judge(s, czar(s), pileIndex(s, w));
      expect(C(s).held[w]).toHaveLength(level === "lots" ? 1 : 0);
    }
  });

  it("never holds more than two", () => {
    const s = game({ settings: { choosePrompt: false } });
    const w = players(s)[0];
    C(s).held[w] = ["veto", "peek"];
    C(s).streaks[w] = 1;
    playAll(s);
    E.judge(s, czar(s), pileIndex(s, w));
    expect(C(s).held[w]).toEqual(["veto", "peek"]);
  });

  it("gives last place a perk once everyone has judged (Lots)", () => {
    const s = game({ settings: { choosePrompt: false } });
    let now = 2_000;
    for (let r = 0; r < 4; r++) {
      C(s).event = null; // keep this about the catch-up
      const w = players(s).find((id) => id !== "d") ?? players(s)[0];
      playAll(s, [], now);
      E.judge(s, czar(s), pileIndex(s, w), now);
      E.tick(s, (now += 60_000));
    }
    expect(C(s).catchUp).toBe(true);
    expect(score(s, "d")).toBe(0);
    expect(C(s).held.d.length).toBeGreaterThanOrEqual(1);
  });
});

describe("perks", () => {
  it("can only be used once, while holding them", () => {
    const s = round(game());
    const p = players(s)[0];
    expect(() => X.usePerk(s, p, "double")).toThrow(/don't have/);
    C(s).held[p] = ["double", "double"];
    X.usePerk(s, p, "double");
    expect(() => X.usePerk(s, p, "double")).toThrow();
    expect(() => X.usePerk(s, czar(s), "double")).toThrow();
  });

  it("Veto: cards go back and the judge picks from 2 new prompts within 10 s", () => {
    const s = round(game({ settings: { submitSeconds: 60 } }), null, 2_000);
    const [p1, p2] = players(s);
    C(s).held[p1] = ["veto"];
    play(s, p2);
    const hand = s.hands[p2].length;
    X.usePerk(s, p1, "veto", {}, 5_000);
    expect(s.phase).toBe("choosing");
    expect(s.promptChoices).toHaveLength(2);
    expect(s.deadline).toBe(15_000);
    expect(s.submissions).toEqual({});
    expect(s.hands[p2].length).toBe(hand + 1);
    expect(E.toPublicView(s).chaos!.vetoBy).toBe(p1);
    C(s).held[players(s)[2]] = ["veto"];
    E.choosePrompt(s, czar(s), 0, 6_000);
    expect(() => X.usePerk(s, players(s)[2], "veto")).toThrow(/already/);
    s.prompt = { ...s.prompt!, pick: 1 };
    playAll(s);
    const v = E.toPublicView(s);
    expect(v.submissions[pileIndex(s, p1)].chaos?.grudge).toBe(p1);
  });

  it("Peek: shows one played answer to the peeker only, and tells its owner", () => {
    const s = round(game());
    const [p1, p2] = players(s);
    C(s).held[p1] = ["peek"];
    expect(() => X.usePerk(s, p1, "peek")).toThrow(/Nothing/);
    play(s, p2);
    const text = s.submissions[p2][0].text;
    X.usePerk(s, p1, "peek");
    expect(X.chaosMine(s, p1)!.peek![0].text).toBe(text);
    expect(X.chaosMine(s, p2)!.peeked).toBe(true);
    expect(X.chaosMine(s, players(s)[2])!.peek).toBeNull();
    expect(JSON.stringify(E.toPublicView(s))).not.toContain(text);
  });

  it("Pickpocket: swaps a card unseen, stamps it at the reveal and pays royalties if it wins", () => {
    const s = round(game());
    const [thief, victim] = players(s);
    C(s).held[thief] = ["pickpocket"];
    play(s, victim);
    const original = s.submissions[victim][0];
    const given = s.hands[thief][0];
    X.usePerk(s, thief, "pickpocket", { card: given.id });
    expect(s.hands[thief].some((c) => c.id === original.id)).toBe(true);
    expect(s.submissions[victim][0].id).toBe(given.id);
    expect(X.playedFor(s, victim, E.playedBy(s, victim))[0].id).toBe(original.id);
    const pv = JSON.stringify(E.toPublicView(s));
    expect(pv).not.toContain(original.text);
    expect(pv).not.toContain(given.text);
    E.submit(s, thief, [original.id], 2_000);
    playAll(s);
    const before = E.getPlayer(s, victim)!.cardPoints ?? 0;
    E.judge(s, czar(s), pileIndex(s, thief));
    expect(E.getPlayer(s, victim)!.cardPoints).toBe(before + X.ROYALTIES);
    expect(E.toPublicView(s).submissions[pileIndex(s, thief)].chaos?.stolenFrom).toBe(victim);
  });

  it("Plot Armour blocks Pickpocket and breaks", () => {
    const s = round(game());
    const [thief, victim] = players(s);
    C(s).held[thief] = ["pickpocket"];
    C(s).held[victim] = ["armour"];
    expect(() => X.usePerk(s, victim, "armour")).toThrow();
    expect(E.toPublicView(s).chaos!.armour).toEqual([victim]);
    play(s, victim);
    const pile = s.submissions[victim][0].id;
    X.usePerk(s, thief, "pickpocket");
    expect(s.submissions[victim][0].id).toBe(pile);
    expect(C(s).held[victim]).toEqual([]);
    expect(C(s).held[thief]).toEqual([]);
    expect(C(s).feed.at(-1)).toMatchObject({ kind: "blocked", playerId: victim });
  });

  it("Puppet Master: picks the target's card from 3, privately, once per target per game", () => {
    const s = round(game());
    const [boss, target] = players(s);
    C(s).held[boss] = ["puppet", "puppet"];
    X.usePerk(s, boss, "puppet", { target });
    const mine = X.chaosMine(s, boss)!.puppet!;
    expect(mine.cards).toHaveLength(3);
    expect(X.chaosMine(s, target)!.puppetedBy).toBe(boss);
    expect(() => play(s, target)).toThrow(/strings/);
    const pv = JSON.stringify(E.toPublicView(s));
    for (const c of mine.cards) expect(pv).not.toContain(c.text);
    X.pullStrings(s, boss, mine.cards[1].id);
    expect(s.submissions[target][0].id).toBe(mine.cards[1].id);
    expect(() => X.usePerk(s, boss, "puppet", { target })).toThrow();
    playAll(s);
    E.judge(s, czar(s), pileIndex(s, target));
    expect(score(s, target)).toBe(1);
    expect(E.toPublicView(s).submissions[pileIndex(s, target)].chaos?.puppetBy).toBe(boss);
  });

  it("Puppet Master is Lots only and Plot Armour blocks it", () => {
    const some = E.createGame("a", { chaos: "some" });
    E.addPlayer(some, { id: "a", name: "A", isBot: false, avatar: 0 });
    E.addPlayer(some, E.makeBot(some));
    E.addPlayer(some, E.makeBot(some));
    for (let i = 0; i < 30; i++) {
      E.startGame(some, "a", PACKS);
      expect(C(some).draft.a).not.toContain("puppet");
      E.endEarly(some, "a");
    }
    const s = round(game());
    const [boss, target] = players(s);
    C(s).held[boss] = ["puppet"];
    C(s).held[target] = ["armour"];
    X.usePerk(s, boss, "puppet", { target });
    expect(X.chaosMine(s, boss)!.puppet).toBeNull();
    play(s, target);
  });

  it("Puppet Master picks at random when time runs out", () => {
    const s = round(game({ settings: { submitSeconds: 60 } }), null, 2_000);
    const [boss, target] = players(s);
    C(s).held[boss] = ["puppet"];
    X.usePerk(s, boss, "puppet", { target }, 3_000);
    const cards = X.chaosMine(s, boss)!.puppet!.cards.map((c) => c.id);
    E.tick(s, 3_000 + X.PUPPET_SECONDS * 1000);
    expect(cards).toContain(s.submissions[target][0].id);
  });

  it("Bribe: escrowed, refunded if it loses, kept by the judge if a vote says fair", () => {
    const s = round(game({ points: 10 }));
    const [p1, p2] = players(s);
    C(s).held[p1] = ["bribe"];
    C(s).held[p2] = ["bribe"];
    expect(() => X.usePerk(s, p1, "bribe", { amount: 4 })).toThrow();
    X.usePerk(s, p1, "bribe", { amount: 3 });
    X.usePerk(s, p2, "bribe", { amount: 2 });
    expect(E.getPlayer(s, p1)!.cardPoints).toBe(7);
    playAll(s);
    expect(E.toPublicView(s).submissions[pileIndex(s, p1)].chaos?.bribe).toBe(3);
    const judge = czar(s);
    const judgePts = E.getPlayer(s, judge)!.cardPoints!;
    E.judge(s, judge, pileIndex(s, p1), 3_000);
    expect(E.getPlayer(s, p2)!.cardPoints).toBeGreaterThanOrEqual(10); // refunded (plus any favourites)
    expect(s.phase).toBe("vote");
    expect(C(s).vote!.kind).toBe("corrupt");
    expect(s.deadline! - 3_000).toBeGreaterThanOrEqual(6_000);
    E.tick(s, 3_000 + 6_000);
    expect(s.phase).toBe("reveal");
    expect(score(s, p1)).toBe(1); // a tie (no votes) keeps the judge's pick
    expect(E.getPlayer(s, judge)!.cardPoints).toBeGreaterThanOrEqual(judgePts + 3);
  });

  it("Bribe: a Corrupt majority takes the point back", () => {
    const s = round(game({ points: 10 }));
    const [p1, p2, p3] = players(s);
    C(s).held[p1] = ["bribe"];
    X.usePerk(s, p1, "bribe", { amount: 1 });
    playAll(s);
    E.judge(s, czar(s), pileIndex(s, p1), 3_000);
    expect(() => X.chaosVote(s, p1, 0)).toThrow(); // the briber has no say
    X.chaosVote(s, p2, 0);
    X.chaosVote(s, p3, 0);
    E.tick(s, 3_100); // everyone's in and no audience: closes early
    expect(s.phase).toBe("reveal");
    expect(score(s, p1)).toBe(0);
    expect(E.toPublicView(s).chaos!.verdict).toMatchObject({ kind: "corrupt", flipped: true });
  });

  it("I Object!: an 8 s appeal; winning flips the point, losing costs one", () => {
    for (const win of [true, false]) {
      const s = round(game());
      const [winner, loser, voter] = players(s);
      E.getPlayer(s, loser)!.score = 2;
      C(s).held[loser] = ["object"];
      playAll(s);
      expect(() => X.usePerk(s, loser, "object")).toThrow();
      E.judge(s, czar(s), pileIndex(s, winner), 3_000);
      expect(() => X.usePerk(s, winner, "object")).toThrow();
      X.usePerk(s, loser, "object", {}, 4_000);
      expect(s.phase).toBe("vote");
      expect(s.deadline).toBe(4_000 + X.VOTE_SECONDS.appeal * 1000);
      expect(C(s).vote!.voters).toEqual([voter]);
      expect(E.toPublicView(s).submissions.every((x) => x.playerId)).toBe(true);
      if (win) X.chaosVote(s, voter, 1);
      E.tick(s, 4_000 + 8_000);
      expect(s.phase).toBe("reveal");
      expect(score(s, winner)).toBe(win ? 0 : 1);
      expect(score(s, loser)).toBe(win ? 3 : 1);
      expect(s.roundWinnerId).toBe(win ? loser : winner);
      expect(() => X.usePerk(s, loser, "object")).toThrow();
    }
  });

  it("Lots: buy a perk for Card Points", () => {
    const s = round(game({ points: 12 }));
    const p = players(s)[0];
    X.buyPerk(s, p);
    expect(C(s).held[p]).toHaveLength(1);
    expect(E.getPlayer(s, p)!.cardPoints).toBe(12 - X.PERK_COST);
    X.buyPerk(s, p);
    expect(() => X.buyPerk(s, p)).toThrow(/2 perks/);
    const some = round(game({ points: 12, settings: { chaos: "some" } }));
    expect(() => X.buyPerk(some, players(some)[0])).toThrow(/Lots/);
  });

  it("takes requests from the perk action", () => {
    const s = round(game());
    const p = players(s)[0];
    C(s).held[p] = ["double"];
    X.applyPerk(s, p, { use: "double" });
    expect(C(s).stakes).toEqual([p]);
    expect(() => X.applyPerk(s, p, { nope: 1 } as never)).toThrow();
  });
});

describe("events", () => {
  function rounds(level: "some" | "lots", n: number, settings: Partial<GameSettings> = {}) {
    const s = game({ settings: { chaos: level, choosePrompt: false, ...settings } });
    const fired: (string | null)[] = [];
    for (let r = 0; r < n; r++) {
      s.round = r + 1;
      s.prompt = null;
      X.chaosRoundStart(s, 0);
      fired.push(C(s).event);
    }
    return fired;
  }

  it("never fires before round 3 or twice in a row", () => {
    const fired = rounds("lots", 4000);
    expect(fired[0]).toBeNull();
    expect(fired[1]).toBeNull();
    for (let i = 1; i < fired.length; i++) expect(fired[i] && fired[i - 1]).toBeFalsy();
  });

  it("fires about every 4th round on Some and every other on Lots", () => {
    const rate = (f: (string | null)[]) => f.filter(Boolean).length / f.length;
    expect(rate(rounds("some", 4000))).toBeGreaterThan(0.21);
    expect(rate(rounds("some", 4000))).toBeLessThan(0.29);
    expect(rate(rounds("lots", 4000))).toBeGreaterThan(0.43);
    expect(rate(rounds("lots", 4000))).toBeLessThan(0.51);
  });

  it("only fires events the room can have", () => {
    const s = game({ settings: { chaos: "some", submitSeconds: 0 }, humans: 3 });
    expect(X.eligibleEvents(s).sort()).toEqual(["blackout", "doublePoints", "rollover"]);
    s.settings.submitSeconds = 30;
    s.audienceCount = 3;
    E.addPlayer(s, E.makeBot(s));
    s.players.forEach((p) => (p.waiting = false));
    s.players[0].score = 2;
    expect(X.eligibleEvents(s)).toContain("hotPotato");
    expect(X.eligibleEvents(s)).toContain("overrule");
    expect(X.eligibleEvents(s)).toContain("mutiny");
    expect(X.eligibleEvents(s)).not.toContain("bankrupt"); // Lots only
    s.settings.chaos = "lots";
    expect(X.eligibleEvents(s)).toContain("bankrupt");
    s.audienceCount = 2;
    expect(X.eligibleEvents(s)).not.toContain("overrule");
  });

  it("adds the title card's 3 s to the choosing clock", () => {
    const s = game({ settings: { judgeSeconds: 30 } });
    vi.spyOn(Math, "random").mockReturnValue(0);
    s.round = 5;
    C(s).lastEventRound = 0;
    playAll(round(s));
    E.judge(s, czar(s), 0, 10_000);
    E.tick(s, 100_000);
    expect(C(s).event).toBe("doublePoints");
    expect(s.deadline).toBe(100_000 + 25_000 + X.FLIP_MS);
  });

  it("Hot Potato: 15 s to play, and the last card scores nothing", () => {
    const s = game({ settings: { submitSeconds: 60 } });
    C(s).event = "hotPotato";
    E.choosePrompt(s, czar(s), 0, 2_000);
    expect(s.deadline).toBe(2_000 + 15_000);
    s.prompt = { ...s.prompt!, pick: 1 };
    const order = players(s);
    for (const id of order) play(s, id);
    const last = order.at(-1)!;
    E.judge(s, czar(s), pileIndex(s, last));
    expect(score(s, last)).toBe(0);
    expect(E.toPublicView(s).submissions[pileIndex(s, last)].chaos?.burnt).toBe(true);
    expect(X.musicCue({ ...E.toPublicView(s), phase: "submitting" })).toBe("hot_potato");
  });

  it("Blackout: hands go face down and cards are played by position", () => {
    const s = round(game(), "blackout");
    const p = players(s)[0];
    const real = s.hands[p][2];
    const shown = X.handFor(s, p);
    expect(shown.every((c) => c.text === "" && c.id.startsWith("blind:"))).toBe(true);
    expect(JSON.stringify(shown)).not.toContain(real.text);
    expect(X.chaosMine(s, p)!.blind).toBe(true);
    E.submit(s, p, ["blind:2"]);
    expect(s.submissions[p][0].id).toBe(real.id);
    expect(X.playedFor(s, p, E.playedBy(s, p))[0].text).toBe("");
    playAll(s);
    expect(X.handFor(s, p)[0].text).not.toBe("");
  });

  it("Bankrupt: the leader pays a point into the pot and the winner takes it; Plot Armour blocks it", () => {
    for (const armour of [false, true]) {
      const s = game({ settings: { choosePrompt: false } });
      const leader = s.players[0];
      leader.score = 4;
      if (armour) C(s).held[leader.id] = ["armour"];
      s.round = 5;
      s.prompt = null;
      const options = X.eligibleEvents(s);
      const rolls = [0, (options.indexOf("bankrupt") + 0.5) / options.length];
      vi.spyOn(Math, "random").mockImplementation(() => rolls.shift() ?? 0);
      X.chaosRoundStart(s, 0);
      vi.restoreAllMocks();
      expect(C(s).event).toBe("bankrupt");
      expect(leader.score).toBe(armour ? 4 : 3);
      expect(C(s).pot).toBe(armour ? 0 : 1);
      expect(C(s).held[leader.id]).toEqual([]);
    }
  });

  it("Rollover: the point only counts with the most favourites, otherwise it rolls into the pot", () => {
    const s = round(game({ settings: { choosePrompt: false } }), "rollover");
    const [p1, p2, p3] = players(s);
    playAll(s);
    s.favourites = { [p3]: { author: p2, paid: false } };
    E.judge(s, czar(s), pileIndex(s, p1), 3_000);
    expect(score(s, p1)).toBe(0);
    expect(C(s).pot).toBe(1);
    E.tick(s, 60_000);
    C(s).event = null;
    playAll(s);
    const w = players(s)[0];
    E.judge(s, czar(s), pileIndex(s, w), 70_000);
    expect(score(s, w)).toBe(2);
    expect(C(s).pot).toBe(0);
  });

  it("Mutiny: no judge, everyone plays and votes, never for themselves", () => {
    const s = round(game(), "mutiny");
    const all = s.players.map((p) => p.id);
    for (const id of all) play(s, id);
    expect(s.phase).toBe("vote");
    expect(C(s).vote!.kind).toBe("mutiny");
    expect(s.deadline! - 2_000).toBeGreaterThanOrEqual(6_000);
    const own = (id: string) => C(s).vote!.options.indexOf(id);
    expect(() => X.chaosVote(s, "a", own("a"))).toThrow(/own/);
    expect(() => X.chaosCrowdVote(s, "aud", 0)).toThrow();
    const target = all[1];
    for (const id of all) X.chaosVote(s, id, id === target ? own(all[2]) : own(target));
    E.tick(s, 2_500);
    expect(s.phase).toBe("reveal");
    expect(s.roundWinnerId).toBe(target);
    expect(score(s, target)).toBe(1);
  });

  it("Audience Overrule: ⅔ of the audience flips the point; less keeps the judge's pick", () => {
    for (const flip of [true, false]) {
      const s = round(game(), "overrule");
      s.audienceCount = 3;
      const [p1, p2] = players(s);
      playAll(s);
      E.judge(s, czar(s), pileIndex(s, p1), 3_000);
      expect(s.phase).toBe("vote");
      expect(C(s).vote!.voters).toEqual([]);
      expect(() => X.chaosVote(s, p2, 0)).toThrow();
      X.chaosCrowdVote(s, "x", pileIndex(s, p2));
      X.chaosCrowdVote(s, "y", pileIndex(s, p2));
      X.chaosCrowdVote(s, "z", flip ? pileIndex(s, p2) : pileIndex(s, p1));
      if (!flip) X.chaosCrowdVote(s, "w", pileIndex(s, p1));
      E.tick(s, 8_000);
      expect(E.tick(s, 9_100)).toBe(true);
      expect(s.phase).toBe("reveal");
      expect(s.roundWinnerId).toBe(flip ? p2 : p1);
      expect(score(s, p2)).toBe(flip ? 1 : 0);
    }
  });

  it("Overrule is off without an audience, and other votes fall back to the players and bots", () => {
    const s = game({ humans: 2, bots: 3, settings: { submitSeconds: 30 } });
    expect(X.eligibleEvents(s)).not.toContain("overrule");
    round(s);
    const briber = players(s).find((id) => !E.getPlayer(s, id)!.isBot)!;
    E.getPlayer(s, briber)!.cardPoints = 5;
    C(s).held[briber] = ["bribe"];
    X.usePerk(s, briber, "bribe", { amount: 1 }, 2_000);
    play(s, briber);
    for (let t = 2_000; s.phase === "submitting"; t += 1000) E.tick(s, t);
    if (s.phase === "judging") E.judge(s, czar(s), pileIndex(s, briber), 40_000);
    expect(s.phase).toBe("vote");
    const bots = C(s).vote!.voters.filter((id) => E.getPlayer(s, id)!.isBot);
    expect(bots.length).toBeGreaterThan(0);
    for (let t = 40_000; s.phase === "vote" && t < 60_000; t += 500) E.tick(s, t);
    expect(s.phase).toBe("reveal");
    expect(C(s).verdict!.counts.reduce((a, b) => a + b, 0)).toBeGreaterThan(0);
  });
});

describe("sudden death", () => {
  it("starts when 2+ players begin a round on match point; only they play, no perks, and the winner takes the game", () => {
    const s = game({ settings: { choosePrompt: false, pointsToWin: 5 } });
    playAll(s);
    const [p1, p2] = players(s);
    E.getPlayer(s, p1)!.score = 4;
    E.getPlayer(s, p2)!.score = 3;
    const w = players(s).find((id) => id !== p1 && id !== p2)!;
    E.judge(s, czar(s), pileIndex(s, p2), 3_000);
    E.tick(s, 60_000);
    expect(C(s).suddenDeath!.sort()).toEqual([p1, p2].sort());
    expect(C(s).event).toBe("suddenDeath");
    expect([p1, p2]).not.toContain(czar(s));
    expect(X.musicCue(E.toPublicView(s))).toBe("sudden_death");
    const benched = s.players.find((p) => ![p1, p2, czar(s)].includes(p.id))!.id;
    expect(() => play(s, benched)).toThrow(/match point/);
    C(s).held[p1] = ["double"];
    expect(() => X.usePerk(s, p1, "double")).toThrow(/Sudden Death/);
    play(s, p1);
    play(s, p2);
    expect(s.phase).toBe("judging");
    E.judge(s, czar(s), pileIndex(s, p2), 61_000);
    E.tick(s, 200_000);
    expect(s.phase).toBe("gameOver");
    expect(s.gameWinnerId).toBe(p2);
    void w;
  });

  it("starts when the deck runs out on a tie", () => {
    const s = game({ settings: { choosePrompt: false } });
    s.promptDeck = [];
    playAll(s);
    const [p1, p2] = players(s);
    E.getPlayer(s, p1)!.score = 2;
    E.getPlayer(s, p2)!.score = 1;
    C(s).spent = [{ id: "x", text: "Spent _", pick: 1 }];
    E.judge(s, czar(s), pileIndex(s, p2), 3_000);
    E.tick(s, 60_000);
    expect(s.phase).not.toBe("gameOver");
    expect(C(s).suddenDeath!.sort()).toEqual([p1, p2].sort());
  });

  it("ends a classic game on the deck running out as before", () => {
    const s = game({ settings: { choosePrompt: false, chaos: undefined } });
    s.promptDeck = [];
    playAll(s);
    E.judge(s, czar(s), 0, 3_000);
    E.tick(s, 60_000);
    expect(s.phase).toBe("gameOver");
  });
});

describe("hidden information", () => {
  it("keeps hands, peeks and puppet options out of the public view", () => {
    const s = round(game(), "blackout");
    const [p1, p2, p3] = players(s);
    C(s).held[p1] = ["peek"];
    C(s).held[p3] = ["puppet"];
    play(s, p2);
    X.usePerk(s, p1, "peek");
    X.usePerk(s, p3, "puppet", { target: p1 });
    const secrets = [...X.chaosMine(s, p1)!.peek!, ...X.chaosMine(s, p3)!.puppet!.cards, ...s.hands[p2]].map((c) => c.text);
    const pv = JSON.stringify(E.toPublicView(s));
    for (const t of secrets) expect(pv).not.toContain(t);
    expect(pv).not.toContain('"peeks"');
    expect(pv).not.toContain('"stolen"');
  });
});

describe("bots", () => {
  it("use perks legally and finish every kind of game", () => {
    const used = new Set<string>();
    for (let g = 0; g < 60; g++) {
      const s = E.createGame("h", { submitSeconds: g % 2 ? 30 : 0, judgeSeconds: 30, smartBots: false, pointsToWin: 6, chaos: g % 3 ? "lots" : "some" });
      for (let i = 0; i < 3 + (g % 4); i++) E.addPlayer(s, E.makeBot(s), 0);
      s.hostId = s.players[0].id;
      s.audienceCount = g % 5 === 0 ? 4 : 0;
      E.startGame(s, s.hostId, PACKS, 0);
      const spy = vi.spyOn(X, "usePerk");
      let now = 0;
      for (let i = 0; i < 6000 && s.phase !== "gameOver"; i++) {
        now += 500;
        E.tick(s, now);
        for (const n of C(s).feed) if (n.kind === "perk" || n.kind === "steal" || n.kind === "blocked") used.add(n.kind === "perk" ? n.perk : n.kind);
        const held = Object.values(C(s).held);
        expect(held.every((h) => h.length <= X.MAX_PERKS)).toBe(true);
        expect(s.players.every((p) => p.score >= 0)).toBe(true);
      }
      spy.mockRestore();
      expect(s.phase).toBe("gameOver");
    }
    for (const p of ["double", "veto", "peek", "puppet", "object"]) expect(used).toContain(p);
    expect([...used].some((k) => k === "steal" || k === "blocked")).toBe(true);
  });
});

describe("music", () => {
  const v = (patch: Partial<PublicView>) => ({ phase: "choosing", ...patch }) as PublicView;
  const chaos = (patch: Partial<X.ChaosView>) => ({ event: null, matchPoint: [], suddenDeath: null, feed: [], ...patch }) as X.ChaosView;

  it("maps the table to one state", () => {
    expect(X.musicCue(null)).toBe("calm");
    expect(X.musicCue(v({ phase: "lobby" }))).toBe("calm");
    expect(X.musicCue(v({ phase: "choosing" }))).toBe("calm");
    expect(X.musicCue(v({ phase: "submitting" }))).toBe("building");
    expect(X.musicCue(v({ phase: "judging" }))).toBe("tense");
    expect(X.musicCue(v({ phase: "vote" }))).toBe("vote");
    expect(X.musicCue(v({ phase: "gameOver" }))).toBe("results");
    expect(X.musicCue(v({ phase: "submitting", chaos: chaos({ event: "hotPotato" }) }))).toBe("hot_potato");
    expect(X.musicCue(v({ phase: "submitting", chaos: chaos({ event: "blackout" }) }))).toBe("blackout");
    expect(X.musicCue(v({ phase: "reveal", chaos: chaos({ matchPoint: ["a"] }) }))).toBe("match_point");
    expect(X.musicCue(v({ phase: "judging", chaos: chaos({ suddenDeath: ["a", "b"] }) }))).toBe("sudden_death");
  });

  it("hands out each sting once", () => {
    const s = round(game({ settings: { choosePrompt: false } }));
    const before = E.toPublicView(s);
    playAll(s);
    E.judge(s, czar(s), 0);
    const after = E.toPublicView(s);
    expect(X.newStings(before, after).map((n) => n.kind)).toEqual(["triumph_round"]);
    expect(X.newStings(after, after)).toEqual([]);
  });
});
