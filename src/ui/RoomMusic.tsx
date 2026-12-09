// The room's music (private online rooms; the host picks it in the lobby): a YouTube playlist or
// video, or a music pack people uploaded. Plays in a small player you can drag around.
// YouTube plays through our own yt.html, hosted on the game's website, which embeds YouTube:
// YouTube only plays embeds on pages with a normal web address, and the desktop app's pages
// don't have one. Uploaded packs play in a plain <audio>.
import { useEffect, useRef, useState } from "react";
import type { PackMusic } from "../../shared/youtube";
import type { SoundPackSummary } from "../../shared/types";
import { WEB_URL, api } from "../lib/api";
import { useSettings } from "../lib/settings";
import { useGame } from "../game/store";
import { Icon } from "./icons";
import { SettingRow } from "./common";

/** True when the room's YouTube music should play here (so the built-in music stays quiet). */
export function useRoomMusicActive() {
  const music = useGame((g) => (g.ctl?.mode === "online" ? g.view?.settings.music : null));
  const on = useSettings((s) => s.roomMusic);
  return !!music && on;
}

const playerBase = () =>
  /^https?:$/.test(location.protocol) && !/tauri/.test(location.host) ? new URL("yt.html", location.href).href : new URL("yt.html", WEB_URL).href;

const level = (s: ReturnType<typeof useSettings.getState>) => (s.muted ? 0 : Math.round(s.volume * s.musicVolume * 100));

const POS_KEY = "rtr.ytpos2";
type Pos = { left: number; top: number };
const W = 240; // YouTube needs at least 200×200 for the video
const H = 234; // bar + video

/** Where it sits until you drag it: the empty corner of the lobby, or up by the scores in a game. */
const autoPos = (inLobby: boolean): Pos => (inLobby ? { left: 54, top: window.innerHeight - H - 130 } : { left: window.innerWidth - W - 18, top: 92 });
const clampPos = (p: Pos): Pos => ({
  left: Math.min(window.innerWidth - W, Math.max(0, p.left)),
  top: Math.min(window.innerHeight - 40, Math.max(0, p.top)),
});

export function RoomMusicPlayer() {
  const active = useRoomMusicActive();
  const music = useGame((g) => g.view?.settings.music ?? null);
  const set = useSettings((s) => s.set);
  const frame = useRef<HTMLIFrameElement>(null);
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
  const isPack = music?.kind === "pack";

  // follow the music volume
  useEffect(() => {
    if (!active || isPack) return;
    const send = () => frame.current?.contentWindow?.postMessage({ rtr: "volume", value: level(useSettings.getState()) }, "*");
    return useSettings.subscribe(send);
  }, [active, isPack]);

  // what the YouTube player tells us: the song title, and why it can't play. (A pack's player
  // sets these itself, and its effects run before this one, so leave them be.)
  useEffect(() => {
    if (isPack) return;
    setTitle("");
    setProblem(null);
    const on = (e: MessageEvent) => {
      if (e.source !== frame.current?.contentWindow) return;
      const m = e.data as {
        rtr?: boolean;
        type?: string;
        title?: string;
        code?: number | string;
      };
      if (!m?.rtr) return;
      if (m.type === "state" && m.title) {
        setTitle(m.title);
        setProblem(null);
      }
      if (m.type === "error")
        setProblem(
          m.code === 101 || m.code === 150
            ? "The owner of this video doesn't allow it to play in other apps. Skipping…"
            : m.code === 100
              ? "That video or playlist is private or gone."
              : m.code === "bad-link"
                ? "That's not a YouTube link."
                : "YouTube couldn't play this one.",
        );
    };
    window.addEventListener("message", on);
    return () => window.removeEventListener("message", on);
  }, [music?.id, isPack]);

  if (!active || !music) return null;
  const src =
    music.kind === "pack"
      ? ""
      : `${playerBase()}?${music.kind === "playlist" ? "list" : "v"}=${encodeURIComponent(music.id)}&vol=${level(useSettings.getState())}`;
  const pack = music.kind === "pack" ? music : null;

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
    <div className={`yt-player${pack ? " audio-only" : ""}`} style={{ left: pos.left, top: pos.top, width: W }}>
      <div
        className="yt-bar"
        onPointerDown={drag}
        onDoubleClick={(e) => {
          if ((e.target as Element).closest("button")) return;
          setSaved(null);
          localStorage.removeItem(POS_KEY);
        }}
        title="Drag to move. Double-click to put it back"
      >
        <Icon name="music" size={14} />
        <span className="grow yt-title" title={problem ?? title}>
          {problem ?? (title || pack?.name || "Room music")}
        </span>
        <button
          className="icon-btn sm"
          title="Next song"
          aria-label="Next song"
          onClick={() => (pack ? setSkip((n) => n + 1) : frame.current?.contentWindow?.postMessage({ rtr: "next" }, "*"))}
        >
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
      {pack ? (
        <PackPlayer key={pack.id} pack={pack} skip={skip} onTitle={setTitle} onProblem={setProblem} />
      ) : (
        <iframe
          key={`${music.kind}:${music.id}`}
          ref={frame}
          src={src}
          title="Room music"
          allow="autoplay; encrypted-media"
          referrerPolicy="strict-origin-when-cross-origin"
        />
      )}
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

/** Plays an uploaded music pack: every track in a shuffled order, round and round. */
const MIME: Record<string, string> = { mp3: "audio/mpeg", m4a: "audio/mp4", aac: "audio/aac", ogg: "audio/ogg", opus: "audio/ogg; codecs=opus", webm: "audio/webm", wav: "audio/wav" };
/** Whether this device's web engine can play the file (the Mac app can't play OGG, for one). */
const canPlay = (url: string) => {
  const ext = url.split("?")[0].split(".").pop()?.toLowerCase() ?? "";
  const type = MIME[ext];
  return !type || new Audio().canPlayType(type) !== "";
};
const CANT_PLAY = "This device can't play this pack's files. Its maker can convert them to MP3 on the pack's page.";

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
  const audio = useRef<HTMLAudioElement>(null);
  const [order] = useState(() => shuffle(pack.tracks.filter((t) => canPlay(t.url))));
  const [at, setAt] = useState(0);
  const failed = useRef(0);
  const first = useRef(skip);
  const track = order[at % order.length];
  const next = () => setAt((i) => i + 1);

  useEffect(() => {
    if (skip !== first.current) next();
  }, [skip]);
  useEffect(() => {
    if (!order.length) onProblem(CANT_PLAY);
  }, [order]);

  useEffect(() => {
    const el = audio.current;
    if (!el) return;
    el.volume = level(useSettings.getState()) / 100;
    return useSettings.subscribe((s) => {
      el.volume = level(s) / 100;
    });
  }, []);

  useEffect(() => {
    const el = audio.current;
    if (!el || !track) return;
    onTitle(track.name);
    el.src = track.url;
    el.play().then(
      () => onProblem(null),
      (e: Error) => {
        // the browser wants a click first
        if (e.name === "NotAllowedError") {
          onProblem("Click anywhere to start the music");
          const go = () =>
            el.play().then(
              () => onProblem(null),
              () => {},
            );
          window.addEventListener("pointerdown", go, { once: true });
        }
      },
    );
  }, [at, track]);

  return (
    <audio
      ref={audio}
      preload="auto"
      onPlaying={() => (failed.current = 0)}
      onEnded={next}
      onError={() => {
        // skip a track that won't load, but don't spin through a whole broken pack
        if (++failed.current >= order.length) onProblem(pack.tracks.some((t) => /\.mp3$/i.test(t.url)) ? "These tracks won't play right now." : CANT_PLAY);
        else next();
      }}
    />
  );
}

