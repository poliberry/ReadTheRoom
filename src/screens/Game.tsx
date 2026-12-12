import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { useToastsAtTop } from "../lib/toastsAtTop";
import { EMOTE_LABELS, REACTIONS, type CardPointAward, type PublicView, type ResponseCard } from "../../shared/types";
import { act, useGame } from "../game/store";
import { serverOffset, watchLink } from "../lib/api";
import { useSettings } from "../lib/settings";
import { useAuth } from "../lib/auth";
import { errorMessage, useUI } from "../lib/ui";
import { TableScene, type PileTag, type Seats } from "../three/TableScene";
import { Avatar, Modal } from "../ui/common";
import { Confetti } from "../ui/Confetti";
import { Icon } from "../ui/icons";
import { EffectsLayer } from "../ui/Effects";
import { sfx } from "../ui/sound";
import { CardPointsButton, WriteCardButton, WriteCardModal } from "../ui/WriteCard";
import { ConnDot } from "../ui/ConnDot";
import { ChatDock, EmoteButton, ExtrasButton, ReportModal, ShareButton } from "../ui/TableExtras";
import { SoundboardButton } from "../ui/Soundboard";
import { focusFirst, onPad, rumble, usePad, type GlyphName } from "../lib/pad";
import { Glyph, GlyphHint } from "../ui/Glyph";
import { TempHud, tempPlateStatus, useTemperature } from "./Temperature";

/** What the keyboard / controller cursor can be on. */
type Target = { kind: "hand" | "choice" | "pile"; key: string; index: number; id?: string };

/** Watching a room you're not in (the bot arena): the table as the players see it, read-only. */
export type WatchSource = { view: PublicView; code: string; live: boolean; onExit: () => void };
const NO_CARDS: ResponseCard[] = [];

