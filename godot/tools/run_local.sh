#!/bin/bash
# Runs the Godot client against the local test server. $1 = script to drive it (res://tools/...)
cd "${GODOT_DIR:-$(dirname "$(readlink -f "$0")")/..}" && timeout 120 godot --headless --import --path . >/dev/null 2>&1
export RTR_API_URL=http://localhost:8801 RTR_TEST_USER=12121212-1212-4121-8121-$(printf "%012d" $(( $(date +%s) % 1000000000000 ))) RTR_TEST_NAME="Test Player"
export RTR_AUTOTEST=$1 RTR_SHOTS=${2:-${RTR_SHOTS_DIR:-/tmp/rtr-shots}}
timeout ${3:-240} xvfb-run -a -s "-screen 0 1280x800x24" godot --path . --rendering-driver opengl3 2>&1 | grep -vE "^\s*$|ALSA|audio_driver_alsa|All audio drivers|audio_server.cpp|V-Sync|gl_manager_x11|init_output_device|Condition \"status < 0\""
