// Room Temperature at the table: the spotlight builds a line, everyone secretly predicts how the
// room will take it, then everyone taps their real reaction. The 3-D table is reused: these helpers
// dress each phase up as the classic phase that lays the cards out the right way.
import { useEffect, useRef, useState, type ReactNode } from "react";
import { TEMP_REACTIONS, TEMP_REACTION_LABELS, type PromptCard, type PublicSubmission, type PublicView, type ResponseCard, type TempMine, type TempReaction } from "../../shared/types";
import { act } from "../game/store";
import { sfx } from "../ui/sound";
import { Icon } from "../ui/icons";
import { Glyph } from "../ui/Glyph";
import type { GlyphName } from "../lib/pad";

export const REACTION_EMOJI: Record<TempReaction, string> = { laugh: "😂", groan: "😩", gasp: "😮", silence: "😶" };
/** The controller's face buttons, in the order of TEMP_REACTIONS (A, B, X, Y). */
export const REACTION_GLYPHS: GlyphName[] = ["select", "back", "favourite", "confirm"];
const PAD_REACTION: Record<string, number> = { select: 0, back: 1, favourite: 2, confirm: 3 };

export const isTemperatureView = (v: PublicView | null | undefined): v is PublicView & { temperature: NonNullable<PublicView["temperature"]> } =>
  !!v?.temperature;

/** How a count reads: "3 laughs", "1 groan", "2 silent". */
function countText(r: TempReaction, n: number) {
  return r === "silence" ? `${n} silent` : `${n} ${r}${n === 1 ? "" : "s"}`;
}

export interface TempTable {
  /** The view the 3-D table draws. */
  tableView: PublicView;
  selected: string[];
  judgePick: number | null;
  onHandClick: (id: string) => void;
  onJudgeClick: (i: number) => void;
  onHandDoubleClick: (id: string) => void;
  onJudgeDoubleClick: (i: number) => void;
  /** The hand card under the controller cursor while building a line. */
  pointed: string | null;
  /** Keyboard and controller (Game routes them here first). */
  key: (e: KeyboardEvent) => boolean;
  pad: (a: string) => boolean;
  hud: {
    view: PublicView;
    meId: string;
    spectator: boolean;
    temp: TempMine | null;
    step: "prompt" | "cards" | null;
    choice: number | null;
    picked: string[];
    busy: boolean;
    back: () => void;
    confirm: () => void;
    react: (r: TempReaction) => void;
  };
}

const blankChoice = (round: number, i: number): PromptCard => ({ id: `tc-${round}-${i}`, text: "", pick: 1 });

