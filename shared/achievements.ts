// Achievements, worked out from profile stats (online games). Shared so the server and the
// client agree, and so new ones apply to everyone's past play straight away.

export interface Stats {
  gamesPlayed: number;
  gamesWon: number;
  roundsWon: number;
  favsReceived: number;
  favsGiven: number;
  backed: number;
  reactionsReceived: number;
  crowdWins: number;
  cardsWritten: number;
  purchases: number;
  hoursPlayed: number;
}

export interface Achievement {
  id: string;
  name: string;
  desc: string;
  icon: string;
  stat: keyof Stats;
  goal: number;
}

export const ACHIEVEMENTS: Achievement[] = [
  { id: "first-game", name: "Pull up a chair", desc: "Finish a game online", icon: "🪑", stat: "gamesPlayed", goal: 1 },
  { id: "first-win", name: "Read the room", desc: "Win a game", icon: "🏆", stat: "gamesWon", goal: 1 },
  { id: "wins-10", name: "House favourite", desc: "Win 10 games", icon: "👑", stat: "gamesWon", goal: 10 },
  { id: "games-25", name: "Regular", desc: "Finish 25 games", icon: "🃏", stat: "gamesPlayed", goal: 25 },
  { id: "rounds-10", name: "On a roll", desc: "Win 10 rounds", icon: "🎯", stat: "roundsWon", goal: 10 },
  { id: "rounds-100", name: "Card shark", desc: "Win 100 rounds", icon: "🦈", stat: "roundsWon", goal: 100 },
  { id: "favs-10", name: "Crowd-pleaser", desc: "Get 10 favourites on your cards", icon: "❤️", stat: "favsReceived", goal: 10 },
  { id: "favs-50", name: "Fan club", desc: "Get 50 favourites on your cards", icon: "💘", stat: "favsReceived", goal: 50 },
  { id: "backed-10", name: "Called it", desc: "Favourite 10 cards that went on to win", icon: "🔮", stat: "backed", goal: 10 },
  { id: "giver-25", name: "Generous", desc: "Favourite 25 cards", icon: "🎁", stat: "favsGiven", goal: 25 },
  { id: "reactions-50", name: "Reaction machine", desc: "Get 50 reactions on your cards", icon: "😂", stat: "reactionsReceived", goal: 50 },
  { id: "crowd-5", name: "Audience darling", desc: "Be the audience's favourite 5 times", icon: "👏", stat: "crowdWins", goal: 5 },
  { id: "writer-5", name: "Wordsmith", desc: "Write 5 cards", icon: "✍️", stat: "cardsWritten", goal: 5 },
  { id: "shopper-10", name: "Big spender", desc: "Buy 10 in-game extras", icon: "💸", stat: "purchases", goal: 10 },
  { id: "hours-10", name: "Lost track of time", desc: "Play for 10 hours", icon: "⏳", stat: "hoursPlayed", goal: 10 },
];

export const unlocked = (stats: Stats | null | undefined) => (stats ? ACHIEVEMENTS.filter((a) => (stats[a.stat] ?? 0) >= a.goal) : []);