export function Game({ watch }: { watch?: WatchSource } = {}) {
  const game = useGame();
  const { ctl, room, connection } = game;
  const spectator = !!watch;
  const view = watch ? watch.view : game.view;
  const hand = watch ? NO_CARDS : game.hand;
  const meId = watch ? "" : game.meId;
  const mySubmitted = watch ? NO_CARDS : game.mySubmitted;
  const tempMine = watch ? null : game.temp;
  const online = spectator || ctl?.mode === "online";
  const settings = useSettings();
  const ui = useUI();
  const [selected, setSelected] = useState<string[]>([]);
  const [judgePick, setJudgePick] = useState<number | null>(null);
  const paused = useUI((s) => s.paused);
  const setPaused = useUI((s) => s.setPaused);
  useEffect(() => () => setPaused(false), []);
  const [confirmLeave, setConfirmLeave] = useState(false);
  const [confirmEnd, setConfirmEnd] = useState(false);
  const [writing, setWriting] = useState(false);
  const [busy, setBusy] = useState(false);
  const roundKey = view ? `${view.round}-${view.phase}` : "";

  // the keyboard / controller cursor over the cards you can pick, the action bar mode and the emoji picker
  const [cursor, setCursor] = useState(-1);
  const [hudMode, setHudMode] = useState(false);
  const [picker, setPicker] = useState<number | null>(null);
  const input = usePad((s) => s.input);

  useEffect(() => {
    setSelected([]);
    setJudgePick(null);
    setCursor(-1);
    setPicker(null);
  }, [roundKey]);

  useSounds(view, meId);
  // Room Temperature: its own phases, laid out on the same table
  const temp = useTemperature(view, hand, meId, tempMine, spectator);

  // Card Points toasts: everything you were awarded since the last update, in one message
  const awardSeq = useRef(view?.lastAward?.seq ?? 0);
  useEffect(() => {
    const fresh = (view?.awards ?? (view?.lastAward ? [view.lastAward] : [])).filter((a) => a.seq > awardSeq.current);
    if (!fresh.length) return;
    awardSeq.current = Math.max(...fresh.map((a) => a.seq));
    const msg = awardMessage(fresh.filter((a) => a.playerId === meId));
    if (msg) setTimeout(() => ui.showToast(msg), 900);
  }, [view?.lastAward?.seq]);

  const me = view?.players.find((p) => p.id === meId);
  const isJudge = view?.czarId === meId;
  const pick = view?.prompt?.pick ?? 1;
  const canPlay = !!view && !spectator && view.phase === "submitting" && !isJudge && !me?.submitted && !me?.waiting;
  const canJudge = !!view && !spectator && view.phase === "judging" && isJudge;
  const canChoose = !!view && !spectator && view.phase === "choosing" && isJudge;

  const run = async (fn: () => Promise<void>) => {
    if (busy) return;
    setBusy(true);
    try {
      await fn();
    } finally {
      setBusy(false);
    }
  };
  const toggleCard = (id: string) => {
    if (!canPlay) return;
    sfx.select();
    setSelected((cur) => {
      if (cur.includes(id)) return cur.filter((c) => c !== id);
      if (pick === 1) return [id];
      if (cur.length >= pick) return [...cur.slice(1), id];
      return [...cur, id];
    });
  };
  const playCards = (ids = selected) => {
    if (!canPlay || ids.length !== pick) return;
    sfx.play();
    run(() => act((c) => c.submit(ids)));
  };
  // the judge's two picks share one selection: the prompt (choosing) and the winner (judging)
  const chooseSubmission = (i: number) => {
    if (!canJudge && !canChoose) return;
    sfx.select();
    setJudgePick(i);
  };
  const crown = (index = judgePick) => {
    if (index === null || index < 0) return;
    if (canChoose) {
      sfx.play();
      run(() => act((c) => c.choosePrompt(index)));
    } else if (canJudge) run(() => act((c) => c.judge(index)));
  };
  // the cursor moves over your hand while you play, the prompt choices or played cards while you
  // judge, the played cards (to favourite or react) for everyone else
  const targets: Target[] = !view || spectator
    ? []
    : canPlay
      ? hand.map((c, i) => ({ kind: "hand" as const, key: c.id, index: i, id: c.id }))
      : canChoose
        ? view.promptChoices.map((p, i) => ({ kind: "choice" as const, key: `choice-${p.id}`, index: i }))
        : view.phase === "judging" || view.phase === "reveal"
          ? view.submissions.flatMap((sub, i) => (sub.cards ? [{ kind: "pile" as const, key: `pile-${view.round}-${i}-0`, index: i }] : []))
          : [];
  const cur = Math.min(cursor, targets.length - 1);
  const target = cur >= 0 ? targets[cur] : null;
  const blocked = !!ui.overlay || confirmLeave || confirmEnd || writing;
  const free = !blocked && !paused && !hudMode && picker === null;
  const moveCursor = (step: number) => {
    if (!targets.length) return;
    const next = cur < 0 ? (step > 0 ? 0 : targets.length - 1) : Math.max(0, Math.min(targets.length - 1, cur + step));
    setCursor(next);
    const t = targets[next];
    // the judge's pick follows the cursor
    if ((canJudge || canChoose) && t.kind !== "hand") chooseSubmission(t.index);
    else sfx.hover?.();
  };
  const selectAtCursor = () => {
    if (!target) return moveCursor(1);
    if (target.kind === "hand") toggleCard(target.id!);
    else if (canJudge || canChoose) chooseSubmission(target.index);
  };
  const confirm = () => {
    if (canPlay) {
      // nothing picked yet: play the card under the cursor (a one-card prompt)
      if (!selected.length && pick === 1 && target?.kind === "hand") playCards([target.id!]);
      else playCards(selected);
    } else if (canJudge || canChoose) crown(judgePick);
  };
  const openChat = () => document.querySelector<HTMLButtonElement>(".hud-top-left .chat-dock .dock-btn:not(.on)")?.click();
  const exitHud = () => {
    // close any pop-out left open, and let go of the focus
    document.querySelectorAll<HTMLButtonElement>(".hud-top-left .dock-btn.on").forEach((b) => b.click());
    (document.activeElement as HTMLElement | null)?.blur?.();
    setHudMode(false);
  };
  const leave = () => (watch ? watch.onExit() : act((c) => c.leave()));
  const requestLeave = () => (settings.confirmLeave && !spectator ? setConfirmLeave(true) : leave());

  // keyboard: 1-9 select, Enter play/crown, Esc pause
  const keyState = useRef({
    canPlay,
    canJudge,
    canChoose,
    hand,
    selected,
    judgePick,
    view,
    paused,
    overlay: ui.overlay,
    confirmLeave: confirmLeave || confirmEnd || writing,
    temp: null as typeof temp,
    pad: null as null | { free: boolean; hudMode: boolean; picker: number | null; target: Target | null; moveCursor: (n: number) => void; selectAtCursor: () => void; confirm: () => void },
  });
  keyState.current = {
    canPlay,
    canJudge,
    canChoose,
    hand,
    selected,
    judgePick,
    view,
    paused,
    overlay: ui.overlay,
    confirmLeave: confirmLeave || confirmEnd || writing,
    temp,
    pad: { free, hudMode, picker, target, moveCursor, selectAtCursor, confirm },
  };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const k = keyState.current;
      const t = e.target as HTMLElement | null;
      if (t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.isContentEditable)) return;
      if (k.overlay || k.confirmLeave) return;
      if (e.key === "Escape") {
        setPaused(!useUI.getState().paused);
        return;
      }
      if (k.paused) return;
      if (k.temp?.key(e)) {
        e.preventDefault();
        return;
      }
      const pad = k.pad!;
      const onButton = !!t && (t.tagName === "BUTTON" || t.tagName === "A");
      if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        if (!pad.free || onButton) return;
        e.preventDefault();
        pad.moveCursor(e.key === "ArrowLeft" ? -1 : 1);
        return;
      }
      if (e.key === " " && !onButton) {
        e.preventDefault();
        pad.selectAtCursor();
        return;
      }
      if (e.key === "Backspace" && k.canPlay && k.selected.length) {
        sfx.back?.();
        setSelected([]);
        return;
      }
      const letter = e.key.toLowerCase();
      if (!e.ctrlKey && !e.metaKey && !e.altKey && (letter === "f" || letter === "r") && pad.target?.kind === "pile") {
        if (letter === "f") {
          sfx.select();
          act((c) => c.favourite(pad.target!.index));
        } else setPicker(pad.target.index);
        return;
      }
      if (!e.ctrlKey && !e.metaKey && !e.altKey && letter === "c") {
        e.preventDefault(); // (don't type the c into the chat box it opens)
        openChat();
        return;
      }
      const n = Number(e.key);
      if (n >= 1 && n <= 9) {
        if (k.canPlay && k.hand[n - 1]) toggleCard(k.hand[n - 1].id);
        else if (k.canJudge && k.view && n - 1 < k.view.submissions.length) chooseSubmission(n - 1);
        else if (k.canChoose && k.view && n - 1 < k.view.promptChoices.length) chooseSubmission(n - 1);
      } else if (e.key === "Enter") {
        pad.confirm();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  });

  // the controller (src/lib/pad.ts): buttons the menus don't take
  const padState = useRef({ fromChat: false });
  useEffect(() =>
    onPad((a) => {
      const k = keyState.current;
      const pad = k.pad!;
      if (k.overlay || k.confirmLeave) return false; // a dialog's: the menu default
      if (k.paused) {
        if (a === "back" || a === "pause") {
          setPaused(false);
          return true;
        }
        return false;
      }
      if (pad.picker !== null) {
        if (a === "back") {
          setPicker(null);
          return true;
        }
        return false;
      }
      if (pad.hudMode) {
        if (a === "back" || a === "hud") exitHud();
        else if (a === "pause") {
          exitHud();
          setPaused(true);
        } else return false; // moving along the bar, pressing: the menu default
        return true;
      }
      if (k.temp?.pad(a)) return true;
      const t = pad.target;
      switch (a) {
        case "left":
        case "right":
          pad.moveCursor(a === "left" ? -1 : 1);
          return true;
        case "select":
          pad.selectAtCursor();
          return true;
        case "confirm":
          pad.confirm();
          return true;
        case "back":
          if (k.canPlay && k.selected.length) {
            sfx.back?.();
            setSelected([]);
          }
          return true;
        case "favourite":
          if (t?.kind === "pile") {
            sfx.select();
            act((c) => c.favourite(t.index));
          }
          return true;
        case "react":
          if (t?.kind === "pile") setPicker(t.index);
          return true;
        case "chat":
          setHudMode(true);
          padState.current.fromChat = true;
          openChat();
          return true;
        case "hud":
          setHudMode(true);
          padState.current.fromChat = false;
          requestAnimationFrame(() => focusFirst());
          return true;
        case "pause":
          setPaused(true);
          return true;
      }
      return true;
    }),
  []);
  // closing the chat opened from the cards goes back to them
  useEffect(() => {
    if (!hudMode || !padState.current.fromChat) return;
    const id = window.setInterval(() => {
      if (document.querySelector(".hud-top-left .chat-dock .dock-btn.on")) return;
      window.clearInterval(id);
      padState.current.fromChat = false;
      setHudMode(false);
    }, 250);
    return () => window.clearInterval(id);
  }, [hudMode]);
  // the mouse takes over: back to the cards
  useEffect(() => {
    if (input === "mouse") setHudMode(false);
  }, [input]);

  if (!view || (!ctl && !spectator)) return null;

  // the top of your hand, as a share of the window's height: the banner, the big button and your
  // plate sit just above it (the layout's hand: lowered once you've played or while you judge, put
  // away while judging and at the reveal)
  const handUp = (view.phase === "choosing" || view.phase === "submitting") && !!me && !me.waiting && hand.length > 0;
  // (Room Temperature: your hand is up only while you build a line; it waits lowered during the pitch)
  const handLine = temp ? (temp.hud.step === "cards" ? 0.21 : view.phase === "pitch" && hand.length ? 0.0825 : 0) : !handUp ? 0 : isJudge || me?.submitted ? 0.0825 : 0.21;
  useToastsAtTop();

  // the buttons that do something now, over the big button (keyboard or controller, tips on)
  const padHints: [GlyphName, string][] = [];
  if (input !== "mouse" && settings.tableHints && view.phase !== "gameOver" && !blocked && !paused) {
    if (hudMode) padHints.push(["accept", "Press"], ["cancel", "Back to the cards"]);
    else if (spectator) padHints.push(["chat", "Chat"], ["pause", "Menu"]);
    else if (temp) {
      if (temp.hud.step === "prompt") padHints.push(["move", "Pick"], ["confirm", "Use prompt"]);
      else if (temp.hud.step === "cards") padHints.push(["move", "Move"], ["select", "Pick"], ["confirm", "Pitch"], ["back", "Other prompt"]);
      padHints.push(["chat", "Chat"], ["hud", "Action bar"]);
    } else if (picker === null) {
      if (canPlay) padHints.push(["move", "Move"], ["select", "Pick"], ["confirm", "Play"], ["back", "Clear"]);
      else if (canJudge || canChoose) padHints.push(["move", "Pick"], ["confirm", canJudge ? "Crown" : "Use prompt"]);
      else if (targets.length) padHints.push(["move", "Move"], ["favourite", "Favourite"], ["react", "React"]);
      padHints.push(["chat", "Chat"], ["hud", "Action bar"]);
    }
  }

  return (
    <div className="screen" style={{ ["--hand-line" as string]: `${handLine * 100}vh` }}>
      <TableScene
        view={temp ? temp.tableView : view}
        hand={hand}
        meId={meId}
        mySubmitted={mySubmitted}
        selected={temp ? temp.selected : selected}
        judgePick={temp ? temp.judgePick : judgePick}
        onHandClick={temp ? temp.onHandClick : toggleCard}
        onHandDoubleClick={(id) => (temp ? settings.doubleClickPlay && temp.onHandDoubleClick(id) : settings.doubleClickPlay && pick === 1 && canPlay && playCards([id]))}
        onJudgeClick={temp ? temp.onJudgeClick : chooseSubmission}
        onJudgeDoubleClick={(i) => (temp ? settings.doubleClickPlay && temp.onJudgeDoubleClick(i) : settings.doubleClickPlay && (canJudge || canChoose) && crown(i))}
        pointed={input !== "mouse" && free ? (temp ? temp.pointed : target ? target.key : null) : null}
        renderSeats={(seats) => <Plates view={view} meId={meId} seats={seats} />}
        renderTags={(tags) => (
          <PileTags
            tags={tags}
            view={view}
            meId={meId}
            mySubmitted={mySubmitted}
            readOnly={spectator}
            picker={picker}
            setPicker={setPicker}
            onReact={(i, e) => act((c) => c.react(i, e))}
            onFavourite={(i) => {
              sfx.select();
              act((c) => c.favourite(i));
            }}
          />
        )}
      />
      <div className="rotate-hint">
        <Icon name="refresh" size={16} /> Turn your phone sideways for a bigger table
      </div>
      <div className="hud">
        <div className="hud-top-left" {...(hudMode ? { "data-pad-scope": "" } : {})}>
          <button className="icon-btn" title="Menu (Esc)" onClick={() => setPaused(true)}>
            <Icon name="pause" />
          </button>
          {spectator && (
            <span className="tag ghost watching-tag" title="You're watching: the bots play on their own">
              <Icon name="eye" size={13} /> {view.arena ? "Bot arena" : "Watching"}
            </span>
          )}
          {room && !spectator && (
            <span
              className="tag ghost"
              style={{
                fontSize: 12,
                padding: "6px 9px",
                letterSpacing: "0.2em",
              }}
            >
              {room.code}
            </span>
          )}
          {spectator ? <ConnDot state={watch!.live ? "live" : "polling"} /> : online && <ConnDot state={connection} />}
          {view.audience > 0 && (
            <span className="tag ghost" style={{ padding: "6px 9px" }} title="People watching by link">
              <Icon name="eye" size={13} /> {view.audience}
            </span>
          )}
          {/* the action bar: each button's pop-out opens below it */}
          <div className="side-dock">
            <ChatDock view={view} meId={meId} readOnly={spectator} />
            {!spectator && (
              <>
                <EmoteButton />
                {view.phase !== "gameOver" && <ExtrasButton />}
                {view.phase !== "gameOver" && <WriteCardButton onClick={() => setWriting(true)} />}
                <SoundboardButton />
              </>
            )}
          </div>
        </div>
        <EffectsLayer effects={view.effects} players={view.players} />
        <div className="hud-top-right">
          <div className="deck-info">
            <span>Round {view.round}</span>
            <span>First to {view.settings.pointsToWin}</span>
          </div>
          <Timer deadline={view.deadline} phase={view.phase} />
        </div>

        {temp && (
          <TempHud
            t={temp.hud}
            hints={settings.tableHints}
            input={input}
            padHints={
              padHints.length > 0 && (
                <div className="pad-hints">
                  {padHints.map(([g, text]) => (
                    <GlyphHint key={g} name={g} text={text} />
                  ))}
                </div>
              )
            }
          />
        )}
        {!temp && (canPlay || canJudge || canChoose || padHints.length > 0) && (
          <div className="action-dock" key={view.phase}>
            {padHints.length > 0 && (
              <div className="pad-hints">
                {padHints.map(([g, text]) => (
                  <GlyphHint key={g} name={g} text={text} />
                ))}
              </div>
            )}
            {canPlay && pick > 1 && (
              <div className="row" style={{ gap: 8 }}>
                <span className="hint">
                  {selected.length}/{pick} chosen
                </span>
                <div className="pick-pips">
                  {Array.from({ length: pick }, (_, i) => (
                    <i key={i} className={i < selected.length ? "on" : ""} />
                  ))}
                </div>
              </div>
            )}
            {settings.tableHints && input === "mouse" && (canPlay || canJudge || canChoose) && (
              <span className="hint">
                <Glyph name="confirm" size={20} /> to confirm
              </span>
            )}
            {canPlay && (
              <button data-sfx="none" className="btn primary lg" disabled={selected.length !== pick || busy} onClick={() => playCards()}>
                {pick > 1 ? `Play ${pick} cards` : "Play card"}
                <Icon name="play" size={20} />
              </button>
            )}
            {canChoose && (
              <button data-sfx="none" className="btn mustard lg" disabled={judgePick === null || busy} onClick={() => crown()}>
                <Icon name="play" size={20} />
                Use this prompt
              </button>
            )}
            {canJudge && (
              <button data-sfx="none" className="btn mustard lg" disabled={judgePick === null || busy} onClick={() => crown()}>
                <Icon name="crown" size={22} />
                Crown winner
              </button>
            )}
          </div>
        )}

        {/* the phase banner sits just above your hand (or at the bottom), over the reveal's answer */}
        {!temp && <div className="bottom-stack">
          <Callout view={view} meId={meId} spectator={spectator} pick={pick} hints={settings.tableHints} mineCount={mySubmitted.length} />
          {view.phase === "reveal" && view.winningIndex !== null && view.prompt && <Reveal view={view} meId={meId} />}
        </div>}

      </div>

      {view.phase === "gameOver" && !writing && <Results view={view} meId={meId} spectator={spectator} onLeave={leave} onWrite={() => setWriting(true)} />}
      {writing && <WriteCardModal onClose={() => setWriting(false)} />}
      {view.phase === "reveal" && view.roundWinnerId === meId && <Confetti />}

      {paused && !ui.overlay && !confirmLeave && !confirmEnd && (
        <PauseMenu
          online={online}
          spectator={spectator}
          onAudience={
            watch
              ? () => {
                  navigator.clipboard?.writeText(watchLink(watch.code)).catch(() => {});
                  ui.showToast("Link copied. Anyone with it can watch the bots.");
                }
              : room
                ? () => {
                    navigator.clipboard?.writeText(watchLink(room.code)).catch(() => {});
                    ui.showToast("Audience link copied. Anyone with it can watch and vote from their phone.");
                  }
                : undefined
          }
          onResume={() => setPaused(false)}
          onSettings={() => ui.open("settings")}
          onHelp={() => ui.open("help")}
          onEnd={view && view.hostId === meId && !spectator && view.phase !== "lobby" && view.phase !== "gameOver" ? () => setConfirmEnd(true) : undefined}
          onLeave={requestLeave}
        />
      )}
      {confirmEnd && (
        <Modal onClose={() => setConfirmEnd(false)} title="End the game?" eyebrow={online ? "Online game" : "Offline game"}>
          <p className="muted" style={{ margin: "0 0 20px", fontWeight: 600, lineHeight: 1.45 }}>
            Everyone goes to the results. Nobody wins: the scores stand as they are, and you can play again from there.
          </p>
          <div className="row" style={{ justifyContent: "flex-end" }}>
            <button className="btn" onClick={() => setConfirmEnd(false)}>
              Keep playing
            </button>
            <button
              className="btn primary"
              onClick={async () => {
                try {
                  await ctl?.endGame();
                  setConfirmEnd(false);
                  setPaused(false);
                } catch (e) {
                  ui.showToast(errorMessage(e));
                }
              }}
            >
              <Icon name="flag" size={18} />
              End game
            </button>
          </div>
        </Modal>
      )}
      {confirmLeave && (
        <Modal onClose={() => setConfirmLeave(false)} title="Leave game?" eyebrow={online ? "Online game" : "Offline game"}>
          <p className="muted" style={{ margin: "0 0 20px", fontWeight: 600, lineHeight: 1.45 }}>
            {online ? "A bot will play for you. You can rejoin from the main menu." : "Your progress in this game will be lost."}
          </p>
          <div className="row" style={{ justifyContent: "flex-end" }}>
            <button className="btn" onClick={() => setConfirmLeave(false)}>
              Stay
            </button>
            <button className="btn primary" onClick={leave}>
              <Icon name="door" size={18} />
              Leave
            </button>
          </div>
        </Modal>
      )}
    </div>
  );
}

