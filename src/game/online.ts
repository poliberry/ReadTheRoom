import type { RealtimeClient, SealedLiveQuery } from "@neon/realtime/client";
import type { PublicView, ResponseCard, TempMine } from "../../shared/types";
import { api, ApiError, serverOffset, type Snapshot } from "../lib/api";
import { useGame, type Controller } from "./store";

type LiveRow = { version: number; view: PublicView; cards: ResponseCard[] | null; submitted: ResponseCard[] | null };

let rtClient: RealtimeClient | null = null;
let rtUrl: string | null | undefined;

/**
 * Give items in `next` the render keys they had in `prev`: by seq for items we already had, and for
 * our own optimistic items (fractional seq, not on the server yet) the matching server copy.
 */
function carryKeys<T extends { seq: number; by: string | null; at: number; key?: string }>(
  prev: T[] | undefined,
  next: T[],
  meId: string,
  same: (a: T, b: T) => boolean,
): T[] {
  if (!prev?.length || !next) return next;
  const bySeq = new Map(prev.filter((m) => m.key).map((m) => [m.seq, m.key!]));
  const out = next.map((m) => (bySeq.has(m.seq) ? { ...m, key: bySeq.get(m.seq) } : m));
  for (const mine of prev) {
    if (!mine.key || Number.isInteger(mine.seq) || mine.by !== meId) continue;
    const i = out.findIndex((m) => !m.key && m.by === meId && same(m, mine) && m.at >= mine.at - 5000);
    if (i >= 0) out[i] = { ...out[i], key: mine.key };
  }
  return out;
}

/** Your Room Temperature picks, kept across a live update (which doesn't carry them). */
function carryTemp(prev: PublicView | null, mine: TempMine | null, next: PublicView): TempMine | null {
  if (!next.temperature) return null;
  if (!prev || !mine || prev.round !== next.round) return { predicted: null, reacted: null };
  return { predicted: mine.predicted, reacted: mine.reacted, ...(next.phase === "pitch" && mine.choices ? { choices: mine.choices } : {}) };
}

