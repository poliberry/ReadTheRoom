// The soundboard: search Freesound.org for a short clip, or pick one from a soundboard pack people
// uploaded, try it yourself for free, then play it to the whole table for Card Points. The server
// looks every clip up itself.
import { useEffect, useRef, useState } from "react";
import { SOUNDBOARD_COST, SOUND_LIMITS, type BoardSound, type SoundPack, type SoundPackSummary } from "../../shared/types";
import { act, useGame } from "../game/store";
import { api } from "../lib/api";
import { useSettings } from "../lib/settings";
import { errorMessage } from "../lib/ui";
import { Icon } from "./icons";
import { useOutside } from "./TableExtras";
import { playAny, type Playing } from "./webClip";
import { useMyCardPoints } from "./WriteCard";

const IDEAS = ["bruh", "fart", "laugh", "scream", "boing", "wow", "fail", "applause"];

/** Whether the server has a Freesound key, and sound packs (asked once). */
const soundboardOn = () =>
  (enabled ??= api.config().then(
    (c) => ({ search: !!c.soundboard, packs: !!c.uploads }),
    () => ((enabled = null), { search: false, packs: false }),
  ));
let enabled: Promise<{ search: boolean; packs: boolean }> | null = null;

/** Sound effects volume, for clips played through <audio>. */
export const clipVolume = () => {
  const s = useSettings.getState();
  return s.muted ? 0 : Math.max(0, Math.min(1, s.volume * s.sfxVolume));
};

let previewing: Playing | null = null;
let previewSeq = 0;
function stopPreview() {
  previewSeq++;
  previewing?.stop();
  previewing = null;
}