/* ---------------------------------------------------------------- plates */

function Plates({ view, meId, seats }: { view: PublicView; meId: string; seats: Seats }) {
  // your plate sits by your hand: it steps back too when a card you lift comes over it
  const mePlate = useRef<HTMLDivElement>(null);
  const [meUnder, setMeUnder] = useState(false);
  useLayoutEffect(() => {
    const r = mePlate.current?.getBoundingClientRect();
    setMeUnder(!!r && seats.blockers.some(([bx, by, bw, bh]) => r.right > bx && r.left < bx + bw && r.bottom > by && r.top < by + bh));
  }, [seats.blockers]);
  // remember scores to show +1 pops
  const prevScores = useRef<Record<string, number>>({});
  const [pops, setPops] = useState<Record<string, { at: number; n: number }>>({});
  useEffect(() => {
    const next: Record<string, number> = {};
    const gained: Record<string, { at: number; n: number }> = {};
    for (const p of view.players) {
      next[p.id] = p.score;
      const before = prevScores.current[p.id];
      if (before !== undefined && p.score > before) gained[p.id] = { at: Date.now(), n: p.score - before };
    }
    prevScores.current = next;
    if (Object.keys(gained).length) {
      sfx.point();
      setPops((cur) => ({ ...cur, ...gained }));
    }
  }, [view.players]);

  // emotes show over the plate for a few seconds
  const [, redraw] = useState(0);
  const latest = useMemo(() => {
    const out: Record<string, { emote: string; seq: number; at: number; key?: string }> = {};
    for (const e of view.emotes ?? []) out[e.by] = e;
    return out;
  }, [view.emotes]);
  const nowServer = Date.now() + serverOffset;
  const live = Object.values(latest).filter((e) => nowServer - e.at < EMOTE_SHOW_MS);
  const nextExpiry = live.length ? Math.min(...live.map((e) => e.at + EMOTE_SHOW_MS)) - nowServer : 0;
  useEffect(() => {
    if (!live.length) return;
    const t = window.setTimeout(() => redraw((n) => n + 1), Math.max(50, nextExpiry + 20));
    return () => window.clearTimeout(t);
  });
  const lastEmote = useRef(0);
  useEffect(() => {
    const top = Math.max(0, ...(view.emotes ?? []).filter((e) => e.by !== meId).map((e) => e.seq));
    if (lastEmote.current && top > lastEmote.current) sfx.select();
    lastEmote.current = top;
  }, [view.emotes]);

  return (
    <div className="plates">
      {view.players.map((p) => {
        // each plate sits at the player's seat, in front of their fan of cards; yours sits by your hand
        const spot = seats.spots.find((x) => x.id === p.id);
        const me = p.id === meId;
        if (!me && !spot) return null;
        const x = spot ? Math.min(Math.max(spot.x, 90), window.innerWidth - 90) : 0;
        const y = spot ? Math.max(spot.y - 16, 64) : 0; // over the foot of their fan, out on the rail
        // a plate under the cards held up to you steps back so the cards read
        const under = me ? meUnder : seats.blockers.some(([bx, by, bw, bh]) => x + 70 > bx && x - 70 < bx + bw && y + 44 > by && y < by + bh);
        const judge = p.id === view.czarId && view.phase !== "gameOver";
        const won = (view.phase === "reveal" || view.phase === "gameOver") && view.roundWinnerId === p.id;
        let status: React.ReactNode = "";
        let done = false;
        if (judge) status = view.phase === "judging" || view.phase === "choosing" ? "Picking" : "Judge";
        else if (view.phase === "submitting") {
          if (p.submitted) {
            status = (
              <>
                <Icon name="check" size={12} strokeWidth={3} /> Played
              </>
            );
            done = true;
          } else
            status = (
              <>
                Choosing
                <span className="thinking">
                  <i />
                  <i />
                  <i />
                </span>
              </>
            );
        } else if (won) status = "+1 point";
        else if (!p.connected) status = "Away";
        const ts = tempPlateStatus(view, p.id);
        if (ts) {
          status = ts.done && view.phase !== "read" ? (
            <>
              <Icon name="check" size={12} strokeWidth={3} /> {ts.text}
            </>
          ) : (
            ts.text
          );
          done = ts.done;
          if (!ts.text && !p.connected) status = "Away";
        }
        if (p.waiting && !judge) status = "Next round";
        const em = latest[p.id] && nowServer - latest[p.id].at < EMOTE_SHOW_MS ? latest[p.id] : null;
        return (
          <div
            key={p.id}
            className={`plate ${me ? "me" : ""} ${seats.spots.length >= 6 ? "packed" : ""} ${judge ? "judge" : ""} ${won ? "won" : ""} ${p.connected ? "" : "away"} ${under ? "under" : ""}`}
            style={me ? undefined : { left: x, top: y }}
            ref={me ? mePlate : undefined}
          >
            {judge && (
              <span className="tag accent judge-tab">
                <Icon name={view.temperature ? "sparkle" : "crown"} size={11} strokeWidth={2.6} />
                {view.temperature ? "Spotlight" : "Judge"}
              </span>
            )}
            <Avatar index={p.avatar} name={p.name} photo={p.photo} size={28} bot={p.isBot} />
            <div className="who">
              <div className="nm">{p.id === meId ? "You" : p.name}</div>
              <div className={`st ${done ? "done" : ""}`}>{status}</div>
            </div>
            <div className="pts">{p.score}</div>
            {pops[p.id] && (
              <span key={pops[p.id].at} className="plus">
                +{pops[p.id].n}
              </span>
            )}
            {view.doubles?.includes(p.id) && view.phase === "submitting" && (
              <span className="tag mustard double-tag" title="Playing two answers this round">
                ×2
              </span>
            )}
            {em && (
              <span key={em.key ?? em.seq} className="emote-bubble">
                <span className="em">{em.emote}</span>
                {EMOTE_LABELS[em.emote] && em.emote !== "GG" && <span className="lb">{EMOTE_LABELS[em.emote]}</span>}
              </span>
            )}
          </div>
        );
      })}
    </div>
  );
}

