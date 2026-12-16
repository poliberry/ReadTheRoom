Game-moment sound effects
=========================

gen_sfx.py synthesizes the table and event sounds in a club/EDM voice, with numpy only (plus ffmpeg's libvorbis for the encode).
It reuses the synth helpers in ../music/fx.py. Output is deterministic (seeded noise) and goes to ../../audio/sfx/<name>.ogg, mono, 44.1 kHz.

    python3 gen_sfx.py             rebuild all of them
    python3 gen_sfx.py deal play   only these

Made here: deal card play point lose notify confirm denied open close select win yourTurn and effect_airhorn
effect_applause effect_crickets effect_drumroll effect_rimshot effect_trombone.

Not made here: hover click back toggle_on toggle_off tab slide slide_0..slide_10 type tick. Those are short, quiet and played
constantly; they stay as the recordings from ../audio_export (src/ui/sound.ts), which sit well under the new sounds.

Durations are the old sounds' durations. Levels follow them: each sound is scaled to the old file's RMS and capped at a peak
ceiling (TARGETS in gen_sfx.py). effect_applause and effect_crickets were almost inaudible before (-53 and -50 dBFS RMS) and are
raised by 9 and 3 dB.

Pitches come from F minor / Ab major, so they sit with the score: arps and bells on Ab, C and Eb, tom and kick hits around F.