export function SoundboardButton() {
  const online = useGame((g) => g.ctl?.mode === "online");
  const view = useGame((g) => g.view);
  const meId = useGame((g) => g.meId);
  const points = useMyCardPoints();
  const [on, setOn] = useState({ search: false, packs: false });
  const [tab, setTab] = useState<"search" | "packs">("search");
  const [packs, setPacks] = useState<SoundPackSummary[] | null>(null);
  const [pack, setPack] = useState<SoundPack | null>(null);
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
    soundboardOn().then((v) => {
      if (!alive) return;
      setOn(v);
      if (!v.search) setTab("packs");
    });
    return () => {
      alive = false;
    };
  }, [online]);
  useEffect(() => {
    if (!open) (stopPreview(), setPlaying(null));
  }, [open]);
  useEffect(() => () => stopPreview(), []);

  const me = view?.players.find((p) => p.id === meId && !p.isBot);
  // the packs, once you look at them: official first, then yours, then everyone else's
  useEffect(() => {
    if (!open || tab !== "packs" || packs) return;
    let alive = true;
    Promise.all([api.soundPacks("public", "board"), api.soundPacks("mine", "board").catch(() => [] as SoundPackSummary[])]).then(
      ([pub, mine]) => {
        if (!alive) return;
        const seen = new Set<string>();
        setPacks(
          [...pub.filter((p) => p.isOfficial), ...mine, ...pub.filter((p) => !p.isOfficial)].filter(
            (p) => p.fileCount > 0 && !seen.has(p.id) && (seen.add(p.id), true),
          ),
        );
      },
      (e) => alive && setErr(errorMessage(e)),
    );
    return () => {
      alive = false;
    };
  }, [open, tab, packs]);

  if (!online || !(on.search || on.packs) || !view || !me) return null;

  const openPack = async (id: string) => {
    setErr(null);
    try {
      setPack(await api.soundPack(id));
    } catch (e) {
      setErr(errorMessage(e));
    }
  };
  const packSounds: BoardSound[] = (pack?.files ?? []).map((f) => ({
    id: f.id,
    name: f.name,
    user: pack?.ownerName ?? "",
    license: "",
    preview: f.url,
    duration: Math.round(f.duration * 10) / 10,
    pack: pack?.name,
  }));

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
    if (playing === s.id) return (stopPreview(), setPlaying(null));
    stopPreview();
    const seq = previewSeq;
    setPlaying(s.id);
    playAny(s.preview, { bus: "sfx", maxSeconds: SOUND_LIMITS.board.seconds, onEnded: () => setPlaying((cur) => (cur === s.id ? null : cur)) }).then(
      (p) => {
        if (seq !== previewSeq) return p?.stop();
        previewing = p;
        if (!p) setPlaying(null);
      },
      () => seq === previewSeq && (setPlaying(null), setErr("That one wouldn't play. Try another.")),
    );
  };

  const play = async (s: BoardSound) => {
    setBusy(true);
    stopPreview();
    setPlaying(null);
    await act((c) => c.sound(s.id, !!s.pack));
    setBusy(false);
    if (!useGame.getState().error) {
      setOpen(false);
      setCooling(true);
      window.setTimeout(() => setCooling(false), 4000);
    }
  };

  const poor = points < SOUNDBOARD_COST;
  const list = (items: BoardSound[]) => (
    <div className="sb-list">
      {items.map((s) => (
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
              {s.license && <>{s.license} · </>}
              {s.duration}s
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
  );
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
          {on.search && on.packs && (
            <div className="seg" style={{ marginBottom: 8, display: "flex" }}>
              <button className={tab === "search" ? "on" : ""} style={{ flex: 1 }} onClick={() => (setTab("search"), setErr(null))}>
                Search
              </button>
              <button className={tab === "packs" ? "on" : ""} style={{ flex: 1 }} onClick={() => (setTab("packs"), setErr(null))}>
                Packs
              </button>
            </div>
          )}
          {tab === "search" ? (
            <>
              <form
                className="row"
                style={{ gap: 6 }}
                onSubmit={(e) => {
                  e.preventDefault();
                  search(q);
                }}
              >
                <input
                  className="grow"
                  value={q}
                  maxLength={60}
                  placeholder="Search sounds…"
                  aria-label="Search sounds"
                  onChange={(e) => setQ(e.target.value)}
                  autoFocus
                />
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
              {sounds && !searching && sounds.length > 0 && list(sounds)}
            </>
          ) : pack ? (
            <>
              <div className="row" style={{ gap: 6 }}>
                <button className="icon-btn sm" aria-label="Back to packs" onClick={() => (stopPreview(), setPlaying(null), setPack(null))}>
                  <Icon name="back" size={13} />
                </button>
                <div className="grow sb-text">
                  <div className="sb-name">{pack.name}</div>
                  <div className="sb-meta">{pack.isOfficial ? "Official" : `by ${pack.ownerName ?? "Anonymous"}`}</div>
                </div>
              </div>
              {err && (
                <div className="sb-note" role="alert">
                  {err}
                </div>
              )}
              {packSounds.length ? list(packSounds) : <div className="sb-note muted">This pack is empty.</div>}
            </>
          ) : (
            <>
              {err && (
                <div className="sb-note" role="alert">
                  {err}
                </div>
              )}
              {!packs && !err && <div className="sb-note muted">Loading packs…</div>}
              {packs && !packs.length && <div className="sb-note muted">No soundboard packs yet. Make one under Sound packs on the home screen.</div>}
              {packs && packs.length > 0 && (
                <div className="sb-list" style={{ marginTop: 0 }}>
                  {packs.map((p) => (
                    <button key={p.id} className="sb-row sb-pack" onClick={() => openPack(p.id)}>
                      <div className="grow sb-text">
                        <div className="sb-name">{p.name}</div>
                        <div className="sb-meta">
                          {p.isOfficial ? "Official" : (p.ownerName ?? "Anonymous")} · {p.fileCount} clip{p.fileCount === 1 ? "" : "s"}
                        </div>
                      </div>
                      <Icon name="chevron" size={13} />
                    </button>
                  ))}
                </div>
              )}
            </>
          )}
          <div className="sb-credit muted">
            {tab === "search" ? "Sounds from Freesound.org." : "Sounds people uploaded."} Everyone hears them, so keep it fun.
          </div>
        </div>
      )}
    </div>
  );
}