const EMOTE_SHOW_MS = 3500;

/* ---------------------------------------------------------------- callout */

function Callout({
  view,
  meId,
  spectator,
  pick,
  hints,
  mineCount,
}: {
  view: PublicView;
  meId: string;
  spectator?: boolean;
  pick: number;
  hints: boolean;
  mineCount: number;
}) {
  const judge = view.players.find((p) => p.id === view.czarId);
  const me = view.players.find((p) => p.id === meId);
  const isJudge = view.czarId === meId;
  let big = "";
  let tone = "";
  let small = "";
  if (view.phase === "choosing") {
    if (isJudge) {
      big = "Pick this round's prompt";
      tone = "mustard";
      small = "Choose one of three. Everyone else answers it.";
    } else big = `${judge?.name ?? "The judge"} is picking a prompt`;
  } else if (me?.waiting && view.phase !== "reveal") {
    big = "You're in from next round";
    small = "Watch this one: you'll be dealt a hand when the next round starts.";
  } else if (view.phase === "submitting") {
    const played = view.players.filter((p) => p.submitted).length;
    const total = view.players.filter((p) => !p.waiting).length - 1;
    const second = !!view.doubles?.includes(meId) && !me?.submitted;
    if (spectator) {
      big = played >= total && total > 0 ? "All in" : "Everyone's answering";
      small = `${played}/${total} played`;
    } else if (isJudge) {
      big = "You're the judge";
      tone = "mustard";
      small = `${played}/${total} played`;
    } else if (me?.submitted) {
      big = "Waiting for others";
      small = `${played}/${total} played`;
    } else if (second && mineCount > 0) {
      big = pick > 1 ? `Pick ${pick} more for your second answer` : "Play your second answer";
      tone = "accent";
    } else {
      big = pick > 1 ? `Pick ${pick} cards` : "Play a card";
      tone = "accent";
      small = pick > 1 ? `Pick them in order. Your first card goes in the first blank.` : "";
    }
  } else if (view.phase === "judging") {
    if (isJudge) {
      big = "Pick a winner";
      tone = "mustard";
      small = "";
    } else {
      big = `${judge?.name ?? "The judge"} is picking`;
      small = "";
    }
  } else if (view.phase === "reveal") {
    const w = view.players.find((p) => p.id === view.roundWinnerId);
    big = w?.id === meId ? "You won the round!" : `${w?.name ?? "Someone"} wins the round`;
    tone = w?.id === meId ? "mustard" : "";
    small = "";
  }
  if (!big) return null;
  return (
    <div className="callout" key={big}>
      <div className={`big ${tone}`}>{big}</div>
      {hints && small && <div className="small">{small}</div>}
    </div>
  );
}

