import { create } from "zustand";

export type Screen = "home" | "packs" | "rooms" | "editor" | "sounds";
export type Overlay = "settings" | "help" | "profile" | "hall" | null;

interface UIState {
  screen: Screen;
  editingPackId: string | null; // null = new pack
  toast: string | null;
  overlay: Overlay;
  paused: boolean; // in-game pause menu open
  /** Audience mode: the room code being watched (from a ?watch= link). */
  watchCode: string | null;
  /** A room to join once signed in (from a ?join= link or a Discord invite). */
  joinCode: string | null;
  go(screen: Screen): void;
  editPack(id: string | null): void;
  showToast(msg: string): void;
  open(o: Overlay): void;
  setPaused(p: boolean): void;
}

let toastTimer = 0;

export const useUI = create<UIState>((set) => ({
  screen: "home",
  editingPackId: null,
  toast: null,
  overlay: null,
  paused: false,
  ...linkCodes(),
  go: (screen) => set({ screen }),
  editPack: (id) => set({ screen: "editor", editingPackId: id }),
  showToast: (msg) => {
    window.clearTimeout(toastTimer);
    set({ toast: msg });
    toastTimer = window.setTimeout(() => set({ toast: null }), 4200);
  },
  open: (overlay) => set({ overlay }),
  setPaused: (paused) => set({ paused }),
}));

export function errorMessage(e: unknown) {
  return e instanceof Error ? e.message : String(e);
}

/** Room codes from the page address: ?watch=CODE (audience) or ?join=CODE. */
function linkCodes() {
  if (typeof location === "undefined") return { watchCode: null, joinCode: null };
  const q = new URLSearchParams(location.search);
  const clean = (v: string | null) => (v ? v.toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 10) || null : null);
  return { watchCode: clean(q.get("watch")), joinCode: clean(q.get("join")) };
}

/** Drop ?watch= / ?join= from the address once handled. */
export function clearLinkCodes() {
  const url = new URL(location.href);
  url.searchParams.delete("watch");
  url.searchParams.delete("join");
  history.replaceState(null, "", url.toString());
}
