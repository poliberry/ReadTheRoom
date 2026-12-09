// Discord Rich Presence (desktop builds with a Discord application ID).
// Shows what you're doing ("Playing vs bots", "Judging round 4", "In the lobby 3/8"), with
// an elapsed timer for the current game. Never shows room codes or other players' names.
// In an online room (with "Discord join button" on), the room code is set as Discord's join
// secret: Discord shows friends a "Join" button and hands the code only to the game of whoever clicks it.
import { create } from "zustand";
import { useGame } from "../game/store";
import { useSettings } from "./settings";
import { useUI } from "./ui";

// Images are served from the repo (assets/discord), so they work without uploading anything
// to the Discord Developer Portal. Badges show as the small circle on the corner of the logo.
const ART = "https://raw.githubusercontent.com/poliberry/ReadTheRoom/main/assets/discord";
const LOGO = `${ART}/logo.png`;
const badge = (name: "playing" | "judging" | "lobby" | "bots" | "winner", text: string) => ({
  smallImage: `${ART}/badge-${name}.png`,
  smallText: text,
});
const DOWNLOAD = "https://github.com/poliberry/ReadTheRoom/releases/latest";

interface Presence {
  details: string;
  state?: string;
  start?: number;
  party?: [number, number];
  largeImage?: string;
  largeText?: string;
  smallImage?: string;
  smallText?: string;
  button?: [string, string];
  partyId?: string;
  joinSecret?: string;
}

/** available: this build has a Discord application ID compiled in. */
export const useDiscord = create<{ available: boolean }>(() => ({ available: false }));

const ordinal = (n: number) => {
  const s = ["th", "st", "nd", "rd"];
  const v = n % 100;
  return n + (s[(v - 20) % 10] || s[v] || s[0]);
};
const now = () => Math.floor(Date.now() / 1000);

const sessionStart = now();
let gameStart: number | null = null;

function current(): Presence | null {
  const { ctl, view, meId, room } = useGame.getState();
  const base = { largeImage: LOGO, largeText: "Read The Room", button: ["Get the game", DOWNLOAD] as [string, string] };

  if (!ctl || !view) {
    gameStart = null;
    const screen = useUI.getState().screen;
    const details = screen === "editor" ? "Writing a card pack" : screen === "packs" ? "Browsing card packs" : screen === "rooms" ? "Looking for a game" : "In the menus";
    return { ...base, details, start: sessionStart };
  }

  const online = ctl.mode === "online";
  const humans = view.players.length;
  const party: [number, number] | undefined = online ? [humans, view.settings.maxPlayers] : undefined;
  const where = online ? "Online" : "Vs bots";
  const joinable =
    online && room && useSettings.getState().discordJoin && view.players.length < view.settings.maxPlayers
      ? { partyId: room.id, joinSecret: room.code }
      : {};
  const me = view.players.find((p) => p.id === meId);

  if (view.phase === "lobby") {
    gameStart = null;
    return { ...base, ...badge("lobby", "In the lobby"), ...joinable, details: "In the lobby", state: online ? "Waiting for players" : "Setting up a game", party, start: sessionStart };
  }

  gameStart ??= now();
  const score = me ? `${me.score}/${view.settings.pointsToWin} points` : undefined;

  if (view.phase === "gameOver") {
    const ranked = [...view.players].sort((a, b) => b.score - a.score);
    const place = ranked.findIndex((p) => p.id === meId) + 1;
    const state = view.gameWinnerId === meId ? "Won the game" : place > 0 ? `Finished ${ordinal(place)}` : "Game over";
    const won = view.gameWinnerId === meId;
    return { ...base, ...(won ? badge("winner", "Winner") : {}), ...joinable, details: `${where} · Game over`, state, party, start: gameStart };
  }

  const judging = view.czarId === meId;
  return {
    ...base,
    ...(judging ? badge("judging", "Judging") : online ? badge("playing", "Playing online") : badge("bots", "Playing vs bots")),
    ...joinable,
    details: `${where} · Round ${view.round}`,
    state: judging ? "Judging" : score,
    party,
    start: gameStart,
  };
}

let last = "";
let timer = 0;

async function push() {
  const { invoke } = await import("@tauri-apps/api/core");
  const enabled = useSettings.getState().discordPresence;
  const p = enabled ? current() : null;
  const key = JSON.stringify(p);
  if (key === last) return;
  last = key;
  if (!p) return invoke("discord_clear").catch(() => {});
  invoke("discord_set", {
    presence: {
      details: p.details,
      state: p.state ?? null,
      start: p.start ?? null,
      party: p.party ?? null,
      largeImage: p.largeImage ?? null,
      largeText: p.largeText ?? null,
      smallImage: p.smallImage ?? null,
      smallText: p.smallText ?? null,
      button: p.button ?? null,
      partyId: p.partyId ?? null,
      joinSecret: p.joinSecret ?? null,
    },
  }).catch(() => {});
}

const schedule = () => {
  window.clearTimeout(timer);
  timer = window.setTimeout(push, 1000);
};

export async function initDiscord() {
  if (!("__TAURI_INTERNALS__" in window)) return;
  const { invoke } = await import("@tauri-apps/api/core");
  const available = await invoke<boolean>("discord_available").catch(() => false);
  useDiscord.setState({ available });
  if (!available) return;
  useGame.subscribe(schedule);
  useUI.subscribe(schedule);
  useSettings.subscribe(schedule);
  push();
  // A friend's "Join" on Discord: their room code arrives here, and the app joins it once signed in.
  // The Rust side keeps it until taken, because when Discord starts the app for a join, the code
  // arrives before this page is listening.
  const take = async () => {
    const secret = await invoke<string | null>("discord_take_join").catch(() => null);
    const code = String(secret ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
    if (code) useUI.setState({ joinCode: code });
  };
  const { listen } = await import("@tauri-apps/api/event");
  await listen<string>("discord-join", () => void take());
  void take();
}
