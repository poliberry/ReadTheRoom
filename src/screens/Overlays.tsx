import { Fragment, useEffect, useRef, useState } from "react";
import { CARD_FONTS, CARD_STYLES, CARD_THEMES, SYSTEM_FONT, TABLE_THEMES, fontFor, systemFontName } from "../three/look";
import { canListFonts, systemFonts } from "../lib/fonts";
import { AVATAR_COLORS } from "../../shared/types";
import { displayAvatar, displayName, displayPhoto, useAuth } from "../lib/auth";
import { squarePhoto } from "../lib/photo";
import { useSettings, type Quality, type Settings } from "../lib/settings";
import type { GlyphName, PromptStyle } from "../lib/pad";
import { Glyph } from "../ui/Glyph";
import { errorMessage, useUI } from "../lib/ui";
import { Avatar, Modal, Seg, SettingRow, Switch } from "../ui/common";
import { Icon } from "../ui/icons";
import { checkForUpdates, download, installAndRestart, useUpdates } from "../lib/updater";
import { useDiscord } from "../lib/discord";
import { ACHIEVEMENTS } from "../../shared/achievements";
import { api, type HallEntry } from "../lib/api";
import { Spinner } from "../ui/common";
import { ReportModal, ShareButton } from "../ui/TableExtras";
import { MUSIC_STYLES, type MusicSetting } from "../ui/music";

/** Renders whichever global overlay is open (settings / how to play / profile). */
export function Overlays() {
  const overlay = useUI((s) => s.overlay);
  const open = useUI((s) => s.open);
  const close = () => open(null);
  if (overlay === "settings") return <SettingsModal onClose={close} />;
  if (overlay === "help") return <HowToPlay onClose={close} />;
  if (overlay === "profile") return <ProfileModal onClose={close} />;
  if (overlay === "hall") return <HallOfFame onClose={close} />;
  return null;
}

