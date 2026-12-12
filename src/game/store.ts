import { create } from "zustand";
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
  /** Bring one of your packs (public or private) into the room for everyone. */
  sharePack(pack: PackSummary): Promise<void>;
  unsharePack(packId: string): Promise<void>;
  /** Spend Card Points on a custom card. */
  writeCard(kind: "prompt" | "response", text: string): Promise<void>;
  /** React to a played card (the same emoji again, or null, takes it back). */
  react(index: number, emoji: string | null): Promise<void>;
  /** Favourite a played card: +1 Card Point for whoever played it. */
  favourite(index: number): Promise<void>;
  /** Room chat. */
  say(text: string): Promise<void>;
  emote(emote: string): Promise<void>;
  /** A table effect, paid for with Card Points (see EFFECTS). */
  effect(effect: string): Promise<void>;
  /** A soundboard clip (a Freesound id, or `clip`: a soundboard pack file), paid for with Card Points. Online only. */
  sound(id: number, clip?: boolean): Promise<void>;
  /** The host picks a music pack as the room's music (private rooms). */
  roomMusicPack(packId: string): Promise<void>;
  /** Host, private online rooms: back to the built-in music. */
  clearRoomMusic(): Promise<void>;
  /** Spend Card Points on an in-round extra (a blank card takes its text). */
  buy(item: Purchase, text?: string): Promise<void>;
  /** Game over: vote for a rematch (offline: just starts one). */
  rematch(): Promise<void>;
  /** The host ends the game for everyone from the pause menu: nobody wins. */
  endGame(): Promise<void>;
  /** Report a card a player wrote. */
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
  room: null,
  error: null,
  connection: "offline",
  setError: (e) => set({ error: e ? (e instanceof Error ? e.message : String(e)) : null }),
  reset: () =>
    set({ ctl: null, view: null, hand: [], mySubmitted: [], temp: null, room: null, error: null, connection: "offline" }),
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
