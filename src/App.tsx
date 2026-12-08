import { useEffect } from "react";
import { useGame } from "./game/store";
import { bootstrapAuth, useAuth } from "./lib/auth";
import { applyStoredSettings } from "./lib/settings";
import { useUI } from "./lib/ui";
import { initUpdates } from "./lib/updater";
import { initDiscord } from "./lib/discord";
import { UpdateNotice } from "./ui/UpdateNotice";
import { setMusic, setMusicMood, type Track } from "./ui/music";
import { sfx } from "./ui/sound";
import { AuthScreen } from "./screens/AuthScreen";
import { Game } from "./screens/Game";
import { Home } from "./screens/Home";
import { Lobby } from "./screens/Lobby";
import { Overlays } from "./screens/Overlays";
import { PackEditor } from "./screens/PackEditor";
import { Packs } from "./screens/Packs";
import { Rooms } from "./screens/Rooms";
import { Spinner, Wordmark } from "./ui/common";

export default function App() {
  const status = useAuth((s) => s.status);
  const phase = useGame((s) => s.view?.phase);
  const inGame = useGame((s) => !!s.ctl);
  const gameError = useGame((s) => s.error);
  const { screen, toast, showToast } = useUI();

  useEffect(() => {
    applyStoredSettings();
    bootstrapAuth();
    initUpdates();
    initDiscord();
  }, []);

  // background music: pause menu, the in-game loop during rounds, "intermission" in the lobby and on results
  const paused = useUI((s) => s.paused);
  useEffect(() => {
    let track: Track | null = null;
    if (inGame && phase) {
      if (paused && phase !== "lobby") track = "pause";
      else if (phase === "lobby" || phase === "gameOver") track = "intermission";
      else track = "round"; // submitting, judging, reveal: one loop so rounds flow into each other
    }
    setMusicMood(phase === "judging" ? "tense" : "full");
    setMusic(track);
  }, [inGame, phase, paused]);

  useEffect(() => {
    if (toast) sfx.notify();
  }, [toast]);

  useEffect(() => {
    if (gameError) {
      showToast(gameError);
      useGame.setState({ error: null });
    }
  }, [gameError]);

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
  else if (screen === "editor") content = <PackEditor />;
  else if (screen === "rooms") content = <Rooms />;
  else content = <Home />;

  return (
    <>
      {content}
      {!inGame && status !== "loading" && <UpdateNotice />}
      <Overlays />
      {toast && (
        <div className="toast" key={toast} onClick={() => useUI.setState({ toast: null })}>
          <span className="bar" />
          {toast}
        </div>
      )}
    </>
  );
}
