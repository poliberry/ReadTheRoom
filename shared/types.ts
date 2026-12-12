import type { RoomMusic } from "./roomMusic";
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

/** Classic: choosing → submitting → judging → reveal. Room Temperature: pitch → predict → react → read. */
export type Phase = "lobby" | "choosing" | "submitting" | "judging" | "reveal" | "gameOver" | TempPhase;
export type TempPhase = "pitch" | "predict" | "react" | "read";

/** The two ways to play online. Missing means classic (every room from before the mode existed). */
export type GameMode = "classic" | "temperature";

export interface Player {
  id: string;
  name: string;
  isBot: boolean;
  avatar: number; // index into the avatar palette (colour, and the fallback when there's no photo)
  photo?: string | null; // profile picture: an API path (/photos/...) or a data: URL for guests
  cardPoints?: number; // spendable on custom cards; won at random by winning rounds and games
  score: number;
  connected: boolean;
  /** Joined mid-round: watching until the next round deals them in. */
  waiting?: boolean;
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
  allowNsfw?: boolean; // public rooms: 18+ packs are off unless the host turns this on
  /** Private rooms: the music pack the host picked as the room's music. */
  music?: RoomMusic | null;
  /** Which game this room plays, fixed when the room is made (missing = classic). */
  mode?: GameMode;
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

/** What the in-game extras cost, in Card Points. */
export const PURCHASES = {
  swap: 3, // throw your hand away and draw a fresh one
  double: 6, // play a second answer this round; the judge picks from both
  blank: 4, // write a one-off answer card straight into your hand
} as const;
export type Purchase = keyof typeof PURCHASES;

/** Table effects anyone can set off for Card Points: everyone at the table (and the audience) sees or hears them. */
export const EFFECTS = {
  airhorn: { kind: "sound", name: "Air horn", icon: "📯", cost: 2 },
  drumroll: { kind: "sound", name: "Drum roll", icon: "🥁", cost: 2 },
  rimshot: { kind: "sound", name: "Ba-dum-tss", icon: "😏", cost: 1 },
  trombone: { kind: "sound", name: "Sad trombone", icon: "🎺", cost: 2 },
  applause: { kind: "sound", name: "Applause", icon: "👏", cost: 1 },
  crickets: { kind: "sound", name: "Crickets", icon: "🦗", cost: 1 },
  confetti: { kind: "visual", name: "Confetti", icon: "🎉", cost: 2 },
  fireworks: { kind: "visual", name: "Fireworks", icon: "🎆", cost: 3 },
  hearts: { kind: "visual", name: "Heart rain", icon: "💖", cost: 2 },
  money: { kind: "visual", name: "Make it rain", icon: "💸", cost: 2 },
  tomatoes: { kind: "visual", name: "Tomato toss", icon: "🍅", cost: 2 },
} as const;
export type EffectId = keyof typeof EFFECTS;

/** Card Points rewards. */
export const REWARDS = {
  cardWin: [1, 3], // your card wins a round
  gameWin: [2, 5], // you win the game
  favourite: 1, // someone favourites your card
  backedWinner: 1, // you favourited the winning card before the judge picked it
  perHour: 10, // every hour of play
  crowd: 1, // the audience voted for your card
} as const;

/** Quick table emotes. */
export const EMOTES = ["👋", "⏰", "😂", "🔥", "🤔", "😤", "🫡", "GG"] as const;
export const EMOTE_LABELS: Record<string, string> = {
  "👋": "Hi!",
  "⏰": "Hurry up!",
  "😂": "Haha",
  "🔥": "Nice one",
  "🤔": "Hmm…",
  "😤": "Rigged!",
  "🫡": "Respect",
  GG: "Good game",
};

export interface ChatMessage {
  seq: number;
  by: string | null; // player id; null for the room itself
  name: string;
  text: string;
  at: number;
  bot?: boolean;
  /** Client only: a render key that stays the same when the server's copy replaces our optimistic one. */
  key?: string;
}

/** A table effect someone paid for (see EFFECTS), or a soundboard clip (effect "soundboard"). */
export interface TableEffect {
  seq: number;
  by: string;
  effect: string;
  at: number;
  sound?: BoardSound;
}

/** A clip from Freesound.org, played to the table from the soundboard. The server looks it up itself. */
export interface BoardSound {
  id: number;
  name: string;
  /** The Freesound user who made it (credited when it plays). */
  user: string;
  /** Short licence name: "CC0", "CC BY", "CC BY-NC"… */
  license: string;
  /** MP3 preview on Freesound's CDN. */
  preview: string;
  /** Seconds. */
  duration: number;
  /** A clip from someone's soundboard pack (credited by pack) rather than from Freesound. */
  pack?: string;
}

/** Card Points to play a soundboard clip to the table. */
export const SOUNDBOARD_COST = 2;
/** Longest clip the soundboard offers, in seconds. */
export const SOUNDBOARD_MAX_SECONDS = 10;

export interface Emote {
  seq: number;
  by: string;
  emote: string;
  at: number;
  /** Client only: see ChatMessage.key. */
  key?: string;
}

/** One finished round, for the end-of-game highlights and the hall of fame. */
export interface RoundRecord {
  round: number;
  prompt: string;
  answers: string[];
  winnerId: string;
  winnerName: string;
  winnerBot: boolean;
  judgeName: string;
  favourites: number;
  reactions: number;
  crowd: number;
  packId?: string;
}

/** Per-game counts for each player, added to their profile stats as they happen. */
export interface Tally {
  roundsWon: number;
  favsReceived: number;
  favsGiven: number;
  backed: number;
  reactionsReceived: number;
  crowdWins: number;
  cardsWritten: number;
  purchases: number;
}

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
  /** The host ended the game from the pause menu: nobody won. */
  endedEarly?: boolean;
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
  /** Lines bots will say if their card wins this round (from the model). */
  botQuips?: Record<string, string>;
  /** Bot table talk: the last chat line the bots looked at, when a bot last spoke up, which claim is
   *  out with the model (`n`) and the last one answered (`done`), the round they last reacted to, and when a bot may answer another bot. */
  botChat?: { asked: number; at: number; n?: number; done?: number; round?: number; over?: number; chatterAt?: number };
  /** Bot lines the model wrote as a little exchange, said one after another (`at`: when each is due). */
  botLines?: { by: string; text: string; at: number }[];
  /** When a bot last set off a table effect or soundboard clip (one at a time per room). */
  botFxAt?: number;
  /** Cards bots wrote this game: answers they played (`blank`) and cards added to the decks (`deck`). */
  botWrites?: { blank: number; deck: number };
  /** A bots-only room anyone can watch (the bot arena). */
  arena?: boolean;
  /** Arena: when the next game starts after a game over. */
  arenaRestartAt?: number | null;
  /** Which played pile won (submissions can be a player's second answer, keyed `id#2`). */
  winningKey?: string | null;
  /** Players who bought a second answer this round. */
  doubles?: Record<string, boolean>;
  chat?: ChatMessage[];
  emotes?: Emote[];
  effects?: TableEffect[];
  /** Game over: who wants a rematch. */
  rematch?: string[];
  /** Audience (spectators who joined by link): audience id -> index of the answer they like. */
  crowd?: Record<string, number>;
  audienceCount?: number;
  history?: RoundRecord[];
  tally?: Record<string, Tally>;
  /** Reported player-written cards: lowercased text -> who reported it. */
  reports?: Record<string, string[]>;
  seq?: number; // counter for chat/emote ids
  /** Room Temperature: this round's line, predictions and reactions (czarId is the spotlight). */
  temp?: TempState;
}

