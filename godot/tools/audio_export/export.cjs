#!/usr/bin/env node
// Records the web client's synthesized sounds and music into the Godot client's audio files.
//
// The web version builds every sound in code with Web Audio (src/ui/sound.ts, src/ui/music.ts).
// This script serves that code with Vite, renders it in headless Chromium through an
// OfflineAudioContext (see harness.js) and encodes the result to Ogg Vorbis with ffmpeg:
//   godot/audio/sfx/<name>.ogg               one per sound, mono, as sfx.gd names them
//   godot/audio/music/<style>/<track>.ogg    seamless loops, stereo (round also as round_tense)
//   godot/audio/music/pause.ogg              the pause loop is the same in every style
//
// Levels are the web's own, baked in at full volume: sound effects at volume 1 x sfxVolume 1, the
// music through its 0.55 master gain and compressor at volume 1 x musicVolume 1. sfx.gd then
// scales them with the same settings on its buses, so music and effects keep the web's balance.
//
// Usage: node godot/tools/audio_export/export.cjs [--web <checkout>] [--only sfx|music]
// --web is the checkout whose src/ is recorded and whose node_modules (vite) serve it; it defaults
// to the repository this script is in. The files are written to this repository's godot/audio.
// DUMP=<dir> also saves each raw music render (left channel, float32) there, for inspection.
const fs = require("fs");
const path = require("path");
const os = require("os");
const { spawnSync } = require("child_process");
const { pathToFileURL } = require("url");
const { chromium } = require("playwright");

const arg = (name, def) => {
  const i = process.argv.indexOf(name);
  return i > 0 ? process.argv[i + 1] : def;
};
const REPO = path.resolve(__dirname, "../../..");
const WEB = path.resolve(arg("--web", REPO));
const ONLY = arg("--only", "");
const OUT = path.join(REPO, "godot/audio");
const SR = 44100;
const QUANTUM = 128; // Web Audio render quantum: suspend() times snap to it
const FFMPEG = process.env.FFMPEG || "/usr/bin/ffmpeg";
const SFX_QUALITY = 4; // Vorbis -q:a
const MUSIC_QUALITY = 4;

/* ------------------------------------------------------------ what to record */

// Every sound sfx.gd plays: [file name, sfx method in sound.ts, arguments]
const SFX = [
  ["hover", "hover"],
  ["click", "click"],
  ["confirm", "confirm"],
  ["back", "back"],
  ["toggle_on", "toggle", [true]],
  ["toggle_off", "toggle", [false]],
  ["tab", "tab"],
  ["slide", "slide", [0.5]],
  // slide(v) is a tone from 420 Hz (v=0) to 1180 Hz (v=1); sfx.gd picks the nearest of these
  ...Array.from({ length: 11 }, (_, i) => [`slide_${i}`, "slide", [i / 10]]),
  // type() is a noise tick at a random 2600..4200 Hz: recorded in the middle (3400 Hz), sfx.gd
  // varies its pitch over the same range
  ["type", "type", [], 0.5],
  ["open", "open"],
  ["close", "close"],
  ["notify", "notify"],
  ["denied", "denied"],
  ["select", "select"],
  ["card", "card"],
  ["deal", "deal"],
  ["play", "play"],
  ["yourTurn", "yourTurn"],
  ["win", "win"],
  ["point", "point"],
  ["lose", "lose"],
  ["tick", "tick"],
  // EFFECT_SOUNDS in sound.ts: the table effects that make a sound
  ...["airhorn", "drumroll", "rimshot", "trombone", "applause", "crickets"].map((id) => [`effect_${id}`, "effect", [id]]),
];

// Tempo and length of each loop, as in music.ts (TRACKS / STYLE_TRACKS). A pattern is `bars`
// bars of 16 sixteenths; the recording is a whole number of patterns, at least ~30 s, so the loop
// point falls where the web's own loop restarts. The check in renderMusic() fails loudly if
// these numbers drift from music.ts.
const MUSIC = [
  { style: "chill", track: "pause", bpm: 68, bars: 4, file: "pause.ogg" },
  { style: "chill", track: "round", bpm: 88, bars: 4, tense: true },
  { style: "chill", track: "intermission", bpm: 104, bars: 4 },
  { style: "pop", track: "round", bpm: 112, bars: 4, tense: true },
  { style: "pop", track: "intermission", bpm: 100, bars: 4 },
  { style: "edm", track: "round", bpm: 126, bars: 8, tense: true },
  { style: "edm", track: "intermission", bpm: 120, bars: 8 },
];
const MIN_LOOP = 30; // seconds
const FIRST_STEP = 0.1; // music.ts starts its first step at currentTime + 0.1
const SEAM = 0.02; // seconds blended across the loop point, just before a downbeat

/* ------------------------------------------------------------ helpers */

