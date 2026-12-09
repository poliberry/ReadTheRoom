// Table effects bought with Card Points: everyone at the table (and the audience) sees or hears
// them. Visuals are plain DOM particles with CSS animations, so they stay cheap on slow machines.
import { useEffect, useRef, useState, type CSSProperties } from "react";
import { EFFECTS, SOUND_LIMITS, type EffectId, type PublicView, type TableEffect } from "../../shared/types";
import { serverOffset } from "../lib/api";
import { useSettings } from "../lib/settings";
import { sfx } from "./sound";
import { clipVolume } from "./Soundboard";
import { playAny, type Playing } from "./webClip";

/** Ignore effects older than this when they reach us (joining late, a slow poll). */
const FRESH_MS = 5000;
const SHOW_MS = 4200;

interface Shown {
  key: number;
  who: string;
  icon: string;
  label: string;
  /** Soundboard clips credit their maker. */
  credit?: string;
  /** Built-in visual effects. */
  visual?: EffectId;
}

/** Soundboard clips playing now, so the next one doesn't pile on top of five others. */
const clips = new Set<Playing>();
function playClip(url: string, maxSeconds = SOUND_LIMITS.board.seconds) {
  if (!clipVolume()) return;
  for (const c of [...clips].slice(0, Math.max(0, clips.size - 2))) (c.stop(), clips.delete(c));
  // uploaded clips are checked when they go up, but cut anything long off anyway
  let me: Playing | null = null;
  playAny(url, { bus: "sfx", maxSeconds, keep: true, onEnded: () => me && clips.delete(me) }).then(
    (p) => {
      me = p;
      if (p) clips.add(p);
    },
    () => {},
  );
}

/** Plays new effects from the view: the sound, the visual and a "who did it" banner. */
export function EffectsLayer({ effects, players }: { effects?: TableEffect[]; players: PublicView["players"] }) {
  const seen = useRef<number | null>(null);
  const [shown, setShown] = useState<Shown[]>([]);
  const timers = useRef<number[]>([]);
  useEffect(() => () => timers.current.forEach((t) => window.clearTimeout(t)), []);
  useEffect(() => {
    const list = effects ?? [];
    const top = Math.max(0, ...list.map((e) => e.seq));
    if (seen.current === null) {
      // first view: whatever is already there happened before we arrived
      seen.current = top;
      return;
    }
    const now = Date.now() + serverOffset;
    const fresh = list.filter(
      (e) => e.seq > seen.current! && now - e.at < FRESH_MS && (Object.hasOwn(EFFECTS, e.effect) || (e.effect === "soundboard" && e.sound)),
    );
    seen.current = Math.max(seen.current, top);
    if (!fresh.length) return;
    const add = fresh.map((e): Shown => {
      const who = players.find((p) => p.id === e.by)?.name ?? "Someone";
      if (e.effect === "soundboard" && e.sound) {
        playClip(e.sound.preview);
        const credit = e.sound.pack
          ? [`from ${e.sound.pack}`, e.sound.user && `by ${e.sound.user}`].filter(Boolean).join(" ")
          : [e.sound.user && `by ${e.sound.user}`, e.sound.license, "Freesound"].filter(Boolean).join(" · ");
        return { key: e.seq, who, icon: "🔊", label: `“${e.sound.name}”`, credit };
      }
      sfx.effect(e.effect);
      const fx = EFFECTS[e.effect as EffectId];
      return { key: e.seq, who, icon: fx.icon, label: fx.name, visual: e.effect as EffectId };
    });
    setShown((cur) => [...cur, ...add].slice(-4));
    timers.current.push(window.setTimeout(() => setShown((cur) => cur.filter((x) => !add.some((a) => a.key === x.key))), SHOW_MS));
  }, [effects]);
  if (!shown.length) return null;
  return (
    <div className="fx-layer" aria-live="polite">
      {shown.map((s) => s.visual && <Visual key={s.key} effect={s.visual} />)}
      <div className="fx-banners">
        {shown.map((s) => (
          <div key={s.key} className="fx-banner">
            <span className="em">{s.icon}</span>
            <span>
              <b>{s.who}</b> played {s.label}
              {s.credit && <span className="fx-credit">{s.credit}</span>}
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}

const rand = (a: number, b: number) => a + Math.random() * (b - a);
const CONFETTI = ["#e8452c", "#f0b429", "#2fa39a", "#5b8def", "#a066e8", "#f2f2f2"];
const FIREWORK = ["#ffd166", "#ef476f", "#06d6a0", "#73c2fb", "#f78c6b"];

function Visual({ effect }: { effect: EffectId }) {
  const calm = useSettings((s) => s.reduceMotion || s.quality === "low");
  // built once per effect, so re-renders don't reshuffle the particles
  const [parts] = useState(() => build(effect, calm ? 0.35 : 1));
  if (EFFECTS[effect].kind !== "visual") return null;
  return <>{parts}</>;
}

function build(effect: EffectId, density: number) {
  const n = (k: number) => Math.max(4, Math.round(k * density));
  const fall = (emoji: string | null, count: number) =>
    Array.from({ length: n(count) }, (_, i) => {
      const style = {
        "--x": `${rand(0, 100)}vw`,
        "--dx": `${rand(-12, 12)}vw`,
        "--r": `${rand(-540, 540)}deg`,
        "--d": `${rand(2.2, 3.6)}s`,
        "--delay": `${rand(0, 0.9)}s`,
        "--s": `${rand(22, 40)}px`,
        "--c": CONFETTI[i % CONFETTI.length],
      } as CSSProperties;
      return emoji ? (
        <span key={i} className="fx-fall" style={style}>
          {emoji}
        </span>
      ) : (
        <span key={i} className="fx-fall fx-confetti" style={style} />
      );
    });
  switch (effect) {
    case "confetti":
      return fall(null, 90);
    case "hearts":
      return fall(["💖", "💕", "❤️", "💘"][Math.floor(rand(0, 4))], 34);
    case "money":
      return fall("💸", 30);
    case "fireworks":
      return Array.from({ length: n(5) }, (_, b) => {
        const color = FIREWORK[b % FIREWORK.length];
        const sparks = 22;
        return (
          <span key={b} className="fx-burst" style={{ "--x": `${rand(15, 85)}vw`, "--y": `${rand(15, 55)}vh`, "--delay": `${b * 0.38}s` } as CSSProperties}>
            {Array.from({ length: sparks }, (_, i) => {
              const a = (i / sparks) * Math.PI * 2;
              const r = rand(90, 150);
              return <i key={i} style={{ "--tx": `${Math.cos(a) * r}px`, "--ty": `${Math.sin(a) * r}px`, "--c": color } as CSSProperties} />;
            })}
          </span>
        );
      });
    case "tomatoes":
      return Array.from({ length: n(6) }, (_, i) => (
        <span
          key={i}
          className="fx-throw"
          style={{ "--x": `${rand(12, 88)}vw`, "--y": `${rand(18, 70)}vh`, "--delay": `${i * 0.28}s`, "--r": `${rand(-200, 200)}deg` } as CSSProperties}
        >
          <span className="tomato">🍅</span>
          <span className="splat" />
        </span>
      ));
    default:
      return [];
  }
}