function SettingsModal({ onClose }: { onClose: () => void }) {
  const s = useSettings();
  const [tab, setTab] = useState<"audio" | "look" | "graphics" | "gameplay" | "system">("audio");
  return (
    <Modal onClose={onClose} title="Settings" eyebrow="Options">
      <Seg
        block
        value={tab}
        onChange={setTab}
        options={[
          { value: "audio", label: "Audio" },
          { value: "look", label: "Look" },
          { value: "graphics", label: "Graphics" },
          { value: "gameplay", label: "Gameplay" },
          { value: "system", label: "System" },
        ]}
      />
      <div className="col" style={{ gap: 0, marginTop: 10, minHeight: 180 }}>
        {tab === "audio" && (
          <>
            <SettingRow label="Master volume" hint={`${Math.round(s.volume * 100)}%`}>
              <input
                type="range"
                min={0}
                max={100}
                value={Math.round(s.volume * 100)}
                style={{ width: 200, ["--fill" as string]: `${s.volume * 100}%` }}
                onChange={(e) => s.set({ volume: Number(e.target.value) / 100 })}
              />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Music" hint={`${Math.round(s.musicVolume * 100)}%`}>
              <input
                type="range"
                min={0}
                max={100}
                value={Math.round(s.musicVolume * 100)}
                style={{ width: 200, ["--fill" as string]: `${s.musicVolume * 100}%` }}
                onChange={(e) => s.set({ musicVolume: Number(e.target.value) / 100 })}
              />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Music style" hint="Shuffle picks a different one each game">
              <Seg<MusicSetting> value={s.musicStyle} onChange={(v) => s.set({ musicStyle: v })} options={MUSIC_STYLES} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Room music" hint="In private rooms, play the music pack the host picked instead">
              <Switch on={s.roomMusic} onChange={(v) => s.set({ roomMusic: v })} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Effects" hint={`${Math.round(s.sfxVolume * 100)}%`}>
              <input
                type="range"
                min={0}
                max={100}
                value={Math.round(s.sfxVolume * 100)}
                style={{ width: 200, ["--fill" as string]: `${s.sfxVolume * 100}%` }}
                onChange={(e) => s.set({ sfxVolume: Number(e.target.value) / 100 })}
              />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Menu sounds" hint="Clicks and blips when you use buttons and menus">
              <Switch on={s.uiSounds} onChange={(v) => s.set({ uiSounds: v })} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Mute all sound">
              <Switch on={s.muted} onChange={(v) => s.set({ muted: v })} />
            </SettingRow>
          </>
        )}
        {tab === "graphics" && (
          <>
            <SettingRow label="Quality" hint="Turn this down if the game runs slowly">
              <Seg<Quality>
                value={s.quality}
                onChange={(v) => s.set({ quality: v })}
                options={[
                  { value: "low", label: "Low" },
                  { value: "medium", label: "Med" },
                  { value: "high", label: "High" },
                ]}
              />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Fullscreen">
              <Switch on={s.fullscreen} onChange={(v) => s.set({ fullscreen: v })} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Reduce motion" hint="Turns off most menu animations">
              <Switch on={s.reduceMotion} onChange={(v) => s.set({ reduceMotion: v })} />
            </SettingRow>
          </>
        )}
        {tab === "gameplay" && (
          <>
            <SettingRow label="Double-click to play" hint="Double-click a card to play it without confirming">
              <Switch on={s.doubleClickPlay} onChange={(v) => s.set({ doubleClickPlay: v })} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Show tips" hint="Small reminders under the round banner">
              <Switch on={s.tableHints} onChange={(v) => s.set({ tableHints: v })} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Ask before leaving a game">
              <Switch on={s.confirmLeave} onChange={(v) => s.set({ confirmLeave: v })} />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Button prompts" hint="Auto shows the buttons of what you used last">
              <Seg<Settings["buttonPrompts"]>
                value={s.buttonPrompts}
                onChange={(v) => s.set({ buttonPrompts: v })}
                options={[
                  { value: "auto", label: "Auto" },
                  { value: "keyboard", label: "Keys" },
                  { value: "xbox", label: "Xbox" },
                  { value: "playstation", label: "PS" },
                ]}
              />
            </SettingRow>
            <hr className="divider" />
            <SettingRow label="Controller vibration" hint="A buzz on your turn and when you win">
              <Switch on={s.rumble} onChange={(v) => s.set({ rumble: v })} />
            </SettingRow>
          </>
        )}
        {tab === "system" && <SystemTab />}
        {tab === "look" && <LookTab />}
      </div>
      <div className="row" style={{ marginTop: 14 }}>
        <button className="link" onClick={s.reset}>
          Reset to defaults
        </button>
        <div className="grow" />
        <button className="btn dark" onClick={onClose}>
          Done
        </button>
      </div>
    </Modal>
  );
}