function encode(file, channels, data, quality) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const interleaved = new Float32Array(data[0].length * channels);
  for (let i = 0; i < data[0].length; i++) for (let c = 0; c < channels; c++) interleaved[i * channels + c] = data[c][i];
  const r = spawnSync(
    FFMPEG,
    ["-hide_banner", "-loglevel", "error", "-y", "-f", "f32le", "-ar", String(SR), "-ac", String(channels), "-i", "pipe:0",
      "-c:a", "libvorbis", "-q:a", String(quality), "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", file],
    { input: Buffer.from(interleaved.buffer), maxBuffer: 1 << 30 },
  );
  if (r.status !== 0) throw new Error(`ffmpeg failed for ${file}: ${r.stderr}`);
}

/** Godot loops an Ogg stream when its .import says loop=true. Godot fills in the rest of a new
 *  .import file on the next import and keeps these params. */
function markLoop(file) {
  const imp = `${file}.import`;
  if (fs.existsSync(imp)) fs.writeFileSync(imp, fs.readFileSync(imp, "utf8").replace(/^loop=false$/m, "loop=true"));
  else
    fs.writeFileSync(
      imp,
      '[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n\n[params]\n\nloop=true\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n',
    );
}

const f32 = (b64) => {
  const b = Buffer.from(b64, "base64");
  return new Float32Array(b.buffer, b.byteOffset, b.length / 4);
};
const peak = (a) => a.reduce((m, x) => Math.max(m, Math.abs(x)), 0);
const rms = (a, from = 0, to = a.length) => {
  let s = 0;
  for (let i = from; i < to; i++) s += a[i] * a[i];
  return Math.sqrt(s / Math.max(1, to - from));
};
const db = (x) => (20 * Math.log10(Math.max(x, 1e-9))).toFixed(1);

async function withPage(ctx, base, fn) {
  const page = await ctx.newPage();
  page.on("pageerror", (e) => console.error("page error:", e.message));
  await page.goto(`${base}/__audio_export__.html`);
  await page.waitForFunction(() => window.harnessReady === true);
  try {
    return await fn(page);
  } finally {
    await page.close();
  }
}

/* ------------------------------------------------------------ sound effects */

async function renderSfx(ctx, base) {
  const slot = QUANTUM * 1400; // ~4.06 s each, longer than the longest sound
  const start = QUANTUM; // suspend() can't be at frame 0
  const jobs = SFX.map(([, fn, args, random]) => ({ fn, args: args ?? [], random }));
  const all = f32(await withPage(ctx, base, (p) => p.evaluate(([j, s, st]) => window.renderSfx(j, s, st), [jobs, slot, start])));
  let total = 0;
  for (let i = 0; i < SFX.length; i++) {
    const name = SFX[i][0];
    const a = all.subarray(i * slot + start, (i + 1) * slot);
    let last = a.length - 1;
    while (last > 0 && Math.abs(a[last]) < 1e-5) last--;
    if (last === 0) throw new Error(`${name}: silent`);
    if (last > a.length - SR * 0.2) throw new Error(`${name}: runs past its slot`);
    const clip = a.slice(0, Math.min(a.length, last + Math.round(SR * 0.01)));
    const file = path.join(OUT, "sfx", `${name}.ogg`);
    encode(file, 1, [clip], SFX_QUALITY);
    const size = fs.statSync(file).size;
    total += size;
    console.log(`sfx ${name.padEnd(18)} ${(clip.length / SR).toFixed(3)} s  peak ${db(peak(clip))} dBFS  ${(size / 1024).toFixed(1)} KB`);
  }
  return total;
}

/* ------------------------------------------------------------ music */