/** The table, the keys and the HUD's state for a Room Temperature round. */
export function useTemperature(view: PublicView | null, hand: ResponseCard[], meId: string, temp: TempMine | null, spectator: boolean): TempTable | null {
  const [choice, setChoice] = useState<number | null>(null);
  const [step, setStep] = useState<"prompt" | "cards">("prompt");
  const [picked, setPicked] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const roundKey = view ? `${view.round}-${view.phase}` : "";
  useEffect(() => {
    setChoice(null);
    setStep("prompt");
    setPicked([]);
  }, [roundKey]);
  // the controller cursor over your hand while you pick the line's answer
  const cursor = useRef(-1);
  const [cursorKey, setCursorKey] = useState<string | null>(null);
  useEffect(() => {
    cursor.current = -1;
    setCursorKey(null);
  }, [roundKey, step]);

  const t = view?.temperature;
  if (!view || !t) return null;
  const isSpot = !spectator && t.spotlightId === meId;
  const choices = temp?.choices ?? [];
  const pitching = isSpot && view.phase === "pitch" && choices.length > 0;
  const chosen = choice !== null ? choices[choice] : null;
  const pick = chosen?.pick ?? 1;
  const me = view.players.find((p) => p.id === meId);
  const playing = !spectator && !!me && !me.waiting;

  const run = async (fn: () => Promise<void>) => {
    if (busy) return;
    setBusy(true);
    try {
      await fn();
    } finally {
      setBusy(false);
    }
  };

  const choose = (i: number) => {
    if (!pitching || step !== "prompt" || !choices[i]) return;
    sfx.select();
    setChoice(i);
  };
  const toggle = (id: string) => {
    if (!pitching || step !== "cards") return;
    sfx.select();
    setPicked((cur) => (cur.includes(id) ? cur.filter((c) => c !== id) : pick === 1 ? [id] : cur.length >= pick ? [...cur.slice(1), id] : [...cur, id]));
  };
  const back = () => {
    if (!pitching || step !== "cards") return;
    sfx.back?.();
    setStep("prompt");
    setPicked([]);
  };
  const confirm = (ids = picked) => {
    if (!pitching || choice === null) return;
    if (step === "prompt") {
      sfx.play();
      setStep("cards");
      return;
    }
    if (ids.length !== pick) return;
    sfx.play();
    run(() => act((c) => c.pitch!(choice, ids)));
  };
  const react = (r: TempReaction) => {
    if (!playing) return;
    if (view.phase === "predict") {
      if (temp?.predicted === r) return;
      sfx.select();
      act((c) => c.predict!(r));
    } else if (view.phase === "react") {
      if (temp?.reacted === r) return;
      sfx.play();
      act((c) => c.tap!(r));
    }
  };

  // ---- the table, dressed as the classic phase that lays it out right ----
  let tableView: PublicView;
  let selected: string[] = [];
  let judgePick: number | null = null;
  if (view.phase === "pitch") {
    if (pitching && step === "cards" && chosen) {
      // your hand comes up to pick the line's answer(s), the prompt beside it
      tableView = { ...view, phase: "submitting", prompt: chosen, czarId: null, promptChoices: [], submissions: [], players: view.players.map((p) => ({ ...p, submitted: false })) };
      selected = picked;
    } else {
      // the three prompts: face up for the spotlight, face down for everyone else
      const shown = pitching ? choices : [0, 1, 2].map((i) => blankChoice(view.round, i));
      tableView = {
        ...view,
        phase: "choosing",
        prompt: null,
        promptChoices: shown,
        czarId: t.spotlightId,
        submissions: [],
        // everyone's hand stays down while the spotlight builds the line
        players: view.players.map((p) => ({ ...p, submitted: true })),
      };
      judgePick = pitching ? choice : null;
    }
  } else if (t.line && (view.phase === "predict" || view.phase === "react" || view.phase === "read")) {
    // the line: the prompt pinned on the left, its answer big in the middle, hands put away
    const sub: PublicSubmission = { index: 0, cards: t.line.cards, playerId: t.spotlightId, reactions: {}, favouritedBy: [] };
    tableView = { ...view, phase: "judging", prompt: t.line.prompt, promptChoices: [], czarId: null, submissions: [sub] };
  } else {
    tableView = { ...view, promptChoices: [], submissions: [] };
  }

  // ---- keys: 1-4 react, 1-3 / 1-9 build the line, Enter confirm, Backspace back ----
  const key = (e: KeyboardEvent) => {
    const n = Number(e.key);
    if (view.phase === "predict" || view.phase === "react") {
      if (n >= 1 && n <= 4) {
        react(TEMP_REACTIONS[n - 1]);
        return true;
      }
      return false;
    }
    if (!pitching) return false;
    if (n >= 1 && n <= 9) {
      if (step === "prompt") choose(n - 1);
      else if (hand[n - 1]) toggle(hand[n - 1].id);
      return true;
    }
    if (e.key === "Enter") {
      confirm();
      return true;
    }
    if (e.key === "Backspace" && step === "cards") {
      back();
      return true;
    }
    return false;
  };
  // ---- controller: A B X Y are the four reactions; building a line uses the usual cursor ----
  const pad = (a: string) => {
    if ((view.phase === "predict" || view.phase === "react") && a in PAD_REACTION) {
      react(TEMP_REACTIONS[PAD_REACTION[a]]);
      return true;
    }
    if (!pitching) return false;
    if (a === "left" || a === "right") {
      const d = a === "left" ? -1 : 1;
      if (step === "prompt") choose(Math.max(0, Math.min(choices.length - 1, (choice ?? (d > 0 ? -1 : choices.length)) + d)));
      else if (hand.length) {
        const at = cursor.current < 0 ? (d > 0 ? 0 : hand.length - 1) : Math.max(0, Math.min(hand.length - 1, cursor.current + d));
        cursor.current = at;
        setCursorKey(hand[at].id);
        sfx.hover?.();
      }
      return true;
    }
    if (a === "select") {
      if (step === "prompt") choose(choice ?? 0);
      else if (cursorKey) toggle(cursorKey);
      return true;
    }
    if (a === "confirm") {
      if (step === "cards" && !picked.length && pick === 1 && cursorKey) confirm([cursorKey]);
      else confirm();
      return true;
    }
    if (a === "back") {
      back();
      return true;
    }
    return false;
  };
  return {
    tableView,
    selected,
    judgePick,
    pointed: pitching && step === "cards" ? cursorKey : null,
    onHandClick: toggle,
    onJudgeClick: (i) => (view.phase === "pitch" ? choose(i) : undefined),
    onHandDoubleClick: (id) => pitching && step === "cards" && pick === 1 && confirm([id]),
    onJudgeDoubleClick: (i) => {
      if (!pitching || step !== "prompt" || !choices[i]) return;
      setChoice(i);
      sfx.play();
      setStep("cards");
    },
    key,
    pad,
    hud: { view, meId, spectator, temp, step: pitching ? step : null, choice, picked, busy, back, confirm: () => confirm(), react },
  };
}

