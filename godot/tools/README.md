# Godot client tools

## Automated run

`autotest.gd` signs in, starts a private game with three bots, plays a round and saves
screenshots. It needs the local test server (it accepts `x-test-user` headers in place of a
real sign-in):

```bash
RTR_API_URL=http://localhost:8801 \
RTR_TEST_USER=12121212-1212-4121-8121-000000000001 RTR_TEST_NAME="Test Player" \
RTR_AUTOTEST=res://tools/autotest.gd RTR_SHOTS=/tmp/rtr-shots \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --rendering-driver opengl3
```

The exit code is 0 when the round finished.

## Sync check

`sync_test.gd` checks that your own moves (playing a card, the judge picking a prompt) don't
flicker back while the server confirms them, and that polls bringing nothing new don't redraw.
It goes through `slow_proxy.mjs`, which delays the local test server so a poll answers in the
middle of a move:

```bash
node godot/tools/slow_proxy.mjs &
RTR_API_URL=http://localhost:8802 \
RTR_TEST_USER=12121212-1212-4121-8121-000000000001 RTR_TEST_NAME="Test Player" \
RTR_AUTOTEST=res://tools/sync_test.gd \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot
```

## Live connection check

`live_test.gd` checks the push connection (`core/live_query.gd`, Neon Realtime): the room goes
live, polling stops, and a guest's moves still arrive. `mock_realtime.mjs` stands in for the
Realtime proxy: it opens the real seals the server issues, runs their query on the local
Postgres and sends changes as protocol v3 frames, checking every frame either way against the
official schema. `FAULTS=drop,suberror` makes it drop connections and fail subscriptions.

```bash
node godot/tools/mock_realtime.mjs &
# a local test server with NEON_REALTIME_URL=http://localhost:8810 and
# NEON_REALTIME_SECRET=nrt_live_1AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA (the mock's test key)
RTR_API_URL=<that server> RTR_LIVE_RENEW_MS=8000 \
RTR_TEST_USER=12121212-1212-4121-8121-000000000001 RTR_TEST_NAME="Host" \
RTR_AUTOTEST=res://tools/live_test.gd \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot
```

## Card motion and card text

`motion_test.gd` films the cards (a hand dealt from the deck, a card picked, then played) and
checks that every card comes to rest exactly on its pose. `--fixed-fps 30` makes each frame 1/30 s
of game time however slowly the machine draws; `RTR_CALM=1` turns on Reduce motion. No server is
needed:

```bash
RTR_AUTOTEST=res://tools/motion_test.gd RTR_SHOTS=/tmp/rtr-motion \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30
```

`card_text_test.gd` draws awkward card texts (question marks, long words, accents) in every card
font, to check the words on the cards. `RTR_FONTS` picks fonts (comma-separated) and
`RTR_CARD_SCALE` zooms in.

## Seats, hover and double-click

`seats_test.gd` starts a full table (`RTR_BOTS` bots, default 7) and checks that every other
player has a fan of cards at their seat, that hovering a hand card spreads its neighbours, and that
double-clicking a card plays it onto the table, face down like everyone else's, after others have played:

```bash
tools/run_local.sh res://tools/seats_test.gd /tmp/rtr-seats 300
```

## Walkthrough

`walkthrough.gd` visits every screen and modal (home, create and join, each settings tab, help,
profile, hall of fame, the rooms, packs and sound packs pages), then plays a whole game against
`RTR_BOTS` bots (default 3, first to 2) with the keyboard. It saves a screenshot of each screen and
phase, films moving frames to `film/`, and checks every frame for cards that cut through the felt,
the rail or each other, printing `WALK clash` lines and saving a `clip-*.png` of the first of each
kind. `RTR_ONLY=screens` or `RTR_ONLY=game` runs just one half:

```bash
RTR_GODOT_ARGS="--fixed-fps 30" tools/run_local.sh res://tools/walkthrough.gd /tmp/rtr-walk 1500
```

## Bot arena

`arena_test.gd` opens the bot arena from the home screen's **Bot arena** tile and watches the
bots play at the game table through a whole game and into the next, with only this watcher ticking
it. It checks there's nothing to press (no hand, no big button, no live reaction buttons, a
read-only chat and nothing else in the action bar), that the results offer only **Stop watching**,
that B doesn't drop you out, and that stopping lets go of the arena and brings the menus' backdrop
back:

```bash
tools/run_local.sh res://tools/arena_test.gd /tmp/rtr-arena 400
```

## Controller

`pad_test.gd` plays a bots game with simulated controller buttons only (`Input.parse_input_event`):
the card cursor and button hints, picking with A and playing with Y, clearing with B, the judge's
choice and crown, the emoji picker on LB, favourites on X, pausing with Menu, the action bar on
View, chat on RB, and the results taking the focus at game over. It checks each step and saves
screenshots, then shows the help and settings with PlayStation prompts:

```bash
tools/run_local.sh res://tools/pad_test.gd /tmp/rtr-pad 420
```

## Fonts

`font_size_test.gd` sets every bundled card font and the installed system fonts it finds in a label
beside Archivo, and flags any that come out far taller or wider (a font drawing at twice the size),
saving sheets of samples:

```bash
tools/run_local.sh res://tools/font_size_test.gd /tmp/rtr-fonts 300
```

## Environment variables

| Variable | Use |
| --- | --- |
| `RTR_API_URL` | Game server to talk to (default: the live server) |
| `RTR_TEST_USER`, `RTR_TEST_NAME` | Local test server only: sign in as this user id |
| `RTR_AUTOTEST` | A script to run after start-up (`res://tools/autotest.gd`) |
| `RTR_SHOTS` | Where `autotest.gd` saves its screenshots |
| `RTR_CALM` | `motion_test.gd`: `1` turns on Reduce motion |
| `RTR_BOTS` | `seats_test.gd`, `walkthrough.gd`: how many bots to seat (default 7, 3) |
| `RTR_ONLY` | `walkthrough.gd`: `screens` or `game` |
| `RTR_LIVE_RENEW_MS` | Renew live-query seals this often (default 40000; tests use less) |