/* ---------------------------------------------------------------- timer */

function Timer({ deadline, phase }: { deadline: number | null; phase: string }) {
  const [now, setNow] = useState(Date.now());
  const total = useRef(1);
  const lastSec = useRef(0);
  useEffect(() => {
    if (!deadline) return;
    total.current = Math.max(1000, deadline - (Date.now() + serverOffset));
    const t = window.setInterval(() => setNow(Date.now()), 200);
    return () => window.clearInterval(t);
  }, [deadline]);
  if (!deadline || phase === "reveal") return null;
  const left = Math.max(0, deadline - (now + serverOffset));
  const frac = Math.min(1, left / total.current);
  const secs = Math.ceil(left / 1000);
  if (secs <= 5 && secs > 0 && secs !== lastSec.current) {
    lastSec.current = secs;
    sfx.tick();
  }
  const r = 24;
  const c = 2 * Math.PI * r;
  const low = secs <= 10;
  return (
    <div className={`timer ${low ? "low" : ""}`} title="Time left">
      <svg viewBox="0 0 58 58">
        <circle cx="29" cy="29" r="27" fill="var(--card)" stroke="var(--ink)" strokeWidth="2" />
        <circle cx="29" cy="29" r={r} fill="none" stroke="rgba(22,19,15,0.1)" strokeWidth="5" />
        <circle
          cx="29"
          cy="29"
          r={r}
          fill="none"
          stroke={low ? "var(--accent)" : "var(--ink)"}
          strokeWidth="5"
          strokeDasharray={c}
          strokeDashoffset={c * (1 - frac)}
          transform="rotate(-90 29 29)"
          style={{ transition: "stroke-dashoffset 0.2s linear" }}
        />
      </svg>
      <div className="t" style={{ color: low ? "var(--accent)" : "var(--ink)" }}>
        {secs}
      </div>
    </div>
  );
}

