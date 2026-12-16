# Read The Room

A fill-in-the-blank party card game for desktop and the web. The judge flips a prompt card, everyone else plays their funniest answer, and the judge picks a winner. Play offline against bots or online with friends, and write your own card packs.

![Main menu](screenshots/51-home-bento.jpg)

Built with Tauri 2, React 19 and three.js (via @react-three/fiber). The backend runs on Neon: Postgres, Neon Auth, Neon Functions and Neon Realtime.

## Features

- A 3D card table: your hand fans along the bottom, the prompt is dealt from its deck, and answers land face down before being flipped for the judge. Answers to "pick 2" and "pick 3" prompts sit side by side, and each revealed pile is labelled with its player.
- The judge picks the round's prompt from three cards. A lobby setting turns this off.
- Offline games against bots, plus online rooms (private with a code, or public with quick match and a room browser).
- Four original card packs (`shared/packs/`). Two of them, After Dark and The Morning After, are NSFW and tagged as such in the lobby.
- A pack workshop for writing and publishing your own packs, and import of the common `{ "black": [...], "white": [...] }` JSON format or plain text.
- Shared packs: anyone in a lobby can add one of their own packs, private ones included, and the table plays with it for that game.
- Card Points: your card winning a round earns 1–3, winning a game 2–5, each favourite on your card 1, favouriting the card that goes on to win 1, and every hour of play 10. Spend them on your own cards (10 points each) before, during or after a game. Cards written mid-game go in near the top of the deck.
- Reactions and favourites: react to played cards with emoji, and favourite one card a round. It is worth a point to whoever played it, paid when the judge picks so nobody's card is given away.
- Smarter bots: bots ask a free AI model (OpenRouter's free models only) which of their cards is funniest, and judge the same way. If the model is slow or unavailable they play as before.
- Trash-talking bots: bots roast each other and the people at the table by name (how they play, never who they are), answer you in chat, fire back at each other, react to every round won, set off table effects and soundboard clips, and now and then write a card of their own, either an answer they play on the spot or a new card for the decks. Without the model they heckle from stock lines. How much of this they do follows the room's Chaos setting (they judge and pick cards the same way at every level):
  - Classic (Chaos off): no bot chat at all. Now and then a bot sets off a table effect or a soundboard clip, or writes an answer to play on the spot (once a game at most). They never add cards to the decks.
  - Some: toned down. Bots speak up about a third as often, one line at a time, with milder teasing and no firing back at each other. Effects, clips and on-the-spot answers stay rare, and they never add cards to the decks.
  - Lots: everything above, at full strength, plus reactions to the Chaos itself: Bankrupt, steals, Vetoes, appeals, Sudden Death, Blackout and the other events.
  - Room Temperature has no Chaos, so its bots behave as in Classic. The numbers per level are in `BOT_RATES` (`shared/bots.ts`).
- Bot arena: a bots-only game anyone can watch from the Bot arena tile on the home screen, no account needed. It uses the normal table, read-only, with the chat to read. It runs while someone is watching and starts the next game by itself. It plays on Chaos: Lots, so it shows everything off.
- Controller support (desktop app and browser) for Xbox, PlayStation and other standard pads. The d-pad or left stick moves along your hand or the played cards, A / Cross picks, Y / Triangle plays or crowns, B / Circle clears, X / Square favourites, LB / L1 reacts, RB / R1 opens chat, View / Create jumps to the action bar and Menu / Options pauses. The menus work with the pad too. The keyboard does the same with the arrows, Space, Enter, Backspace, F, R and C. Button hints show the glyphs for whatever you used last (keyboard, Xbox or PlayStation), or you can pin one under Settings → Gameplay → Button prompts. The pad buzzes on your turn and when you win (Controller vibration). All the controls are listed in How to play. The glyphs are drawn by `assets/glyphs/make_glyphs.py`.
- Every card shows which pack it came from.
- Profile photos, shown on the player plates, in lobbies and on results.
- Card themes (Classic, Ink, Pastel, Neon, Kraft, Ocean, Skyline), table themes (Navy, Casino, Burgundy, Slate, Midnight, Walnut), card fonts, card layouts and an interface font, all under Settings → Look.
- Accounts with stats (games, wins, rounds won). Guests can play offline.
- Settings for audio (volume, music, mute), graphics (quality, fullscreen, reduced motion) and gameplay (double-click to play, tips, confirm on leave). Keyboard shortcuts: `1`–`9` to select a card (or one of the three prompts), `Enter` to play or crown, `Esc` for the pause menu.
- Procedural music: a groove during rounds (it thins out while the judge decides), a lounge track for the lobby and results, and a slow one for the pause menu. Menu and card sounds are synthesized too, so there are no audio files.
- Auto-updates and Discord Rich Presence in the desktop app (setup below).

## Web version

The same app runs in the browser. `npm run build` writes a static site to `dist/`; asset URLs are relative, so it works from any path. It also works on phones: the layout adapts, and in portrait the game asks you to rotate.

`.github/workflows/web.yml` builds the site and deploys it to GitHub Pages on every push to `main`. Enable it once under Settings → Pages → Source: GitHub Actions. The API accepts any origin, so the server needs no change.

## Performance

The table renders on demand, so an idle table costs almost nothing. Card textures are shared and reference-counted, with a small cache for old ones. The menu background runs at 30 fps and pauses while a modal is open or the window is hidden. three.js, the pack editor, the realtime client and the card packs load when first needed.

## Project layout

```
src/            React app (screens, HUD, three.js table, audio)
  three/        table scene, card meshes, canvas-drawn card textures, layout
  screens/      Auth, Home, Lobby, Game (HUD), Packs, PackEditor, Rooms, Overlays
  game/         offline controller (local engine + bots) and online controller
shared/         rules engine used by both the client (offline) and server (online)
server/         Hono API deployed as a Neon Function
src-tauri/      desktop shell
```

### Backend

| Piece | What it does |
| --- | --- |
| Neon Postgres | `profiles`, `packs`, `pack_cards`, `rooms`, `room_views`, `room_members`, `room_hands` (see `server/schema.sql`) |
| Neon Auth | Email and password accounts. The API proxies sign-in, so the desktop webview needs no third-party cookies. It keeps an opaque session and trades it for short-lived JWTs. |
| Neon Functions | `server/src/index.ts`: packs, rooms, game actions. Game state is authoritative on the server and uses the same engine as offline play. |
| Neon Realtime | Clients subscribe to their room's public view with live queries, and fall back to polling if the socket drops. |

Your hand is only returned to you. Other players' cards stay hidden until judging.

## Development

```bash
npm install
npm run tauri dev       # desktop app with hot reload
npm run dev             # or just the web build at http://localhost:1420
```

The client uses the hosted API by default. To point it somewhere else, set `VITE_API_URL`.

### Server

```bash
cd server
npm install
npm run build                           # bundles to server/dist/index.mjs
DEPLOY_TOKEN=... node deploy.mjs        # uploads to the Neon Function loader
node test/e2e.mjs                       # end-to-end test against the live API
```

Smarter bots need an OpenRouter key. Deploy the function with an `OPENROUTER_API_KEY` environment variable (`neon functions deploy ... --env OPENROUTER_API_KEY=...`), or put it in the database from the Neon console's SQL Editor (picked up within a minute, no redeploy):

```sql
INSERT INTO private.settings (name, value) VALUES ('OPENROUTER_API_KEY', 'sk-or-...')
ON CONFLICT (name) DO UPDATE SET value = EXCLUDED.value, updated_at = now();
```

Without it, bots play at random. `BOT_MODEL` can name a different model, but only free ones are accepted (`openrouter/free`, the default, or any `:free` model), and every request carries a $0 price cap. OpenRouter allows 50 free-model requests a day on an account that has never bought credits, or 1,000 a day once it has bought $10 of credits (free models never spend them). A game uses about three requests a round. When the quota runs out, the server stops asking until it resets, and bots play at random until then.

The Neon Function (`server/loader/index.mjs`) is a small loader that runs the latest uploaded bundle, which keeps deploys fast and under the function size limit.

## Building installers

The desktop game is the Godot app in `godot/`. Every push to `main` that touches `godot/` runs `.github/workflows/godot.yml`, which exports:

- Windows: `ReadTheRoom-<version>-windows-x86_64.exe`
- macOS: `ReadTheRoom-<version>-macos-universal.zip`
- Linux: `ReadTheRoom-<version>-linux-x86_64.AppImage`, plus the plain program `ReadTheRoom-<version>-linux.x86_64` for system installs (like the old app's .deb in `/usr/bin`, where an AppImage would need FUSE)

and publishes them as a GitHub release tagged `v<version>-stable`, where the version is `config/version` in `godot/project.godot`. The `-stable` suffix separates these from the old app's plain `vX.Y.Z` releases. There is no tag to push: bump the version to cut a release. A push without a bump rebuilds the current one.

The old desktop app (Tauri, `src-tauri/`) is retired. Its workflow, `.github/workflows/desktop.yml`, only runs when `src-tauri/` changes. Its last release, v0.7.5, moves players to the Godot app: on launch it downloads the newest `-stable` build for that computer, checks its signature and puts it where the old app is installed. Shortcuts keep working, and sign-in and settings come along (`src-tauri/src/migrate.rs`, `godot/core/tauri_import.gd`). If anything fails, the player can retry, download the new app by hand, or keep playing in the old one.

Release order for the move: publish the Godot `-stable` release first, then the v0.7.5 Tauri release. Old installs update to v0.7.5 through their usual updater, and v0.7.5 moves them across. Each Godot release also carries a copy of the newest Tauri `latest.json`, so installs still on an old version reach v0.7.5 later.

### Auto-updates

The Godot app checks GitHub for a newer `-stable` release when it starts and every few hours. With auto-update on, it downloads the build in the background, checks its SHA-256 against the release's `godot.json` and shows a "Restart now" card in the menus. It never restarts by itself. Bump `config/version` in `godot/project.godot` to ship an update.

Builds are signed with the key the old app's updater trusts, and the move from the old app checks that signature. One-time setup on your own machine:

```bash
npx tauri signer generate -w ~/.tauri/readtheroom.key
```

Then in the GitHub repo settings (Secrets and variables → Actions):

| Name | Kind | Value |
| --- | --- | --- |
| `TAURI_SIGNING_PRIVATE_KEY` | Secret | contents of `~/.tauri/readtheroom.key` |
| `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` | Secret | the password you chose |
| `TAURI_UPDATER_PUBKEY` | Variable | contents of `~/.tauri/readtheroom.key.pub` |

Keep the private key safe: if it is lost, existing installs can't verify future updates. Until these are set, builds work but don't include the updater. The release workflow writes `latest.json` (the file the app checks) to each release. The repo must be public for the app to reach it.

### Discord Rich Presence

Create an application at the Discord Developer Portal and add its Application ID as a `DISCORD_CLIENT_ID` repository variable. Builds then show what you're doing ("Online · Round 4", "In the lobby 3/8") on your Discord profile. Players can turn it off in Settings → System.

Artwork for Discord is in [`assets/discord/`](assets/discord):

| File | Use it for |
| --- | --- |
| `logo.png` (1024²) | App icon in the Developer Portal. Also the Rich Presence image |
| `cover-1024x576.png` / `cover-1920x1080.png` | Rich Presence cover image, store or social banner |
| `badge-*.png` (512²) | Small status badge on the logo: playing, judging, lobby, bots, winner |

The game loads the logo and badges from this repo, so they need no upload as Rich Presence art assets.

Linux builds need `libwebkit2gtk-4.1-dev`, `libappindicator3-dev`, `librsvg2-dev` and `patchelf`.

`.github/workflows/server.yml` redeploys the API whenever `server/` or `shared/` changes on `main`. It needs a `DEPLOY_TOKEN` repository secret.

## Card content

The bundled packs are original writing. Whoever publishes an imported or user-made pack is responsible for it, so only publish cards you have the right to share.

## Screenshots

| | |
|---|---|
| ![The judge picks the prompt](screenshots/57-judge-picks-prompt.jpg) | ![Reveal shows who played each card](screenshots/59-reveal-who-played.jpg) |
| The judge picks one of three prompts | The reveal names who played each card |
| ![Skyline card theme](screenshots/60-skyline-theme.jpg) | ![Look settings](screenshots/51-settings-look.jpg) |
| The Skyline card theme on the Midnight table | Settings → Look |
| ![Writing a custom card](screenshots/55-write-card.jpg) | ![Lobby with shared packs and custom cards](screenshots/56-lobby-custom-cards.jpg) |
| Writing a card with Card Points | Lobby packs and custom cards |
| ![Phone, landscape](screenshots/64-phone-game.jpg) | ![Profile photo](screenshots/53-profile-photo.jpg) |
| On a phone in the browser | Profile photo |

All screenshots are in [`screenshots/`](screenshots).

## Third-party code

Sound pack uploads are converted to MP3 in the browser with LAME, via
[`@breezystack/lamejs`](https://github.com/shijinyu/lamejs) (LGPL-3.0). It ships unmodified, as its own
file (`mp3.worker-*.js`), so it can be swapped for another build.
