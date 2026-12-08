import type { RealtimeClient, SealedLiveQuery } from "@neon/realtime/client";
import type { PublicView, ResponseCard } from "../../shared/types";
import { api, ApiError, serverOffset, type Snapshot } from "../lib/api";
import { useGame, type Controller } from "./store";

type LiveRow = { version: number; view: PublicView; cards: ResponseCard[] | null; submitted: ResponseCard[] | null };

let rtClient: RealtimeClient | null = null;
let rtUrl: string | null | undefined;

async function realtimeClient() {
  if (rtUrl === undefined) {
    try {
      rtUrl = (await api.config()).realtimeUrl;
    } catch {
      rtUrl = null;
    }
  }
  if (!rtUrl) return null;
  // loaded on first online game: keeps the realtime client out of the startup bundle
  const { createRealtimeClient } = await import("@neon/realtime/client");
  rtClient ??= createRealtimeClient({ url: rtUrl.replace(/^http/, "ws"), logLevel: import.meta.env.DEV ? "warn" : "silent" });
  return rtClient;
}

/** Join the online room described by a server snapshot and keep it in sync. */
export function enterOnlineRoom(first: Snapshot, meId: string) {
  const roomId = first.room.id;
  let disposed = false;
  let lastRequest = Date.now();
  let lastTick = 0;
  let liveStatus = "connecting";
  let unsubscribe: (() => void) | null = null;
  let renewTimer = 0;

  // While one of our own actions is in flight its result is already on screen (see `optimistic`);
  // anything not newer than the state we acted on would briefly undo it, so it's ignored.
  type Local = { view: PublicView; hand: ResponseCard[]; mySubmitted: ResponseCard[] };
  let pendingBase: number | null = null;
  let pendingPredict: ((st: Local) => void) | null = null;

  const apply = (snap: { view: PublicView; hand: ResponseCard[]; submitted: ResponseCard[] }) => {
    if (disposed) return;
    const cur = useGame.getState().view;
    if (cur && snap.view.version < cur.version) return; // stale
    if (pendingBase != null && snap.view.version <= pendingBase) return;
    // heartbeats and polls usually return what we already have: skip the re-render
    if (cur && snap.view.version === cur.version && pendingBase == null) return;
    let next: Local = { view: snap.view, hand: snap.hand, mySubmitted: snap.submitted };
    if (pendingPredict) {
      // someone else's move landed before ours was confirmed: keep showing ours on top of it.
      // Predictions refuse to apply twice, so once the server has our move this is a no-op.
      const mine = { view: structuredClone(snap.view), hand: [...snap.hand], mySubmitted: [...snap.submitted] };
      try {
        pendingPredict(mine);
        next = mine;
      } catch {
        /* the new state already includes it, or it no longer applies */
      }
    }
    useGame.setState(next);
  };

  const kickedOut = (msg: string) => {
    if (disposed) return;
    ctl.dispose();
    useGame.getState().reset();
    useGame.setState({ error: msg });
  };

  const run = async (action: string, body?: unknown) => {
    lastRequest = Date.now();
    try {
      const snap = await api.action(roomId, action, body);
      apply(snap);
    } catch (e) {
      if (e instanceof ApiError && (e.status === 403 || e.status === 404)) kickedOut(e.message);
      else throw e;
    }
  };

  /**
   * Show an action's result at once, then confirm it with the server. `predict` edits a copy of the
   * current state; if the server refuses, the previous state comes back and the error is rethrown.
   */
  const optimistic = async (
    action: string,
    body: unknown,
    predict: (st: Local) => void,
  ) => {
    const g = useGame.getState();
    if (!g.view || pendingBase != null) return run(action, body);
    const before = { view: g.view, hand: g.hand, mySubmitted: g.mySubmitted };
    const next = { view: structuredClone(g.view), hand: [...g.hand], mySubmitted: [...g.mySubmitted] };
    try {
      predict(next);
    } catch {
      return run(action, body); // couldn't predict: just wait for the server
    }
    pendingBase = g.view.version;
    pendingPredict = predict;
    useGame.setState(next);
    try {
      await run(action, body);
    } catch (e) {
      // only roll back if nothing newer has arrived in the meantime
      if (useGame.getState().view?.version === before.view.version) useGame.setState(before);
      throw e;
    } finally {
      pendingBase = null;
      pendingPredict = null;
    }
  };

  // --- live updates via Neon Realtime ---
  async function startLive() {
    const client = await realtimeClient();
    if (!client || disposed) return;
    try {
      const { sealed } = await api.live(roomId);
      if (!sealed || disposed) return;
      const sub = client.subscribe(sealed as SealedLiveQuery<LiveRow>);
      const offChange = sub.onChange((s) => {
        liveStatus = s.status;
        useGame.setState({ connection: s.status === "live" ? "live" : "polling" });
        if (s.status === "live") {
          const row = s.data?.[0];
          if (row) apply({ view: row.view, hand: row.cards ?? [], submitted: row.submitted ?? [] });
          else if (s.data && s.data.length === 0) kickedOut("You're no longer in that room.");
        }
        if (s.status === "error") {
          // resubscribe with a fresh seal after a short pause
          cleanupLive();
          window.setTimeout(() => !disposed && startLive(), 3000);
        }
      });
      // seals expire after ~60s: renew periodically
      renewTimer = window.setInterval(async () => {
        try {
          const { sealed: next } = await api.live(roomId);
          if (next) await sub.renew(next as SealedLiveQuery<LiveRow>);
        } catch {
          /* polling covers us */
        }
      }, 40_000);
      unsubscribe = () => {
        offChange();
        sub.unsubscribe();
      };
    } catch {
      liveStatus = "error";
    }
  }
  function cleanupLive() {
    window.clearInterval(renewTimer);
    unsubscribe?.();
    unsubscribe = null;
    liveStatus = "connecting";
  }
  startLive();

  // --- timers: bot moves / deadlines are advanced by whichever client calls /tick ---
  const loop = window.setInterval(async () => {
    if (disposed) return;
    const view = useGame.getState().view;
    const now = Date.now() + serverOffset;
    const due = view?.nextTimerAt && now >= view.nextTimerAt + 250 && Date.now() - lastTick > 1200;
    const heartbeat = Date.now() - lastRequest > 15_000;
    const poll = liveStatus !== "live" && Date.now() - lastRequest > 2000;
    if (due || heartbeat) {
      lastTick = Date.now();
      run("tick").catch(() => {});
    } else if (poll) {
      lastRequest = Date.now();
      api
        .room(roomId)
        .then(apply)
        .catch((e) => {
          if (e instanceof ApiError && (e.status === 403 || e.status === 404)) kickedOut(e.message);
        });
    }
  }, 400);

  const ctl: Controller = {
    mode: "online",
    submit: (cardIds) =>
      optimistic("submit", { cardIds }, (st) => {
        const byId = new Map(st.hand.map((c) => [c.id, c]));
        const played = cardIds.map((id) => byId.get(id));
        if (played.some((c) => !c)) throw new Error("unknown card");
        st.hand = st.hand.filter((c) => !cardIds.includes(c.id));
        st.mySubmitted = played as ResponseCard[];
        const me = st.view.players.find((p) => p.id === meId);
        if (me) me.submitted = true;
      }),
    judge: (index) => run("judge", { index }),
    choosePrompt: (index) =>
      optimistic("prompt", { index }, (st) => {
        const v = st.view;
        const prompt = v.promptChoices[index];
        if (v.phase !== "choosing" || v.czarId !== meId || !prompt) throw new Error("can't predict");
        v.prompt = prompt;
        v.promptChoices = [];
        v.phase = "submitting";
        v.deadline = null; // the server sets the round timer
        v.lastEvent = { type: "promptChosen", round: v.round };
      }),
    sharePack: (pack) => run("share", { packId: pack.id }),
    unsharePack: (packId) => run("unshare", { packId }),
    writeCard: (kind, text) => run("write", { kind, text }),
    react: (index, emoji) =>
      optimistic("react", { index, emoji }, (st) => {
        const sub = st.view.submissions[index];
        if (!sub?.cards || !sub.reactions) throw new Error("can't predict");
        const r = sub.reactions;
        const had = Object.keys(r).find((e) => r[e].includes(meId));
        for (const e of Object.keys(r)) {
          r[e] = r[e].filter((id) => id !== meId);
          if (!r[e].length) delete r[e];
        }
        if (emoji && emoji !== had) (r[emoji] ??= []).push(meId);
      }),
    favourite: (index) =>
      optimistic("favourite", { index }, (st) => {
        const subs = st.view.submissions;
        if (!subs[index]?.cards || !subs[index].favouritedBy) throw new Error("can't predict");
        const was = subs[index].favouritedBy.includes(meId);
        for (const s of subs) s.favouritedBy = (s.favouritedBy ?? []).filter((id) => id !== meId);
        if (!was) subs[index].favouritedBy.push(meId);
      }),
    start: () => run("start"),
    addBot: () => run("bot"),
    kick: (playerId) => run("kick", { playerId }),
    updateSettings: (patch) =>
      optimistic("settings", patch, (st) => {
        const { isPublic: _ignored, ...rules } = patch as typeof patch & { isPublic?: boolean };
        st.view.settings = { ...st.view.settings, ...rules };
      }),
    leave: async () => {
      ctl.dispose();
      useGame.getState().reset();
      await api.leave(roomId).catch(() => {});
    },
    dispose: () => {
      disposed = true;
      window.clearInterval(loop);
      cleanupLive();
    },
  };

  useGame.getState().ctl?.dispose();
  useGame.setState({
    ctl,
    meId,
    room: first.room,
    error: null,
    connection: "connecting",
    view: first.view,
    hand: first.hand,
    mySubmitted: first.submitted,
  });
  return ctl;
}
