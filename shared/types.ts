// Shared types used by the desktop client and the game server (Neon Function).

export interface PromptCard {
  id: string;
  text: string; // blanks are written as "_"
  pick: number; // how many response cards to play
  packId?: string;
}

export interface ResponseCard {
  id: string;
  text: string;
  packId?: string;
}

/** A card pack as stored on disk / in the database. */
export interface PackData {
  id: string;
  name: string;
  description: string;
  prompts: { text: string; pick: number }[];
  responses: string[];
}

export interface PackSummary {
  id: string;
  name: string;
  description: string;
  ownerId: string | null;
  ownerName: string | null;
  isPublic: boolean;
  isOfficial: boolean;
  promptCount: number;
  responseCount: number;
  playCount: number;
  updatedAt: string;
}

export type Phase = "lobby" | "submitting" | "judging" | "reveal" | "gameOver";

export interface Player {
  id: string;
  name: string;
  isBot: boolean;
  avatar: number; // index into the avatar palette
  score: number;
  connected: boolean;
}

export interface GameSettings {
  pointsToWin: number;
  handSize: number;
  submitSeconds: number; // 0 = no timer
  judgeSeconds: number; // 0 = no timer
  revealSeconds: number;
  maxPlayers: number;
  packIds: string[];
}

export const DEFAULT_SETTINGS: GameSettings = {
  pointsToWin: 7,
  handSize: 10,
  submitSeconds: 60,
  judgeSeconds: 45,
  revealSeconds: 6,
  maxPlayers: 8,
  packIds: ["base"],
};

/** Full authoritative state. Never sent to clients as-is (hands + decks are secret). */
export interface GameState {
  version: number;
  phase: Phase;
  round: number;
  hostId: string;
  players: Player[]; // seat order
  czarId: string | null;
  prompt: PromptCard | null;
  hands: Record<string, ResponseCard[]>;
  submissions: Record<string, ResponseCard[]>; // playerId -> played cards (in order)
  revealOrder: string[]; // shuffled playerIds, defines anonymous submission order
  roundWinnerId: string | null;
  gameWinnerId: string | null;
  deadline: number | null; // epoch ms for current phase timer
  botActAt: number | null; // epoch ms when a bot judge should decide
  botTimers: Record<string, number>; // bot playerId -> epoch ms when it plays
  promptDeck: PromptCard[];
  responseDeck: ResponseCard[];
  responseDiscard: ResponseCard[];
  settings: GameSettings;
  lastEvent: GameEvent | null;
}

export type GameEvent =
  | { type: "roundStart"; round: number; czarId: string }
  | { type: "submitted"; playerId: string }
  | { type: "judgingStart" }
  | { type: "roundWon"; playerId: string; index: number }
  | { type: "gameWon"; playerId: string }
  | { type: "playerJoined"; playerId: string }
  | { type: "playerLeft"; playerId: string };

export interface PublicSubmission {
  index: number;
  cards: ResponseCard[] | null; // hidden (null) until judging
  playerId: string | null; // revealed only after the round is won
}

/** What every player in the room may see. */
export interface PublicView {
  version: number;
  phase: Phase;
  round: number;
  hostId: string;
  players: (Player & { submitted: boolean })[];
  czarId: string | null;
  prompt: PromptCard | null;
  submissions: PublicSubmission[];
  roundWinnerId: string | null;
  winningIndex: number | null;
  gameWinnerId: string | null;
  deadline: number | null;
  settings: GameSettings;
  promptsLeft: number;
  responsesLeft: number;
  lastEvent: GameEvent | null;
  nextTimerAt: number | null;
}

export interface RoomInfo {
  id: string;
  code: string;
  isPublic: boolean;
  hostId: string;
  hostName: string;
  playerCount: number;
  maxPlayers: number;
  status: Phase;
  packNames: string[];
}

// Print-ink player colours (index = Player.avatar)
export const AVATAR_COLORS = [
  "#e8472b",
  "#e9b23a",
  "#2f8f83",
  "#5b86d6",
  "#9a6ad0",
  "#e07aa5",
  "#7aa846",
  "#d07a3a",
  "#4fb3cf",
  "#b84a55",
  "#8a96a6",
  "#f0d264",
];