/** Card + table themes, fonts and card layout, with little previews. */
function LookTab() {
  const s = useSettings();
  // make every font available for the previews
  useEffect(() => {
    for (const f of Object.values(CARD_FONTS)) if ("load" in f) f.load().catch(() => {});
  }, []);
  const theme = CARD_THEMES[s.cardTheme as keyof typeof CARD_THEMES] ?? CARD_THEMES.classic;
  const font = fontFor(s.cardFont);
  const [picking, setPicking] = useState<"cardFont" | "uiFont" | null>(null);
  return (
    <div className="col look-tab" style={{ gap: 14, paddingTop: 6 }}>
      <div>
        <div className="eyebrow">Cards</div>
        <div className="look-grid">
          {Object.entries(CARD_THEMES).map(([id, t]) => (
            <button key={id} className={`look-swatch ${s.cardTheme === id ? "on" : ""}`} onClick={() => s.set({ cardTheme: id, ...("font" in t ? { cardFont: t.font } : {}) })} title={t.name}>
              <span className="look-cards">
                <i style={{ background: t.prompt.bg, color: t.prompt.fg }}>Aa</i>
                <i style={{ background: t.response.bg, color: t.response.fg }}>Aa</i>
              </span>
              <span className="look-name">{t.name}</span>
            </button>
          ))}
        </div>
      </div>
      <div>
        <div className="eyebrow">Table</div>
        <div className="look-grid">
          {Object.entries(TABLE_THEMES).map(([id, t]) => (
            <button key={id} className={`look-swatch ${s.tableTheme === id ? "on" : ""}`} onClick={() => s.set({ tableTheme: id })} title={t.name}>
              <span className="look-felt" style={{ background: `radial-gradient(circle at 50% 45%, ${t.felt[0]}, ${t.felt[2]} 72%)`, boxShadow: `inset 0 0 0 5px ${t.rim}` }} />
              <span className="look-name">{t.name}</span>
            </button>
          ))}
        </div>
      </div>
      <div className="look-bottom">
        <div className="col" style={{ gap: 10, minWidth: 0 }}>
          <FontSelect label="Card font" value={s.cardFont} onChange={(v) => s.set({ cardFont: v })} onPickSystem={() => setPicking("cardFont")} />
          <FontSelect label="Interface font" value={s.uiFont} onChange={(v) => s.set({ uiFont: v })} onPickSystem={() => setPicking("uiFont")} />
        </div>
        <div className={`look-preview style-${s.cardStyle}`} style={{ fontFamily: font.family }}>
          <div className="mini-card" style={{ background: theme.prompt.bg, color: theme.prompt.fg, fontWeight: font.weight }}>
            <div className="mini-text">The group chat went silent after I sent _____.</div>
            {s.cardStyle !== "minimal" && <div className="mini-foot">READ THE ROOM</div>}
          </div>
          <div className="mini-card" style={{ background: theme.response.bg, color: theme.response.fg, fontWeight: font.weight }}>
            <div className="mini-text">A voice memo, eleven minutes long.</div>
            {s.cardStyle !== "minimal" && <div className="mini-foot">READ THE ROOM</div>}
          </div>
        </div>
      </div>
      {picking && (
        <SystemFontPicker
          what={picking === "cardFont" ? "cards" : "menus and buttons"}
          current={systemFontName(s[picking])}
          onPick={(name) => (s.set({ [picking]: SYSTEM_FONT + name }), setPicking(null))}
          onClose={() => setPicking(null)}
        />
      )}
      <div>
        <div className="eyebrow" style={{ marginBottom: 8 }}>Card layout</div>
        <Seg block value={s.cardStyle} onChange={(v) => s.set({ cardStyle: v })} options={Object.entries(CARD_STYLES).map(([value, st]) => ({ value, label: st.name }))} />
      </div>
    </div>
  );
}

