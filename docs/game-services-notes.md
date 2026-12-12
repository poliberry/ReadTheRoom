# Read The Room's server today (notes for Wildmouth game services)

How the Read The Room server works now, written for planning its move to Wildmouth game services
(api.wildmouth.games, with phones joining at play.wildmouth.games). This is a write-up only:
nothing here has been moved, switched off or changed.

The code is in this repository:

- `server/src/`: the API (TypeScript, Hono).
- `shared/`: the game rules, used by the server and the clients alike.
  - `engine.ts`: classic mode.
  - `temperature.ts`: Room Temperature.
  - `bots.ts`: bot behaviour.
  - `types.ts`: state shapes.
- `server/schema.sql`: the database.

## At a glance

| Part | What it is today |
|---|---|
| API | One Node 24 app (Hono) running as a Neon Function, US East 2 (Ohio): `https://br-dry-rain-be5eamp4-api.compute.c-9.us-east-2.aws.neon.tech` |
| Database | Neon Postgres 18, the same Neon project |
| Live updates | Neon Realtime (live SQL queries pushed over a WebSocket), with HTTP polling as a fallback |
| Accounts | Neon Auth (managed Better Auth): email and password, shown to players as "Wildmouth Account" |
| Files | Profile photos in Postgres (`bytea`); sound pack audio in Neon Object Storage (S3-compatible bucket `sounds`) |
| Third parties | OpenRouter (the "smarter bots" model), Freesound (the soundboard) |
| Clients | Web app (React and three.js, on GitHub Pages at `poliberry.github.io/ReadTheRoom`) and desktop app (Godot 4, released on GitHub Releases with its own updater) |
| Offline play | Games against bots run entirely in the client; they only call the server for the optional smarter-bots model and for Card Points |

## Rooms and room codes

- **The room state.** A room is one row in `rooms`. Its `state` column (jsonb) holds the whole
  game, including secrets: decks, every hand, Room Temperature predictions and bots' timers.
  `version` goes up on every change. The rules live in `shared/`, so the server never has its own
  copy of how the game plays.
- **Projections.** Each change also writes two copies (`persist()` in `server/src/rooms.ts`, done
  in one statement):
  - `room_views`: the public view that every player and audience member may see;
  - `room_hands`: one row per human player, holding their own hand and the cards they played.
- **Room codes.** 5 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (no I, O, 0 or 1), so about
  33.5 million codes.
  - They are made at random and kept unique by a `UNIQUE` constraint on `rooms.code`, with up to
    8 tries.
  - Codes are matched case-insensitively and are only unique within Read The Room.
- **Kinds of room.**
  - Private room: shared by its code or a link.
  - Public room: listed by `GET /rooms` and used by quick match.
  - The bot arena: a bots-only room that anyone can watch, hosted by the all-zero UUID.
  - The mode (classic or Room Temperature) is fixed when the room is made, in
    `state.settings.mode`.
  - Quick match only joins a public lobby of the mode you asked for, updated in the last
    10 minutes; otherwise it opens a new one.
- **One room at a time.** Membership is `room_members (room_id, user_id, last_seen)`. Creating or
  joining a room leaves any other room you are in.
- **Presence.** Every request bumps the caller's `last_seen`; anyone silent for 45 seconds is
  shown as disconnected.
- **Clean-up.** Rooms are deleted 6 hours after their last change. This runs on about 1 in 20
  `POST /rooms` calls; there is no scheduled job. The hall of fame keeps winning rounds after
  their room is gone.
- **Concurrency.** Every change runs in a transaction that does `SELECT … FOR UPDATE` on the room
  row. Changes to one room happen one at a time, and the database is the only lock.

## Time, bots and timers

There are no timers running on the server.

- **Client-driven ticks.** The public view carries `nextTimerAt`, the moment the next deadline or
  bot move is due. Clients check every 400 ms. When it's due, or after 15 seconds of quiet as a
  heartbeat, a client calls `POST /rooms/:id/tick`, which moves the game on.
- **Server time.** Clients line their clocks up with the server from the HTTP `Date` header.
- **The arena.** It has no human players, so the people watching it tick it
  (`POST /watch/:id/tick`). After a game ends it starts the next one 20 seconds later. Ticks for
  ordinary rooms from the audience do nothing.
