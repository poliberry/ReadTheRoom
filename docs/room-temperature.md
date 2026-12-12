# Room Temperature: plan for the new online mode

Room Temperature is a second way to play Read The Room online, alongside the original game (now
called **Classic** where the two need telling apart). It has its own tile on the home screen, its own
rooms and its own quick match. Classic stays exactly as it is.

The idea comes from the Wildmouth concepts doc: you don't score for being funny, you score for
knowing how your friends will react.

## How a round plays

1. **Pitch (30 s).** The round's *spotlight* player (it rotates round the table, like the judge in
   Classic) gets three prompt cards and their hand, and builds one line: a prompt plus an answer, as
   no-filter as they dare. Nobody else sees it yet.
2. **Predict (15 s).** The line is revealed on the table. Everyone, the spotlight included,
   privately predicts how the *rest of the room* will react: **Laugh**, **Groan**, **Gasp** or
   **Silence**. The table shows who has locked in, not what. (Showing the line here, rather than at
   the React, is what makes it a read of your friends and not a blind guess.)
3. **React (8 s).** Everyone taps their real reaction. The table shows who has tapped, but what they
   tapped and the totals stay hidden until the timer ends. You can change your tap until then.
4. **Read (6 s).** The bars rise to the final split, predictions flip over on each plate, and points
   land. Then the next player takes the spotlight.

The game ends when someone reaches the target score (default 12), or after everyone has had the
spotlight twice if the host picks a fixed length.

## Scoring

Each player is scored against **everyone else's** reactions, never their own, so you can't win by
reacting the way you predicted.

- **Prediction points:** 0 to 3, by how much of the rest of the room reacted the way you predicted:
  `round(3 × share)`. Predict Laugh when 4 of the other 5 laughed: 3 × 0.8 = 2.4, so 2 points.
- **Spotlight bonus:** the spotlight's prediction points count double. Picking a line whose reaction
  you can call is the skill.
- **Clean read:** +1 Card Point (not a game point) when the whole rest of the room reacted the way
  you predicted. It fits the existing Card Point awards and toasts.
- **Silence is real:** if nobody taps, they count as Silence when the timer ends, so a dead line is a
  readable outcome rather than a missing one.

Ties at the target score go to a sudden-death round.

## What it reuses

Almost everything around the round itself:

- Rooms, codes, lobbies, invites, the rematch vote, reconnecting, and leaving with a bot taking over.
- Card packs, custom cards and the 18+ settings (the pitch uses prompts and answers as they are).
- The 3D table, plates, seats, timer, chat, emotes, effects, soundboard and the audience.
- Live updates (realtime with polling as a fallback), the tick and timers, and optimistic moves.
- Profiles, stats and the hall of fame, with new Room Temperature stats.

## What's new

### Shared engine (`shared/`)

- `GameSettings.mode: "classic" | "temperature"` (missing = classic, so every existing room and
  server stays as it is). A room's mode is fixed when it's created.
- A new module, `shared/temperature.ts`, holding the mode's state and moves, so `engine.ts` doesn't
  grow branches everywhere. The engine's `startGame`, `tick` and `toPublicView` hand off to it by
  mode. Phases: `pitch`, `predict`, `react`, `read`, plus the shared `lobby` and `gameOver`.
- Moves: `pitch(promptIndex, cardId)`, `predict(reaction)`, `react(reaction)`.
- `PublicView.temperature`: the spotlight, the line once revealed, who has predicted or reacted
  (not what), and at `read` the full split with each player's prediction and points.
- Predictions and in-progress reactions are private until `read`, like hands are now: they go out
  in the player's own snapshot, never in the shared view.

### Server (`server/src`)

- `POST /rooms` and quick match take the mode. Quick match matches on mode, so you only ever land
  in a game of the kind you picked.
- `POST /rooms/:id/:action` gains `pitch`, `predict` and `react`. The React phase is short and busy,
  so `react` uses the optimistic path, and the server merges taps rather than rejecting late ones
  that arrive inside a 300 ms grace window.