// ---------------------------------------------------------------- Room Temperature

/** How the room can react to a line. */
export const TEMP_REACTIONS = ["laugh", "groan", "gasp", "silence"] as const;
export type TempReaction = (typeof TEMP_REACTIONS)[number];
export const TEMP_REACTION_LABELS: Record<TempReaction, string> = { laugh: "Laugh", groan: "Groan", gasp: "Gasp", silence: "Silence" };
/** Room Temperature plays to more points than classic: a round can pay up to 6. */
export const TEMP_POINTS_TO_WIN = 12;

/** The spotlight's line: a prompt and the answer card(s) they put with it. */
export interface TempLine {
  prompt: PromptCard;
  cards: ResponseCard[];
}

/** One player's round at the Read. */
export interface TempResult {
  id: string;
  predicted: TempReaction | null;
  reacted: TempReaction;
  /** Points scored this round (doubled for the spotlight). */
  points: number;
  /** The whole rest of the room reacted as predicted. */
  clean: boolean;
}

export interface TempState {
  line: TempLine | null;
  /** Secret until the Read: player id -> reaction. */
  predictions: Record<string, TempReaction>;
  reactions: Record<string, TempReaction>;
  /** Audience taps: shown at the Read, never scored. */
  crowd: Record<string, TempReaction>;
  /** When each bot predicts or reacts this phase. */
  botAt: Record<string, number>;
  /** When the React timer ran out (taps arriving within the grace still count). */
  reactEnd?: number;
  /** Filled at the Read. */
  counts?: Record<TempReaction, number>;
  crowdCounts?: Record<TempReaction, number>;
  results?: TempResult[];
}

