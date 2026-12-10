import { lazy, Suspense, useEffect, useRef } from "react";
import { api } from "./lib/api";
import { useGame } from "./game/store";
import { bootstrapAuth, useAuth } from "./lib/auth";
import { applyStoredSettings } from "./lib/settings";
import { clearLinkCodes, errorMessage, useUI } from "./lib/ui";
import { enterOnlineRoom } from "./game/online";
import { initMove } from "./lib/move";
import { initDiscord } from "./lib/discord";
import { UpdateNotice } from "./ui/UpdateNotice";
import { MoveScreen } from "./ui/MoveScreen";
import { setMusic, setMusicMood, type Track } from "./ui/music";
import { RoomMusicPlayer, useRoomMusicActive } from "./ui/RoomMusic";
import { sfx } from "./ui/sound";
import { AuthScreen } from "./screens/AuthScreen";
import { Home } from "./screens/Home";
import { Lobby } from "./screens/Lobby";
import { Overlays } from "./screens/Overlays";
import { Packs } from "./screens/Packs";
import { SoundPacks } from "./screens/SoundPacks";
import { Rooms } from "./screens/Rooms";
import { Spinner, Wordmark } from "./ui/common";
import { Backdrop } from "./ui/Backdrop";
import { NopeOverlay } from "./ui/Nope";

// The game table (three.js scene) and the pack editor load when first needed.
const Game = lazy(() => import("./screens/Game").then((m) => ({ default: m.Game })));
const PackEditor = lazy(() => import("./screens/PackEditor").then((m) => ({ default: m.PackEditor })));
const Watch = lazy(() => import("./screens/Watch").then((m) => ({ default: m.Watch })));
// Start fetching the table as soon as the menus are up, so starting a game is instant.
const preloadGame = () => import("./screens/Game");

export default function App() {
  const status = useAuth((s) => s.status);
  const phase = useGame((s) => s.view?.phase);
  const inGame = useGame((s) => !!s.ctl);
  const gameError = useGame((s) => s.error);
  const screen = useUI((s) => s.screen);
  const toast = useUI((s) => s.toast);
  const showToast = useUI((s) => s.showToast);
  const watchCode = useUI((s) => s.watchCode);
  const joinCode = useUI((s) => s.joinCode);
  const meId = useAuth((s) => s.me?.id);
  const rejoinRoom = useAuth((s) => s.me?.roomId);

  // ?join=CODE links and Discord invites: join once signed in (the code waits while signed out)
  const askedToSignIn = useRef<string | null>(null);
  useEffect(() => {
    if (!joinCode || status === "loading") return;
    if (status !== "signedIn" || !meId) {
      if (askedToSignIn.current !== joinCode) showToast(`Sign in to join game ${joinCode}.`);
      askedToSignIn.current = joinCode;
      return;
    }
    useUI.setState({ joinCode: null });
    clearLinkCodes();
    api
      .joinRoom(joinCode)
      .then((snap) => enterOnlineRoom(snap, meId))
      .catch((e) => showToast(errorMessage(e)));
  }, [joinCode, status, meId]);

  // Back after a crash or a lost connection: go straight back into a game that's still running.
  const rejoined = useRef(false);
  useEffect(() => {
    if (rejoined.current || !rejoinRoom || !meId || inGame || joinCode || watchCode) return;
    rejoined.current = true;
    api
      .room(rejoinRoom)
      .then((snap) => {
        if (snap.view.phase === "lobby" || snap.view.phase === "gameOver" || useGame.getState().ctl) return;
        enterOnlineRoom(snap, meId);
        showToast("Welcome back. You're in your game again.");
      })
      .catch(() => {});
  }, [rejoinRoom, meId]);

  useEffect(() => {
    applyStoredSettings();
    bootstrapAuth();
    initMove(); // the old desktop app's last release: move to the new one (starts the updater otherwise)
    initDiscord();
    const idle = window.requestIdleCallback ?? ((fn: () => void) => setTimeout(fn, 1500));
    idle(() => {
      void preloadGame();
      void import("./screens/PackEditor");
      // warm the pack list so Card packs and the lobby open with it already there
      api.listPacks("public").catch(() => {});
    });
  }, []);

  // background music: pause menu, the in-game loop during rounds, "intermission" in the lobby and on results
  const paused = useUI((s) => s.paused);
  const roomMusic = useRoomMusicActive();
  useEffect(() => {
    let track: Track | null = null;
    if (inGame && phase) {
      if (paused && phase !== "lobby") track = "pause";
      else if (phase === "lobby" || phase === "gameOver") track = "intermission";
      else track = "round"; // submitting, judging, reveal: one loop so rounds flow into each other
    }
    setMusicMood(phase === "judging" ? "tense" : "full");
    setMusic(roomMusic ? null : track); // the room's YouTube music takes over when there is some
  }, [inGame, phase, paused, roomMusic]);

  useEffect(() => {
    if (toast) sfx.notify();
  }, [toast]);

  useEffect(() => {
    if (gameError) {
      showToast(gameError);
      useGame.setState({ error: null });
    }
  }, [gameError]);

  if (watchCode)
    return (
      <>
        <Suspense fallback={<div className="screen center"><Spinner /></div>}>
          <Watch
            code={watchCode}
            onExit={() => {
              clearLinkCodes();
              useUI.setState({ watchCode: null });
            }}
          />
        </Suspense>
        {toast && (
          <div className="toast" key={toast} onClick={() => useUI.setState({ toast: null })}>
            <span className="bar" />
            {toast}
          </div>
        )}
      </>
    );

  let content;
  if (status === "loading")
    content = (
      <div className="screen center col" style={{ gap: 40 }}>
        <Wordmark size={72} />
        <Spinner />
      </div>
    );
  else if (status === "signedOut") content = <AuthScreen />;
  else if (inGame && phase) content = phase === "lobby" ? <Lobby /> : <Game />;
  else if (screen === "packs") content = <Packs />;
  else if (screen === "sounds") content = <SoundPacks />;
  else if (screen === "editor") content = <PackEditor />;
  else if (screen === "rooms") content = <Rooms />;
  else content = <Home />;

  const menus = status !== "loading" && !(inGame && phase && phase !== "lobby");
  return (
    <>
      {status !== "loading" && <Backdrop active={menus} />}
      <Suspense fallback={<div className="screen center"><Spinner /></div>}>{content}</Suspense>
      {!inGame && status !== "loading" && <UpdateNotice />}
      <Overlays />
      <NopeOverlay />
      <RoomMusicPlayer />
      <MoveScreen />
      {toast && (
        <div className="toast" key={toast} onClick={() => useUI.setState({ toast: null })}>
          <span className="bar" />
          {toast}
        </div>
      )}
    </>
  );
}
