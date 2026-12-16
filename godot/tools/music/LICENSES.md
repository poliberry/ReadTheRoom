# Licences

Every sound in `audio/music/score/` is synthesized from this project's own generator (`build_score.py`, `score_parts.py`, `lmmsgen.py`, `fx.py`). The sources are:

- LMMS 1.2.2's built-in TripleOscillator and Kicker instruments (rendered headless; the .mmp files in `mmp/` are the projects). Audio rendered with LMMS belongs to whoever makes it; the programme's GPL covers the programme, not its output.
- numpy synthesis (`fx.py`): kick drums, 808s, risers, impacts, zaps, plus reverb, filtering, the side-chain pump and echo, then a Vorbis encode.

No third-party samples, soundfonts or presets are used: no SF2, no AudioFileProcessor, none of the sample drums, instruments or presets that ship with LMMS, and nothing was downloaded.

The sound effects in `audio/sfx/` that `tools/sfx/gen_sfx.py` makes (the game-moment ones and the effect_* set) are numpy synthesis only. The other interface sounds there are recordings of the web client's own Web Audio synthesis (`tools/audio_export`).

The generator code and the rendered audio belong to the project.
