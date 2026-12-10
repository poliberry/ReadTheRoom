// Runs in the browser, on a page served by Vite from the web client's root, so it can import
// the web's own sound code (src/ui/sound.ts, src/ui/music.ts) unchanged. The page's
// AudioContext is swapped for an OfflineAudioContext, so the sounds render to a buffer as fast
// as the CPU allows instead of playing. export.cjs loads a fresh page for every render, which
// gives each one fresh module state (the modules cache their context and nodes).

const SR = 44100;

/** A seeded Math.random, so a re-run renders the same noise (Chromium's rendering itself still
 *  differs very slightly from run to run). */
function seed(n) {
  let a = n >>> 0;
  Math.random = () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Full volume, not muted, interface sounds on, high quality: nothing may silence the recording. */
function settings(patch) {
  const s = { volume: 1, musicVolume: 1, sfxVolume: 1, muted: false, uiSounds: true, quality: "high", ...patch };
  localStorage.setItem("rtr.settings", JSON.stringify(s));
}

/** Makes audio.ts hand out this OfflineAudioContext. The modules call ctx.resume() whenever the
 *  context isn't "running", which during a suspend() would restart rendering too early, so their
 *  resume is a no-op and the harness keeps the real one. */
function offline(channels, frames) {
  const ctx = new OfflineAudioContext({ numberOfChannels: channels, length: frames, sampleRate: SR });
  const resume = ctx.resume.bind(ctx);
  ctx.resume = () => Promise.resolve();
  window.AudioContext = function () {
    return ctx;
  };
  window.webkitAudioContext = undefined;
  return { ctx, resume };
}

function base64(f32) {
  return new Promise((ok) => {
    const r = new FileReader();
    r.onload = () => ok(String(r.result).split(",")[1]);
    r.readAsDataURL(new Blob([f32.buffer.slice(f32.byteOffset, f32.byteOffset + f32.byteLength)]));
  });
}

/** Renders every sound effect into one mono buffer, one per slot: at each slot's start the
 *  rendering suspends, the sound is triggered at currentTime (as in the game), and it resumes. */
window.renderSfx = async (jobs, slotFrames, startFrames) => {
  seed(1);
  settings({});
  const { ctx, resume } = offline(1, jobs.length * slotFrames);
  const { sfx } = await import("/src/ui/sound.ts");
  jobs.forEach((job, i) => {
    ctx.suspend((i * slotFrames + startFrames) / SR).then(() => {
      // a sound that picks a random value (type's pitch) can be recorded at a fixed one
      const random = Math.random;
      if (job.random !== undefined) Math.random = () => job.random;
      sfx[job.fn](...job.args);
      Math.random = random;
      resume();
    });
  });
  const buf = await ctx.startRendering();
  return base64(buf.getChannelData(0));
};

/** Renders a music track (style, track, mood) from its start. music.ts schedules notes from a
 *  setInterval timer that looks 0.3 s ahead of ctx.currentTime; here the timer is captured and
 *  called at every suspend instead, so the scheduling is exactly what the game does. */
window.renderMusic = async ({ style, track, mood, frames, tickFrames, seedNo }) => {
  seed(seedNo);
  settings({ musicStyle: style });
  const { ctx, resume } = offline(2, frames);
  const music = await import("/src/ui/music.ts");
  music.setMusicMood(mood);
  const timers = [];
  const setInterval = window.setInterval;
  window.setInterval = (fn) => (timers.push(fn), 0);
  try {
    music.setMusic(track);
  } finally {
    window.setInterval = setInterval;
  }
  if (timers.length !== 1) throw new Error(`expected one music timer, got ${timers.length}`);
  for (let f = tickFrames; f < frames; f += tickFrames) {
    ctx.suspend(f / SR).then(() => {
      timers[0]();
      resume();
    });
  }
  const buf = await ctx.startRendering();
  return [await base64(buf.getChannelData(0)), await base64(buf.getChannelData(1))];
};

window.harnessReady = true;