/** What everyone may see of a Room Temperature round. */
export interface TempView {
  spotlightId: string | null;
  /** Shown from Predict on. */
  line: TempLine | null;
  /** Who has locked in a prediction / tapped a reaction (not what). */
  predicted: string[];
  reacted: string[];
  /** How many audience taps are in. */
  crowdTaps: number;
  /** At the Read and after. */
  counts: Record<TempReaction, number> | null;
  crowdCounts: Record<TempReaction, number> | null;
  results: TempResult[] | null;
}

/** A player's own secret picks this round (only in their snapshot). */
export interface TempMine {
  predicted: TempReaction | null;
  reacted: TempReaction | null;
  /** The spotlight, during the Pitch: the three prompts to build the line from. */
  choices?: PromptCard[];
}

export interface BotBrain {
  key: string; // `${round}:${phase}`
  askedAt: number;
  plan?: { plays?: Record<string, string[]>; index?: number; quips?: Record<string, string>; quip?: string; write?: { by: string; text: string } };
  failed?: boolean;
}

export interface CardPointAward {
  playerId: string;
  amount: number;
  reason: "round" | "game" | "favourite" | "backed" | "time" | "crowd" | "read";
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
  crowd?: number; // audience votes
  custom?: boolean; // contains a card a player wrote (reportable)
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
  /** The host ended the game from the pause menu: nobody won. */
  endedEarly?: boolean;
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
  chat: ChatMessage[];
  emotes: Emote[];
  /** Effects from the last few seconds (missing from older servers). */
  effects?: TableEffect[];
  rematch: string[];
  audience: number;
  history: RoundRecord[];
  /** Players who bought a second answer this round. */
  doubles: string[];
  /** A bots-only room (the bot arena): watchers keep its clock going. */
  arena?: boolean;
  /** The bot arena after a game: when the next one is dealt (missing until it's set, and from older servers). */
  arenaNextAt?: number | null;
  /** Room Temperature rooms only. */
  temperature?: TempView;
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
  nsfw?: boolean;
  /** Missing from older servers (classic). */
  mode?: GameMode;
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

// ---------------------------------------------------------------- sound packs

/** Music packs play as a private room's music; soundboard packs are clips for the soundboard. */
export type SoundPackKind = "music" | "board";

export interface SoundPackSummary {
  id: string;
  kind: SoundPackKind;
  name: string;
  description: string;
  ownerId: string | null;
  ownerName: string | null;
  isPublic: boolean;
  isOfficial: boolean;
  fileCount: number;
  playCount: number;
  updatedAt: string;
}

export interface SoundFile {
  id: number;
  name: string;
  /** Where to stream it from (public). */
  url: string;
  /** Seconds, as measured when it was uploaded. */
  duration: number;
  bytes: number;
}

export interface SoundPack extends SoundPackSummary {
  files: SoundFile[];
}

/** What uploads may be: audio types, sizes and counts. */
export const SOUND_LIMITS = {
  music: { fileBytes: 15 * 1024 * 1024, files: 25 },
  board: { fileBytes: 1024 * 1024, files: 40, seconds: 10 },
  /** All of one person's uploads together. */
  userBytes: 250 * 1024 * 1024,
  packs: 20,
} as const;

/** Allowed upload types and the file extension each is stored with. WAV and FLAC: clips only (size). */
export const SOUND_TYPES: Record<string, string> = {
  "audio/mpeg": "mp3",
  "audio/mp3": "mp3",
  "audio/mp4": "m4a",
  "audio/x-m4a": "m4a",
  "audio/aac": "aac",
  "audio/ogg": "ogg",
  "audio/opus": "opus",
  "audio/webm": "webm",
  "audio/wav": "wav",
  "audio/x-wav": "wav",
  "audio/wave": "wav",
  "audio/flac": "flac",
};
