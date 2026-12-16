import { create } from "zustand";
import type { ChaosMine, PerkRequest } from "../../shared/chaos";
import type { GameSettings, PackSummary, PublicView, Purchase, ResponseCard, TempMine, TempReaction } from "../../shared/types";

export interface Controller {
  mode: "offline" | "online";
  submit(cardIds: string[]): Promise<void>;
  judge(index: number): Promise<void>;
  choosePrompt(index: number): Promise<void>;
  /** Room Temperature (online only): the spotlight's line, your prediction, your tap. */
  pitch?(promptIndex: number, cardIds: string[]): Promise<void>;
  predict?(reaction: TempReaction): Promise<void>;
  tap?(reaction: TempReaction): Promise<void>;
  sharePack(pack: PackSummary): Promise<void>;
  unsharePack(packId: string): Promise<void>;
  writeCard(kind: "prompt" | "response", text: string): Promise<void>;
  /** React to a played card (the same emoji again, or null, takes it back). */
  react(index: number, emoji: string | null): Promise<void>;
  /** Favourite a played card: +1 Card Point for whoever played it. */
  favourite(index: number): Promise<void>;
  say(text: string): Promise<void>;
  emote(emote: string): Promise<void>;
  /** A table effect, paid for with Card Points (see EFFECTS). */
  effect(effect: string): Promise<void>;
  /** A soundboard clip (a Freesound id, or `clip`: a soundboard pack file), paid for with Card Points. Online only. */
  sound(id: number, clip?: boolean): Promise<void>;
  roomMusicPack(packId: string): Promise<void>;
  clearRoomMusic(): Promise<void>;
  buy(item: Purchase, text?: string): Promise<void>;
  /** Chaos: draft, use or buy a perk, or pick a puppet's card. */
  perk(req: PerkRequest): Promise<void>;
  /** Chaos: your ballot in a vote window (an index into its options). */
  ballot(option: number): Promise<void>;
  rematch(): Promise<void>;
  endGame(): Promise<void>;
  report(text: string, reason: string): Promise<void>;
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
  /** Room Temperature: your own prediction and tap, and the spotlight's prompt choices. */
  temp: TempMine | null;
  /** Chaos rooms: your perks and anything only you may see. */
  chaos: ChaosMine | null;
  room: RoomMeta | null;
  error: string | null;
  connection: "live" | "polling" | "offline" | "connecting" | "reconnecting";
  setError(e: unknown): void;
  reset(): void;
}

export const useGame = create<GameStore>((set) => ({
  ctl: null,
  meId: "",
  view: null,
  hand: [],
  mySubmitted: [],
  temp: null,
  chaos: null,
  room: null,
  error: null,
  connection: "offline",
  setError: (e) => set({ error: e ? (e instanceof Error ? e.message : String(e)) : null }),
  reset: () =>
    set({ ctl: null, view: null, hand: [], mySubmitted: [], temp: null, chaos: null, room: null, error: null, connection: "offline" }),
}));

export async function act(fn: (c: Controller) => Promise<void>) {
  const { ctl, setError } = useGame.getState();
  if (!ctl) return;
  try {
    await fn(ctl);
  } catch (e) {
    setError(e);
  }
}
