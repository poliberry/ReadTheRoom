// The soundboard: search Freesound.org for a short clip, try it yourself for free, then play it
// to the whole table for Card Points. The server looks every clip up on Freesound itself.
import { useEffect, useRef, useState } from "react";
import { SOUNDBOARD_COST, type BoardSound } from "../../shared/types";
import { act, useGame } from "../game/store";
import { api } from "../lib/api";
import { useSettings } from "../lib/settings";
import { errorMessage } from "../lib/ui";
import { Icon } from "./icons";
import { useOutside } from "./TableExtras";
import { useMyCardPoints } from "./WriteCard";

const IDEAS = ["bruh", "fart", "laugh", "scream", "boing", "wow", "fail", "applause"];

let enabled: Promise<boolean> | null = null;
/** Whether the server has a Freesound key (asked once). */
const soundboardOn = () => (enabled ??= api.config().then((c) => !!c.soundboard, () => ((enabled = null), false)));

/** Sound effects volume, for clips played through <audio>. */
export const clipVolume = () => {
  const s = useSettings.getState();
  return s.muted ? 0 : Math.max(0, Math.min(1, s.volume * s.sfxVolume));
};

let previewing: HTMLAudioElement | null = null;
function stopPreview() {
  previewing?.pause();
  previewing = null;
}

export function SoundboardButton() {
  const online = useGame((g) => g.ctl?.mode === "online");
  const view = useGame((g) => g.view);
  const meId = useGame((g) => g.meId);
  const points = useMyCardPoints();
  const [on, setOn] = useState(false);
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState("");
  const [sounds, setSounds] = useState<BoardSound[] | null>(null);
  const [searching, setSearching] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [playing, setPlaying] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [cooling, setCooling] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useOutside(ref, open, () => setOpen(false));

  useEffect(() => {
    if (!online) return;
    let alive = true;
    soundboardOn().then((v) => alive && setOn(v));
    return () => {
      alive = false;
    };
  }, [online]);
  useEffect(() => {
    if (!open) (stopPreview(), setPlaying(null));
  }, [open]);
  useEffect(() => () => stopPreview(), []);

  const me = view?.players.find((p) => p.id === meId && !p.isBot);
  if (!online || !on || !view || !me) return null;

  const search = async (text: string) => {
    const query = text.trim();
    if (!query || searching) return;
    setQ(query);
    setSearching(true);
    setErr(null);
    try {
      const { sounds } = await api.searchSounds(query);
      setSounds(sounds);
    } catch (e) {
      setErr(errorMessage(e));
    } finally {
      setSearching(false);
    }
  };

  const preview = (s: BoardSound) => {
    if (playing === s.id) return stopPreview(), setPlaying(null);
    stopPreview();
    const a = new Audio(s.preview);
    a.volume = clipVolume();
    a.onended = () => setPlaying((cur) => (cur === s.id ? null : cur));
    a.onerror = () => (setPlaying(null), setErr("That one wouldn't play. Try another."));
    previewing = a;
    setPlaying(s.id);
    a.play().catch(() => setPlaying(null));
  };

  const play = async (s: BoardSound) => {
    setBusy(true);
    stopPreview();
    setPlaying(null);
    await act((c) => c.sound(s.id));
    setBusy(false);
    if (!useGame.getState().error) {
      setOpen(false);
      setCooling(true);
      window.setTimeout(() => setCooling(false), 4000);
    }
  };

  const poor = points < SOUNDBOARD_COST;
  return (
    <div className="pop-wrap" ref={ref}>
      <button className={`dock-btn ${open ? "on" : ""}`} title="Soundboard (Card Points)" aria-label="Soundboard" onClick={() => setOpen(!open)}>
        <Icon name="volume" size={20} />
      </button>
      {open && (
        <div className="extras-pop paper sb-pop">
          <div className="row" style={{ marginBottom: 8 }}>
            <div className="eyebrow grow">Soundboard</div>
            <span className="tag mustard num">{points} pts</span>
          </div>
          <form
            className="row"
            style={{ gap: 6 }}
            onSubmit={(e) => {
              e.preventDefault();
              search(q);
            }}
          >
            <input className="grow" value={q} maxLength={60} placeholder="Search sounds…" aria-label="Search sounds" onChange={(e) => setQ(e.target.value)} autoFocus />
            <button className="btn sm dark" disabled={searching || !q.trim()} aria-label="Search">
              <Icon name="search" size={14} />
            </button>
          </form>
          {!sounds && !searching && (
            <div className="sb-ideas">
              {IDEAS.map((i) => (
                <button key={i} className="tag outline click" onClick={() => search(i)}>
                  {i}
                </button>
              ))}
            </div>
          )}
          {err && (
            <div className="sb-note" role="alert">
              {err}
            </div>
          )}
          {searching && <div className="sb-note muted">Searching…</div>}
          {sounds && !searching && !sounds.length && <div className="sb-note muted">Nothing short enough came up. Try another word.</div>}
          {sounds && !searching && sounds.length > 0 && (
            <div className="sb-list">
              {sounds.map((s) => (
                <div key={s.id} className="sb-row">
                  <button
                    className="icon-btn sm"
                    data-sfx="none"
                    title={playing === s.id ? "Stop" : "Listen (just you, free)"}
                    aria-label={playing === s.id ? `Stop ${s.name}` : `Listen to ${s.name}`}
                    onClick={() => preview(s)}
                  >
                    <Icon name={playing === s.id ? "pause" : "play"} size={13} />
                  </button>
                  <div className="grow sb-text">
                    <div className="sb-name" title={s.name}>
                      {s.name}
                    </div>
                    <div className="sb-meta">
                      {s.user && <>by {s.user} · </>}
                      {s.license} · {s.duration}s
                    </div>
                  </div>
                  <button
                    className="btn sm"
                    data-sfx="none"
                    disabled={poor || busy || cooling}
                    title={poor ? `Needs ${SOUNDBOARD_COST} Card Points` : "Play it to everyone"}
                    onClick={() => play(s)}
                  >
                    Play <span className="tag num">{SOUNDBOARD_COST}</span>
                  </button>
                </div>
              ))}
            </div>
          )}
          <div className="sb-credit muted">Sounds from Freesound.org. Everyone hears them, so keep it fun.</div>
        </div>
      )}
    </div>
  );
}
