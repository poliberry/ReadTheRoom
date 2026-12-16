# Godot client tools

## Automated run

`autotest.gd` starts a private game with three bots, plays a round and saves screenshots. It needs
the local test server (which accepts `x-test-user` headers in place of a sign-in):

```bash
RTR_API_URL=http://localhost:8801 \
RTR_TEST_USER=12121212-1212-4121-8121-000000000001 RTR_TEST_NAME="Test Player" \
RTR_AUTOTEST=res://tools/autotest.gd RTR_SHOTS=/tmp/rtr-shots \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --rendering-driver opengl3
```

The exit code is 0 when the round finished.

## Sync check

`sync_test.gd` checks that your own moves don't flicker back while the server confirms them, and
that polls bringing nothing new don't redraw. It goes through `slow_proxy.mjs`, which delays the
local test server so a poll answers in the middle of a move:

```bash
node godot/tools/slow_proxy.mjs &
RTR_API_URL=http://localhost:8802 \
RTR_TEST_USER=12121212-1212-4121-8121-000000000001 RTR_TEST_NAME="Test Player" \
RTR_AUTOTEST=res://tools/sync_test.gd \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot
```

## Live connection check

`live_test.gd` checks the push connection (`core/live_query.gd`): the room goes live, polling
stops, and a guest's moves still arrive. `mock_realtime.mjs` stands in for the Realtime proxy.
`FAULTS=drop,suberror` makes it drop connections and fail subscriptions.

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

`motion_test.gd` films the cards (dealt, picked, played) and checks every card comes to rest
exactly on its pose. `--fixed-fps 30` makes each frame 1/30 s of game time; `RTR_CALM=1` turns on
Reduce motion. No server is needed:

```bash
RTR_AUTOTEST=res://tools/motion_test.gd RTR_SHOTS=/tmp/rtr-motion \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30
```

`room3d_test.gd` stages the table for screenshots, also with no server: a round in play, a hand
card under the pointer, the judging row and the reveal. `RTR_TAG` prefixes the file names,
`RTR_THEME` picks a table theme, `RTR_QUALITY` a quality setting, `RTR_CALM=1` turns on Reduce motion:

```bash
RTR_AUTOTEST=res://tools/room3d_test.gd RTR_SHOTS=/tmp/rtr-room RTR_TAG=after \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30
```

`chaos_test.gd` stages Chaos, again with no server: a fake API stands behind `Room` and feeds it the
views and snapshots the server would send. It checks what each perk and ballot sends and the music
cues, and saves a screenshot of every Chaos moment (lobby control, draft, perk sheet, each event,
Hot Potato, Blackout, Sudden Death, the votes, stamps and chips). `RTR_CALM=1` and `RTR_QUALITY=low`
check Reduce motion and low quality; `RTR_ONLY=votes,reveal` runs just those scenes:

```bash
RTR_AUTOTEST=res://tools/chaos_test.gd RTR_SHOTS=/tmp/rtr-chaos \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30
```

The table's models and textures come from `tools/blender/make_table_props.py` (Blender as a
Python module) and `make_textures.py`; see `table/models/LICENSES.md`.

## The room

The card room round the table (`table/room_set.gd`) is modelled and light-baked by
`tools/blender/make_room.py`: run `make_textures.py` first, then `make_room.py` (a few minutes on
the CPU, mostly the Cycles bake; `ROOM_SAMPLES=8 ROOM_LIGHTMAP=1024` for a quick draft), then
`godot --headless --import --path godot`. The room is unshaded and lit only by the bake, so it
costs no lights.

`room_look_test.gd` shoots it: the menu backdrop at four points of its swing, a new game's opening
shot (start, middle, settled) and a Sudden Death round. `RTR_ONLY=backdrop` or `game` for one half,
`RTR_CAM="x,y,z;x,y,z"` for the backdrop from any camera. `room_bench.gd` times the backdrop and the
table in play (wall-clock, so no `--fixed-fps`):

```bash
RTR_API_URL=http://127.0.0.1:9 RTR_AUTOTEST=res://tools/room_look_test.gd RTR_SHOTS=/tmp/rtr-room \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30
RTR_API_URL=http://127.0.0.1:9 RTR_AUTOTEST=res://tools/room_bench.gd \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot
```

`card_text_test.gd` draws awkward card texts in every card font. `RTR_FONTS` picks fonts
(comma-separated) and `RTR_CARD_SCALE` zooms in.

## Seats, hover and double-click

`seats_test.gd` starts a full table (`RTR_BOTS` bots, default 7) and checks each other player has a
fan of cards at their seat, that hovering a hand card spreads its neighbours, and that
double-clicking a card plays it:

```bash
tools/run_local.sh res://tools/seats_test.gd /tmp/rtr-seats 300
```

## Walkthrough

`walkthrough.gd` visits every screen and modal, then plays a whole game against `RTR_BOTS` bots
(default 3, first to 2) with the keyboard. It saves screenshots, films moving frames to `film/`,
and checks every frame for cards that cut through the felt, the rail or each other (`WALK clash`
lines, with a `clip-*.png` of the first of each kind). `RTR_ONLY=screens` or `game` runs one half:

```bash
RTR_GODOT_ARGS="--fixed-fps 30" tools/run_local.sh res://tools/walkthrough.gd /tmp/rtr-walk 1500
```

## Bot arena

`arena_test.gd` opens the bot arena from the home screen and watches the bots play through a
whole game and into the next, with only this watcher ticking it. It checks there's nothing to
press, that the results offer only **Stop watching**, that B doesn't drop you out, and that
stopping lets go of the arena:

```bash
tools/run_local.sh res://tools/arena_test.gd /tmp/rtr-arena 400
```

## Controller

`pad_test.gd` plays a bots game with simulated controller buttons only, checking each step and
saving screenshots, then shows the help and settings with PlayStation prompts:

```bash
tools/run_local.sh res://tools/pad_test.gd /tmp/rtr-pad 420
```

## Fonts

`font_size_test.gd` sets every bundled card font and installed system font beside Archivo, flags any
that come out far taller or wider, and saves sheets of samples:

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
| `RTR_ONLY` | `walkthrough.gd`: `screens` or `game`; `chaos_test.gd`: scene names, comma-separated |
| `RTR_LIVE_RENEW_MS` | Renew live-query seals this often (default 40000; tests use less) |

`ui_look_test.gd` stages the menus for screenshots, also with no server: the sign-in screen, home
(a made-up signed-in player), each settings tab, the dialogs, the menu pages, the loading screen and
the bare menu backdrop. `RTR_TAG`, `RTR_THEME`, `RTR_QUALITY` and `RTR_CALM` work as above;
`RTR_ONLY` takes a comma list of `auth`, `home`, `settings`, `dialogs`, `pages`, `backdrop`.
The style it should show is described in `ui/STYLE.md`.

`hud_look_test.gd` does the same for the table: a lobby, a Classic round (to play, picked, played),
judging, the reveal (also with the button hints showing), results, Room Temperature and a Bot Arena
table. `RTR_ONLY` takes `lobby`, `round`, `judging`, `reveal`, `results`, `temperature`, `arena`.
`RTR_MODES=<dir>` also saves the home screen's mode pictures (`classic`, `bots`, `arena`,
`temperature`, 960x600 webp); point it at `godot/ui/modes` and re-import to replace them.

```bash
RTR_API_URL=http://127.0.0.1:9 RTR_AUTOTEST=res://tools/ui_look_test.gd RTR_SHOTS=/tmp/rtr-ui RTR_TAG=after \
xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30
```
