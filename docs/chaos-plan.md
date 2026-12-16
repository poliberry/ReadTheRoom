# Chaos (perks and table events): plan for approval

Where the server lives: the live API is Wildmouth game services (`api.wildmouth.games/read-the-room`, commits 077569f and 2658073). `server/src/rooms.ts` is still in this repo, but it is the old Neon Function: its deploy workflow only runs by hand and no client points at it. The endpoint work below goes in the game-services repo. The rules go in `shared/` here, where the offline web client (`src/game/offline.ts`) already uses them. We still need to confirm how game services picks up `shared/` (a copy or a package).

One lobby setting: `Chaos: Off / Some / Lots`. It is Off by default, so Classic plays as it does now.
- Some: each player drafts 1 perk at the start. An event fires about every 4th round (never two in a row, never before round 3).
- Lots: each player drafts 1 perk, and can earn or buy more. An event fires about every other round.

## Perks

You hold 2 at most. Only you see which, and your plate shows how many.

How you get one:
- Draft 1 of 3 at the start.
- Win 2 rounds in a row (Lots).
- Be in last place after every player has judged once (Lots). This is the catch-up perk, so perks don't snowball for the leader.
- Buy one in a round for Card Points (Lots), alongside swap, double and blank.

| Perk | What it does | Counter-play |
|---|---|---|
| Pickpocket 🫳 | While cards are being played, swap one of your hand cards with a random face-down answer that's already on the table. The victim doesn't know until the reveal. | The reveal stamps it "STOLEN from X". If it wins, the victim gets 2 Card Points in "royalties". Plot Armour blocks it. |
| Double or Nothing 🎲 | Put a gold chip on your pile. If it wins, you get 2 points. If it loses, you lose 1 (you can't go below 0). | The judge sees which pile carries the chip. So it's a bluff, and it tempts a petty judge to pick against it. |
| Veto ✋ | Throw out the prompt the judge picked. The judge has to pick from 2 new prompts within 10 s. | The judge sees who vetoed, and that player's answer is shown with their name on it this round ("Grudge"). |
| Peek 👀 | See one random answer that's already been played (not who played it). | Whoever played it gets "Someone peeked at you 👀". You can use it once per round, and only while cards are being played. |
| Bribe 💰 | Pin 1–3 Card Points to your pile. If the judge crowns it, the judge keeps them. | The reveal stamps it "BRIBED" with an air horn. If the audience or the other players vote "Corrupt!" by majority, the point is taken back. |
| Puppet Master 🎭 | See 3 random cards from another player's hand and choose which one they play. | They're told who did it, and if it wins, the point is theirs. You can't target the same player twice in a game. |
| I Object! ⚖️ | After a round you lost, call an 8 s vote between the winning card and yours. The other players and the audience vote. | If you lose the appeal, you lose 1 point and a sad trombone plays. A tie keeps the judge's pick. Once per game. |
| Plot Armour 🛡️ | Passive. It cancels the next Pickpocket, Puppet Master or Bankrupt aimed at you, then breaks. | It shows on your plate, so everyone knows to aim somewhere else. |

## Table events

Events are drawn from a red Chaos deck on the table at the start of a round, and weighted by what is happening in the game:
- Bankrupt only fires if someone leads by 2 or more.
- Overrule only fires when 3 or more phones are watching.
- Hot Potato only fires in rooms that have a timer.

| Event | What happens | When |
|---|---|---|
| Double Points | The round is worth 2 (and Double or Nothing on it is worth 4). | Random |
| Hot Potato 💣 | Players get 15 s to play. The last card played scores nothing. A fuse burns on the TV and phones buzz. | Random, if the room has a timer |
| Blackout 🌑 | You play blind. Your hand is face down and you pick by position. The server doesn't send the card text. | Random |
| Audience Overrule 📣 | After the judge picks, phones get 6 s. If ⅔ of them back a different card, the point flips to it. | When 3 or more phones are watching |
| Bankrupt 💸 | Before the round, the leader puts 1 point in a pot, and whoever wins the round takes it. | When the lead is 2 or more |
| Mutiny 🏴‍☠️ | No judge this round. Everyone plays, and the players vote. You can't vote for your own card. | Random, with 4 or more players |
| Rollover 🎰 | The point only counts if the judge's pick also has the most favourites. Otherwise it rolls into the next round's pot. | Random |
| Match Point / Sudden Death ☠️ | Match Point is a banner and music cue when someone is 1 point from winning. Sudden Death: if 2 or more players start a round on match point, or the deck runs out on a tie, only they play, there are no perks, and the winner takes the game. | Always on when Chaos is on |

On the TV (Godot):
- A card flips off the Chaos deck in the middle of the 3D table, followed by a full-screen title card for 3 s. To fit that in, the choosing deadline gets 3 s longer.
- The table light changes colour: red for Sudden Death, dark for Blackout.
- A chip for the event stays on screen.
- Stamps and chips (STOLEN, BRIBED, a gold chip) sit on the piles.
- Plates show how many perks each player holds, and Plot Armour.

On phones:
- Players' phones show a banner strip that shrinks to a chip after 3 s. Perks sit behind one ⚡n button next to the hand, which opens a sheet. Landscape phones are already tight, so there's no permanent tray.
- Audience phones show the event banner and one big vote button when Overrule, Corrupt or an appeal is open.

## Modes, bots, offline

- Classic only at first. Room Temperature comes later with a smaller set:
  - Double or Nothing on your prediction.
  - Peek: see one player's locked prediction.
  - Veto: the spotlight has to pitch again.
  - Plot Armour.
  - Double Points.
  - Hot Potato: a 4 s React.
  - Blackout: predict from the prompt only.
  - Sudden Death, which the RT doc already calls for on a tie.
- Bots:
  - Bots use perks by simple rules in the engine, with no model call, about 30% of the time in each round where a perk is legal. They vote in Mutiny and appeals.
  - Bot banter gets a new `ChatEvent "chaos"` ("Bankrupt. Couldn't happen to a nicer guy.").
  - Banter and the bots' bigger powers follow the level, from one table, `BOT_RATES` in `shared/bots.ts`:

    | | Off (Classic) | Some | Lots |
    |---|---|---|---|
    | Chat (share of moments a bot speaks up) | none | ⅓ | all |
    | Lines per exchange, firing back | 0, no | 1, no | 3, yes |
    | Tone | (silent) | mild | savage |
    | Chaos reactions | none | none | 80% of moments |
    | Effect / clip offered to the model after a win | 10% / 8% | 15% / 12% | 55% / 45% |
    | Stock effect after a win (no model) | 6% | 10% | 30% |
    | Gap between bot effects | 45 s | 30 s | 15 s |
    | Own answer played on the spot (chance a round, most a game) | 8%, 1 | 12%, 2 | 35%, 4 |
    | New card into the decks (chance an exchange, most a game) | never | never | 20%, 3 |
  - The bot arena runs on Lots as a showcase.
- Offline vs online: the rules live in `shared/chaos.ts` (next to `temperature.ts`), so offline gets everything except the audience votes. With no audience, Overrule is turned off and Corrupt and appeals fall back to the players and bots. Online, the server picks events and perks, just as it already decides everything else.

## Music: moments the stem system should react to

Today there is one `round` loop with a synced `round_tense` stem. Replace it with a shared `musicCue(view)` function so the web and Godot clients agree:
- calm: lobby, choosing.
- building: cards being played. It rises as piles land and when the timer is under 10 s.
- tense: judging.
- event sting: a one-shot when a Chaos card flips.
- hot-potato: a ticking layer.
- blackout: a low-pass filter on the music.
- vote suspense: a drumroll for Overrule, appeals and Mutiny.
- match-point: the building layer stays up.
- sudden-death: its own loop.
- steal / bankrupt sting: a one-shot.
- triumph: a round win, a flipped vote or a game win.

## Changes needed (rough size)

Types (S):
- `GameSettings.chaos?` (missing means off).
- `PERKS` and `CHAOS_EVENTS` tables.
- `GameState.chaos {held, event, stakes, bribes, streaks, used, vote?, pot}`.
- `PublicView.chaos`, with held perks counted, not named.
- The snapshot's `mine` gets your perks and your peek result.
- New `GameEvent` types for events and perks.
- `Tally.perksUsed`.

`shared/chaos.ts` plus tests (L, about 700 lines):
- `draftPerks`, `rollEvent` (called from `startRound`) and `usePerk(s, by, perk, arg)`.
- `scoreRound()` replaces `winner.score += 1` in `judge()`.
- A short vote window: a new phase `vote` between judging and reveal, handled in `tick` and `nextTimerAt`.
- Sudden Death in the reveal's game-end check.
- Bots' perk rules.

Server, game services (S–M):
- A `perk` action.
- The `chaos` setting.
- Perks in snapshots.
- `POST audience/:id/vote`.
- Stats columns for the new achievements.
- Raise `/config minVersion`, so old desktop builds can't sit in a Chaos room and run into the unknown `vote` phase.

Web client (M): the lobby toggle, the ⚡ sheet, the banner, the stamps, the vote UI.

Godot (L): the 3D Chaos deck and flip, the light changes, the plate badges, the HUD, and the controller mapping (LB+RB opens perks).

Phone audience page (S): the vote button.

Music (M): the cue function, stems for each style (chill, edm, pop) and the stings.

## Risks

- Balance:
  - Steals and Bankrupt can feel bad. The guards: you can't go below 0, catch-up perks go to last place, Plot Armour exists, and Bankrupt and Puppet Master are Lots-only.
  - Tune after watching bot-arena games and logging perk win rates.
- Online sync:
  - A perk can arrive as the phase changes. Perk use is checked against the phase and version, and doesn't use the optimistic path.
  - Vote windows need at least 6 s, because some clients fall back to polling.
  - Peek and Blackout must stay out of the shared view.
- Phone space: one ⚡ button, a sheet, and banners that shrink.
- Old clients: the minVersion gate covers Godot. The web always runs the latest build.

## Recommended first slice (Classic, Chaos Some and Lots, draft plus streak only)

Perks: Double or Nothing, Veto, Peek, Plot Armour. These need no vote window and no cross-player hand surgery.

Events: Double Points, Hot Potato, Blackout, Match Point / Sudden Death.

Music cues: event sting, hot-potato, match-point, sudden-death.

Slice 2: the vote window (Audience Overrule, I Object!, Mutiny, Bribe's Corrupt vote), then Pickpocket, Puppet Master, Bankrupt, Rollover, the shop, and Room Temperature.
