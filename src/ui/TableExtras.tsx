// Things around the table: room chat, quick emotes, Card Point extras, reports and sharing.
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { EFFECTS, EMOTE_LABELS, EMOTES, PURCHASES, type ChatMessage, type EffectId, type Purchase, type PublicView } from "../../shared/types";
import { act, useGame } from "../game/store";
import { shareRound, type ShareRound } from "../lib/shareCard";
import { errorMessage, useUI } from "../lib/ui";
import { avatarColor, Modal } from "./common";
import { Icon } from "./icons";
import { nope } from "./Nope";
import { sfx } from "./sound";
import { useMyCardPoints } from "./WriteCard";

/** Close a popover when clicking anywhere outside `ref`. */
export function useOutside(ref: React.RefObject<HTMLElement | null>, open: boolean, close: () => void) {
  useEffect(() => {
    if (!open) return;
    const fn = (e: PointerEvent) => !ref.current?.contains(e.target as Node) && close();
    window.addEventListener("pointerdown", fn);
    return () => window.removeEventListener("pointerdown", fn);
  }, [open]);
}

/* ---------------------------------------------------------------- chat */

export function ChatLog({ chat, players, meId, compact }: { chat: ChatMessage[]; players: PublicView["players"]; meId: string; compact?: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  const last = chat.at(-1)?.seq;
  useLayoutEffect(() => {
    const el = ref.current;
    if (el) el.scrollTop = el.scrollHeight;
  }, [last]);
  return (
    <div className={`chat-log ${compact ? "compact" : ""}`} ref={ref}>
      {chat.length === 0 && <div className="chat-empty">No messages yet. Say hi!</div>}
      {chat.map((m) => {
        if (!m.by)
          return (
            <div key={m.key ?? m.seq} className="chat-sys">
              {m.text}
            </div>
          );
        const p = players.find((x) => x.id === m.by);
        return (
          <div key={m.key ?? m.seq} className={`chat-msg ${m.by === meId ? "mine" : ""}`}>
            <b style={{ color: avatarColor(p?.avatar ?? 0) }}>
              {m.by === meId ? "You" : m.name}
              {m.bot && <span className="chat-bot">bot</span>}
            </b>{" "}
            <span>{m.text}</span>
          </div>
        );
      })}
    </div>
  );
}

/** Round chat button with an unread count; opens the room chat. */
export function ChatDock({
  view,
  meId,
  placement = "hud",
  readOnly,
}: {
  view: PublicView;
  meId: string;
  placement?: "hud" | "lobby";
  /** watching: read the table's chat, no box to type in */
  readOnly?: boolean;
}) {
  const chat = view.chat ?? [];
  const [open, setOpen] = useState(false);
  const [seen, setSeen] = useState(() => chat.at(-1)?.seq ?? 0);
  const [text, setText] = useState("");
  const ref = useRef<HTMLDivElement>(null);
  const lastSeq = chat.at(-1)?.seq ?? 0;
  useEffect(() => {
    if (open) setSeen(lastSeq);
  }, [open, lastSeq]);
  const unread = open ? 0 : chat.filter((m) => m.seq > seen && m.by && m.by !== meId).length;
  const prevUnread = useRef(0);
  useEffect(() => {
    if (unread > prevUnread.current) sfx.select();
    prevUnread.current = unread;
  }, [unread]);
  // the newest message from someone else pops up beside the button for a few seconds
  const [peek, setPeek] = useState<ChatMessage | null>(null);
  const peeked = useRef(lastSeq);
  useEffect(() => {
    const m = chat.at(-1);
    if (!m || m.seq <= peeked.current) return;
    peeked.current = m.seq;
    if (open || !m.by || m.by === meId) return;
    setPeek(m);
    const t = window.setTimeout(() => setPeek((cur) => (cur?.seq === m.seq ? null : cur)), 5000);
    return () => window.clearTimeout(t);
  }, [lastSeq]);
  useEffect(() => {
    if (open) setPeek(null);
  }, [open]);
  if (!view.chat) return null; // older server

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    const t = text.trim();
    if (!t) return;
    if (nope(t)) return;
    setText("");
    act((c) => c.say(t));
  };
  return (
    <div className={`chat-dock ${placement}`} ref={ref}>
      {open && (
        <div className="chat-panel paper">
          <div className="row" style={{ marginBottom: 8 }}>
            <div className="eyebrow grow">{readOnly ? "Table chat" : "Room chat"}</div>
            <button className="icon-btn sm" title="Close" onClick={() => setOpen(false)}>
              <Icon name="close" size={14} />
            </button>
          </div>
          <ChatLog chat={chat} players={view.players} meId={meId} />
          {!readOnly && (
          <form className="chat-input" onSubmit={send}>
            <input
              autoFocus
              value={text}
              maxLength={200}
              placeholder="Say something…"
              onChange={(e) => setText(e.target.value)}
              onKeyDown={(e) => e.key === "Escape" && (e.stopPropagation(), setOpen(false))}
            />
            <button className="btn sm dark" disabled={!text.trim()} title="Send">
              <Icon name="send" size={16} />
            </button>
          </form>
          )}
        </div>
      )}
      {peek && !open && (
        <button key={peek.seq} className="chat-peek" onClick={() => setOpen(true)} title="Open chat" aria-live="polite">
          <span className="who" style={{ color: avatarColor(view.players.find((p) => p.id === peek.by)?.avatar ?? 0) }}>
            {peek.name}
            {peek.bot && <span className="bot-tag">bot</span>}
          </span>
          <span className="what">{peek.text}</span>
        </button>
      )}
      <button className={`dock-btn ${open ? "on" : ""}`} title="Chat" aria-label="Chat" onClick={() => setOpen(!open)}>
        <Icon name="chat" size={20} />
        {unread > 0 && <span className="badge num">{unread > 9 ? "9+" : unread}</span>}
      </button>
    </div>
  );
}

