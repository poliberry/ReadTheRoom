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

function wake() {
  const c = audioContext();
  if (c && c.state !== "running") c.resume().catch(() => {});
}

for (const type of ["pointerdown", "pointerup", "click", "keydown", "touchend"] as const) {
  window.addEventListener(type, wake, { capture: true, passive: true });
}
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && ctx) wake();
});
