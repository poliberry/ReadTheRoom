// The move to the new desktop app (desktop builds only).
//
// The desktop game is now its own app, released under "vX.Y.Z-stable" tags. This last release of
// the old app swaps itself out for it on launch: the Rust side (src-tauri/src/migrate.rs) downloads
// the new app, checks its signature, and puts it where this one is installed. The player's sign-in
// and settings go with it. If anything goes wrong the player can try again, download it by hand,
// or keep playing here; the old updater stays off while the move is on offer.
import { create } from "zustand";
import { initUpdates } from "./updater";

export type MoveStatus = "off" | "moving" | "error";
export type MovePhase = "start" | "download" | "check" | "install";

interface MoveState {
  status: MoveStatus;
  phase: MovePhase;
  version: string | null;
  size: number;
  progress: number; // 0..1 while downloading
  error: string | null;
}

export const useMove = create<MoveState>(() => ({
  status: "off",
  phase: "start",
  version: null,
  size: 0,
  progress: 0,
  error: null,
}));

const isTauri = () => "__TAURI_INTERNALS__" in window;
let started = false;

/** On launch: move when the new app is out, otherwise carry on with the usual updater. */
export async function initMove() {
  if (started) return;
  started = true;
  if (!isTauri()) return;
  const { invoke } = await import("@tauri-apps/api/core");
  const plan = await invoke<{ version: string; size: number } | null>("migrate_check").catch(() => null);
  if (!plan) {
    // a dev build, offline, or nothing to move to yet: play here, and look again next launch
    initUpdates();
    return;
  }
  useMove.setState({ version: plan.version, size: plan.size });
  const { listen } = await import("@tauri-apps/api/event");
  await listen<{ phase: MovePhase; done: number; total: number }>("migrate-progress", (e) => {
    const { phase, done, total } = e.payload;
    useMove.setState({ phase, progress: total ? done / total : 0 });
  });
  await move();
}

export async function move() {
  if (useMove.getState().status === "moving") return;
  useMove.setState({ status: "moving", phase: "start", progress: 0, error: null });
  let settings: unknown = null;
  try {
    settings = JSON.parse(localStorage.getItem("rtr.settings") ?? "null");
  } catch {
    // unreadable settings: the new app starts with its defaults
  }
  const handoff = { session: localStorage.getItem("rtr.session"), settings };
  try {
    const { invoke } = await import("@tauri-apps/api/core");
    await invoke("migrate_run", { handoff }); // closes this app once the new one is ready to start
  } catch (e) {
    useMove.setState({ status: "error", error: String(e) });
  }
}

/** "Keep playing here": the old app as it was, until the next launch. */
export function stayHere() {
  useMove.setState({ status: "off" });
}