/* ---------------------------------------------------------------- the HUD */

export function TempHud({ t, hints, input, padHints }: { t: TempTable["hud"]; hints: boolean; input: string; padHints?: ReactNode }) {
  const { view, meId, spectator, temp } = t;
  const tv = view.temperature!;
  const spot = view.players.find((p) => p.id === tv.spotlightId);
  const isSpot = !spectator && tv.spotlightId === meId;
  const me = view.players.find((p) => p.id === meId);
  const playing = !spectator && !!me && !me.waiting;
  const active = view.players.filter((p) => !p.waiting);
  const spotName = spot ? (isSpot ? "You" : spot.name) : "Someone";

  let big = "";
  let small = "";
  let tone = "";
  if (view.phase === "pitch") {
    if (t.step === "prompt") {
      big = "Build your line: pick a prompt";
      small = "Then the card that goes with it. Everyone predicts how the room takes it.";
      tone = "mustard";
    } else if (t.step === "cards") {
      const pick = temp?.choices?.[t.choice ?? 0]?.pick ?? 1;
      big = pick > 1 ? `Pick ${pick} cards for your line` : "Pick a card for your line";
      tone = "mustard";
    } else big = `${spotName} ${isSpot ? "are" : "is"} building a line`;
  } else if (view.phase === "predict") {
    if (!playing) big = "Everyone's predicting";
    else if (temp?.predicted) big = "Locked in. Change it any time before the React.";
    else {
      big = "How will the room react?";
      tone = "accent";
    }
    small = isSpot ? "Your own read counts double." : "Secret until the Read. Points for each player who reacts the way you said.";
  } else if (view.phase === "react") {
    big = playing ? (temp?.reacted ? "Got it. You can still change it." : "React! Tap your honest reaction") : "The room is reacting";
    tone = playing && !temp?.reacted ? "accent" : "";
    small = playing ? "No tap counts as Silence." : "";
  }

  const counted = view.phase === "predict" ? tv.predicted.length : view.phase === "react" ? tv.reacted.length : 0;
  const mine = view.phase === "predict" ? temp?.predicted : view.phase === "react" ? temp?.reacted : null;
  const myResult = tv.results?.find((r) => r.id === meId);

  const callout = big && (
    <div className="callout" key={big}>
      <div className={`big ${tone}`}>{big}</div>
      {hints && small && <div className="small">{small}</div>}
    </div>
  );

  if (view.phase === "pitch")
    return (
      <>
        {(t.step || padHints) && (
          <div className="action-dock" key={`pitch-${t.step}`}>
            {padHints}
            {t.step === "cards" && (
              <button className="btn" onClick={t.back}>
                <Icon name="back" size={18} /> Other prompt
              </button>
            )}
            {t.step && (
              <button
                data-sfx="none"
                className="btn mustard lg"
                disabled={t.busy || t.choice === null || (t.step === "cards" && t.picked.length !== (temp?.choices?.[t.choice!]?.pick ?? 1))}
                onClick={t.confirm}
              >
                <Icon name="play" size={20} />
                {t.step === "prompt" ? "Use this prompt" : "Pitch it"}
              </button>
            )}
          </div>
        )}
        <div className="bottom-stack">{callout}</div>
      </>
    );

  return (
    <div className={`temp-stage ${view.phase}`} key={view.phase}>
      {padHints}
      {callout}
      {(view.phase === "predict" || view.phase === "react") && (
        <>
          <div className={`temp-pad ${view.phase}`}>
            {TEMP_REACTIONS.map((r, i) => (
              <button key={r} data-sfx="none" className={`temp-btn ${r} ${mine === r ? "on" : ""}`} disabled={!playing} onClick={() => t.react(r)}>
                <span className="em">{REACTION_EMOJI[r]}</span>
                <span className="lb">{TEMP_REACTION_LABELS[r]}</span>
                {hints && playing && (input === "pad" ? <Glyph name={REACTION_GLYPHS[i]} size={20} /> : input === "keyboard" ? <kbd>{i + 1}</kbd> : null)}
              </button>
            ))}
          </div>
          <span className="temp-count">
            {view.phase === "predict" ? "Predicted" : "Tapped"} {counted}/{active.length}
            {view.phase === "react" && tv.crowdTaps > 0 && <> · Audience {tv.crowdTaps}</>}
          </span>
        </>
      )}
      {view.phase === "read" && tv.counts && <ReadPanel view={view} meId={meId} />}
      {view.phase === "read" && myResult && myResult.points > 0 && (
        <span className="temp-gain" key={view.round}>
          +{myResult.points}
        </span>
      )}
    </div>
  );
}

