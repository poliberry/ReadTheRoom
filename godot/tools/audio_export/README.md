# Audio export

The web client makes every sound in code with Web Audio (`src/ui/sound.ts`, `src/ui/music.ts`).
`export.cjs` records those same sounds into `godot/audio/` for the Godot client: it serves the web
code with Vite, renders it in headless Chromium through an `OfflineAudioContext` (`harness.js`)
and encodes Ogg Vorbis with ffmpeg. Re-run it whenever the web's sounds or music change:

```bash
node godot/tools/audio_export/export.cjs --web /path/to/checkout-with-node_modules   # [--only sfx|music]
```

It needs `node_modules` (vite) in the `--web` checkout, Playwright's Chromium and `/usr/bin/ffmpeg`
with libvorbis. It takes under a minute and prints each file's length, level and size.

- **Sound effects** (`audio/sfx/<name>.ogg`, mono): every `sfx.<name>()`; `toggle_on`/`toggle_off`;
  `slide_0`..`slide_10` (`slide(v)` at v = 0, 0.1, … 1; `Sfx.slide(v)` pitches the nearest);
  `type` at the middle of its random pitch range; `effect_<id>` for each `EFFECT_SOUNDS` entry.
- **Music** (`audio/music/<style>/<track>.ogg`, stereo): `intermission` and `round` per style,
  `round_tense` (the round as it plays while the judge decides), and `pause.ogg`, which is the same
  in every style. Each is a whole number of the track's patterns (30–43 s) cut just before a
  downbeat and blended across the loop point, so it loops seamlessly; `.import` files have `loop=true`.
- **Levels** are the web's own at full volume (music includes its 0.55 master gain, reverb and
  compressor). `Sfx` applies volume, music volume and effects volume on its buses, as the web does.
- Rendering is seeded (`Math.random`), but Chromium's rendering isn't bit-exact from run to run,
  so a re-run rewrites the files with inaudible differences: commit them only when the sounds changed.

`godot/tools/audio_test.gd` checks the result in the client (see the comment at its top).