function SystemTab() {
  const s = useSettings();
  const u = useUpdates();
  const discord = useDiscord((d) => d.available);
  const desktop = u.status !== "unsupported";
  const busy = u.status === "checking" || u.status === "downloading" || u.status === "installing";

  let hint = "You're up to date.";
  const web = !("__TAURI_INTERNALS__" in window);
  if (web) hint = "You're playing in the browser, so you always have the latest version.";
  else if (!desktop) hint = "This build doesn't update itself. Grab new versions from the releases page.";
  else if (u.status === "idle") hint = "Checks for new versions when the game starts.";
  else if (u.status === "checking") hint = "Checking…";
  else if (u.status === "available") hint = `Version ${u.version} is available.`;
  else if (u.status === "downloading") hint = `Downloading ${u.version}… ${Math.round(u.progress * 100)}%`;
  else if (u.status === "ready") hint = `Version ${u.version} is ready. Restart to finish.`;
  else if (u.status === "installing") hint = "Installing…";
  else if (u.status === "error") hint = "Couldn't check for updates. Are you online?";

  return (
    <>
      <SettingRow label={`Version ${u.current}`} hint={hint}>
        {web ? null : u.status === "ready" ? (
          <button className="btn primary sm" onClick={installAndRestart}>
            Restart now
          </button>
        ) : u.status === "available" ? (
          <button className="btn primary sm" onClick={download}>
            Download
          </button>
        ) : (
          <button className="btn sm" disabled={!desktop || busy} onClick={() => checkForUpdates()}>
            <Icon name="refresh" size={16} />
            Check now
          </button>
        )}
      </SettingRow>
      {web && (
        <>
          <hr className="divider" />
          <SettingRow label="Get the desktop app" hint="Windows, macOS and Linux, with Discord status">
            <a className="btn sm" href="https://github.com/poliberry/ReadTheRoom/releases/latest" target="_blank" rel="noreferrer">
              <Icon name="download" size={16} />
              Download
            </a>
          </SettingRow>
        </>
      )}
      {!web && (
        <>
      <hr className="divider" />
      <SettingRow label="Download updates automatically" hint="You'll still choose when to restart">
        <Switch on={s.autoUpdate} disabled={!desktop} onChange={(v) => s.set({ autoUpdate: v })} />
      </SettingRow>
      <hr className="divider" />
      <SettingRow label="Discord status" hint={discord ? "Show what you're playing on your Discord profile" : "Only in the desktop app"}>
        <Switch on={s.discordPresence && discord} disabled={!discord} onChange={(v) => s.set({ discordPresence: v })} />
      </SettingRow>
      <hr className="divider" />
      <SettingRow label="Discord join button" hint="Friends can join your online game from your Discord profile">
        <Switch on={s.discordJoin && s.discordPresence && discord} disabled={!discord || !s.discordPresence} onChange={(v) => s.set({ discordJoin: v })} />
      </SettingRow>
        </>
      )}
    </>
  );
}

const STEPS = [
  {
    n: "01",
    t: "Flip a prompt",
    d: "Each round, one player is the judge. A red prompt card is flipped over.",
  },
  {
    n: "02",
    t: "Play your answers",
    d: "Everyone else plays a card from their hand. Some prompts ask for two cards.",
  },
  {
    n: "03",
    t: "Judge picks a winner",
    d: "The answers are shuffled so nobody knows who played what. The judge picks their favorite.",
  },
  {
    n: "04",
    t: "Next judge",
    d: "The winner gets a point and the next player becomes judge. First to the target score wins.",
  },
];

function HowToPlay({ onClose }: { onClose: () => void }) {
  return (
    <Modal onClose={onClose} title="How to play" eyebrow="Rules" wide>
      <div className="grid stagger steps-grid" style={{ gridTemplateColumns: "1fr 1fr" }}>
        {STEPS.map((s) => (
          <div key={s.n} className="tile flat" style={{ display: "grid", gridTemplateColumns: "48px 1fr", gap: 12 }}>
            <div className="display" style={{ fontSize: 38, color: "var(--accent)" }}>
              {s.n}
            </div>
            <div>
              <div className="h3" style={{ fontSize: 16 }}>
                {s.t}
              </div>
              <div className="muted" style={{ fontWeight: 600, fontSize: 14, marginTop: 4, lineHeight: 1.4 }}>
                {s.d}
              </div>
            </div>
          </div>
        ))}
      </div>
      <ControlsList />
      <div className="row" style={{ marginTop: 18, fontSize: 13, fontWeight: 600 }}>
        <span className="muted">
          Shortcuts: <span className="kbd">1</span>–<span className="kbd">9</span> select a card · <span className="kbd">Enter</span> play ·{" "}
          <span className="kbd">Esc</span> menu
        </span>
        <div className="grow" />
        <button className="btn dark" onClick={onClose}>
          Got it
        </button>
      </div>
    </Modal>
  );
}

