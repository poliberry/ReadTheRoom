import { useState } from "react";
import { startOfflineGame } from "../game/offline";
import { enterOnlineRoom } from "../game/online";
import type { GameMode } from "../../shared/types";
import { api, type Snapshot } from "../lib/api";
import { adjustCardPoints, displayAvatar, displayCardPoints, displayName, displayPhoto, useAuth } from "../lib/auth";
import { loadPacks } from "../lib/packs";
import { useSettings } from "../lib/settings";
import { errorMessage, useUI } from "../lib/ui";
import { useUpdates } from "../lib/updater";
import { BackdropSlot } from "../ui/Backdrop";
import { Avatar, Modal, Seg, Wordmark } from "../ui/common";
import { Icon } from "../ui/icons";

export function TopRight() {
  const ui = useUI();
  const auth = useAuth();
  const s = useSettings();
  return (
    <div className="row" style={{ gap: 10 }}>
      <button className="icon-btn" title="How to play" onClick={() => ui.open("help")}>
        <Icon name="help" />
      </button>
      <button className="icon-btn" title={s.muted ? "Unmute" : "Mute"} onClick={() => s.set({ muted: !s.muted })}>
        <Icon name={s.muted ? "mute" : "volume"} />
      </button>
      <button className="icon-btn" title="Settings" onClick={() => ui.open("settings")}>
        <Icon name="gear" />
      </button>
      <button className="slab profile-card" onClick={() => ui.open("profile")}>
        <Avatar index={displayAvatar()} name={displayName()} photo={displayPhoto()} size={38} />
        <span>
          <div className="name">{displayName()}</div>
          <div className="meta">{auth.me ? `${auth.me.gamesWon} wins · ${auth.me.gamesPlayed} games` : "Guest"}</div>
        </span>
      </button>
    </div>
  );
}

