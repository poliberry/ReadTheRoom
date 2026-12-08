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

  const apply = (snap: { view: PublicView; hand: ResponseCard[]; submitted: ResponseCard[] }) => {
    if (disposed) return;
    const cur = useGame.getState().view;
    if (cur && snap.view.version < cur.version) return; // stale
    useGame.setState({ view: snap.view, hand: snap.hand, mySubmitted: snap.submitted });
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
    submit: (cardIds) => run("submit", { cardIds }),
    judge: (index) => run("judge", { index }),
    choosePrompt: (index) => run("prompt", { index }),
    sharePack: (pack) => run("share", { packId: pack.id }),
    unsharePack: (packId) => run("unshare", { packId }),
    writeCard: (kind, text) => run("write", { kind, text }),
    start: () => run("start"),
    addBot: () => run("bot"),
    kick: (playerId) => run("kick", { playerId }),
    updateSettings: (patch) => run("settings", patch),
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