- A database migration only if stats need columns. The room state is JSON already.

### Bots

- **Pitching:** the existing bot brain picks the line it thinks gets the biggest reaction. Savage
  bots go for Gasp.
- **Predicting:** each bot has a "read" of the table (a personality value plus how the room reacted
  in earlier rounds), with some noise so bots aren't perfect.
- **Reacting:** weighted by personality (the deadpan bot leans Silence, the chaotic one Gasp), with a
  short random delay so taps trickle in like people's.
- Bot banter gets Room Temperature lines ("Nobody laughed. Nobody.").
- Later: run the bot arena in Room Temperature too, alternating modes between games.

### Web client (`src/`)

- Home: the Room Temperature tile (see the bento home screen) with Quick match, Create room and
  Join with code, and the mode picker in the create-room dialog.
- Lobby: shows the mode, its rules in one line, and the target score.
- Table (`Game.tsx`, split into a `Temperature.tsx` for the round's own HUD):
  - Pitch: your hand plus the three prompts, the line building as you pick, and one Pitch button.
  - Predict and React: four big reaction buttons along the bottom, where the hand usually sits.
  - Read: four bars over the middle of the table, and each plate flips to show its prediction and
    points.
- Controller: the four face buttons map straight to the four reactions (A Laugh, B Groan, X Gasp,
  Y Silence), shown with the existing glyphs. On the keyboard: 1 to 4.
- How to play gets a Room Temperature page.

### Godot client (`godot/`)

The same screens as the web, as with every feature so far: `screens/game/temperature.gd` for the
round's HUD, the four-button bar, the bars at the reveal, and the lobby and home changes. The pad
mapping matches the web.

### Audience

Watchers tap reactions too. Their taps show on the table and in a separate "the crowd" bar at the
Read, but they don't count toward anyone's score. That keeps a stream from swinging the game, while
still giving viewers something to do.

## Milestones

1. **Engine and tests.** `shared/temperature.ts` with the full round, scoring and timers, plus unit
   tests for scoring edge cases (no taps, everyone silent, a player who leaves mid-round, ties).
2. **Server.** Mode on rooms and quick match, the three actions, private predictions in snapshots.
   Tested against the local stack.
3. **Web client.** Lobby, the round's HUD, the reveal, controller and keyboard. Playwright tests with
   bots.
4. **Godot client.** The same, with a `temperature_test.gd` that plays a game against bots.
5. **Bots and polish.** Bot pitching, predicting and reacting; sounds; banter; Card Point awards;
   stats and achievements.
6. **Release.** Deploy the API, push to main, desktop release. Then watch real games and tune timers
   and scoring.

Milestones 1 and 2 can ship to production before any client shows the mode, since nothing reaches
it until the clients do.

## Decisions

The open questions below were settled with the plan's defaults: the spotlight builds the line,
totals stay hidden during the React, a game needs at least 3 players (bots fill seats), and the game
plays to 12 points.

How the web client does it: the table is the classic 3-D table, with each phase dressed as the
classic phase that lays the cards out the same way (`src/screens/Temperature.tsx`). Your own
prediction and tap, and the spotlight's three prompts, come with your snapshot rather than the live
feed, so `room_hands` needs no new column: the client keeps the picks it made this round, and the
spotlight fetches a snapshot once per turn for its prompts. When a game starts with fewer than 3
players, bots take the empty seats.

Progress: milestones 1 to 4 are built (engine, server, web client, desktop client).

## Open questions (settled: see Decisions)

- **Who builds the line?** This plan has the spotlight player pick a prompt and an answer. The
  alternative is dealing a ready-made prompt and answer pair, which is faster but takes away the
  spotlight's choice.
- **Hidden or live totals during React?** This plan hides them until the Read, so early taps don't
  sway late ones. Showing them live is more chaotic and maybe more fun.
- **Minimum players.** Scoring against the rest of the room needs at least 3 players. Should the
  lobby fill up to 3 with bots, as quick match does now?
- **Game length.** First to 12 points, or a fixed number of rounds (everyone has the spotlight twice)?
