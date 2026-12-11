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

## Environment variables

| Variable | Use |
| --- | --- |
| `RTR_API_URL` | Game server to talk to (default: the live server) |
| `RTR_TEST_USER`, `RTR_TEST_NAME` | Local test server only: sign in as this user id |
| `RTR_AUTOTEST` | A script to run after start-up (`res://tools/autotest.gd`) |
| `RTR_SHOTS` | Where `autotest.gd` saves its screenshots |
| `RTR_LIVE_RENEW_MS` | Renew live-query seals this often (default 40000; tests use less) |
