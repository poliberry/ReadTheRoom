// Audience mode: watch a room from a phone (no account, no seat) and vote for the answer you like.
// The audience's favourite earns its player a bonus Card Point.
import { useEffect, useRef, useState } from "react";
import type { SealedLiveQuery } from "@neon/realtime/client";
import { TEMP_REACTIONS, TEMP_REACTION_LABELS, type PublicView, type TempReaction } from "../../shared/types";
import { realtimeClient } from "../game/online";
import { api, ApiError, type WatchSnapshot } from "../lib/api";
import { errorMessage, useUI } from "../lib/ui";
import { Avatar, Spinner, Wordmark } from "../ui/common";
import { Icon } from "../ui/icons";
import { ChatLog, ShareButton } from "../ui/TableExtras";
import { EffectsLayer } from "../ui/Effects";
import { ConnDot } from "../ui/ConnDot";
import { Game } from "./Game";
import { REACTION_EMOJI } from "./Temperature";
import { CHAOS_EVENTS } from "../../shared/chaos";

type Cred = { roomId: string; token: string };
const credKey = (code: string) => `rtr.watch.${code.toUpperCase()}`;

function fill(prompt: string, answers: string[]) {
  const clean = answers.map((a) => a.replace(/\.$/, ""));
  if (!prompt.includes("_")) return `${prompt} ${answers.join(" / ")}`;
  let i = 0;
  return prompt.replace(/_+/g, () => clean[i++] ?? "____");
}

