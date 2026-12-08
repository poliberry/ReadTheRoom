import { create } from "zustand";
import type { GameSettings, PackSummary, PublicView, ResponseCard } from "../../shared/types";

export interface Controller {
  mode: "offline" | "online";
  submit(cardIds: string[]): Promise<void>;
  judge(index: number): Promise<void>;
  choosePrompt(index: number): Promise<void>;
  /** Bring one of your packs (public or private) into the room for everyone. */
  sharePack(pack: PackSummary): Promise<void>;
  unsharePack(packId: string): Promise<void>;
  /** Spend Card Points on a custom card. */
  writeCard(kind: "prompt" | "response", text: string): Promise<void>;
  /** React to a played card (the same emoji again, or null, takes it back). */
  react(index: number, emoji: string | null): Promise<void>;
  /** Favourite a played card: +1 Card Point for whoever played it. */
  favourite(index: number): Promise<void>;
  start(): Promise<void>;
  addBot(): Promise<void>;
  kick(playerId: string): Promise<void>;
  updateSettings(patch: Partial<GameSettings>): Promise<void>;
  leave(): Promise<void>;
  dispose(): void;
}

export interface RoomMeta {
  id: string;
  code: string;
  isPublic: boolean;
}

interface GameStore {
  ctl: Controller | null;
  meId: string;
  view: PublicView | null;
  hand: ResponseCard[];
  mySubmitted: ResponseCard[];
  room: RoomMeta | null;
  error: string | null;
  connection: "live" | "polling" | "offline" | "connecting";
  setError(e: unknown): void;
  reset(): void;
}

export const useGame = create<GameStore>((set) => ({
  ctl: null,
  meId: "",
  view: null,
  hand: [],
  mySubmitted: [],
  room: null,
  error: null,
  connection: "offline",
  setError: (e) => set({ error: e ? (e instanceof Error ? e.message : String(e)) : null }),
  reset: () =>
    set({ ctl: null, view: null, hand: [], mySubmitted: [], room: null, error: null, connection: "offline" }),
}));

/** Run an action, surfacing errors as a toast instead of throwing. */
export async function act(fn: (c: Controller) => Promise<void>) {
  const { ctl, setError } = useGame.getState();
  if (!ctl) return;
  try {
    await fn(ctl);
  } catch (e) {
    setError(e);
  }
}