- **Smarter bots.** When bots need the model, the server claims the work inside the transaction,
  replies to the client, then asks OpenRouter in the background (Neon's `waitUntil`). The answer
  is applied as a separate change to the room.
  - If the model is off or fails, bots fall back to the built-in rules in `shared/bots.ts`.

## Messages between clients and server

Everything is JSON over HTTPS. There is no game socket of our own; live updates come from Neon
Realtime (next section).

- **Signed-in calls** send `Authorization: Bearer <jwt>`.
- **Audience calls** send `x-audience: <id>.<token>`.
- **CORS** is `*`, since auth uses bearer tokens and no cookies.
- **Timing.** Every response has a `Server-Timing` header.
- **Errors** are `{ "error": "<message for the player>" }` with a matching HTTP status.

Endpoints:

- Meta:
  - `GET /`: health check.
  - `GET /config`: the realtime address, and whether realtime, the soundboard and uploads are
    switched on.
- Accounts (see the next section):
  - `POST /auth/sign-up`, `/auth/sign-in`, `/auth/token`, `/auth/sign-out`.
- Profile:
  - `GET /me` returns the profile, stats and your current room id.
  - `PUT /me` sets the name and avatar.
  - `POST /me/card-points` adds what offline games won or spent. It is capped at −100 to +40 per
    call.
  - `PUT /me/photo` and `DELETE /me/photo` set or remove the photo (96 KB at most).
  - `GET /photos/:userId?v=<version>` serves the photo, cached forever.
- Rooms:
  - `GET /rooms` lists public rooms.
  - `POST /rooms` creates a room.
  - `POST /rooms/join` joins by `{ code }` or `{ roomId }`.
  - `POST /rooms/quick` is quick match `{ mode }`.
  - `GET /rooms/:id` returns a snapshot.
  - `POST /rooms/:id/live` returns a sealed live query (next section).
- Room actions: `POST /rooms/:id/<action>`.
  - Lobby and admin: `start`, `settings`, `bot`, `kick`, `leave`, `end` (host ends the game
    early), `rematch`.
  - Classic play: `submit`, `judge`, `prompt` (judge picks 1 of 3 prompts), `write` (a custom
    card), `share` and `unshare` (a private pack).
  - Room Temperature: `pitch`, `predict`, `tap`.
  - Table extras: `react`, `favourite`, `say` (chat), `emote`, `effect`, `sound`, `music`, `buy`
    (Card Point purchases), `report`.
  - `tick`, described above.
  - Every action answers with the caller's new snapshot: `{ room, view, hand, submitted, temp? }`.
- Audience (no account needed):
  - `POST /watch` takes `{ code }` and returns `{ roomId, audienceId, token }` plus the view.
  - `GET /watch/:id` returns the view.
  - `POST /watch/:id/vote` is a crowd vote (classic).
  - `POST /watch/:id/tap` is a crowd reaction (Room Temperature).
  - `POST /watch/:id/tick` keeps the arena going.
  - `POST /watch/:id/live` returns the audience's sealed live query.
  - `POST /arena` returns the bot arena's code.
- Content:
  - `GET/POST/PUT/DELETE /packs…`: card packs (official packs, plus up to 50 of your own, public or
    private).
  - `POST /packs/:id/report`.
  - `GET /hall` (week, all, me or room) and `POST /hall/:id/report`.
  - `/sound-packs…`: music and soundboard packs, including signed upload links.
  - `GET /sounds?q=`: a Freesound search.
- Bots for offline games: `POST /bots/think`. It is public, so it is limited per IP and per
  instance.

## Live updates (Neon Realtime)

- **Sealing.** `POST /rooms/:id/live` returns a query sealed with `NEON_REALTIME_SECRET`. It
  selects the room's view joined to the caller's membership and hand, so only members can
  subscribe, and only to their own hand.
- **Subscribing.** The client subscribes over a WebSocket at `NEON_REALTIME_URL` (handed out by
  `GET /config`) and gets a new row each time the room's `room_views` or `room_hands` rows change.
  - Clients renew the seal from time to time.
  - Clients drop updates older than the `version` they already have.
- **The audience** gets the same thing from `POST /watch/:id/live`. That query only returns rows
  while their `room_audience` row exists.
- **Fallback.** If the live connection is down, clients poll `GET /rooms/:id` every 2 seconds.
- **Private picks.** Room Temperature's secret picks come only in snapshots, not in the live feed.
- **Database rules.** Tables used this way need a primary key and must not have row-level security
  turned on.

## Accounts and sign-in (Wildmouth Account)

- **Provider.** Accounts are Neon Auth (managed Better Auth) users signed in with email and
  password. Since 0.9.1 the sign-in screens on web and desktop say "Wildmouth Account" and that
  one account works for every Wildmouth game. Only the wording changed; the accounts are still
  Neon Auth's.
- **Sign-in goes through the API.** The client never talks to Neon Auth directly
  (`server/src/auth.ts`), because the desktop app couldn't hold Neon Auth's third-party cookie.
  1. Sign-in posts to `/auth/sign-in` (or `/auth/sign-up`).
  2. The API signs in with Neon Auth and returns the opaque session token, a JWT and the user.
  3. The client keeps the session token (`rtr.session` in local storage on web, saved in the
     user data folder on desktop).
  4. Before the 15-minute JWT runs out, the client swaps the session token for a new JWT at
     `/auth/token`.
- **Checking the JWT.** The API checks each JWT against Neon Auth's JWKS, with issuer and audience
  both the Neon Auth origin. The `sub` claim is the user id (a UUID).
- **Settings involved.** `NEON_AUTH_BASE_URL`, optionally `NEON_AUTH_JWKS_URL`, and
  `AUTH_PROXY_ORIGIN`, which must be a trusted domain in Neon Auth.
- **Profiles.** The game's own profile lives in `profiles`, keyed by that UUID. It holds:
  - display name, avatar and photo version;
  - Card Points;
  - stats (games played and won, rounds won, favourites, crowd wins, cards written, purchases,
    play time);
  - achievements, which are worked out from the stats in `shared/achievements.ts`.
- **Where the user UUID appears:** `profiles`, `profile_photos`, `room_members`, `room_hands`,
  `rooms.host_id`, `packs.owner_id`, `sound_packs.owner_id`, `hall_of_fame.winner_id` and
  `reports.reporter`, as well as player ids inside `rooms.state`.
- **Guests.** They can play offline against bots without an account. Their name and Card Points
  stay on the device.

## Audience mode

- **No account or seat.** Anyone with the room code watches from a browser, usually a phone.
- **Links.** Players share `https://poliberry.github.io/ReadTheRoom/?watch=CODE`. A watcher with
  the desktop app can open the same view there.
- **Joining.** `POST /watch` makes a `room_audience` row with a random token, stores only its
  SHA-256 hash, and returns `<audienceId>.<token>`. The watcher sends that in `x-audience` from
  then on.
- **Limits.** Joining (`POST /watch`) and opening the arena (`POST /arena`) share a limit of 30
  calls per IP per 10 minutes, held in memory on each instance.
- **What the audience can do.**
  - Classic: vote for their favourite answer. Crowd votes add to the hall of fame and the "crowd
    wins" stat, and are never the judge's pick.
  - Room Temperature: tap a reaction during the Read. Taps are shown as the crowd and never
    scored.
- **Counting.** The number watching, counting those seen in the last 60 seconds, is shown to the
  table.
- **What they see.** Exactly the public view (`room_views`), so no hands or secrets.

## Database

The database is Neon Postgres 18 (database `neondb`). `server/schema.sql` can safely be run more
than once and is applied by hand (the comment in its header saying the server runs it on cold
start is out of date). The server does insert or refresh the four official packs (base, office,
afterdark, hangover) from `shared/packs/*.json` on cold start.

| Table | Holds |
|---|---|
| `profiles`, `profile_photos` | Player profiles, stats and Card Points; photos as `bytea` |
| `packs`, `pack_cards` | Official and player-made card packs |
| `rooms` | Full game state (jsonb), code, host, public flag, status, counts |
| `room_views`, `room_hands` | Public view and per-player hands (what live queries read) |
| `room_members`, `room_audience` | Who is in a room, and who is watching it (token hashes) |
| `hall_of_fame` | Winning rounds, kept after rooms are deleted |
| `reports` | Reports of cards, packs, hall entries and sound packs. Three different reporters hide a pack or hall entry |
| `sound_packs`, `sound_files` | Music and soundboard packs; the audio itself is in object storage |
| `private.settings` | Server-only settings that can be set without a redeploy (the OpenRouter key, bot model, storage keys). No other role can read them |
| `server_bundles` | Uploaded server builds (see hosting) |

## Hosting and deploys

- **The loader.** A tiny loader (`server/loader/index.mjs`) is what's deployed on Neon. It keeps
  the real server bundle in the `server_bundles` table and loads it at runtime, checking for a new
  one every 20 seconds.
- **Deploying.**
  1. On a push to `main` that touches `server/` or `shared/`, the "Deploy API" workflow
     (`.github/workflows/server.yml`) type-checks the server.
  2. It bundles the server with esbuild (`server/build.mjs`).
  3. It posts the bundle to `/__deploy` on the API with the `DEPLOY_TOKEN` secret
     (`server/deploy.mjs`).
- **Settings (names only).**
  - Database: `DATABASE_URL`, `NEON_DATABASE_NAME`.
  - Live updates: `NEON_REALTIME_URL`, `NEON_REALTIME_SECRET`.
  - Accounts: `NEON_AUTH_BASE_URL`, `NEON_AUTH_JWKS_URL`, `AUTH_PROXY_ORIGIN`.
  - Bots: `OPENROUTER_API_KEY`, `OPENROUTER_API_BASE`, `BOT_MODEL`, `BOT_DAILY_PAID_CALLS`.
  - Soundboard: `FREESOUND_API_KEY`, `FREESOUND_API_BASE`, `FREESOUND_PREVIEW_HOSTS`.
  - Sound storage: `STORAGE_ACCESS_KEY_ID`, `STORAGE_SECRET_ACCESS_KEY`, `SOUNDS_S3_ENDPOINT`,
    `SOUNDS_S3_REGION`, `SOUNDS_BUCKET`.
  - Some of these can come from `private.settings` instead.
- **Web.** The web app is built by the "Web build (Pages)" workflow with `VITE_API_URL` and
  published to GitHub Pages.
- **Desktop.** Desktop builds come from the "Godot desktop builds" workflow. Raising the version
  in `godot/` publishes `vX-stable` on GitHub Releases, and the in-game updater reads the
  releases list from the GitHub API.
- **Tests.** Pushes to `main` and pull requests run them: vitest for the shared rules and server,
  plus type checks.

## What would make a move to a shared server hard

1. **The API address is built into released clients.**
   - Desktop (`godot/core/api.gd`, `DEFAULT_URL`) and web (`src/lib/api.ts`) both default to the
     Neon Function URL.
   - The web app can be repointed with a rebuild. Installed desktop copies keep calling the old
     address until they update.
   - So the old URL needs to keep answering, or forward to api.wildmouth.games, for a while after
     the switch. The updater helps, but only for people who open the game.
2. **Account identity.**
   - Every table and every saved room uses Neon Auth's user UUIDs.
   - Clients hold Neon Auth session tokens, and the API checks Neon Auth's JWTs.
   - If Wildmouth game services uses a different account system, either it keeps the same UUIDs
     for the same people, or every user id needs mapping across the tables listed under Accounts.
     Players would also need to sign in again unless the sessions carry over.
3. **Live updates depend on Neon Realtime.** Sealed live SQL queries are specific to Neon. A
   shared server either keeps Neon Realtime pointed at this data or replaces it with its own push
   channel (for example a WebSocket per room). Both clients have a Neon Realtime client built in
   (web: `@neon/realtime/client`; desktop: `godot/core/live_query.gd`). Polling already works
   without it, as a fallback.
4. **Clients drive the clock.** Bots, deadlines and the arena only move when a client calls
   `tick`. A shared server with its own timers would be better, but old clients will keep
   ticking, so ticks must stay harmless (they already do nothing if nothing is due).
5. **Room codes are only unique within this game.** If play.wildmouth.games has one code box for
   every game, codes need a shared namespace or a game prefix, and lookups by code need to know
   the game. Today's 5-character codes would clash with other games' codes.
6. **The audience is on the web app's address.** `?watch=CODE` links go to the GitHub Pages web
   app. Moving the audience to play.wildmouth.games means:
   - building the phone screen there;
   - changing the links in both clients;
   - keeping old `?watch=` links working, or at least explaining them.
7. **State lives in the database, one row per room, locked per change.** This moves easily as a
   design, but it is per-room jsonb, not a shared schema. The data would move (or stay) as a
   whole, and `shared/engine.ts` and `shared/temperature.ts` must run on the new server
   unchanged. They are plain TypeScript with no Neon dependencies.
8. **Some things live in memory on each instance.** These are the rate limits (`/bots/think`,
   `/watch`, `/arena`), the daily cap on paid bot calls, and the arena tick throttle. With several
   instances behind one shared server they would no longer be global.
9. **Storage and secrets are on Neon.**
   - Sound audio is in a public Neon Object Storage bucket. File URLs are built from the stored
     object keys when read, so moving storage means copying the objects and changing one base
     URL.
   - Profile photos are in Postgres.
   - Some keys are in `private.settings`, not in the environment.
10. **Deploying through the loader** (bundle in the database, `/__deploy` with `DEPLOY_TOKEN`)
    is particular to this setup. It would be replaced by whatever deploys the shared server.
11. **Region.** Everything is in AWS US East 2 (Ohio), which matches the planned US region.