/** Lobby row: the host sets the room's YouTube playlist (private rooms only); everyone else sees it. */
export function RoomMusicSetting({ isHost, isPublic }: { isHost: boolean; isPublic: boolean }) {
  const music = useGame((g) => g.view?.settings.music ?? null);
  const ctl = useGame((g) => g.ctl);
  const on = useSettings((s) => s.roomMusic);
  const set = useSettings((s) => s.set);
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const [picking, setPicking] = useState(false);
  const label = music
    ? music.kind === "pack"
      ? music.name
      : (music.name ?? (music.kind === "playlist" ? "YouTube playlist" : "YouTube video"))
    : "Built-in music";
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
  const save = async (value: string) => {
    if (!ctl || busy) return;
    setBusy(true);
    setErr(null);
    try {
      await ctl.roomMusic(value);
      setInput("");
    } catch (e) {
      setErr(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  if (isPublic)
    return (
      <SettingRow label="Room music" hint="Playlists and music packs are for private rooms only">
        <span className="tag outline">Built-in</span>
      </SettingRow>
    );

  return (
    <div className="col" style={{ gap: 8, padding: "10px 0" }}>
      <div className="row" style={{ gap: 12 }}>
        <div className="grow">
          <div style={{ fontWeight: 800 }}>Room music</div>
          <div className="muted" style={{ fontSize: 13, fontWeight: 600 }}>
            {isHost ? "Pick a music pack, or paste a YouTube playlist or video link" : "The host can pick a music pack or YouTube playlist"}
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
        <form
          className="row"
          style={{ gap: 8 }}
          onSubmit={(e) => {
            e.preventDefault();
            if (input.trim()) save(input.trim());
          }}
        >
          <input
            className="grow"
            value={input}
            maxLength={300}
            placeholder="youtube.com/playlist?list=…"
            aria-label="YouTube link"
            onChange={(e) => (setInput(e.target.value), setErr(null))}
          />
          <button className="btn sm dark" disabled={busy || !input.trim()}>
            Set
          </button>
          <button type="button" className="btn sm" disabled={busy} onClick={() => setPicking((x) => !x)} aria-expanded={picking}>
            Packs
          </button>
          {music && (
            <button type="button" className="btn sm" disabled={busy} onClick={() => save("")}>
              Clear
            </button>
          )}
        </form>
      )}
      {isHost && picking && <MusicPackPicker current={music?.kind === "pack" || music?.name ? label : null} busy={busy} onPick={pickPack} />}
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
          (p) => (p.youtube || p.fileCount > 0) && !seen.has(p.id) && (seen.add(p.id), true),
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
              {p.isOfficial ? "Official" : (p.ownerName ?? "Anonymous")} · {p.youtube ? "YouTube" : `${p.fileCount} track${p.fileCount === 1 ? "" : "s"}`}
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