/* ---------------------------------------------------------------- name tags */

/** Every played card gets a tag: reactions and a favourite, and who played it once the judge picks. */
function PileTags({
  tags,
  view,
  meId,
  mySubmitted,
  readOnly,
  picker,
  setPicker,
  onReact,
  onFavourite,
}: {
  tags: PileTag[];
  view: PublicView;
  meId: string;
  mySubmitted: ResponseCard[];
  /** watching: the names and counts, no buttons */
  readOnly?: boolean;
  /** the play whose emoji picker is open (the keyboard's R and the controller's LB open it too) */
  picker: number | null;
  setPicker: (i: number | null) => void;
  onReact: (index: number, emoji: string | null) => void;
  onFavourite: (index: number) => void;
}) {
  const [reporting, setReporting] = useState<string | null>(null);
  // opened from the keyboard or a controller: the focus goes to the first emoji; Esc closes it
  const input = usePad((s) => s.input);
  useEffect(() => {
    if (picker === null) return;
    if (input !== "mouse") requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(".react-picker button")?.focus({ focusVisible: true } as FocusOptions));
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopImmediatePropagation();
      setPicker(null);
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [picker]);
  // a click anywhere else closes the emoji picker
  useEffect(() => {
    if (picker === null) return;
    const close = (e: PointerEvent) => !(e.target as Element | null)?.closest?.(".pile-tag-wrap") && setPicker(null);
    window.addEventListener("pointerdown", close);
    return () => window.removeEventListener("pointerdown", close);
  }, [picker]);
  const nameOf = (id: string) => (id === meId ? "You" : (view.players.find((p) => p.id === id)?.name ?? "Someone"));
  const myFavourite = view.submissions.findIndex((s) => s.favouritedBy?.includes(meId));
  return (
    <div className="pile-tags" aria-live="polite">
      {tags.map((t) => {
        const sub = view.submissions[t.index];
        if (!sub?.cards) return null;
        // servers from before reactions send no reaction data: just the name tag then
        const canReact = !!sub.reactions && !!sub.favouritedBy;
        const pid = sub.playerId;
        if (!canReact && !pid) return null;
        const p = pid ? view.players.find((x) => x.id === pid) : undefined;
        const mine = readOnly || (pid ? pid === meId : sub.cards.length > 0 && sub.cards.every((c) => mySubmitted.some((m) => m.id === c.id)));
        const won = view.winningIndex === t.index;
        const myReaction = Object.keys(sub.reactions ?? {}).find((e) => sub.reactions[e].includes(meId)) ?? null;
        const faved = myFavourite === t.index;
        const reactions = REACTIONS.filter((e) => sub.reactions?.[e]?.length);
        return (
          <div
            key={`${view.round}-${t.index}`}
            className={`pile-tag-wrap ${p ? "" : "no-tag"}`}
            style={{
              left: t.x,
              top: t.y,
              animationDelay: `${0.15 + t.index * 0.06}s`,
            }}
          >
            {p && (
              <div className={`pile-tag ${won ? "won" : ""}`} style={{ maxWidth: Math.max(120, t.width + 24) }}>
                {won && <Icon name="crown" size={14} strokeWidth={2.6} />}
                <Avatar index={p.avatar} name={p.name} photo={p.photo} size={22} bot={p.isBot} />
                <span className="nm">{p.id === meId ? "You" : p.name}</span>
              </div>
            )}
            {canReact && (
              <div className="react-row">
                {reactions.map((e) => (
                  <button
                    key={e}
                    className={`react-chip ${myReaction === e ? "on" : ""}`}
                    title={sub.reactions[e].map(nameOf).join(", ")}
                    disabled={mine}
                    onClick={() => onReact(t.index, e)}
                  >
                    {e} <b>{sub.reactions[e].length}</b>
                  </button>
                ))}
                {(sub.crowd ?? 0) > 0 && (
                  <span className="react-chip fav-count" title="Audience votes">
                    <Icon name="eye" size={13} strokeWidth={2.6} /> <b>{sub.crowd}</b>
                  </span>
                )}
                {sub.favouritedBy.length > 0 && (
                  <span className="react-chip fav-count" title={`Favourited by ${sub.favouritedBy.map(nameOf).join(", ")}`}>
                    <Icon name="heart" size={13} strokeWidth={2.6} /> <b>{sub.favouritedBy.length}</b>
                  </span>
                )}
                {!mine && (
                  <>
                    <button
                      className={`react-btn ${picker === t.index ? "on" : ""}`}
                      title="React"
                      aria-label="React"
                      onClick={() => setPicker(picker === t.index ? null : t.index)}
                    >
                      <Icon name="smile" size={16} strokeWidth={2.4} />
                    </button>
                    <button
                      data-sfx="none"
                      className={`react-btn fav ${faved ? "on" : ""}`}
                      title={
                        faved
                          ? "Your favourite this round: +1 Card Point for whoever played it, and +1 for you if it wins"
                          : view.phase === "judging"
                            ? "Favourite: +1 Card Point for whoever played it, and +1 for you if it wins"
                            : "Favourite: +1 Card Point for whoever played it"
                      }
                      aria-label="Favourite"
                      aria-pressed={faved}
                      onClick={() => onFavourite(t.index)}
                    >
                      <Icon name="heart" size={16} strokeWidth={2.4} />
                    </button>
                    {sub.custom && (
                      <button
                        className="react-btn"
                        title="Report this player-written card"
                        aria-label="Report"
                        onClick={() => setReporting(sub.cards!.find((c) => c.packId === "custom" || c.packId === "blank")?.text ?? null)}
                      >
                        <Icon name="flag" size={15} strokeWidth={2.4} />
                      </button>
                    )}
                  </>
                )}
              </div>
            )}
            {canReact && !readOnly && picker === t.index && (
              <div className="react-picker" data-pad-scope="">
                {REACTIONS.map((e) => (
                  <button key={e} className={myReaction === e ? "on" : ""} onClick={() => (setPicker(null), onReact(t.index, e))}>
                    {e}
                  </button>
                ))}
              </div>
            )}
          </div>
        );
      })}
      {reporting && (
        <ReportModal what={`“${reporting}”`} onClose={() => setReporting(null)} onReport={(reason) => act((c) => c.report(reporting, reason))} />
      )}
    </div>
  );
}

