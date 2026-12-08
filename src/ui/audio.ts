// One AudioContext shared by sound effects and music.
//
// Browsers only let audio start after a user gesture, and WebKit (the webview on macOS
// and Linux) is stricter than Chromium: a context can start suspended, and it can be
// suspended again later (window loses focus, audio device changes, "interrupted" state).
// So rather than unlocking once, try to resume on every gesture until it's running.

let ctx: AudioContext | null = null;

export function audioContext(): AudioContext | null {
  if (ctx) return ctx;
  const Ctor: typeof AudioContext | undefined =
    window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
  if (!Ctor) return null;
  try {
    ctx = new Ctor({ latencyHint: "interactive" });
  } catch {
    return null;
  }
  return ctx;
}

// iOS: Web Audio follows the ring/silent switch unless the page's audio session says it's
// playing media. Safari 16.4+ exposes that directly; older versions only switch once an
// <audio> element has played, so play a tiny silent clip on the first touch.
const nav = navigator as Navigator & { audioSession?: { type: string } };
if (nav.audioSession) {
  try {
    nav.audioSession.type = "playback";
  } catch {
    /* not allowed here */
  }
}
const iOS = /iP(hone|ad|od)/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
let unlocked = !iOS || !!nav.audioSession;
const SILENCE = "data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=";

function wake() {
  const c = audioContext();
  if (c && c.state !== "running") c.resume().catch(() => {});
  if (!unlocked) {
    unlocked = true;
    const a = new Audio(SILENCE);
    a.setAttribute("playsinline", "");
    a.play().catch(() => (unlocked = false));
  }
}

for (const type of ["pointerdown", "pointerup", "click", "keydown", "touchend"] as const) {
  window.addEventListener(type, wake, { capture: true, passive: true });
}
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && ctx) wake();
});
