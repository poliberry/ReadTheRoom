// The room's music (private online rooms; the host picks it in the lobby): a music pack of
// uploaded tracks. Plays through Web Audio, with a small bar you can drag around.
import { useEffect, useRef, useState } from "react";
import type { PackMusic } from "../../shared/roomMusic";
import type { SoundPackSummary } from "../../shared/types";
import { api } from "../lib/api";
import { useSettings } from "../lib/settings";
import { useGame } from "../game/store";
import { Icon } from "./icons";
import { audioContext } from "./audio";
import { loadBuffer, playBuffer, whenRunning, type Playing } from "./webClip";
import { SettingRow } from "./common";

/** The room's music pack, when there is one. */
const usePackMusic = (): PackMusic | null =>
  useGame((g) => {
    const m = g.ctl?.mode === "online" ? g.view?.settings.music : null;
    return m?.kind === "pack" ? m : null;
  });

/** True when the room's music should play here (so the built-in music stays quiet). */
export function useRoomMusicActive() {
  const music = usePackMusic();
  const on = useSettings((s) => s.roomMusic);
  return !!music && on;
}

const POS_KEY = "rtr.musicpos";
type Pos = { left: number; top: number };
const W = 240;
const H = 40;

/** Where it sits until you drag it: the empty corner of the lobby, or up by the scores in a game. */
const autoPos = (inLobby: boolean): Pos => (inLobby ? { left: 54, top: window.innerHeight - H - 130 } : { left: window.innerWidth - W - 18, top: 92 });
const clampPos = (p: Pos): Pos => ({
  left: Math.min(window.innerWidth - W, Math.max(0, p.left)),
  top: Math.min(window.innerHeight - 40, Math.max(0, p.top)),
});

export function RoomMusicPlayer() {
  const active = useRoomMusicActive();
  const pack = usePackMusic();
  const set = useSettings((s) => s.set);
  const [title, setTitle] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const inLobby = useGame((g) => g.view?.phase === "lobby");
  // null: not dragged yet, so it follows the screen
  const [saved, setSaved] = useState<Pos | null>(() => {
    try {
      const p = JSON.parse(localStorage.getItem(POS_KEY) ?? "null");
      return typeof p?.left === "number" && typeof p?.top === "number" ? p : null;
    } catch {
      return null;
    }
  });
  const [, resized] = useState(0);
  const [skip, setSkip] = useState(0);
  useEffect(() => {
    const on = () => resized((n) => n + 1);
    window.addEventListener("resize", on);
    return () => window.removeEventListener("resize", on);
  }, []);
  const pos = clampPos(saved ?? autoPos(inLobby));

  if (!active || !pack) return null;

  const drag = (e: React.PointerEvent) => {
    if ((e.target as Element).closest("button")) return;
    const start = { x: e.clientX, y: e.clientY, ...pos };
    const el = e.currentTarget as HTMLElement;
    el.setPointerCapture(e.pointerId);
    let last = pos;
    const move = (ev: PointerEvent) => {
      last = clampPos({
        left: start.left + ev.clientX - start.x,
        top: start.top + ev.clientY - start.y,
      });
      setSaved(last);
    };
    const up = () => {
      el.removeEventListener("pointermove", move);
      el.removeEventListener("pointerup", up);
      localStorage.setItem(POS_KEY, JSON.stringify(last));
    };
    el.addEventListener("pointermove", move);
    el.addEventListener("pointerup", up);
  };

  return (
    <div className="room-player" style={{ left: pos.left, top: pos.top, width: W }}>
      <div
        className="room-player-bar"
        onPointerDown={drag}
        onDoubleClick={(e) => {
          if ((e.target as Element).closest("button")) return;
          setSaved(null);
          localStorage.removeItem(POS_KEY);
        }}
        title="Drag to move. Double-click to put it back"
      >
        <Icon name="music" size={14} />
        <span className="grow room-player-title" title={problem ?? title}>
          {problem ?? (title || pack.name)}
        </span>
        <button className="icon-btn sm" title="Next song" aria-label="Next song" onClick={() => setSkip((n) => n + 1)}>
          <Icon name="next" size={13} />
        </button>
        <button
          className="icon-btn sm"
          title="Turn off room music for me (back on in Settings)"
          aria-label="Turn off room music"
          onClick={() => set({ roomMusic: false })}
        >
          <Icon name="close" size={13} />
        </button>
      </div>
      <PackPlayer key={pack.id} pack={pack} skip={skip} onTitle={setTitle} onProblem={setProblem} />
    </div>
  );
}

const shuffle = <T,>(xs: T[]) => {
  const a = xs.slice();
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
};

const CANT_PLAY = "These tracks won't play here. The pack's maker can convert them to MP3 on its page.";

/**
 * Plays an uploaded music pack: every track in a shuffled order, round and round. Through Web
 * Audio (see webClip.ts): each track is downloaded and decoded, and the next one is fetched while
 * this one plays.
 */
function PackPlayer({
  pack,
  skip,
  onTitle,
  onProblem,
}: {
  pack: PackMusic;
  skip: number;
  onTitle: (t: string) => void;
  onProblem: (p: string | null) => void;
}) {
  const [order] = useState(() => shuffle(pack.tracks));
  const [at, setAt] = useState(0);
  const failed = useRef(0);
  const first = useRef(skip);
  const next = () => setAt((i) => i + 1);

  useEffect(() => {
    if (skip !== first.current) next();
  }, [skip]);

  useEffect(() => {
    const ctx = audioContext();
    if (!ctx || !order.length) return onProblem(CANT_PLAY);
    const track = order[at % order.length];
    let alive = true;
    let playing: Playing | null = null;
    onTitle(track.name);
    onProblem(`Loading ${track.name}…`);
    (async () => {
      try {
        const buf = await loadBuffer(track.url);
        if (!alive) return;
        await whenRunning(ctx, () => onProblem("Click anywhere to start the music"));
        if (!alive) return;
        onProblem(null);
        failed.current = 0;
        playing = playBuffer(buf, {
          bus: "music",
          onEnded: () => alive && next(),
        });
        // fetch the next one while this plays (the browser keeps the download, not the decode)
        if (order.length > 1) fetch(order[(at + 1) % order.length].url).catch(() => {});
      } catch {
        if (!alive) return;
        // skip a track that won't load, but don't spin through a whole broken pack
        if (++failed.current >= order.length) onProblem(CANT_PLAY);
        else next();
      }
    })();
    return () => {
      alive = false;
      playing?.stop();
    };
  }, [at]);

  return null;
}