function ProfileModal({ onClose }: { onClose: () => void }) {
  const auth = useAuth();
  const ui = useUI();
  const [name, setName] = useState(displayName());
  const [avatar, setAvatar] = useState(displayAvatar());
  const [photo, setPhoto] = useState<string | null>(displayPhoto());
  const [busy, setBusy] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);
  const me = auth.me;

  const pickPhoto = async (file: File | undefined) => {
    if (!file) return;
    try {
      setPhoto(await squarePhoto(file));
    } catch (e) {
      ui.showToast(errorMessage(e));
    }
  };

  const save = async () => {
    setBusy(true);
    try {
      if (photo !== displayPhoto()) await auth.setPhoto(photo);
      await auth.updateProfile({ name: name.trim(), avatar });
      onClose();
    } catch (e) {
      ui.showToast(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal onClose={onClose} title="Profile" eyebrow={me ? me.email : "Guest"}>
      <div className="row" style={{ gap: 16, marginBottom: 16 }}>
        <div className="col" style={{ gap: 6, alignItems: "center" }}>
          <button className="avatar-pick" title="Change photo" onClick={() => fileRef.current?.click()}>
            <Avatar index={avatar} name={name || "?"} photo={photo} size={72} />
            <span className="avatar-pick-badge">
              <Icon name="edit" size={13} />
            </span>
          </button>
          <input ref={fileRef} type="file" accept="image/png,image/jpeg,image/webp,image/gif" hidden onChange={(e) => (pickPhoto(e.target.files?.[0]), (e.target.value = ""))} />
        </div>
        <div className="col grow" style={{ gap: 8 }}>
          <label className="field">
            <span>Display name</span>
            <input value={name} maxLength={24} onChange={(e) => setName(e.target.value)} />
          </label>
          <div className="row" style={{ gap: 8 }}>
            <button className="btn sm" onClick={() => fileRef.current?.click()}>
              {photo ? "Change photo" : "Add a photo"}
            </button>
            {photo && (
              <button className="btn sm" onClick={() => setPhoto(null)}>
                Remove
              </button>
            )}
          </div>
        </div>
      </div>
      <div className="field" style={{ marginBottom: 16 }}>
        <span>{photo ? "Colour (shows behind your photo and on your plate)" : "Colour"}</span>
        <div style={{ display: "grid", gridTemplateColumns: "repeat(12, 1fr)", gap: 6 }}>
          {AVATAR_COLORS.map((c, i) => (
            <button
              key={c}
              aria-label={`Colour ${i + 1}`}
              onClick={() => (setAvatar(i))}
              style={{
                width: "100%",
                aspectRatio: "1",
                borderRadius: "50%",
                background: c,
                border: "2px solid var(--ink)",
                cursor: "pointer",
                boxShadow: avatar === i ? "0 0 0 3px var(--card), 0 0 0 5px var(--ink)" : "none",
              }}
            />
          ))}
        </div>
      </div>
      {me && (
        <div className="grid" style={{ gridTemplateColumns: "repeat(4, 1fr)", gap: 8, marginBottom: 14 }}>
          {(
            [
              ["Games", me.gamesPlayed],
              ["Wins", me.gamesWon],
              ["Rounds won", me.roundsWon],
              ["Card Points", me.cardPoints],
              ...(me.stats
                ? ([
                    ["Favourites", me.stats.favsReceived],
                    ["Reactions", me.stats.reactionsReceived],
                    ["Backed winners", me.stats.backed],
                    ["Hours played", me.stats.hoursPlayed],
                  ] as const)
                : []),
            ] as const
          ).map(([l, v]) => (
            <div key={l} className="tile flat" style={{ padding: "10px 10px 8px" }}>
              <div className="display num" style={{ fontSize: 28 }}>
                {v}
              </div>
              <div className="eyebrow" style={{ marginTop: 2, fontSize: 9.5 }}>
                {l}
              </div>
            </div>
          ))}
        </div>
      )}
      {me?.stats && (
        <div style={{ marginBottom: 18 }}>
          <div className="eyebrow" style={{ marginBottom: 8 }}>
            Achievements · {ACHIEVEMENTS.filter((a) => (me.stats![a.stat] ?? 0) >= a.goal).length}/{ACHIEVEMENTS.length}
          </div>
          <div className="achievements scroll">
            {ACHIEVEMENTS.map((a) => {
              const have = me.stats![a.stat] ?? 0;
              const done = have >= a.goal;
              return (
                <div key={a.id} className={`ach ${done ? "done" : ""}`} title={a.desc}>
                  <span className="ic">{a.icon}</span>
                  <span className="grow" style={{ minWidth: 0 }}>
                    <b>{a.name}</b>
                    <small>{a.desc}</small>
                  </span>
                  <span className="num prog">{done ? <Icon name="check" size={16} strokeWidth={3} /> : `${Math.min(have, a.goal)}/${a.goal}`}</span>
                </div>
              );
            })}
          </div>
          <div className="muted" style={{ fontSize: 11.5, fontWeight: 650, marginTop: 6 }}>
            Stats and achievements count online games.
          </div>
        </div>
      )}
      <div className="row">
        <button className="btn sm" onClick={() => (onClose(), auth.signOut())}>
          <Icon name="logout" size={16} />
          {me ? "Sign out" : "Sign in"}
        </button>
        <div className="grow" />
        <button className="btn" onClick={onClose}>
          Cancel
        </button>
        <button className="btn dark" disabled={busy || name.trim().length < 2} onClick={save}>
          Save
        </button>
      </div>
    </Modal>
  );
}

/* ---------------------------------------------------------------- hall of fame */

function HallOfFame({ onClose }: { onClose: () => void }) {
  const signedIn = useAuth((a) => a.status === "signedIn");
  const myId = useAuth((a) => a.me?.id);
  const settings = useSettings();
  const ui = useUI();
  const [scope, setScope] = useState<"week" | "all" | "me">("week");
  const [rows, setRows] = useState<HallEntry[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [reporting, setReporting] = useState<HallEntry | null>(null);
  useEffect(() => {
    let alive = true;
    setRows(null);
    setErr(null);
    api
      .hall(scope, { nsfw: settings.hallNsfw })
      .then((r) => alive && setRows(r))
      .catch((e) => alive && setErr(errorMessage(e)));
    return () => {
      alive = false;
    };
  }, [scope, settings.hallNsfw]);
  const fill = (h: HallEntry) => {
    const clean = h.answers.map((a) => a.replace(/\.$/, ""));
    if (!h.prompt.includes("_")) return `${h.prompt} ${h.answers.join(" / ")}`;
    let i = 0;
    return h.prompt.replace(/_+/g, () => clean[i++] ?? "____");
  };
  return (
    <Modal onClose={onClose} title="Hall of fame" eyebrow="The funniest winning cards" wide>
      <div className="row" style={{ gap: 10, marginBottom: 14, flexWrap: "wrap" }}>
        <Seg
          value={scope}
          onChange={(v) => (v === "me" && !signedIn ? ui.showToast("Sign in to see your own winning cards.") : setScope(v))}
          options={[
            { value: "week", label: "This week" },
            { value: "all", label: "All time" },
            { value: "me", label: "Mine" },
          ]}
        />
        <div className="grow" />
        <label className="row" style={{ gap: 8, fontWeight: 750, fontSize: 13 }}>
          Show 18+
          <Switch on={settings.hallNsfw} onChange={(v) => settings.set({ hallNsfw: v })} />
        </label>
      </div>
      <div className="col scroll" style={{ gap: 8, maxHeight: "min(58vh, 560px)", margin: "0 -6px", padding: "2px 6px" }}>
        {err && <div className="error">{err}</div>}
        {!rows && !err && (
          <div className="row" style={{ justifyContent: "center", padding: 30 }}>
            <Spinner />
          </div>
        )}
        {rows?.length === 0 && (
          <div className="muted" style={{ padding: 20, fontWeight: 700, textAlign: "center" }}>
            {scope === "me" ? "None of your winning cards here yet. Win a round online that people react to!" : "Nothing here yet. Go make people laugh."}
          </div>
        )}
        {rows?.map((h, i) => (
          <div key={h.id} className="tile flat highlight">
            <span className="display num" style={{ fontSize: 26, width: 34, textAlign: "center", opacity: 0.5 }}>
              {i + 1}
            </span>
            <div className="grow" style={{ minWidth: 0 }}>
              <div className="hl-text">{fill(h)}</div>
              <div className="muted" style={{ fontSize: 12, fontWeight: 700, marginTop: 3 }}>
                {h.winnerId && h.winnerId === myId ? "You" : h.winnerName} · picked by {h.judgeName}
                {h.favourites ? ` · ${h.favourites} ♥` : ""}
                {h.reactions ? ` · ${h.reactions} reactions` : ""}
                {h.crowd ? ` · ${h.crowd} audience vote${h.crowd === 1 ? "" : "s"}` : ""}
                {h.nsfw && <span className="tag nsfw" style={{ marginLeft: 6 }}>18+</span>}
              </div>
            </div>
            <ShareButton round={{ prompt: h.prompt, answers: h.answers, winnerName: h.winnerName, judgeName: h.judgeName }} label="" className="btn sm square" />
            {signedIn && (
              <button className="btn sm square" title="Report" aria-label="Report" onClick={() => setReporting(h)}>
                <Icon name="flag" size={15} />
              </button>
            )}
          </div>
        ))}
      </div>
      {reporting && (
        <ReportModal
          what="Hall of fame card"
          onClose={() => setReporting(null)}
          onReport={async (reason) => {
            await api.reportHall(reporting.id, reason);
            setRows((r) => r?.filter((x) => x.id !== reporting.id) ?? r);
          }}
        />
      )}
    </Modal>
  );
}

const PICK_SYSTEM = "__system__";

/** A font setting: one of the game's fonts, or a font installed on this computer. */
function FontSelect({ label, value, onChange, onPickSystem }: { label: string; value: string; onChange: (v: string) => void; onPickSystem: () => void }) {
  const sys = systemFontName(value);
  return (
    <label className="field">
      <span>{label}</span>
      <select
        value={value}
        onChange={(e) => (e.target.value === PICK_SYSTEM ? onPickSystem() : onChange(e.target.value))}
        style={{ fontFamily: fontFor(value).family }}
      >
        {Object.entries(CARD_FONTS).map(([id, f]) => (
          <option key={id} value={id} style={{ fontFamily: f.family }}>
            {f.name}
          </option>
        ))}
        {sys && (
          <option value={value} style={{ fontFamily: fontFor(value).family }}>
            {sys}
          </option>
        )}
        <option value={PICK_SYSTEM}>{sys ? "Another font on this computer…" : "A font on this computer…"}</option>
      </select>
    </label>
  );
}

const SAMPLE = "The group chat went silent.";

/** Pick any installed font: a searchable list where each name is shown in its own font. */
function SystemFontPicker({ what, current, onPick, onClose }: { what: string; current: string | null; onPick: (name: string) => void; onClose: () => void }) {
  const [fonts, setFonts] = useState<string[] | null | undefined>(canListFonts() ? undefined : null);
  const [q, setQ] = useState(current ?? "");
  const [problem, setProblem] = useState<string | null>(null);
  useEffect(() => {
    if (fonts !== undefined) return;
    let alive = true;
    systemFonts().then((list) => {
      if (!alive) return;
      if (!list) setProblem("This browser didn't share its font list. Type a font name instead.");
      setFonts(list && list.length ? list : null);
    });
    return () => {
      alive = false;
    };
  }, []);
  const query = q.trim().toLowerCase();
  const shown = fonts ? fonts.filter((f) => f.toLowerCase().includes(query)).slice(0, 150) : [];
  const typed = q.trim();
  return (
    <div className="font-picker tile flat">
      <div className="row" style={{ gap: 8 }}>
        <div className="grow" style={{ fontWeight: 800 }}>
          A font on this computer, for {what}
        </div>
        <button className="icon-btn sm" title="Close" aria-label="Close font list" onClick={onClose}>
          <Icon name="close" size={13} />
        </button>
      </div>
      <input
        autoFocus
        value={q}
        maxLength={100}
        placeholder={fonts ? "Search your fonts…" : "Type a font name, e.g. Comic Sans MS"}
        aria-label="Font name"
        onChange={(e) => setQ(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter" && !fonts && typed) onPick(typed);
          if (e.key === "Escape") (e.stopPropagation(), onClose());
        }}
      />
      {problem && <div className="muted" style={{ fontSize: 12.5, fontWeight: 650 }}>{problem}</div>}
      {fonts === undefined && <div className="muted" style={{ fontSize: 12.5, fontWeight: 650 }}>Looking for your fonts…</div>}
      {fonts && (
        <div className="font-list" role="listbox" aria-label="Installed fonts">
          {shown.map((f) => (
            <button key={f} role="option" aria-selected={f === current} className={`font-opt ${f === current ? "on" : ""}`} onClick={() => onPick(f)}>
              <span className="nm">{f}</span>
              <span className="sample" style={{ fontFamily: `"${f}", sans-serif` }}>
                {SAMPLE}
              </span>
            </button>
          ))}
          {!shown.length && <div className="muted" style={{ padding: 8, fontSize: 12.5, fontWeight: 650 }}>No font called that here.</div>}
          {fonts.length > shown.length && shown.length === 150 && (
            <div className="muted" style={{ padding: 8, fontSize: 12, fontWeight: 650 }}>Keep typing to narrow it down.</div>
          )}
        </div>
      )}
      {fonts === null && typed && (
        <div className="row" style={{ gap: 10 }}>
          <div className="grow font-sample" style={{ fontFamily: `"${typed.replace(/["\\]/g, "")}", monospace` }}>
            {SAMPLE}
          </div>
          <button className="btn sm dark" onClick={() => onPick(typed)}>
            Use it
          </button>
        </div>
      )}
      {fonts === null && (
        <div className="muted" style={{ fontSize: 11.5, fontWeight: 650 }}>
          If the sample shows in a typewriter font, that name isn't installed. Other players see their own fonts.
        </div>
      )}
    </div>
  );
}

/** The controls on the keyboard and on Xbox and PlayStation controllers, as their glyphs. */
const CONTROLS: [GlyphName, string][] = [
  ["move", "Move between cards"],
  ["select", "Pick a card"],
  ["confirm", "Play / crown"],
  ["back", "Clear your pick"],
  ["favourite", "Favourite"],
  ["react", "React"],
  ["chat", "Chat"],
  ["hud", "Action bar"],
  ["pause", "Menu"],
  ["cancel", "Back"],
];

function ControlsList() {
  const styles: PromptStyle[] = ["keyboard", "xbox", "playstation"];
  return (
    <div className="tile flat" style={{ marginTop: 14 }}>
      <div className="row" style={{ marginBottom: 8 }}>
        <div className="h3 grow" style={{ fontSize: 16 }}>
          Controls
        </div>
        <span className="muted" style={{ fontSize: 12, fontWeight: 700 }}>
          Keyboard · Xbox · PlayStation
        </span>
      </div>
      <div className="controls-grid">
        {CONTROLS.map(([g, label]) => (
          <Fragment key={g}>
            <span>{label}</span>
            {styles.map((st) => (
              <span key={st} className="glyph-cell">
                <Glyph name={g} style={st} size={24} />
              </span>
            ))}
          </Fragment>
        ))}
      </div>
    </div>
  );
}
