import {
  addPlayer,
  applyBotChat,
  applyBotPlan,
  botBrainFailed,
  claimBotChat,
  claimBotWork,
  createGame,
  favourite,
  judge,
  react,
  choosePrompt,
  sharePack,
  unsharePack,
  writeCard,
  makeBot,
  playedBy,
  removePlayer,
  startGame,
  submit,
  tick,
  toPublicView,
  updateSettings,
  say,
  emote,
  playEffect,
  buy,
  reportCard,
  endEarly,
} from "../../shared/engine";
import { applyPerk, chaosMine, chaosVote, handFor, playedFor } from "../../shared/chaos";
import type { GameSettings, GameState, PackData } from "../../shared/types";
import { useGame, type Controller } from "./store";
import { api, ApiError } from "../lib/api";

export function startOfflineGame(opts: {
  name: string;
  avatar: number;
  photo?: string | null;
  cardPoints?: number;
  onCardPoints?: (delta: number) => void;
  bots: number;
  settings: Partial<GameSettings>;
  loadPacks: (ids: string[]) => Promise<PackData[]>;
}) {
  const meId = "me";
  const s: GameState = createGame(meId, { submitSeconds: 0, judgeSeconds: 0, ...opts.settings });
  addPlayer(s, { id: meId, name: opts.name, isBot: false, avatar: opts.avatar, photo: opts.photo ?? null, cardPoints: opts.cardPoints ?? 0 });
  for (let i = 0; i < opts.bots; i++) addPlayer(s, makeBot(s));

  let points = s.players[0]?.cardPoints ?? 0;
  const publish = () => {
    const now = s.players.find((p) => p.id === meId)?.cardPoints ?? points;
    if (now !== points) opts.onCardPoints?.(now - points);
    points = now;
    useGame.setState({
      view: toPublicView(s),
      hand: [...handFor(s, meId)],
      mySubmitted: playedFor(s, meId, playedBy(s, meId)),
      chaos: chaosMine(s, meId) ?? null,
    });
  };

  // Smarter bots: ask the server's model, with the engine's normal moves as the fallback.
  let brainOff = false;
  const think = () => {
    if (brainOff) return false;
    const talk = claimBotChat(s);
    if (talk)
      api
        .botThink(talk)
        .then((r) => applyBotChat(s, talk.key, r.plan))
        .catch(() => {})
        .finally(publish);
    const work = claimBotWork(s);
    if (!work) return false;
    api
      .botThink(work)
      .then((r) => applyBotPlan(s, work.key, r.plan))
      .catch((e) => {
        // not set up on the server (or an older server), or rate limited: stop asking for this game
        if (e instanceof ApiError && [404, 429, 503].includes(e.status)) brainOff = true;
        botBrainFailed(s, work.key);
      })
      .finally(publish);
    return true;
  };

  const timer = window.setInterval(() => {
    const ticked = tick(s);
    if (think() || ticked) publish();
  }, 200);

  const wrap = (fn: () => void) => async () => {
    fn();
    publish();
  };

  const ctl: Controller = {
    mode: "offline",
    submit: async (ids) => wrap(() => submit(s, meId, ids))(),
    judge: async (i) => wrap(() => judge(s, meId, i))(),
    choosePrompt: async (i) => wrap(() => choosePrompt(s, meId, i))(),
    sharePack: async (p) =>
      wrap(() => sharePack(s, meId, { id: p.id, name: p.name, isPublic: p.isPublic, promptCount: p.promptCount, responseCount: p.responseCount }))(),
    unsharePack: async (id) => wrap(() => unsharePack(s, meId, id))(),
    writeCard: async (kind, text) => wrap(() => writeCard(s, meId, kind, text))(),
    react: async (index, emoji) => wrap(() => react(s, meId, index, emoji))(),
    favourite: async (index) => wrap(() => favourite(s, meId, index))(),
    say: async (text) => wrap(() => say(s, meId, text))(),
    emote: async (e) => wrap(() => emote(s, meId, e))(),
    effect: async (e) => wrap(() => playEffect(s, meId, e))(),
    sound: async () => {
      throw new Error("The soundboard needs an online game.");
    },
    roomMusicPack: async () => {},
    clearRoomMusic: async () => {},
    buy: async (item, text) => wrap(() => buy(s, meId, item, text ?? ""))(),
    perk: async (req) => wrap(() => applyPerk(s, meId, req))(),
    ballot: async (option) => wrap(() => chaosVote(s, meId, option))(),
    rematch: async () => ctl.start(),
    endGame: async () => wrap(() => endEarly(s, meId))(),
    report: async (text) => wrap(() => void reportCard(s, meId, text))(),
    start: async () => {
      const packs = await opts.loadPacks(s.settings.packIds);
      startGame(s, meId, packs);
      publish();
    },
    addBot: async () => wrap(() => addPlayer(s, makeBot(s)))(),
    kick: async (id) => wrap(() => removePlayer(s, id))(),
    updateSettings: async (patch) => wrap(() => updateSettings(s, meId, patch))(),
    leave: async () => {
      window.clearInterval(timer);
      useGame.getState().reset();
    },
    dispose: () => window.clearInterval(timer),
  };

  useGame.getState().ctl?.dispose();
  useGame.setState({ ctl, meId, room: null, error: null, connection: "offline" });
  publish();
  return ctl;
}
