Read The Room score
===================

Layered stems for the TV client: neon-club music (house, EDM, synthwave bass, trap hats and 808s for the tense parts).
The sound comes from LMMS's own oscillators plus numpy synthesis for the parts LMMS is awkward at (kicks, risers, impacts,
808s); no samples or soundfonts (see LICENSES.md). Everything is original; it imitates a genre feel, not any song.

Regenerate (needs lmms 1.2.2, ffmpeg with libvorbis, numpy):

    python3 build_score.py              all stems -> ../../audio/music/score/*.ogg   (about a minute)
    python3 build_score.py layer_bass   one stem
    python3 build_score.py --mmp-only   only rewrite mmp/*.mmp
    python3 verify_score.py             loop length, seam, level and tail checks

LMMS runs headless as root here (the script sets QT_QPA_PLATFORM=offscreen and passes --allowroot).
Output is deterministic. Files: score_parts.py (notes and numpy extras), lmmsgen.py (LMMS project writer and synth presets),
fx.py (numpy synths), build_score.py (render, fold, reverb, pump, level, encode).

How a stem is built: each track group (melodic "m", drums "d", numpy extras "x") is rendered on its own, folded to the loop
length, reverbed, and the melodic group gets a kick-synced side-chain pump (gain dip on every beat) before the groups are
summed and levelled. Kicks are numpy (LMMS's Kicker sweeps its pitch too slowly), so the .mmp of a drum stem has no kick track.
layer_blackout has no .mmp: it is the bass, keys, pad and soft drums low-passed at 380 Hz (the club heard through a wall).

Layers: 128 BPM, F minor, 12 bars = 992250 samples = 22.5 s at 44.1 kHz. They start together and stay in step.
Progression: Fm Db Ab Eb | Fm Db Ab C7 | Bbm Fm Db C7. Loops are folded so release tails wrap onto the start; the seam is continuous.

stem                       game moment
-------------------------  ----------------------------------------------------------
layer_pad                  calm bed: lobby, judge choosing a prompt. Detuned supersaw pad, pumped by the kick; stays under everything
layer_keys                 calm and up: house chord stabs (off-beat and syncopated 16ths), with a dotted-eighth ping-pong echo
layer_bass                 calm and up: synthwave off-beat bass (saw plus sub), runs on the "and" of every beat
layer_drums_soft           calm: soft four-on-the-floor kick, finger snaps on 2 and 4, off-beat hats, shaker
layer_drums_full           building: club kick, claps, open hats, 16th hats; snare-roll builds into bars 4, 8 and 12; crash on bar 1. For cards being played, piles landing, timer under 10 s, match point
layer_percussion           building: trap-style hat rolls (32nd and triplet), rim and tom accents; added on top of drums_full as piles land
layer_lead                 building and round results: supersaw lead hook in F minor with a dotted-eighth echo
layer_tension              judging: dark Reese drone with a flat second, muted minor arp, heartbeat toms, noise risers at the end of every phrase
layer_tick                 hot-potato: digital ticking, doubles up in the last bar of every 4 (bars 4, 8, 12)
layer_drumroll             vote suspense: snare roll and kick pulse that swell to the middle of the loop and fall, under a noise riser and its reverse
layer_blackout             blackout: muffled mix; fade it in while fading the other layers out
loop_sudden_death          sudden death: own loop, 140 BPM, F phrygian trap/EDM: Reese and 808, siren stabs, rolling hats (13.7 s, 8 bars)
loop_pause                 pause menu: own loop, 100 BPM deep-house chill in F minor: soft pad, mellow keys, muffled kick (19.2 s, 8 bars)
loop_results               results screen: own loop, 126 BPM, Ab major: house groove that builds to the lead hook and a riser (30.5 s, 16 bars)
sting_event                one-shot: Chaos event card flips; rising arp, riser, zaps, drop and impact (2.6 s)
sting_triumph_round        one-shot: round win; Ab-major arp into a supersaw chord, kick and clap (3.2 s)
sting_triumph_game         one-shot: game win; roll and riser build, then a drop with chords, bass, kicks and hook, long ring (7.5 s)
sting_steal                one-shot: steal; sneaky chromatic pluck steps, sub drop, coin chime (2.0 s)
sting_bankrupt             one-shot: bankrupt; wobble-bass "womp womp" down a minor third with an 808 slide (3.0 s)
sting_match_point          one-shot: match point reached; riser and roll into a big stab and impact; the building layers stay up after it (4.0 s)

Levels: loops are balanced to about -26 dBFS RMS (drums, percussion and ticks a few dB lower), peaks stay under -3 dBFS.
Stings peak at -3 dBFS. Play the stack about 6 dB down so it sits with the chill, pop and edm loops.
Dance music has a lot of energy below 60 Hz (kick and sub); the spectral balance is checked, but a TV speaker will drop it.
