import { create } from "zustand";
import { fontFor, setLook } from "../three/look";

export type Quality = "low" | "medium" | "high";

export interface Settings {
  volume: number; // 0..1
  musicVolume: number; // 0..1, relative to volume
  musicStyle: "chill" | "pop" | "edm" | "shuffle"; // see MUSIC_STYLES
  roomMusic: boolean; // play a private room's music pack when the host has picked one
  sfxVolume: number; // 0..1, relative to volume
  uiSounds: boolean; // hover/click/toggle sounds in menus
  autoUpdate: boolean; // download updates in the background
  discordPresence: boolean; // show what you're playing on Discord
  discordJoin: boolean; // let Discord friends join your online game from your profile
  hallNsfw: boolean; // show 18+ rounds in the hall of fame
  muted: boolean;
  quality: Quality;
  reduceMotion: boolean;
  fullscreen: boolean;
  doubleClickPlay: boolean;
  confirmLeave: boolean;
  tableHints: boolean;
  buttonPrompts: "auto" | "keyboard" | "xbox" | "playstation"; // which button glyphs to show (auto: the device used last)
  rumble: boolean; // controller vibration
  // appearance
  cardTheme: string; // see CARD_THEMES
  cardFont: string; // see CARD_FONTS
  cardStyle: string; // see CARD_STYLES
  tableTheme: string; // see TABLE_THEMES
  uiFont: string; // menus and HUD (a CARD_FONTS id)
}

const DEFAULTS: Settings = {
  volume: 0.7,
  musicVolume: 0.6,
  musicStyle: "chill",
  roomMusic: true,
  sfxVolume: 0.8,
  uiSounds: true,
  autoUpdate: true,
  discordPresence: true,
  discordJoin: true,
  hallNsfw: false,
  muted: false,
  quality: "high",
  reduceMotion: false,
  fullscreen: false,
  doubleClickPlay: true,
  confirmLeave: true,
  tableHints: true,
  buttonPrompts: "auto",
  rumble: true,
  cardTheme: "classic",
  cardFont: "archivo",
  cardStyle: "classic",
  tableTheme: "navy",
  uiFont: "archivo",
};

const KEY = "rtr.settings";

function load(): Settings {
  try {
    return { ...DEFAULTS, ...JSON.parse(localStorage.getItem(KEY) ?? "{}") };
  } catch {
    return DEFAULTS;
  }
}

interface SettingsStore extends Settings {
  set(patch: Partial<Settings>): void;
  reset(): void;
}

export const useSettings = create<SettingsStore>((set, get) => ({
  ...load(),
  set(patch) {
    set(patch);
    const { set: _s, reset: _r, ...data } = { ...get(), ...patch };
    localStorage.setItem(KEY, JSON.stringify(data));
    apply(patch);
  },
  reset() {
    set(DEFAULTS);
    localStorage.setItem(KEY, JSON.stringify(DEFAULTS));
    apply(DEFAULTS);
  },
}));

/** Side effects for settings that touch the OS window / document. */
const LOOK_KEYS = ["cardTheme", "cardFont", "cardStyle", "tableTheme"] as const;

/** Apply the card/table look and the interface font. */
export async function applyLook(s: Settings = useSettings.getState()) {
  const ui = fontFor(s.uiFont);
  if (ui.load) await ui.load().catch(() => {});
  document.documentElement.style.setProperty("--ui-font", ui.family);
  await setLook(s);
}

async function apply(patch: Partial<Settings>) {
  if (LOOK_KEYS.some((k) => k in patch) || "uiFont" in patch) applyLook();
  if (patch.reduceMotion !== undefined) document.body.classList.toggle("reduce-motion", patch.reduceMotion);
  if (patch.fullscreen !== undefined) await setFullscreen(patch.fullscreen);
}

async function setFullscreen(on: boolean) {
  try {
    if ((window as unknown as { __TAURI_INTERNALS__?: unknown }).__TAURI_INTERNALS__) {
      const { getCurrentWindow } = await import("@tauri-apps/api/window");
      await getCurrentWindow().setFullscreen(on);
    } else if (on && !document.fullscreenElement) await document.documentElement.requestFullscreen();
    else if (!on && document.fullscreenElement) await document.exitFullscreen();
  } catch {
    /* not supported */
  }
}

export function applyStoredSettings() {
  const s = useSettings.getState();
  document.body.classList.toggle("reduce-motion", s.reduceMotion);
  if (s.fullscreen) setFullscreen(true);
}

export const qualityDpr = (q: Quality): [number, number] => (q === "high" ? [1, 2] : q === "medium" ? [1, 1.5] : [1, 1]);