/** Lobby row: the host picks the room's music pack (private rooms only); everyone else sees it. */
export function RoomMusicSetting({ isHost, isPublic }: { isHost: boolean; isPublic: boolean }) {
  const music = usePackMusic();
  const ctl = useGame((g) => g.ctl);
  const on = useSettings((s) => s.roomMusic);
  const set = useSettings((s) => s.set);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const [picking, setPicking] = useState(false);
  const label = music ? music.name : "Built-in music";
  const pickPack = async (id: string) => {
    if (!ctl || busy) return;
    setBusy(true);
    setErr(null);
    try {
      await ctl.roomMusicPack(id);
      setPicking(false);
    } catch (e) {
      setErr(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };
  const clear = async () => {
    if (!ctl || busy) return;
    setBusy(true);
    setErr(null);
    try {
      await ctl.clearRoomMusic();
    } catch (e) {
      setErr(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  if (isPublic)
    return (
      <SettingRow label="Room music" hint="Music packs are for private rooms only">
        <span className="tag outline">Built-in</span>
      </SettingRow>
    );

  return (
    <div className="col" style={{ gap: 8, padding: "10px 0" }}>
      <div className="row" style={{ gap: 12 }}>
        <div className="grow">
          <div style={{ fontWeight: 800 }}>Room music</div>
          <div className="muted" style={{ fontSize: 13, fontWeight: 600 }}>
            {isHost ? "Pick a music pack for this room" : "The host can pick a music pack"}
          </div>
        </div>
        <span
          className={`tag ${music ? "mustard" : "outline"}`}
          style={{
            maxWidth: 180,
            overflow: "hidden",
            textOverflow: "ellipsis",
            whiteSpace: "nowrap",
          }}
          title={label}
        >
          <Icon name="music" size={11} /> {label}
        </span>
      </div>
      {music && !on && (
        <div
          className="row tile flat"
          style={{
            padding: "6px 8px 6px 12px",
            gap: 8,
            fontSize: 13,
            fontWeight: 700,
          }}
        >
          <span className="grow">You turned room music off.</span>
          <button className="btn sm" onClick={() => set({ roomMusic: true })}>
            Turn on
          </button>
        </div>
      )}
      {isHost && (
        <div className="row" style={{ gap: 8 }}>
          <button type="button" className="btn sm" disabled={busy} onClick={() => setPicking((x) => !x)} aria-expanded={picking}>
            Packs
          </button>
          {music && (
            <button type="button" className="btn sm" disabled={busy} onClick={clear}>
              Clear
            </button>
          )}
        </div>
      )}
      {isHost && picking && <MusicPackPicker current={music ? label : null} busy={busy} onPick={pickPack} />}
      {err && (
        <div style={{ color: "var(--accent-2)", fontSize: 12.5, fontWeight: 700 }} role="alert">
          {err}
        </div>
      )}
    </div>
  );
}

/** The host's list of music packs to play: the official ones, their own, and other people's public ones. */
function MusicPackPicker({ current, busy, onPick }: { current: string | null; busy: boolean; onPick: (id: string) => void }) {
  const [packs, setPacks] = useState<SoundPackSummary[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    Promise.all([api.soundPacks("public", "music"), api.soundPacks("mine", "music").catch(() => [] as SoundPackSummary[])]).then(
      ([pub, mine]) => {
        if (!live) return;
        const seen = new Set<string>();
        const all = [...pub.filter((p) => p.isOfficial), ...mine, ...pub.filter((p) => !p.isOfficial)].filter(
          (p) => p.fileCount > 0 && !seen.has(p.id) && (seen.add(p.id), true),
        );
        setPacks(all);
      },
      (e) => live && setErr(e instanceof Error ? e.message : String(e)),
    );
    return () => {
      live = false;
    };
  }, []);
  if (err)
    return (
      <div className="muted" style={{ fontSize: 12.5, fontWeight: 700 }}>
        {err}
      </div>
    );
  if (!packs)
    return (
      <div className="muted" style={{ fontSize: 12.5, fontWeight: 700 }}>
        Loading packs…
      </div>
    );
  if (!packs.length)
    return (
      <div className="muted" style={{ fontSize: 12.5, fontWeight: 700 }}>
        No music packs yet. Make one under Sound packs on the home screen.
      </div>
    );
  return (
    <div className="sb-list" style={{ marginTop: 0, maxHeight: 220 }}>
      {packs.map((p) => (
        <div key={p.id} className="sb-row">
          <div className="grow sb-text">
            <div className="sb-name">{p.name}</div>
            <div className="sb-meta">
              {p.isOfficial ? "Official" : (p.ownerName ?? "Anonymous")} · {p.fileCount} track{p.fileCount === 1 ? "" : "s"}
            </div>
          </div>
          <button className="btn sm dark" disabled={busy || current === p.name} onClick={() => onPick(p.id)}>
            {current === p.name ? "Playing" : "Play"}
          </button>
        </div>
      ))}
    </div>
  );
}