/** The Read: how the room really took the line, and how everyone's prediction did. */
function ReadPanel({ view, meId }: { view: PublicView; meId: string }) {
  const tv = view.temperature!;
  const counts = tv.counts!;
  const crowd = tv.crowdCounts;
  const total = Math.max(1, ...TEMP_REACTIONS.map((r) => counts[r]));
  const crowdTotal = crowd ? TEMP_REACTIONS.reduce((n, r) => n + crowd[r], 0) : 0;
  const top = TEMP_REACTIONS.filter((r) => counts[r] === total);
  const mine = tv.results?.find((r) => r.id === meId);
  const spot = view.players.find((p) => p.id === tv.spotlightId);
  const name = (id: string) => (id === meId ? "You" : (view.players.find((p) => p.id === id)?.name ?? "?"));
  return (
    <div className="read-panel" role="status">
      <div className="read-head">
        <span className="eyebrow">The Read</span>
        <span className="read-verdict">
          {top.length === 1 ? `The room ${verb(top[0])}` : "The room was split"}
          {spot && ` at ${spot.id === meId ? "your" : `${spot.name}'s`} line`}
        </span>
      </div>
      <div className="read-bars">
        {TEMP_REACTIONS.map((r) => (
          <div key={r} className={`read-bar ${r} ${mine?.predicted === r ? "mine" : ""}`}>
            <span className="em">{REACTION_EMOJI[r]}</span>
            <div className="track">
              <i style={{ width: `${(counts[r] / total) * 100}%` }} />
              {crowd && crowdTotal > 0 && <b style={{ width: `${(crowd[r] / crowdTotal) * 100}%` }} title="Audience" />}
            </div>
            <span className="n">{counts[r]}</span>
          </div>
        ))}
      </div>
      {crowd && crowdTotal > 0 && <div className="read-crowd">Audience: {TEMP_REACTIONS.filter((r) => crowd[r]).map((r) => countText(r, crowd[r])).join(", ")}</div>}
      <div className="read-results">
        {(tv.results ?? [])
          .slice()
          .sort((a, b) => b.points - a.points)
          .map((r) => (
            <span key={r.id} className={`read-chip ${r.id === meId ? "me" : ""} ${r.points > 0 ? "scored" : ""}`}>
              <b>{name(r.id)}</b>
              {r.predicted ? REACTION_EMOJI[r.predicted] : "–"}
              {r.id === tv.spotlightId && <span className="x2">×2</span>}
              <span className="pts">+{r.points}</span>
              {r.clean && <span className="tag mustard">Clean read</span>}
            </span>
          ))}
      </div>
    </div>
  );
}

const verb = (r: TempReaction) => ({ laugh: "laughed", groan: "groaned", gasp: "gasped", silence: "went quiet" })[r];

/** Plate status during a Room Temperature round. */
export function tempPlateStatus(view: PublicView, playerId: string): { text: string; done: boolean } | null {
  const tv = view.temperature;
  if (!tv) return null;
  if (view.phase === "pitch") return tv.spotlightId === playerId ? { text: "Pitching", done: false } : { text: "", done: false };
  if (view.phase === "predict") return tv.predicted.includes(playerId) ? { text: "Predicted", done: true } : { text: "Predicting", done: false };
  if (view.phase === "react") return tv.reacted.includes(playerId) ? { text: "Tapped", done: true } : { text: "", done: false };
  if (view.phase === "read") {
    const r = tv.results?.find((x) => x.id === playerId);
    return r ? { text: `${REACTION_EMOJI[r.reacted]} ${TEMP_REACTION_LABELS[r.reacted]}`, done: r.points > 0 } : null;
  }
  return null;
}

/** For awards and banners: what a reaction is called. */
export const reactionLabel = (r: TempReaction) => TEMP_REACTION_LABELS[r];