async function renderMusic(ctx, base, def, mood, seedNo) {
  const pattern = (def.bars * 240) / def.bpm; // seconds
  const reps = Math.ceil(MIN_LOOP / pattern);
  const loop = pattern * reps;
  // one pattern of pre-roll first: the loop's start then already carries the reverb and note
  // tails of the pattern before it, just as it does when it comes round again
  const t0 = FIRST_STEP + pattern;
  const frames = Math.ceil((t0 + loop + 2.5) * SR / QUANTUM) * QUANTUM; // + the stretch the checks and the blend read
  const job = { style: def.style, track: def.track, mood, frames, tickFrames: QUANTUM * 35, seedNo };
  const [l, r] = (await withPage(ctx, base, (p) => p.evaluate((j) => window.renderMusic(j), job))).map(f32);
  if (process.env.DUMP) fs.writeFileSync(`${process.env.DUMP}/${def.style}-${def.track}-${mood}.f32`, Buffer.from(l.buffer, l.byteOffset, l.byteLength));
  // The file starts SEAM before a downbeat and ends SEAM before the downbeat a whole number of
  // patterns later. Its first SEAM seconds blend in the audio that followed its end, so the wrap
  // is continuous. The blend sits just before the downbeat, where only the quiet tails of the bar
  // before are sounding: Chromium's oscillators don't land on the same phase every time a note
  // repeats (a kick's sweep differs a little from one bar to the next), so blending over a note
  // itself could thin it out.
  const x = Math.round(SEAM * SR);
  const s0 = Math.round(t0 * SR) - x;
  const n = Math.round(loop * SR);
  const out = [l, r].map((ch) => {
    const a = ch.slice(s0, s0 + n);
    for (let i = 0; i < x; i++) {
      const w = (i + 0.5) / x;
      a[i] = ch[s0 + i] * w + ch[s0 + n + i] * (1 - w);
    }
    return a;
  });
  // The music repeats every pattern. Check that it does at this length, by the loudness envelope
  // (10 ms frames) of the next 2 s against the loop's start, and against a copy one sixteenth off,
  // which must match far worse: this catches a bpm/bars table out of step with music.ts.
  const frame = Math.round(0.01 * SR);
  const envelope = (from) => Array.from({ length: 200 }, (_, i) => rms(l, from + i * frame, from + (i + 1) * frame));
  const corr = (p, q) => {
    const mp = p.reduce((s, v) => s + v, 0) / p.length;
    const mq = q.reduce((s, v) => s + v, 0) / q.length;
    let sp = 0, sq = 0, spq = 0;
    for (let i = 0; i < p.length; i++) (sp += (p[i] - mp) ** 2), (sq += (q[i] - mq) ** 2), (spq += (p[i] - mp) * (q[i] - mq));
    return spq / Math.sqrt(sp * sq);
  };
  const ref = envelope(s0 + x);
  const match = corr(ref, envelope(s0 + x + n));
  const off = corr(ref, envelope(s0 + x + n - Math.round((pattern / def.bars / 16) * SR)));
  if (!(match >= 0.9 && match - off >= 0.2)) throw new Error(`${def.style}/${def.track}: doesn't repeat after ${loop.toFixed(2)} s (envelope match ${match.toFixed(2)}, ${off.toFixed(2)} a sixteenth off); check bpm/bars against music.ts`);
  return { out, loop, reps, pattern, match };
}

async function music(ctx, base) {
  let total = 0;
  let seedNo = 100;
  for (const def of MUSIC) {
    for (const mood of def.tense ? ["full", "tense"] : ["full"]) {
      const name = def.file ?? `${def.style}/${def.track}${mood === "tense" ? "_tense" : ""}.ogg`;
      const { out, loop, reps, pattern, match } = await renderMusic(ctx, base, def, mood, seedNo++);
      const file = path.join(OUT, "music", name);
      encode(file, 2, out, MUSIC_QUALITY);
      markLoop(file);
      const size = fs.statSync(file).size;
      total += size;
      console.log(
        `music ${name.padEnd(24)} ${loop.toFixed(3)} s (${reps} x ${def.bars} bars at ${def.bpm} bpm, ${pattern.toFixed(3)} s)  ` +
          `peak ${db(Math.max(peak(out[0]), peak(out[1])))} dBFS  rms ${db(rms(out[0]))} dBFS  repeat match ${match.toFixed(3)}  ${(size / 1024).toFixed(0)} KB`,
      );
    }
  }
  return total;
}

/* ------------------------------------------------------------ main */

(async () => {
  if (!fs.existsSync(path.join(WEB, "node_modules/vite"))) {
    console.error(`No node_modules/vite in ${WEB}; run npm install there or pass --web <checkout with node_modules>`);
    process.exit(1);
  }
  const { createServer } = await import(pathToFileURL(path.join(WEB, "node_modules/vite/dist/node/index.js")).href);
  const server = await createServer({
    root: WEB,
    configFile: path.join(WEB, "vite.config.ts"),
    cacheDir: path.join(os.tmpdir(), "rtr-audio-export-vite"), // keep the web checkout untouched
    logLevel: "warn",
    server: { port: 5199, strictPort: false, hmr: false, watch: null },
  });
  await server.listen();
  const base = server.resolvedUrls.local[0].replace(/\/$/, "");
  const harness = fs.readFileSync(path.join(__dirname, "harness.js"), "utf8");
  const browser = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
  try {
    // the harness page and script come from here, everything it imports from Vite
    const ctx = await browser.newContext();
    await ctx.route(`${base}/__audio_export__.html`, (r) =>
      r.fulfill({ contentType: "text/html", body: '<!doctype html><script type="module" src="/__audio_export__/harness.js"></script>' }),
    );
    await ctx.route(`${base}/__audio_export__/harness.js`, (r) => r.fulfill({ contentType: "text/javascript", body: harness }));
    let sfxBytes = 0;
    let musicBytes = 0;
    if (ONLY !== "music") sfxBytes = await renderSfx(ctx, base);
    if (ONLY !== "sfx") musicBytes = await music(ctx, base);
    console.log(`\nsfx ${(sfxBytes / 1048576).toFixed(2)} MB, music ${(musicBytes / 1048576).toFixed(2)} MB`);
  } finally {
    await browser.close();
    await server.close();
  }
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