const pts = (n: number) => `${n} Card Point${n === 1 ? "" : "s"}`;
function awardMessage(mine: CardPointAward[]) {
  if (!mine.length) return null;
  const sum = (r: CardPointAward["reason"]) => mine.filter((a) => a.reason === r).reduce((n, a) => n + a.amount, 0);
  const parts: string[] = [];
  if (sum("game")) parts.push(`you won the game: +${pts(sum("game"))}`);
  if (sum("round")) parts.push(`your card won: +${pts(sum("round"))}`);
  const favs = mine.filter((a) => a.reason === "favourite").length;
  if (favs) parts.push(`${favs === 1 ? "someone" : `${favs} players`} favourited your card: +${pts(sum("favourite"))}`);
  if (sum("backed")) parts.push(`you favourited the winner: +${pts(sum("backed"))}`);
  if (sum("time")) parts.push(`an hour of play: +${pts(sum("time"))}`);
  if (sum("crowd")) parts.push(`the audience loved your card: +${pts(sum("crowd"))}`);
  if (sum("read")) parts.push(`you read the whole room: +${pts(sum("read"))}`);
  const text = parts.join(", ");
  return text.charAt(0).toUpperCase() + text.slice(1) + (sum("game") ? "! Spend them on custom cards." : "");
}

/* ---------------------------------------------------------------- reveal */

function Reveal({ view, meId }: { view: PublicView; meId: string }) {
  const sub = view.submissions[view.winningIndex!];
  const answers = (sub?.cards ?? []).map((c) => c.text.replace(/\.$/, ""));
  const winner = view.players.find((p) => p.id === view.roundWinnerId);
  const parts = useMemo(() => {
    const text = view.prompt!.text;
    if (!text.includes("_"))
      return [
        { t: text + " ", b: false },
        { t: answers.join(" / "), b: true },
      ];
    const segs: { t: string; b: boolean }[] = [];
    text.split(/_+/).forEach((piece, i) => {
      if (i > 0) segs.push({ t: answers[i - 1] ?? "____", b: true });
      segs.push({ t: piece, b: false });
    });
    return segs;
  }, [view.prompt, answers.join("|")]);
  return (
    <div className="paper reveal">
      <div className="row" style={{ justifyContent: "center", gap: 8, marginBottom: 8 }}>
        {winner && <Avatar index={winner.avatar} name={winner.name} photo={winner.photo} size={24} bot={winner.isBot} />}
        <span className="eyebrow" style={{ color: "var(--ink)" }}>
          {winner?.id === meId ? "Your answer" : `${winner?.name ?? "Winner"}'s answer`}
        </span>
      </div>
      <div className="line">{parts.map((p, i) => (p.b ? <b key={i}>{p.t}</b> : <span key={i}>{p.t}</span>))}</div>
    </div>
  );
}

/* ---------------------------------------------------------------- pause */

function PauseMenu({
  online,
  spectator,
  onAudience,
  onResume,
  onSettings,
  onHelp,
  onEnd,
  onLeave,
}: {
  online: boolean;
  spectator?: boolean;
  onAudience?: () => void;
  onResume: () => void;
  onSettings: () => void;
  onHelp: () => void;
  /** The host's End game (for everyone). */
  onEnd?: () => void;
  onLeave: () => void;
}) {
  const item = (icon: Parameters<typeof Icon>[0]["name"], label: string, fn: () => void, cls = "") => (
    <button className={`btn lg block ${cls}`} style={{ justifyContent: "flex-start" }} onClick={fn}>
      <Icon name={icon} size={22} />
      {label}
    </button>
  );
  useEffect(() => {
    sfx.open();
    return () => sfx.close();
  }, []);
  return (
    <div className="modal-bg" data-pad-scope="" onMouseDown={(e) => e.target === e.currentTarget && onResume()}>
      <div className="col stagger" style={{ width: 340, gap: 12 }}>
        <div style={{ textAlign: "center", marginBottom: 10 }}>
          <div className="display" style={{ fontSize: 64, color: "var(--card)" }}>
            Paused
          </div>
          {online && (
            <div
              style={{
                color: "var(--muted-2)",
                fontWeight: 700,
                fontSize: 13,
                marginTop: 6,
              }}
            >
              {spectator ? "The bots keep playing" : "Other players keep playing"}
            </div>
          )}
        </div>
        {item("play", "Resume", onResume, "primary")}
        {item("gear", "Settings", onSettings)}
        {item("help", "How to play", onHelp)}
        {onAudience && item("eye", spectator ? "Copy watch link" : "Copy audience link", onAudience)}
        {onEnd && item("flag", "End game", onEnd)}
        {item("door", spectator ? "Stop watching" : "Quit to menu", onLeave, "dark")}
      </div>
    </div>
  );
}

/* ---------------------------------------------------------------- results */