export function Watch({ code, onExit }: { code: string; onExit: () => void }) {
  const [snap, setSnap] = useState<WatchSnapshot | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [live, setLive] = useState(false);
  const [vote, setVote] = useState<{ round: number; index: number } | null>(null);
  const [tap, setTap] = useState<{ round: number; reaction: TempReaction } | null>(null);
  const [ballot, setBallot] = useState<{ key: string; option: number } | null>(null);
  const cred = useRef<Cred | null>(null);
  const liveRef = useRef(false);
  const ui = useUI();

  const apply = (s: WatchSnapshot) => setSnap((cur) => (cur && cur.view.version > s.view.version ? cur : s));
  const snapRef = useRef<WatchSnapshot | null>(null);
  snapRef.current = snap;
  const arena = !!snap?.view.arena;

  // the bot arena has no players to run its clock: watchers ask for a tick when it is due
  useEffect(() => {
    if (!arena) return;
    let last = 0;
    let busy = false;
    const t = window.setInterval(() => {
      const c = cred.current;
      const v = snapRef.current?.view;
      if (!c || !v || busy) return;
      const due = v.nextTimerAt != null && Date.now() >= v.nextTimerAt + 250 && Date.now() - last > 1200;
      if (!due && Date.now() - last < 6000) return;
      last = Date.now();
      busy = true;
      api
        .watchTick(c.roomId, c.token)
        .then(apply)
        .catch(() => {})
        .finally(() => (busy = false));
    }, 300);
    return () => window.clearInterval(t);
  }, [arena]);

  useEffect(() => {
    let alive = true;
    let poll = 0;
    let renew = 0;
    let unsub: (() => void) | null = null;
    const join = async () => {
      const saved = sessionStorage.getItem(credKey(code));
      if (saved) {
        try {
          const c = JSON.parse(saved) as Cred;
          const s = await api.watchView(c.roomId, c.token);
          cred.current = c;
          return s;
        } catch {
          sessionStorage.removeItem(credKey(code));
        }
      }
      const w = await api.watch(code);
      cred.current = { roomId: w.roomId, token: w.token };
      sessionStorage.setItem(credKey(code), JSON.stringify(cred.current));
      return w;
    };
    (async () => {
      try {
        const first = await join();
        if (!alive) return;
        apply(first);
        const c = cred.current!;
        poll = window.setInterval(() => {
          if (liveRef.current) return;
          api
            .watchView(c.roomId, c.token)
            .then((s) => alive && apply(s))
            .catch((e) => {
              if (e instanceof ApiError && (e.status === 404 || e.status === 401)) setErr(e.message);
            });
        }, 2500);
        // live updates, when the server has them
        const client = await realtimeClient();
        const { sealed } = await api.watchLive(c.roomId, c.token);
        if (!client || !sealed || !alive) return;
        const sub = client.subscribe(sealed as SealedLiveQuery<{ version: number; view: PublicView }>);
        const off = sub.onChange((st) => {
          liveRef.current = st.status === "live";
          setLive(st.status === "live");
          const row = st.status === "live" ? st.data?.[0] : undefined;
          if (row) apply({ room: { id: c.roomId, code }, view: row.view });
        });
        renew = window.setInterval(async () => {
          try {
            const { sealed: next } = await api.watchLive(c.roomId, c.token);
            if (next) await sub.renew(next as SealedLiveQuery<{ version: number; view: PublicView }>);
          } catch {
            liveRef.current = false;
          }
        }, 40_000);
        unsub = () => (off(), sub.unsubscribe());
      } catch (e) {
        if (alive) setErr(errorMessage(e));
      }
    })();
    return () => {
      alive = false;
      window.clearInterval(poll);
      window.clearInterval(renew);
      unsub?.();
    };
  }, [code]);

  if (err)
    return (
      <div className="screen center col watch" style={{ gap: 20, padding: 24 }}>
        <Wordmark size={64} />
        <div className="paper" style={{ padding: 22, maxWidth: 420, textAlign: "center", fontWeight: 700 }}>
          {err}
        </div>
        <button className="btn" onClick={onExit}>
          Back to the game
        </button>
      </div>
    );
  if (!snap)
    return (
      <div className="screen center col watch" style={{ gap: 30 }}>
        <Wordmark size={64} />
        <Spinner />
      </div>
    );

  if (snap.view.arena) return <Game watch={{ view: snap.view, code: snap.room.code, live, onExit }} />;

  const v = snap.view;
  const judge = v.players.find((p) => p.id === v.czarId);
  const myVote = vote && vote.round === v.round ? vote.index : null;
  const sendVote = async (index: number) => {
    if (v.phase !== "judging" || !cred.current) return;
    setVote(myVote === index ? null : { round: v.round, index });
    try {
      apply(await api.watchVote(cred.current.roomId, cred.current.token, index));
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };
  const tv = v.temperature;
  const myTap = tap && tap.round === v.round ? tap.reaction : null;
  const sendTap = async (reaction: TempReaction) => {
    if (v.phase !== "react" || !cred.current || myTap === reaction) return;
    setTap({ round: v.round, reaction });
    try {
      apply(await api.watchTap(cred.current.roomId, cred.current.token, reaction));
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };
  const cv = v.chaos?.vote;
  const voteKey = cv ? `${v.round}:${cv.kind}:${cv.ends}` : "";
  const myBallot = ballot && ballot.key === voteKey ? ballot.option : null;
  const sendBallot = async (option: number) => {
    if (!cv || !cred.current) return;
    setBallot({ key: voteKey, option });
    try {
      apply(await api.watchBallot(cred.current.roomId, cred.current.token, option));
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };
  const ev = v.chaos?.event ? CHAOS_EVENTS[v.chaos.event] : null;
  const spot = tv ? v.players.find((p) => p.id === tv.spotlightId) : undefined;
  const ranked = [...v.players].sort((a, b) => b.score - a.score);
  const winner = v.players.find((p) => p.id === v.roundWinnerId);
  let headline = "";
  if (v.phase === "lobby") headline = "Waiting for the game to start";
  else if (v.phase === "choosing") headline = `${judge?.name ?? "The judge"} is picking a prompt`;
  else if (v.phase === "submitting") headline = `Players are answering · ${v.players.filter((p) => p.submitted).length}/${v.players.filter((p) => !p.waiting).length - 1}`;
  else if (v.phase === "judging") headline = "Vote for your favourite!";
  else if (v.phase === "vote") headline = cv?.kind === "mutiny" ? "Mutiny! The players are voting" : "Vote now!";
  else if (v.phase === "reveal") headline = `${winner?.name ?? "Someone"} wins the round`;
  else if (v.phase === "pitch") headline = `${spot?.name ?? "Someone"} is building a line`;
  else if (v.phase === "predict") headline = `Players are predicting · ${tv?.predicted.length ?? 0}/${v.players.filter((p) => !p.waiting).length}`;
  else if (v.phase === "react") headline = "React! How does it land with you?";
  else if (v.phase === "read") headline = "The Read";
  else headline = `${v.players.find((p) => p.id === v.gameWinnerId)?.name ?? "Someone"} wins the game!`;

  return (
    <div className="screen watch">
      <EffectsLayer effects={v.effects} players={v.players} />
      <div className="watch-top">
        <button className="icon-btn" title="Leave" onClick={onExit}>
          <Icon name="close" />
        </button>
        <div className="grow">
          <div className="eyebrow" style={{ color: "var(--muted-2)" }}>
            {v.arena ? "Bot arena · bots only" : `Audience · room ${snap.room.code}`}
          </div>
          <div className="watch-head">{headline}</div>
        </div>
        <ConnDot state={live ? "live" : "polling"} />
      </div>

      <div className="watch-scores">
        {ranked.map((p) => (
          <div key={p.id} className={`watch-score ${p.id === v.czarId && v.phase !== "gameOver" ? "judge" : ""}`}>
            <Avatar index={p.avatar} name={p.name} photo={p.photo} size={26} bot={p.isBot} />
            <span className="nm">{p.name}</span>
            <b className="num">{p.score}</b>
          </div>
        ))}
      </div>

      <div className="watch-body">
        {ev && v.phase !== "gameOver" && v.phase !== "lobby" && (
          <div className="watch-event">
            <b>
              {ev.icon} {ev.name}
            </b>{" "}
            {ev.text}
          </div>
        )}
        {cv && v.phase === "vote" && cv.kind !== "mutiny" && (
          <div className="watch-ballot">
            <p className="watch-hint">
              {cv.kind === "overrule"
                ? "Back a different card? If ⅔ of the audience does, the point flips to it."
                : cv.kind === "corrupt"
                  ? "That answer came with a bribe. Corrupt?"
                  : "Someone objects! Which card should win?"}
            </p>
            <div className="watch-answers">
              {cv.options.map((o, i) => (
                <button key={i} className={`watch-answer big-vote ${myBallot === i ? "voted" : ""}`} onClick={() => sendBallot(i)}>
                  <span className="txt">{o.pile != null ? (v.submissions[o.pile]?.cards ?? []).map((c) => c.text).join(" / ") : o.label}</span>
                  <span className="meta">
                    {o.pile != null && <span>{o.label}</span>}
                    {cv.pick === i && <span>Judge's pick</span>}
                    {myBallot === i && <span className="tag accent">Your vote</span>}
                  </span>
                </button>
              ))}
            </div>
          </div>
        )}
        {tv?.line && v.phase !== "gameOver" && v.phase !== "lobby" && (
          <div className="watch-prompt">
            {fill(tv.line.prompt.text, tv.line.cards.map((c) => c.text))}
            <span className="pk">{spot?.name}'s line</span>
          </div>
        )}
        {tv && (v.phase === "react" || v.phase === "predict") && (
          <>
            <p className="watch-hint">
              {v.phase === "react" ? "Tap your honest reaction. The room sees the audience's at the Read." : "Get ready: when the timer flips, tap how it lands with you."}
            </p>
            <div className="watch-taps">
              {TEMP_REACTIONS.map((r) => (
                <button key={r} className={`temp-btn ${r} ${myTap === r ? "on" : ""}`} disabled={v.phase !== "react"} onClick={() => sendTap(r)}>
                  <span className="em">{REACTION_EMOJI[r]}</span>
                  <span className="lb">{TEMP_REACTION_LABELS[r]}</span>
                </button>
              ))}
            </div>
          </>
        )}
        {tv && v.phase === "read" && tv.counts && (
          <div className="watch-read">
            {TEMP_REACTIONS.map((r) => (
              <div key={r} className={`watch-read-row ${r === myTap ? "mine" : ""}`}>
                <span className="em">{REACTION_EMOJI[r]}</span>
                <span className="lb">{TEMP_REACTION_LABELS[r]}</span>
                <b className="num">{tv.counts![r]}</b>
                {tv.crowdCounts && (
                  <span className="crowd">
                    <Icon name="eye" size={12} /> {tv.crowdCounts[r]}
                  </span>
                )}
              </div>
            ))}
          </div>
        )}
        {!tv && v.prompt && v.phase !== "gameOver" && (
          <div className="watch-prompt">
            {v.phase === "reveal" && v.winningIndex != null ? fill(v.prompt.text, (v.submissions[v.winningIndex]?.cards ?? []).map((c) => c.text)) : v.prompt.text.replace(/_+/g, "_____")}
            <span className="pk">Pick {v.prompt.pick}</span>
          </div>
        )}
        {(v.phase === "judging" || v.phase === "reveal") && (
          <>
            {v.phase === "judging" && (
              <p className="watch-hint">Tap the answer you like best. The audience's favourite earns its player a bonus Card Point.</p>
            )}
            <div className="watch-answers">
              {v.submissions.map((sub) => {
                const won = v.phase === "reveal" && sub.index === v.winningIndex;
                const author = sub.playerId ? v.players.find((p) => p.id === sub.playerId) : undefined;
                return (
                  <button
                    key={sub.index}
                    className={`watch-answer ${myVote === sub.index ? "voted" : ""} ${won ? "won" : ""} ${v.phase === "reveal" && !won ? "dim" : ""}`}
                    disabled={v.phase !== "judging"}
                    onClick={() => sendVote(sub.index)}
                  >
                    <span className="txt">{(sub.cards ?? []).map((c) => c.text).join(" / ")}</span>
                    <span className="meta">
                      {author && <span>{author.name}</span>}
                      {(sub.crowd ?? 0) > 0 && (
                        <span>
                          <Icon name="eye" size={12} /> {sub.crowd}
                        </span>
                      )}
                      {myVote === sub.index && <span className="tag accent">Your vote</span>}
                    </span>
                  </button>
                );
              })}
            </div>
            {v.phase === "reveal" && v.winningIndex != null && v.prompt && (
              <ShareButton
                className="btn"
                round={{ prompt: v.prompt.text, answers: (v.submissions[v.winningIndex]?.cards ?? []).map((c) => c.text), winnerName: winner?.name ?? "Someone", judgeName: judge?.name }}
              />
            )}
          </>
        )}
        {v.phase === "gameOver" && (
          <div className="col" style={{ gap: 8 }}>
            {(v.history ?? [])
              .slice()
              .sort((a, b) => b.favourites * 3 + b.reactions + b.crowd * 2 - (a.favourites * 3 + a.reactions + a.crowd * 2))
              .slice(0, 3)
              .map((h) => (
                <div key={h.round} className="watch-prompt small">
                  {fill(h.prompt, h.answers)}
                  <span className="pk">{h.winnerName}</span>
                </div>
              ))}
          </div>
        )}
        {v.chat && v.chat.length > 0 && (
          <div className="paper watch-chat">
            <div className="eyebrow" style={{ marginBottom: 6 }}>
              Table chat
            </div>
            <ChatLog chat={v.chat} players={v.players} meId="" compact />
          </div>
        )}
      </div>
    </div>
  );
}
