// Auto-updates (desktop builds only).
//
// On launch, and every few hours while the game is open, check GitHub for a newer release.
// With "Download updates automatically" on, the update downloads in the background and the
// player gets a "Restart to update" prompt; nothing restarts on its own, so a game in progress
// is never interrupted. Updates are signed; the updater refuses anything that doesn't verify.
import { create } from "zustand";
import { useSettings } from "./settings";

export type UpdateStatus = "unsupported" | "idle" | "checking" | "upToDate" | "available" | "downloading" | "ready" | "installing" | "error";

interface UpdateState {
  status: UpdateStatus;
  current: string;
  version: string | null;
  notes: string | null;
  progress: number; // 0..1 while downloading
  error: string | null;
  dismissed: boolean;
}

export const useUpdates = create<UpdateState>(() => ({
  status: "unsupported",
  current: __APP_VERSION__,
  version: null,
  notes: null,
  progress: 0,
  error: null,
  dismissed: false,
}));

const isTauri = () => "__TAURI_INTERNALS__" in window;
const CHECK_EVERY = 4 * 60 * 60 * 1000;

type Update = import("@tauri-apps/plugin-updater").Update;
let pending: Update | null = null;
let downloaded = false;
let started = false;

export async function initUpdates() {
  if (started || !isTauri()) return;
  started = true;
  const { invoke } = await import("@tauri-apps/api/core");
  const { getVersion } = await import("@tauri-apps/api/app");
  useUpdates.setState({ current: await getVersion().catch(() => __APP_VERSION__) });
  const enabled = await invoke<boolean>("updates_enabled").catch(() => false);
  if (!enabled) return; // dev or unsigned build
  useUpdates.setState({ status: "idle" });
  setTimeout(() => checkForUpdates(true), 4000);
  setInterval(() => checkForUpdates(true), CHECK_EVERY);
}

/** quiet: background check, so failures (offline etc.) don't nag the player. */
export async function checkForUpdates(quiet = false) {
  const s = useUpdates.getState().status;
  if (s === "unsupported" || s === "checking" || s === "downloading" || s === "installing") return;
  if (s === "ready" || (s === "available" && pending)) {
    if (!quiet) useUpdates.setState({ dismissed: false });
    return;
  }
  useUpdates.setState({ status: "checking", error: null });
  try {
    const { check } = await import("@tauri-apps/plugin-updater");
    const update = await check();
    if (!update) {
      useUpdates.setState({ status: "upToDate" });
      return;
    }
    pending = update;
    downloaded = false;
    useUpdates.setState({ status: "available", version: update.version, notes: update.body ?? null, dismissed: false });
    if (useSettings.getState().autoUpdate) await download();
  } catch (e) {
    useUpdates.setState({ status: quiet ? "idle" : "error", error: String(e) });
  }
}

export async function download() {
  if (!pending || downloaded) return;
  let total = 0;
  let got = 0;
  useUpdates.setState({ status: "downloading", progress: 0 });
  try {
    await pending.download((ev) => {
      if (ev.event === "Started") total = ev.data.contentLength ?? 0;
      if (ev.event === "Progress") {
        got += ev.data.chunkLength;
        if (total) useUpdates.setState({ progress: Math.min(1, got / total) });
      }
    });
    downloaded = true;
    useUpdates.setState({ status: "ready", progress: 1 });
  } catch (e) {
    useUpdates.setState({ status: "error", error: String(e) });
  }
}

/** Install the downloaded update and restart into the new version. */
export async function installAndRestart() {
  if (!pending) return;
  if (!downloaded) await download();
  if (!downloaded) return;
  useUpdates.setState({ status: "installing" });
  try {
    await pending.install(); // on Windows the installer takes over and closes the game
    const { relaunch } = await import("@tauri-apps/plugin-process");
    await relaunch();
  } catch (e) {
    useUpdates.setState({ status: "error", error: String(e) });
  }
}

export const dismissUpdate = () => useUpdates.setState({ dismissed: true });
