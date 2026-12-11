import { useState } from "react";
import { startOfflineGame } from "../game/offline";
import { enterOnlineRoom } from "../game/online";
import { api, type Snapshot } from "../lib/api";
import { adjustCardPoints, displayAvatar, displayCardPoints, displayName, displayPhoto, useAuth } from "../lib/auth";
import { loadPacks } from "../lib/packs";
import { useSettings } from "../lib/settings";
import { errorMessage, useUI } from "../lib/ui";
import { useUpdates } from "../lib/updater";
import { BackdropSlot } from "../ui/Backdrop";
import { Avatar, Modal, Seg, Wordmark } from "../ui/common";
import { Icon, type IconName } from "../ui/icons";

function MenuButton({
  icon,
  label,
  desc,
  onClick,
  primary,
  disabled,
  locked,
}: {
  icon: IconName;
  label: string;
  desc: string;
  onClick: () => void;
  primary?: boolean;
  disabled?: boolean;
  locked?: boolean;
}) {
  return (
    <button className={`btn menu-btn ${primary ? "primary" : ""}`} disabled={disabled} onClick={onClick}>
      <span className="ico">
        <Icon name={icon} size={26} />
      </span>
      <span>
        <span className="label">{label}</span>
        <span className="desc" style={{ display: "block" }}>
          {desc}
        </span>
      </span>
      <span className="chev">{locked ? <Icon name="lock" /> : <Icon name="chevron" />}</span>
    </button>
  );
}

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
  const [modal, setModal] = useState<"create" | "join" | null>(null);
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

  return (
    <div className="screen">
      <BackdropSlot />
      <div className="topbar">
        <div className="grow" />
        <TopRight />
      </div>
      <div className="menu">
        <div className="col" style={{ gap: 26 }}>
          <Wordmark size={112} />
          <div className="col stagger" style={{ gap: 12, width: 420 }}>
            {online && auth.me?.roomId && (
              <MenuButton icon="refresh" label="Rejoin game" desc="Get back to your game" primary disabled={busy} onClick={() => guard(async () => enter(await api.joinRoomById(auth.me!.roomId!)))} />
            )}
            <MenuButton icon="bot" label="Play vs bots" desc="Offline" primary={!auth.me?.roomId} disabled={busy} onClick={playBots} />
            <MenuButton icon="bolt" label="Quick match" desc="Join a public game" locked={!online} disabled={busy} onClick={() => (online ? guard(async () => enter(await api.quickMatch())) : needOnline())} />
            <MenuButton icon="door" label="Create room" desc="Play with friends" locked={!online} disabled={busy} onClick={() => (online ? (setModal("create")) : needOnline())} />
            <MenuButton icon="hash" label="Join with code" desc="Enter a room code" locked={!online} disabled={busy} onClick={() => (online ? (setModal("join")) : needOnline())} />
          </div>
          <div className="row" style={{ gap: 18, paddingLeft: 4 }}>
            <button className="link" style={{ color: "var(--paper)" }} onClick={() => (online ? ui.go("rooms") : needOnline())}>
              Browse open rooms
            </button>
            <button className="link" style={{ color: "var(--paper)" }} onClick={() => ui.go("packs")}>
              Card packs
            </button>
            <button className="link" style={{ color: "var(--paper)" }} onClick={() => ui.go("sounds")}>
              Sound packs
            </button>
            <button className="link" style={{ color: "var(--paper)" }} onClick={() => ui.open("hall")}>
              Hall of fame
            </button>
            <button
              className="link"
              style={{ color: "var(--paper)" }}
              title="Watch a game where only bots play"
              disabled={busy}
              onClick={() => guard(async () => useUI.setState({ watchCode: (await api.arena()).code }))}
            >
              Bot arena
            </button>
            {!online && (
              <button className="link" onClick={() => auth.signOut()}>
                Sign in
              </button>
            )}
          </div>
        </div>
      </div>
      <div className="deck-info" style={{ zIndex: 1, background: "none", color: "rgba(243,237,226,0.4)" }}>
        v{version}
      </div>
      {modal === "create" && <CreateRoomModal onClose={() => setModal(null)} onCreated={enter} />}
      {modal === "join" && <JoinModal onClose={() => setModal(null)} onJoined={enter} />}
    </div>
  );
}

function CreateRoomModal({ onClose, onCreated }: { onClose: () => void; onCreated: (s: Snapshot) => void }) {
  const [vis, setVis] = useState<"private" | "public">("private");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  return (
    <Modal onClose={onClose} title="Create room" eyebrow="Online">
      <div className="col" style={{ gap: 16 }}>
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
                onCreated(await api.createRoom(vis === "public", { packIds: ["base"] }));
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
