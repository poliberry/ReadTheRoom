Read The Room score
===================

Layered stems for the TV client, synthesized in LMMS by a Python generator.
Everything comes from LMMS's own oscillators and Kicker; no samples or soundfonts (see LICENSES.md).

Regenerate (needs lmms 1.2.2, ffmpeg with libvorbis, numpy):

    python3 build_score.py              all stems -> ../../audio/music/score/*.ogg
    python3 build_score.py layer_bass   one stem
    python3 build_score.py --mmp-only   only rewrite mmp/*.mmp
    python3 verify_score.py             loop length, seam, level and tail checks

LMMS runs headless as root here (the script sets QT_QPA_PLATFORM=offscreen and passes --allowroot).
Output is deterministic. layer_blackout has no .mmp: it is the bass, keys, pad and soft drums low-passed at 380 Hz.

Layers (90 BPM, D minor, 8 bars = 940800 samples = 21.333 s at 44.1 kHz). They start together and stay in step.
Loops are folded so release tails wrap onto the start; the seam is continuous.

stem                       game moment
-------------------------  ----------------------------------------------------------
layer_pad                  calm bed: lobby, judge choosing a prompt; stays under everything
layer_keys                 calm and up: Rhodes-style comping
layer_bass                 calm and up: funk bass
layer_drums_soft           calm: sidestick, soft kick, shaker (swap for drums_full when building)
layer_drums_full           building: cards being played, piles landing, timer under 10 s, match point
layer_percussion           building: shaker, clav, congas; add on top of drums_full as piles land
layer_lead                 building and round results: muted-trumpet style melody
layer_tension              tense: judging (tremolo strings, sub drone, heartbeat toms)
layer_tick                 hot-potato: ticking, doubles up in bars 4 and 8
layer_drumroll             vote suspense: snare roll that swells and falls over the loop
layer_blackout             blackout: muffled mix; fade it in while fading the other layers out
loop_sudden_death          sudden death: own loop, 120 BPM (16.0 s)
loop_pause                 pause menu: own loop, 80 BPM (24.0 s)
loop_results               results screen: own loop, 100 BPM, F major (19.2 s)
sting_event                one-shot: Chaos event card flips (2.6 s)
sting_triumph_round        one-shot: round win (3.2 s)
sting_triumph_game         one-shot: game win (7.5 s)
sting_steal                one-shot: steal (2.0 s)
sting_bankrupt             one-shot: bankrupt (3.0 s)
sting_match_point          one-shot: match point reached; the building layers stay up after it (4.0 s)

Levels: loops are balanced to about -26 dBFS RMS (drums, percussion and ticks a few dB lower), peaks stay under -3 dBFS.
Stings peak at -3 dBFS. Play the stack about 6 dB down so it sits with the chill, pop and edm loops.
