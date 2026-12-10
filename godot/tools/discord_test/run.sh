#!/bin/bash
# Tests core/discord.gd against a fake Discord (fake_discord.py) and the local test server.
#   tools/discord_test/run.sh full    the whole check, through tools/run_local.sh (about 3 minutes)
#   tools/discord_test/run.sh quick   headless: Windows-style sync reads, a discord-<id>:// launch
#                                     argument, a join and a Discord restart
# Needs the local test server on :8801 (RTR_API_URL to change it). Exit code 0 when every check passed.
set -u
HERE=$(dirname "$(readlink -f "$0")")
GODOT_DIR=$(readlink -f "$HERE/../..")
MODE=${1:-full}
API=${RTR_API_URL:-http://localhost:8801}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/rtr-discord.XXXXXX")
ID=123456789012345678

export XDG_RUNTIME_DIR=$TMP/run RTR_DISCORD_CLIENT_ID=$ID
mkdir -p "$XDG_RUNTIME_DIR" && chmod 700 "$XDG_RUNTIME_DIR"
# the launch link: written under a temporary XDG_DATA_HOME, for a pretend AppImage
export RTR_DISCORD_REGISTER=1 XDG_DATA_HOME=$TMP/data APPIMAGE="$TMP/Read The Room \$1.AppImage"

python3 "$HERE/fake_discord.py" "$XDG_RUNTIME_DIR" >"$TMP/fake-discord.out" 2>&1 &
FAKE=$!
for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/fake-discord.ctl" ] && break; sleep 0.1; done

# a friend's room to join (a second test user)
FRIEND=12121212-1212-4121-8121-99$(date +%s%N | tail -c 11)
ROOM=$(curl -s -X POST "$API/rooms" -H "x-test-user: $FRIEND" -H "x-test-name: Friend" -H "content-type: application/json" -d '{"isPublic":false}')
export RTR_JOIN_CODE=$(printf '%s' "$ROOM" | python3 -c 'import json,sys; print(json.load(sys.stdin)["room"]["code"])')
ROOM_ID=$(printf '%s' "$ROOM" | python3 -c 'import json,sys; print(json.load(sys.stdin)["room"]["id"])')
echo "friend's room: $RTR_JOIN_CODE"

OUT=$TMP/godot.out
if [ "$MODE" = quick ]; then
	cd "$GODOT_DIR" && timeout 120 godot --headless --import --path . >/dev/null 2>&1
	RTR_API_URL=$API RTR_TEST_USER=12121212-1212-4121-8121-$(printf "%012d" $(( $(date +%s) % 1000000000000 ))) RTR_TEST_NAME="Test Player" \
	RTR_AUTOTEST=res://tools/discord_test/discord_driver.gd RTR_DISCORD_TEST_MODE=quick RTR_DISCORD_SYNC_READS=1 RTR_EXPECT_LAUNCH=1 \
		timeout 120 godot --headless --path "$GODOT_DIR" "discord-$ID://" 2>&1 | grep -vE "^\s*$|ALSA|audio" | tee "$OUT"
else
	RTR_SHOTS_DIR=$TMP/shots "$GODOT_DIR/tools/run_local.sh" res://tools/discord_test/discord_driver.gd "$TMP/shots" 420 | tee "$OUT"
fi

fail=0
grep -q "DISCORD_TEST done, failures=0" "$OUT" || { echo "CHECK FAIL: the driver reported failures (or didn't finish)"; fail=1; }
# on the way out: clear the presence, then close
python3 - "$XDG_RUNTIME_DIR/fake-discord.log" <<'EOF' || fail=1
import json, sys
frames = [json.loads(l) for l in open(sys.argv[1]) if '"op"' in l]
tail = frames[-2:]
ok = len(tail) == 2 and tail[0]["data"].get("cmd") == "SET_ACTIVITY" and tail[0]["data"]["args"]["activity"] is None and tail[1]["op"] == 2
print("CHECK", "PASS" if ok else "FAIL", "clears the presence and closes on exit:", json.dumps(tail))
sets = [f for f in frames if f["op"] == 1 and f["data"].get("cmd") == "SET_ACTIVITY"]
print("CHECK info: %d frames, %d SET_ACTIVITY" % (len(frames), len(sets)))
sys.exit(0 if ok else 1)
EOF
DESKTOP=$XDG_DATA_HOME/applications/discord-$ID.desktop
if grep -qF "Exec=\"$TMP/Read The Room \\\$1.AppImage\" %u" "$DESKTOP" 2>/dev/null && grep -q "MimeType=x-scheme-handler/discord-$ID;" "$DESKTOP"; then
	echo "CHECK PASS launch link registered: $DESKTOP"
else
	echo "CHECK FAIL launch link: $(cat "$DESKTOP" 2>&1)"; fail=1
fi

curl -s -X POST "$API/rooms/$ROOM_ID/leave" -H "x-test-user: $FRIEND" >/dev/null
printf 'quit\n' | python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(b"quit\n"); s.recv(100)' "$XDG_RUNTIME_DIR/fake-discord.ctl" 2>/dev/null
sleep 0.3; kill $FAKE 2>/dev/null
echo "fake Discord's log: $XDG_RUNTIME_DIR/fake-discord.log"
[ $fail = 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"
exit $fail