/* ---------------------------------------------------------------- emotes */

export function EmoteButton() {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useOutside(ref, open, () => setOpen(false));
  const supported = useGame((g) => !!g.view?.emotes);
  if (!supported) return null;
  return (
    <div className="pop-wrap" ref={ref}>
      <button className={`dock-btn ${open ? "on" : ""}`} title="Emotes" aria-label="Emotes" onClick={() => setOpen(!open)}>
        <Icon name="emote" size={20} />
      </button>
      {open && (
        <div className="emote-pop">
          {EMOTES.map((e) => (
            <button
              key={e}
              data-sfx="none"
              title={EMOTE_LABELS[e]}
              onClick={() => {
                setOpen(false);
                sfx.select();
                act((c) => c.emote(e));
              }}
            >
              <span className="em">{e}</span>
              <span className="lb">{EMOTE_LABELS[e]}</span>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

/* ---------------------------------------------------------------- extras */

const EXTRAS: { item: Purchase; name: string; desc: string; icon: Parameters<typeof Icon>[0]["name"] }[] = [
  { item: "swap", name: "New hand", desc: "Throw your hand away and draw a fresh one", icon: "swap" },
  { item: "double", name: "Second answer", desc: "Play two answers this round; the judge picks from both", icon: "cards" },
  { item: "blank", name: "Blank card", desc: "Write a one-off answer straight into your hand", icon: "edit" },
];

/** Why an extra can't be bought right now (or null if it can). */
function blocked(item: Purchase, v: PublicView, meId: string, handSize: number, playedCount: number): string | null {
  const me = v.players.find((p) => p.id === meId);
  if (!me) return "You're not playing";
  if (me.waiting) return "You're dealt in next round";
  const inRound = v.phase === "choosing" || v.phase === "submitting";
  if (!inRound) return "During a round";
  if (item === "swap" && playedCount > 0) return "You've already played";
  if (item === "double") {
    if (v.phase !== "submitting") return "Once the prompt is down";
    if (v.czarId === meId) return "The judge doesn't play";
    if (v.doubles?.includes(meId)) return "Already bought";
    const pick = v.prompt?.pick ?? 1;
    if (handSize - (playedCount ? 0 : pick) < pick) return "Not enough cards";
  }
  return null;
}

export function ExtrasButton() {
  const { view, meId, hand, mySubmitted } = useGame();
  const points = useMyCardPoints();
  const ui = useUI();
  const [open, setOpen] = useState(false);
  const [blank, setBlank] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useOutside(ref, open, () => (setOpen(false), setBlank(null)));
  const [cooling, setCooling] = useState(false);
  if (!view || !view.doubles) return null; // older server
  const me = view.players.find((p) => p.id === meId && !p.isBot);
  const play = async (id: EffectId) => {
    setBusy(true);
    await act((c) => c.effect(id));
    setBusy(false);
    if (!useGame.getState().error) {
      setOpen(false);
      // one at a time: the server allows another a few seconds later
      setCooling(true);
      window.setTimeout(() => setCooling(false), 4000);
    }
  };
  const buy = async (item: Purchase, text?: string) => {
    setBusy(true);
    await act((c) => c.buy(item, text));
    setBusy(false);
    if (!useGame.getState().error) {
      sfx.point();
      setOpen(false);
      setBlank(null);
      ui.showToast(item === "swap" ? "Fresh hand dealt." : item === "double" ? "Play a second answer this round." : "Your card is in your hand.");
    }
  };
  return (
    <div className="pop-wrap" ref={ref}>
      <button className={`dock-btn ${open ? "on" : ""}`} title="Extras (Card Points)" aria-label="Extras" onClick={() => setOpen(!open)}>
        <Icon name="sparkle" size={20} />
      </button>
      {open && (
        <div className="extras-pop paper">
          <div className="row" style={{ marginBottom: 8 }}>
            <div className="eyebrow grow">Extras</div>
            <span className="tag mustard num">{points} pts</span>
          </div>
          {EXTRAS.map((x) => {
            const why = blocked(x.item, view, meId, hand.length, mySubmitted.length);
            const cost = PURCHASES[x.item];
            const poor = points < cost;
            return (
              <div key={x.item} className="extra">
                <button
                  className="tile flat click extra-btn"
                  disabled={!!why || poor || busy}
                  onClick={() => (x.item === "blank" ? setBlank(blank === null ? "" : null) : buy(x.item))}
                >
                  <Icon name={x.icon} size={20} />
                  <span className="grow" style={{ textAlign: "left" }}>
                    <b>{x.name}</b>
                    <small>{why ?? (poor ? `Needs ${cost} Card Points` : x.desc)}</small>
                  </span>
                  <span className="tag num">{cost}</span>
                </button>
                {x.item === "blank" && blank !== null && (
                  <form
                    className="chat-input"
                    onSubmit={(e) => {
                      e.preventDefault();
                      const t = blank.trim();
                      if (t.length < 2 || nope(t)) return;
                      buy("blank", t);
                    }}
                  >
                    <input autoFocus maxLength={140} placeholder="Your answer card…" value={blank} onChange={(e) => setBlank(e.target.value.replace(/_/g, ""))} />
                    <button className="btn sm dark" disabled={blank.trim().length < 2 || busy}>
                      Add
                    </button>
                  </form>
                )}
              </div>
            );
          })}
          {view.effects && (
            <>
              <div className="row" style={{ margin: "12px 0 6px" }}>
                <div className="eyebrow grow">Effects for the whole table</div>
              </div>
              <div className="fx-grid">
                {(Object.keys(EFFECTS) as EffectId[]).map((id) => {
                  const fx = EFFECTS[id];
                  const poor = points < fx.cost;
                  return (
                    <button
                      key={id}
                      data-sfx="none"
                      className="fx-btn"
                      disabled={poor || busy || !me || cooling}
                      title={poor ? `Needs ${fx.cost} Card Point${fx.cost === 1 ? "" : "s"}` : `${fx.name}: everyone ${fx.kind === "sound" ? "hears" : "sees"} it`}
                      onClick={() => play(id)}
                    >
                      <span className="em">{fx.icon}</span>
                      <span className="lb">{fx.name}</span>
                      <span className="tag num">{fx.cost}</span>
                    </button>
                  );
                })}
              </div>
            </>
          )}
        </div>
      )}
    </div>
  );
}

/* ---------------------------------------------------------------- reports */

const REASONS = ["Hateful or harassing", "Sexual content in a non-18+ game", "Personal information", "Spam", "Something else"];

/** Ask why, then send a report. `onReport` does the sending. */
export function ReportModal({ what, onReport, onClose }: { what: string; onReport: (reason: string) => Promise<void>; onClose: () => void }) {
  const [reason, setReason] = useState(REASONS[0]);
  const [busy, setBusy] = useState(false);
  const ui = useUI();
  return (
    <Modal onClose={onClose} title="Report" eyebrow={what}>
      <p className="muted" style={{ margin: "0 0 14px", fontWeight: 600, lineHeight: 1.45, fontSize: 14 }}>
        Reports go to the people who run Read The Room. Cards written by players are taken out of the room when the host reports them, or when two players do.
      </p>
      <div className="col" style={{ gap: 8, marginBottom: 18 }}>
        {REASONS.map((r) => (
          <label key={r} className={`tile ${reason === r ? "sel" : "flat"} click`} style={{ padding: "9px 12px", display: "flex", gap: 10, alignItems: "center", fontWeight: 750 }}>
            <input type="radio" name="reason" checked={reason === r} onChange={() => setReason(r)} />
            {r}
          </label>
        ))}
      </div>
      <div className="row" style={{ justifyContent: "flex-end" }}>
        <button className="btn" onClick={onClose}>
          Cancel
        </button>
        <button
          className="btn primary"
          disabled={busy}
          onClick={async () => {
            setBusy(true);
            try {
              await onReport(reason);
              ui.showToast("Thanks. Reported.");
              onClose();
            } catch (e) {
              ui.showToast(errorMessage(e));
              setBusy(false);
            }
          }}
        >
          <Icon name="flag" size={16} />
          Report
        </button>
      </div>
    </Modal>
  );
}

/* ---------------------------------------------------------------- sharing */

export function ShareButton({ round, label = "Share", className = "btn sm" }: { round: ShareRound; label?: string; className?: string }) {
  const ui = useUI();
  const [busy, setBusy] = useState(false);
  return (
    <button
      className={className}
      disabled={busy}
      title="Share this card as an image"
      onClick={async () => {
        setBusy(true);
        try {
          const msg = await shareRound(round);
          if (msg) ui.showToast(msg);
        } catch (e) {
          ui.showToast(errorMessage(e));
        } finally {
          setBusy(false);
        }
      }}
    >
      <Icon name="share" size={15} />
      {label}
    </button>
  );
}
