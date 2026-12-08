import { create } from "zustand";

export type Screen = "home" | "packs" | "rooms" | "editor";
export type Overlay = "settings" | "help" | "profile" | null;

interface UIState {
  screen: Screen;
  editingPackId: string | null; // null = new pack
  toast: string | null;
  overlay: Overlay;
  paused: boolean; // in-game pause menu open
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
