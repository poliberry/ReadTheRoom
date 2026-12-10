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

## Environment variables

| Variable | Use |
| --- | --- |
| `RTR_API_URL` | Game server to talk to (default: the live server) |
| `RTR_TEST_USER`, `RTR_TEST_NAME` | Local test server only: sign in as this user id |
| `RTR_AUTOTEST` | A script to run after start-up (`res://tools/autotest.gd`) |
| `RTR_SHOTS` | Where `autotest.gd` saves its screenshots |