function Results({
  view,
  meId,
  spectator,
  onLeave,
  onWrite,
}: {
  view: PublicView;
  meId: string;
  spectator?: boolean;
  onLeave: () => void;
  onWrite: () => void;
}) {
  const ranked = [...view.players].sort((a, b) => b.score - a.score);
  const winner = view.players.find((p) => p.id === view.gameWinnerId) ?? ranked[0];
  const isHost = view.hostId === meId;
  const online = useGame((g) => g.ctl?.mode === "online") && !spectator;
  const people = view.players.filter((p) => !p.isBot && p.connected);
  const votes = view.rematch ?? [];
  const iVoted = votes.includes(meId);
  // the funniest rounds of the game: most favourites, then reactions and audience votes
  // stats and achievements were just updated on the server
  useEffect(() => {
    if (!online) return;
    const t = window.setTimeout(() => useAuth.getState().refreshMe().catch(() => {}), 1500);
    return () => window.clearTimeout(t);
  }, []);
  const best = [...(view.history ?? [])].sort((a, b) => b.favourites * 3 + b.reactions + b.crowd * 2 - (a.favourites * 3 + a.reactions + a.crowd * 2)).slice(0, 3);
  const ended = !!view.endedEarly; // the host ended it: nobody won
  const iWon = winner?.id === meId && !ended;
  const target = view.settings.pointsToWin;
  return (
    <div className="modal-bg">
      {iWon && <Confetti />}
      <div className="paper modal wide" style={{ padding: 0, overflow: "hidden" }}>
        <div
          style={{
            background: iWon ? "var(--mustard)" : "var(--ink)",
            color: iWon ? "var(--ink)" : "var(--card)",
            padding: "26px 30px 22px",
            borderBottom: "2px solid var(--ink)",
          }}
        >
          <div className="row" style={{ gap: 18 }}>
            {!ended && <Avatar index={winner.avatar} name={winner.name} photo={winner.photo} size={76} bot={winner.isBot} />}
            <div className="grow">
              <div className="eyebrow" style={{ color: "inherit", opacity: 0.7 }}>
                {ended ? "Ended early" : "Game over"} · {view.round} {view.round === 1 ? "round" : "rounds"}
              </div>
              <div className="display" style={{ fontSize: 60, marginTop: 6 }}>
                {ended ? "Game ended" : iWon ? "You win!" : `${winner.name} wins`}
              </div>
            </div>
            {!ended && <Icon name="trophy" size={58} strokeWidth={1.6} />}
          </div>
        </div>
        <div style={{ padding: "22px 30px 26px" }}>
          <div className="eyebrow" style={{ marginBottom: 10 }}>
            Final standings
          </div>
          <div className="standings">
            {ranked.map((p, i) => (
              <div key={p.id} className={`standing ${i === 0 ? "first" : ""}`} style={{ animationDelay: `${i * 0.07}s` }}>
                <div className="rank">{i + 1}</div>
                <Avatar index={p.avatar} name={p.name} photo={p.photo} size={36} bot={p.isBot} />
                <div style={{ fontWeight: 800 }}>
                  {p.id === meId ? "You" : p.name}
                  {p.isBot && (
                    <span className="tag outline" style={{ marginLeft: 8 }}>
                      Bot
                    </span>
                  )}
                </div>
                <div className="bar">
                  <i
                    style={{
                      width: `${Math.min(100, (p.score / target) * 100)}%`,
                    }}
                  />
                </div>
                <div className="display num" style={{ fontSize: 26, textAlign: "right" }}>
                  {p.score}
                </div>
              </div>
            ))}
          </div>
          {spectator ? (
            <div className="row" style={{ marginTop: 22 }}>
              <button className="btn" onClick={onLeave}>
                <Icon name="back" size={18} />
                Stop watching
              </button>
              <div className="grow" />
              {view.arena && <ArenaNext at={view.arenaNextAt ?? null} />}
            </div>
          ) : (
          <div className="row" style={{ marginTop: 22 }}>
            <button className="btn" onClick={onLeave}>
              <Icon name="back" size={18} />
              Main menu
            </button>
            <CardPointsButton onClick={onWrite} small={false} />
            <div className="grow" />
            {online && view.rematch && people.length > 1 && (
              <span className="muted num" style={{ fontWeight: 750, fontSize: 13 }} title={votes.map((id) => view.players.find((p) => p.id === id)?.name).join(", ")}>
                {votes.length}/{people.length} want a rematch
              </span>
            )}
            {online && view.rematch && people.length > 1 ? (
              <>
                {isHost && (
                  <button data-sfx="none" className="btn" onClick={() => (sfx.deal(), act((c) => c.start()))} title="Start the next game now">
                    Start now
                  </button>
                )}
                <button data-sfx="none" className={`btn lg ${iVoted ? "dark" : "primary"}`} onClick={() => (sfx.select(), act((c) => c.rematch()))}>
                  <Icon name={iVoted ? "check" : "refresh"} size={20} />
                  {iVoted ? "Ready" : "Rematch"}
                </button>
              </>
            ) : isHost ? (
              <button data-sfx="none" className="btn primary lg" onClick={() => (sfx.deal(), act((c) => c.start()))}>
                <Icon name="refresh" size={20} />
                Play again
              </button>
            ) : (
              <span className="muted" style={{ fontWeight: 700 }}>
                Waiting for the host…
              </span>
            )}
          </div>
          )}
          {best.length > 0 && (
            <>
              <div className="eyebrow" style={{ margin: "22px 0 10px" }}>
                Best of the game
              </div>
              <div className="col" style={{ gap: 8 }}>
                {best.map((h) => (
                  <div key={h.round} className="tile flat highlight">
                    <div className="grow" style={{ minWidth: 0 }}>
                      <div className="hl-text">{fillAnswers(h.prompt, h.answers)}</div>
                      <div className="muted" style={{ fontSize: 12, fontWeight: 700, marginTop: 3 }}>
                        {h.winnerId === meId ? "You" : h.winnerName} · round {h.round}
                        {h.favourites ? ` · ${h.favourites} ♥` : ""}
                        {h.reactions ? ` · ${h.reactions} reactions` : ""}
                        {h.crowd ? ` · ${h.crowd} audience vote${h.crowd === 1 ? "" : "s"}` : ""}
                      </div>
                    </div>
                    <ShareButton round={{ prompt: h.prompt, answers: h.answers, winnerName: h.winnerName, judgeName: h.judgeName }} />
                  </div>
                ))}
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
}

/** The bot arena between games: when the next one starts. */
export function ArenaNext({ at }: { at: number | null }) {
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    const t = window.setInterval(() => setNow(Date.now()), 500);
    return () => window.clearInterval(t);
  }, []);
  const left = at ? Math.max(0, Math.ceil((at - (now + serverOffset)) / 1000)) : 0;
  return (
    <span className="muted num arena-next" style={{ fontWeight: 750 }}>
      {!at ? "The next game starts soon" : left > 0 ? `Next game in ${left}s` : "Dealing the next game…"}
    </span>
  );
}

/** A prompt with its answers filled in, as plain text. */
function fillAnswers(prompt: string, answers: string[]) {
  const clean = answers.map((a) => a.replace(/\.$/, ""));
  if (!prompt.includes("_")) return `${prompt} ${answers.join(" / ")}`;
  let i = 0;
  return prompt.replace(/_+/g, () => clean[i++] ?? "____");
}

/* ---------------------------------------------------------------- sounds */

function useSounds(view: PublicView | null, meId: string) {
  const prev = useRef<{ phase?: string; round?: number; subs?: number }>({});
  useEffect(() => {
    if (!view) return;
    const p = prev.current;
    if (p.round !== view.round && (view.phase === "choosing" || view.phase === "submitting" || view.phase === "pitch")) {
      sfx.deal();
      if (view.czarId === meId) {
        setTimeout(sfx.yourTurn, 400);
        rumble(0.35, 0, 150);
      }
    }
    if (p.phase !== view.phase) {
      if (p.phase === "choosing" && view.phase === "submitting") setTimeout(sfx.card, 120);
      if (view.phase === "judging" && view.czarId === meId) {
        sfx.yourTurn();
        rumble(0.35, 0, 150);
      }
      if (view.phase === "judging") setTimeout(sfx.card, 150);
      // Room Temperature: the line lands, the React starts, the Read comes in
      if (view.phase === "predict") setTimeout(sfx.card, 120);
      if (view.phase === "react") {
        sfx.yourTurn();
        rumble(0.4, 0.2, 160);
      }
      if (view.phase === "read") {
        const mine = view.temperature?.results?.find((r) => r.id === meId);
        mine && mine.points > 0 ? sfx.win() : sfx.card();
      }
      if (view.phase === "reveal") view.roundWinnerId === meId ? (sfx.win(), rumble(0.5, 0.35, 300)) : sfx.card();
      if (view.phase === "gameOver") view.endedEarly ? sfx.card() : view.gameWinnerId === meId ? (sfx.win(), rumble(0.8, 0.7, 700)) : sfx.lose();
    } else if (view.phase === "submitting" && (p.subs ?? 0) < view.submissions.length) sfx.card();
    prev.current = {
      phase: view.phase,
      round: view.round,
      subs: view.submissions.length,
    };
  }, [view, meId]);
}