export function Home() {
  const auth = useAuth();
  const ui = useUI();
  const version = useUpdates((u) => u.current);
  const online = auth.status === "signedIn";
  const [modal, setModal] = useState<"create" | "createTemp" | "join" | null>(null);
  const [busy, setBusy] = useState(false);

  const enter = (snap: Snapshot) => {
    enterOnlineRoom(snap, auth.me!.id);
  };

  const guard = async (fn: () => Promise<void>) => {
    setBusy(true);
    try {
      await fn();
    } catch (e) {
      ui.showToast(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  const playBots = () =>
    guard(async () => {
      startOfflineGame({ name: displayName(), avatar: displayAvatar(), photo: displayPhoto(), cardPoints: displayCardPoints(), onCardPoints: adjustCardPoints, bots: 3, settings: { packIds: ["base"] }, loadPacks });
    });

  const needOnline = () => ui.showToast("Sign in to play online.");

  const join = () => (online ? setModal("join") : needOnline());
  const create = (mode: GameMode = "classic") => (online ? setModal(mode === "temperature" ? "createTemp" : "create") : needOnline());
  const quick = (mode: GameMode = "classic") => (online ? guard(async () => enter(await api.quickMatch(mode))) : needOnline());
  const arena = () => guard(async () => useUI.setState({ watchCode: (await api.arena()).code }));

  return (
    <div className="screen">
      <BackdropSlot />
      <div className="topbar">
        <div className="grow" />
        <TopRight />
      </div>
      <div className="home">
        <Wordmark size={76} inline />
        {online && auth.me?.roomId && (
          <button className="btn primary rejoin" disabled={busy} onClick={() => guard(async () => enter(await api.joinRoomById(auth.me!.roomId!)))}>
            <Icon name="refresh" size={20} />
            Rejoin your game
            <Icon name="chevron" size={18} />
          </button>
        )}
        {/* one tile for each way to play, each with a look at it */}
        <div className="bento stagger">
          <div className="tile classic">
            <img src={`${import.meta.env.BASE_URL}modes/classic.webp`} alt="" draggable={false} />
            <div className="tile-body">
              <span className="tag accent">The original</span>
              <h2>Read The Room</h2>
              <p>Play your funniest card. The judge crowns a winner. Online with friends or anyone.</p>
              <div className="tile-actions">
                <button className="btn primary" disabled={busy} onClick={() => quick()} title="Join a public game">
                  {online ? <Icon name="bolt" size={18} /> : <Icon name="lock" size={16} />}
                  Quick match
                </button>
                <button className="btn" disabled={busy} onClick={() => create()} title="Play with friends">
                  {online ? <Icon name="door" size={18} /> : <Icon name="lock" size={16} />}
                  Create room
                </button>
                <button className="btn" disabled={busy} onClick={join} title="Enter a room code">
                  {online ? <Icon name="hash" size={18} /> : <Icon name="lock" size={16} />}
                  Join with code
                </button>
              </div>
            </div>
          </div>
          <button className="tile bots" disabled={busy} onClick={playBots}>
            <img src={`${import.meta.env.BASE_URL}modes/bots.webp`} alt="" draggable={false} />
            <div className="tile-body">
              <span className="tag">Offline</span>
              <h2>Play vs bots</h2>
              <p>You and three bots, no account needed.</p>
            </div>
            <Icon name="chevron" size={20} className="tile-go" />
          </button>
          <button className="tile arena" disabled={busy} onClick={arena} title="Watch a game where only bots play">
            <img src={`${import.meta.env.BASE_URL}modes/arena.webp`} alt="" draggable={false} />
            <div className="tile-body">
              <span className="tag teal">
                <Icon name="eye" size={12} /> Watch
              </span>
              <h2>Bot arena</h2>
              <p>Six bots play and roast each other. Pull up a chair.</p>
            </div>
            <Icon name="chevron" size={20} className="tile-go" />
          </button>
          <div className="tile temperature">
            <img src={`${import.meta.env.BASE_URL}modes/temperature.webp`} alt="" draggable={false} />
            <div className="tile-body">
              <span className="tag mustard">New mode</span>
              <h2>Room Temperature</h2>
              <p>Predict how the room will react, then react for real. Score for reading your friends.</p>
              <div className="tile-actions">
                <button className="btn mustard" disabled={busy} onClick={() => quick("temperature")} title="Join a public Room Temperature game">
                  {online ? <Icon name="bolt" size={18} /> : <Icon name="lock" size={16} />}
                  Quick match
                </button>
                <button className="btn" disabled={busy} onClick={() => create("temperature")} title="Play Room Temperature with friends">
                  {online ? <Icon name="door" size={18} /> : <Icon name="lock" size={16} />}
                  Create room
                </button>
              </div>
            </div>
          </div>
        </div>
        <div className="row home-links">
          <button className="link" onClick={() => (online ? ui.go("rooms") : needOnline())}>
            Browse open rooms
          </button>
          <button className="link" onClick={() => ui.go("packs")}>
            Card packs
          </button>
          <button className="link" onClick={() => ui.go("sounds")}>
            Sound packs
          </button>
          <button className="link" onClick={() => ui.open("hall")}>
            Hall of fame
          </button>
          {!online && (
            <button className="link sign-in" onClick={() => auth.signOut()}>
              Sign in
            </button>
          )}
        </div>
      </div>
      <div className="deck-info" style={{ zIndex: 1, background: "none", color: "rgba(243,237,226,0.4)" }}>
        v{version}
      </div>
      {/* the maker's mark, small in the corner like on the box */}
      <img className="maker-mark" src={`${import.meta.env.BASE_URL}brand/wildmouth-wordmark.svg`} alt="Wildmouth" draggable={false} />
      {(modal === "create" || modal === "createTemp") && (
        <CreateRoomModal initialMode={modal === "createTemp" ? "temperature" : "classic"} onClose={() => setModal(null)} onCreated={enter} />
      )}
      {modal === "join" && <JoinModal onClose={() => setModal(null)} onJoined={enter} />}
    </div>
  );
}

function CreateRoomModal({ initialMode, onClose, onCreated }: { initialMode: GameMode; onClose: () => void; onCreated: (s: Snapshot) => void }) {
  const [vis, setVis] = useState<"private" | "public">("private");
  const [mode, setMode] = useState<GameMode>(initialMode);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  return (
    <Modal onClose={onClose} title="Create room" eyebrow="Online">
      <div className="col" style={{ gap: 16 }}>
        <Seg
          block
          value={mode}
          onChange={setMode}
          options={[
            { value: "classic", label: "Classic" },
            { value: "temperature", label: "Room Temperature" },
          ]}
        />
        <p className="muted" style={{ margin: 0, fontWeight: 600, lineHeight: 1.45 }}>
          {mode === "classic"
            ? "Play your funniest card; the judge crowns a winner."
            : "One player builds a line, everyone predicts how the room takes it, then reacts for real. Three or more players; bots fill the seats."}
        </p>
        <Seg
          block
          value={vis}
          onChange={setVis}
          options={[
            { value: "private", label: "Private" },
            { value: "public", label: "Public" },
          ]}
        />
        <p className="muted" style={{ margin: 0, fontWeight: 600, lineHeight: 1.45 }}>
          {vis === "private"
            ? "Only people with the code can join."
            : "Anyone can find and join this room."}{" "}
          You can change packs and rules in the lobby.
        </p>
        {err && <div className="error">{err}</div>}
        <div className="row" style={{ justifyContent: "flex-end", marginTop: 4 }}>
          <button className="btn" onClick={onClose}>
            Cancel
          </button>
          <button
            className="btn primary"
            disabled={busy}
            onClick={async () => {
              setBusy(true);
              try {
                onCreated(await api.createRoom(vis === "public", { packIds: ["base"], mode }));
              } catch (e) {
                setErr(errorMessage(e));
                setBusy(false);
              }
            }}
          >
            {busy ? "Creating…" : "Create room"}
          </button>
        </div>
      </div>
    </Modal>
  );
}

function JoinModal({ onClose, onJoined }: { onClose: () => void; onJoined: (s: Snapshot) => void }) {
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setErr(null);
    try {
      onJoined(await api.joinRoom(code));
    } catch (er) {
      setErr(errorMessage(er));
      setBusy(false);
    }
  };
  return (
    <Modal onClose={onClose} title="Join with code" eyebrow="Online">
      <form className="col" style={{ gap: 16 }} onSubmit={submit}>
        <input
          autoFocus
          placeholder="ABCDE"
          maxLength={5}
          value={code}
          onChange={(e) => setCode(e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, ""))}
          style={{ fontSize: 44, fontWeight: 900, fontStretch: "75%", letterSpacing: "0.32em", textAlign: "center", padding: "14px 10px 14px 24px" }}
        />
        {err && <div className="error">{err}</div>}
        <div className="row" style={{ justifyContent: "flex-end" }}>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <div className="grow" />
          <button
            type="button"
            className="btn"
            disabled={code.length < 5}
            title="Watch without a seat, and vote for your favourite answers"
            onClick={() => (onClose(), useUI.setState({ watchCode: code }))}
          >
            <Icon name="eye" size={16} /> Watch
          </button>
          <button className="btn primary" disabled={busy || code.length < 5}>
            {busy ? "Joining…" : "Join"}
          </button>
        </div>
      </form>
    </Modal>
  );
}
