// Interface sounds for the whole app, wired up once with delegated listeners so every
// button, toggle, tab, slider and text field gets feedback without per-component code.
//
// Opt an element out with data-sfx="none" (e.g. buttons that already play a table sound),
// or pick a specific sound with data-sfx="confirm" | "back" | "tab" | "click".
import { sfx } from "./sound";

const CLICKABLE = "button, [role=button], [role=switch], .click, a[href], summary";
const TEXT_INPUT = "input:not([type]), input[type=text], input[type=email], input[type=password], input[type=search], textarea";

const disabled = (el: Element) => el.matches(":disabled, [aria-disabled=true]");
const target = (e: Event) => (e.target instanceof Element ? e.target : null);

let lastHover: Element | null = null;
let lastHoverAt = 0;
let lastSlideAt = 0;
let lastTypeAt = 0;

document.addEventListener(
  "pointerover",
  (e) => {
    if (e.pointerType === "touch") return;
    const el = target(e)?.closest(CLICKABLE) ?? null;
    if (el === lastHover) return;
    lastHover = el;
    if (!el || disabled(el) || el.getAttribute("data-sfx") === "none") return;
    const now = performance.now();
    if (now - lastHoverAt < 45) return;
    lastHoverAt = now;
    sfx.hover();
  },
  true,
);

document.addEventListener(
  "click",
  (e) => {
    const el = target(e)?.closest(CLICKABLE);
    if (!el || disabled(el)) return;
    const kind = el.getAttribute("data-sfx");
    if (kind === "none") return;
    if (kind === "confirm") return sfx.confirm();
    if (kind === "back") return sfx.back();
    if (kind === "tab") return sfx.tab();
    if (kind === "click") return sfx.click();

    // A switch is about to flip: play the sound for the state it's going to.
    if (el.getAttribute("role") === "switch") return sfx.toggle(el.getAttribute("aria-checked") !== "true");
    if (el.parentElement?.matches(".seg, .tabs-dark")) return sfx.tab();
    const title = (el.getAttribute("title") ?? el.getAttribute("aria-label") ?? "").toLowerCase();
    if (title === "back" || title === "leave") return sfx.back();
    if (el.matches(".primary")) return sfx.confirm();
    sfx.click();
  },
  true,
);

document.addEventListener(
  "input",
  (e) => {
    const el = target(e);
    if (!(el instanceof HTMLInputElement) || el.type !== "range") return;
    const now = performance.now();
    if (now - lastSlideAt < 45) return;
    lastSlideAt = now;
    const min = Number(el.min || 0);
    const max = Number(el.max || 100);
    sfx.slide((Number(el.value) - min) / (max - min || 1));
  },
  true,
);

document.addEventListener(
  "keydown",
  (e) => {
    const el = target(e);
    if (!el?.matches(TEXT_INPUT) || e.repeat || e.ctrlKey || e.metaKey) return;
    if (e.key.length !== 1 && e.key !== "Backspace" && e.key !== "Delete") return;
    const now = performance.now();
    if (now - lastTypeAt < 28) return;
    lastTypeAt = now;
    sfx.type();
  },
  true,
);