export async function realtimeClient() {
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
  type Local = { view: PublicView; hand: ResponseCard[]; mySubmitted: ResponseCard[]; temp: TempMine | null };
  let pendingBase: number | null = null;
  let pendingPredict: ((st: Local) => void) | null = null;

  const apply = (snap: { view: PublicView; hand: ResponseCard[]; submitted: ResponseCard[]; temp?: TempMine | null }) => {
    if (disposed) return;
    const cur = useGame.getState().view;
    if (cur && snap.view.version < cur.version) return; // stale
    if (pendingBase != null && snap.view.version <= pendingBase) return;
    // heartbeats and polls usually return what we already have: skip the re-render
    if (cur && snap.view.version === cur.version && pendingBase == null && (snap.temp === undefined || JSON.stringify(snap.temp) === JSON.stringify(useGame.getState().temp))) return;
    if (cur) {
      // keep render keys steady, so our own chat lines and emotes don't appear a second time when
      // the server's copy replaces the one we showed straight away
      if (snap.view.chat) snap.view.chat = carryKeys(cur.chat, snap.view.chat, meId, (a, b) => a.text === b.text);
      if (snap.view.emotes) snap.view.emotes = carryKeys(cur.emotes, snap.view.emotes, meId, (a, b) => a.emote === b.emote);
    }
    // Room Temperature: your own picks come with snapshots, not the live feed; between snapshots
    // the ones you made this round stay (only the spotlight's prompt choices need fetching)
    const temp = snap.temp !== undefined ? snap.temp : carryTemp(cur, useGame.getState().temp, snap.view);
    let next: Local = { view: snap.view, hand: snap.hand, mySubmitted: snap.submitted, temp };
    if (pendingPredict) {
      // someone else's move landed before ours was confirmed: keep showing ours on top of it.
      // Predictions refuse to apply twice, so once the server has our move this is a no-op.
      const mine = { view: structuredClone(snap.view), hand: [...snap.hand], mySubmitted: [...snap.submitted], temp: temp && { ...temp } };
      try {
        pendingPredict(mine);
        next = mine;
      } catch {
        /* the new state already includes it, or it no longer applies */
      }
    }
    useGame.setState(next);
    // in the spotlight: your three prompts are private, so they come with a snapshot
    const v = next.view;
    if (v.temperature && v.phase === "pitch" && v.czarId === meId && !next.temp?.choices?.length && choicesFor !== v.round) {
      choicesFor = v.round;
      api
        .room(roomId)
        .then(apply)
        .catch(() => (choicesFor = -1));
    }
  };
  let choicesFor = -1;

  const kickedOut = (msg: string) => {
    if (disposed) return;
    ctl.dispose();
    useGame.getState().reset();
    useGame.setState({ error: msg });
  };

  // Dropped connection: show "Reconnecting", keep trying, and pick the game back up when it returns.
  const offline = (e: unknown) => {
    if (disposed || !(e instanceof ApiError) || e.status !== 0) return;
    useGame.setState({ connection: "reconnecting" });
  };
  const online = () => {
    if (!disposed && useGame.getState().connection === "reconnecting") useGame.setState({ connection: liveStatus === "live" ? "live" : "polling" });
  };

  const run = async (action: string, body?: unknown) => {
    lastRequest = Date.now();
    try {
      const snap = await api.action(roomId, action, body);
      online();
      apply(snap);
    } catch (e) {
      if (e instanceof ApiError && (e.status === 403 || e.status === 404)) kickedOut(e.message);
      else {
        offline(e);
        throw e;
      }
    }
  };

  /**
   * Show an action's result at once, then confirm it with the server. `predict` edits a copy of the
   * current state; if the server refuses, the previous state comes back and the error is rethrown.
   */
  const optimistic = async (action: string, body: unknown, predict: (st: Local) => void) => {
    const g = useGame.getState();
    if (!g.view || pendingBase != null) return run(action, body);
    const before = { view: g.view, hand: g.hand, mySubmitted: g.mySubmitted, temp: g.temp };
    const next = { view: structuredClone(g.view), hand: [...g.hand], mySubmitted: [...g.mySubmitted], temp: g.temp && { ...g.temp } };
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

  // back online: check straight away instead of waiting for the next poll
  const wake = () => {
    lastRequest = 0;
  };
  window.addEventListener("online", wake);

  // --- timers: bot moves / deadlines are advanced by whichever client calls /tick ---
  const loop = window.setInterval(async () => {
    if (disposed) return;
    const view = useGame.getState().view;
    const now = Date.now() + serverOffset;
    const due = view?.nextTimerAt && now >= view.nextTimerAt + 250 && Date.now() - lastTick > 1200;
    const heartbeat = Date.now() - lastRequest > 15_000;
    const down = useGame.getState().connection === "reconnecting";
    const poll = (down || liveStatus !== "live") && Date.now() - lastRequest > 2000;
    if ((due || heartbeat) && !down) {
      lastTick = Date.now();
      run("tick").catch(() => {});
    } else if (poll) {
      lastRequest = Date.now();
      api
        .room(roomId)
        .then((snap) => {
          online();
          apply(snap);
        })
        .catch((e) => {
          if (e instanceof ApiError && (e.status === 403 || e.status === 404)) kickedOut(e.message);
          else offline(e);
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
    // Room Temperature: the line shows at once; your prediction and tap light up straight away
    pitch: (promptIndex, cardIds) =>
      optimistic("pitch", { promptIndex, cardIds }, (st) => {
        const v = st.view;
        const prompt = st.temp?.choices?.[promptIndex];
        const byId = new Map(st.hand.map((c) => [c.id, c]));
        const cards = cardIds.map((id) => byId.get(id));
        if (v.phase !== "pitch" || v.czarId !== meId || !prompt || !v.temperature || cards.some((c) => !c)) throw new Error("can't predict");
        st.hand = st.hand.filter((c) => !cardIds.includes(c.id));
        v.prompt = prompt;
        v.phase = "predict";
        v.deadline = null; // the server sets the timer
        v.temperature.line = { prompt, cards: cards as ResponseCard[] };
        st.temp = { predicted: null, reacted: null };
      }),
    predict: (reaction) =>
      optimistic("predict", { reaction }, (st) => {
        const t = st.view.temperature;
        if (st.view.phase !== "predict" || !t || !st.temp || st.temp.predicted === reaction) throw new Error("can't predict");
        st.temp.predicted = reaction;
        if (!t.predicted.includes(meId)) t.predicted = [...t.predicted, meId];
      }),
    tap: (reaction) =>
      optimistic("tap", { reaction }, (st) => {
        const t = st.view.temperature;
        if (st.view.phase !== "react" || !t || !st.temp || st.temp.reacted === reaction) throw new Error("can't predict");
        st.temp.reacted = reaction;
        if (!t.reacted.includes(meId)) t.reacted = [...t.reacted, meId];
      }),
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
    // shared packs tick at once
    sharePack: (pack) =>
      optimistic("share", { packId: pack.id }, (st) => {
        const v = st.view;
        if (v.settings.packIds.includes(pack.id)) throw new Error("already shared");
        const me = v.players.find((p) => p.id === meId);
        v.settings = { ...v.settings, packIds: [...v.settings.packIds, pack.id] };
        v.sharedPacks = [
          ...v.sharedPacks,
          { id: pack.id, name: pack.name, nsfw: pack.nsfw, promptCount: pack.promptCount, responseCount: pack.responseCount, isPublic: pack.isPublic, sharedBy: meId, sharedByName: me?.name ?? "" },
        ];
      }),
    unsharePack: (packId) =>
      optimistic("unshare", { packId }, (st) => {
        const v = st.view;
        if (!v.settings.packIds.includes(packId)) throw new Error("not shared");
        v.settings = { ...v.settings, packIds: v.settings.packIds.filter((x) => x !== packId) };
        v.sharedPacks = v.sharedPacks.filter((x) => x.id !== packId);
      }),
    writeCard: (kind, text) => run("write", { kind, text }),
    react: (index, emoji) => {
      let want: string | null | undefined; // fixed on the first run, so a re-run can't toggle it back
      return optimistic("react", { index, emoji }, (st) => {
        const sub = st.view.submissions[index];
        if (!sub?.cards || !sub.reactions) throw new Error("can't predict");
        const r = sub.reactions;
        const had = Object.keys(r).find((e) => r[e].includes(meId)) ?? null;
        if (want === undefined) want = emoji && emoji !== had ? emoji : null;
        if (had === want) throw new Error("already there");
        for (const e of Object.keys(r)) {
          r[e] = r[e].filter((id) => id !== meId);
          if (!r[e].length) delete r[e];
        }
        if (want) (r[want] ??= []).push(meId);
      });
    },
    favourite: (index) => {
      let want: boolean | null = null;
      return optimistic("favourite", { index }, (st) => {
        const subs = st.view.submissions;
        if (!subs[index]?.cards || !subs[index].favouritedBy) throw new Error("can't predict");
        want ??= !subs[index].favouritedBy.includes(meId);
        if (subs[index].favouritedBy.includes(meId) === want) throw new Error("already there");
        for (const s of subs) s.favouritedBy = (s.favouritedBy ?? []).filter((id) => id !== meId);
        if (want) subs[index].favouritedBy.push(meId);
      });
    },
    // Predictions run again on top of every newer server view until ours is confirmed, so each one
    // must spot that the server already has it (and throw) rather than add it a second time.
    say: (text) => {
      const clean = text.replace(/\s+/g, " ").trim().slice(0, 200);
      const sentAt = Date.now() + serverOffset;
      return optimistic("say", { text }, (st) => {
        const me = st.view.players.find((p) => p.id === meId);
        if (!me || !st.view.chat) throw new Error("can't predict");
        if (st.view.chat.some((m) => m.by === meId && m.text === clean && m.at >= sentAt - 3000)) throw new Error("already there");
        const seq = (st.view.chat.at(-1)?.seq ?? 0) + 0.5;
        st.view.chat = [...st.view.chat, { seq, by: meId, name: me.name, text: clean, at: sentAt, key: `me-${sentAt}` }];
      });
    },
    emote: (e) => {
      const sentAt = Date.now() + serverOffset;
      return optimistic("emote", { emote: e }, (st) => {
        if (!st.view.emotes) throw new Error("can't predict");
        if (st.view.emotes.some((x) => x.by === meId && x.emote === e && x.at >= sentAt - 3000)) throw new Error("already there");
        const seq = (st.view.emotes.at(-1)?.seq ?? 0) + 0.5;
        st.view.emotes = [...st.view.emotes, { seq, by: meId, emote: e, at: sentAt, key: `me-${sentAt}` }];
      });
    },
    buy: (item, text) => run("buy", { item, text: text ?? "" }),
    endGame: () => run("end"),
    effect: (e) => run("effect", { effect: e }),
    sound: (id, clip) => run("sound", clip ? { clip: id } : { id }),
    roomMusicPack: (pack) => run("music", { pack }),
    clearRoomMusic: () => run("music", { input: "" }),
    rematch: () => {
      let want: boolean | null = null; // fixed on the first run, so a re-run can't toggle it back
      return optimistic("rematch", {}, (st) => {
        const votes = st.view.rematch;
        if (!votes) throw new Error("can't predict");
        want ??= !votes.includes(meId);
        if (votes.includes(meId) === want) throw new Error("already there");
        st.view.rematch = want ? [...votes, meId] : votes.filter((x) => x !== meId);
      });
    },
    report: (text, reason) => run("report", { text, reason }),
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
      window.removeEventListener("online", wake);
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
    temp: first.temp ?? null,
  });
  return ctl;
}
