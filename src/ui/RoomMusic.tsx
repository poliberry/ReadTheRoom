// The room's YouTube music (private online rooms; the host picks it in the lobby).
// Plays in a small player you can drag around. It embeds our own yt.html, hosted on the game's
// website, which embeds YouTube: YouTube only plays embeds on pages with a normal web address,
// and the desktop app's pages don't have one.
import { useEffect, useRef, useState } from "react";
import { WEB_URL } from "../lib/api";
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
const autoPos = (inLobby: boolean): Pos =>
  inLobby ? { left: 54, top: window.innerHeight - H - 130 } : { left: window.innerWidth - W - 18, top: 92 };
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
  useEffect(() => {
    const on = () => resized((n) => n + 1);
    window.addEventListener("resize", on);
    return () => window.removeEventListener("resize", on);
  }, []);
  const pos = clampPos(saved ?? autoPos(inLobby));

  // follow the music volume
  useEffect(() => {
    if (!active) return;
    const send = () => frame.current?.contentWindow?.postMessage({ rtr: "volume", value: level(useSettings.getState()) }, "*");
    return useSettings.subscribe(send);
  }, [active]);

  // what the player tells us: the song title, and why it can't play
  useEffect(() => {
    setTitle("");
    setProblem(null);
    const on = (e: MessageEvent) => {
      if (e.source !== frame.current?.contentWindow) return;
      const m = e.data as { rtr?: boolean; type?: string; title?: string; code?: number | string };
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
  }, [music?.id]);

  if (!active || !music) return null;
  const src = `${playerBase()}?${music.kind === "playlist" ? "list" : "v"}=${encodeURIComponent(music.id)}&vol=${level(useSettings.getState())}`;

  const drag = (e: React.PointerEvent) => {
    if ((e.target as Element).closest("button")) return;
    const start = { x: e.clientX, y: e.clientY, ...pos };
    const el = e.currentTarget as HTMLElement;
    el.setPointerCapture(e.pointerId);
    let last = pos;
    const move = (ev: PointerEvent) => {
      last = clampPos({ left: start.left + ev.clientX - start.x, top: start.top + ev.clientY - start.y });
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
    <div className="yt-player" style={{ left: pos.left, top: pos.top, width: W }}>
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
        <span className="grow yt-title">{problem ?? (title || "Room music")}</span>
        <button className="icon-btn sm" title="Next song" aria-label="Next song" onClick={() => frame.current?.contentWindow?.postMessage({ rtr: "next" }, "*")}>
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
      <iframe
        key={`${music.kind}:${music.id}`}
        ref={frame}
        src={src}
        title="Room music"
        allow="autoplay; encrypted-media"
        referrerPolicy="strict-origin-when-cross-origin"
      />
    </div>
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

  const label = music ? (music.kind === "playlist" ? "YouTube playlist" : "YouTube video") : "Built-in music";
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
      <SettingRow label="Room music" hint="YouTube playlists are for private rooms only">
        <span className="tag outline">Built-in</span>
      </SettingRow>
    );

  return (
    <div className="col" style={{ gap: 8, padding: "10px 0" }}>
      <div className="row" style={{ gap: 12 }}>
        <div className="grow">
          <div style={{ fontWeight: 800 }}>Room music</div>
          <div className="muted" style={{ fontSize: 13, fontWeight: 600 }}>
            {isHost ? "Paste a YouTube playlist or video link to play it for everyone here" : "The host can pick a YouTube playlist"}
          </div>
        </div>
        <span className={`tag ${music ? "mustard" : "outline"}`}>
          <Icon name="music" size={11} /> {label}
        </span>
      </div>
      {music && !on && (
        <div className="row tile flat" style={{ padding: "6px 8px 6px 12px", gap: 8, fontSize: 13, fontWeight: 700 }}>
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
          {music && (
            <button type="button" className="btn sm" disabled={busy} onClick={() => save("")}>
              Clear
            </button>
          )}
        </form>
      )}
      {err && (
        <div style={{ color: "var(--accent-2)", fontSize: 12.5, fontWeight: 700 }} role="alert">
          {err}
        </div>
      )}
    </div>
  );
}
