import {
  addPlayer,
  createGame,
  judge,
  makeBot,
  removePlayer,
  startGame,
  submit,
  tick,
  toPublicView,
  updateSettings,
} from "../../shared/engine";
import type { GameSettings, GameState, PackData } from "../../shared/types";
import { useGame, type Controller } from "./store";

/** Local game against bots. The engine runs entirely in the client. */
export function startOfflineGame(opts: {
  name: string;
  avatar: number;
  bots: number;
  settings: Partial<GameSettings>;
  loadPacks: (ids: string[]) => Promise<PackData[]>;
}) {
  const meId = "me";
  const s: GameState = createGame(meId, { submitSeconds: 0, judgeSeconds: 0, ...opts.settings });
  addPlayer(s, { id: meId, name: opts.name, isBot: false, avatar: opts.avatar });
  for (let i = 0; i < opts.bots; i++) addPlayer(s, makeBot(s));

  const publish = () => {
    useGame.setState({
      view: toPublicView(s),
      hand: [...(s.hands[meId] ?? [])],
      mySubmitted: [...(s.submissions[meId] ?? [])],
    });
  };

  const timer = window.setInterval(() => {
    if (tick(s)) publish();
  }, 200);

  const wrap = (fn: () => void) => async () => {
    fn();
    publish();
  };

  const ctl: Controller = {
    mode: "offline",
    submit: async (ids) => wrap(() => submit(s, meId, ids))(),
    judge: async (i) => wrap(() => judge(s, meId, i))(),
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
