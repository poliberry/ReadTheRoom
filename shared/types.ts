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
  nsfw?: boolean; // 18+ content
  prompts: { text: string; pick: number }[];
  responses: string[];
}

export interface PackSummary {
  id: string;
  name: string;
  description: string;
  nsfw?: boolean;
  ownerId: string | null;
  ownerName: string | null;
  isPublic: boolean;
  isOfficial: boolean;
  promptCount: number;
  responseCount: number;
  playCount: number;
  updatedAt: string;
}

export type Phase = "lobby" | "choosing" | "submitting" | "judging" | "reveal" | "gameOver";

export interface Player {
  id: string;
  name: string;
  isBot: boolean;
  avatar: number; // index into the avatar palette (colour, and the fallback when there's no photo)
  photo?: string | null; // profile picture: an API path (/photos/...) or a data: URL for guests
  cardPoints?: number; // spendable on custom cards; won at random by winning rounds and games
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
  choosePrompt?: boolean; // the judge picks the round's prompt from three (default on)
  smartBots?: boolean; // bots ask a free language model for their moves (default on)
}

export const DEFAULT_SETTINGS: GameSettings = {
  pointsToWin: 7,
  handSize: 10,
  submitSeconds: 60,
  judgeSeconds: 45,
  revealSeconds: 6,
  maxPlayers: 8,
  packIds: ["base"],
  choosePrompt: true,
  smartBots: true,
};

/** A pack a player brought to the room. Private packs can be shared this way too: the server
 *  loads them with the sharer's permission when the game starts. */
export interface SharedPack {
  id: string;
  name: string;
  nsfw?: boolean;
  promptCount: number;
  responseCount: number;
  isPublic: boolean;
  sharedBy: string; // player id
  sharedByName: string;
}

/** A card a player wrote with Card Points. It joins the decks for every game in this room. */
export interface CustomCard {
  kind: "prompt" | "response";
  text: string;
  pick: number;
  by: string; // player id
  byName: string;
}

/** What custom cards cost, in Card Points. */
export const CARD_COST = { response: 10, prompt: 10 } as const;

/** Card Points rewards. */
export const REWARDS = {
  cardWin: [1, 3], // your card wins a round
  gameWin: [2, 5], // you win the game
  favourite: 1, // someone favourites your card
  backedWinner: 1, // you favourited the winning card before the judge picked it
  perHour: 10, // every hour of play
} as const;

/** Full authoritative state. Never sent to clients as-is (hands + decks are secret). */
export interface GameState {
  version: number;
  phase: Phase;
  round: number;
  hostId: string;
  players: Player[]; // seat order
  czarId: string | null;
  prompt: PromptCard | null;
  promptChoices?: PromptCard[]; // "choosing": the prompts the judge picks from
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
  sharedPacks?: SharedPack[];
  customCards?: CustomCard[];
  lastAward?: CardPointAward | null;
  awards?: CardPointAward[];
  packNames?: Record<string, string>;
  /** This round's reactions: author id -> reactor id -> emoji. */
  reactions?: Record<string, Record<string, string>>;
  /** This round's favourites: who favourited -> whose card, and whether its point was paid. */
  favourites?: Record<string, { author: string; paid: boolean }>;
  /** Time played, for the hourly Card Points: player id -> counted ms and last activity. */
  playTime?: Record<string, { ms: number; at: number }>;
  /** Smarter bots: the decision currently being asked of the model, and its answer once it arrives. */
  botBrain?: BotBrain | null;
}

export interface BotBrain {
  key: string; // `${round}:${phase}`
  askedAt: number;
  plan?: { plays?: Record<string, string[]>; index?: number };
  failed?: boolean;
}

export interface CardPointAward {
  playerId: string;
  amount: number;
  reason: "round" | "game" | "favourite" | "backed" | "time";
  seq: number; // increases with every award, so clients can tell repeats apart
}

export type GameEvent =
  | { type: "roundStart"; round: number; czarId: string }
  | { type: "promptChosen"; round: number }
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
  reactions: Record<string, string[]>; // emoji -> ids of the players who reacted
  favouritedBy: string[];
}

/** Reactions players can put on played cards. */
export const REACTIONS = ["😂", "🔥", "💀", "😬", "🤢", "👏"] as const;

/** What every player in the room may see. */
export interface PublicView {
  version: number;
  phase: Phase;
  round: number;
  hostId: string;
  players: (Player & { submitted: boolean })[];
  czarId: string | null;
  prompt: PromptCard | null;
  promptChoices: PromptCard[]; // filled while the judge is choosing
  submissions: PublicSubmission[];
  roundWinnerId: string | null;
  winningIndex: number | null;
  gameWinnerId: string | null;
  deadline: number | null;
  settings: GameSettings;
  sharedPacks: SharedPack[];
  customCards: CustomCard[];
  lastAward: CardPointAward | null;
  awards: CardPointAward[]; // recent awards, newest last
  packNames: Record<string, string>; // pack id -> name, for the label on each card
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
