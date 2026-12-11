import { create } from "zustand";
import { useSettings } from "./settings";

/**
 * Controllers and button prompts (the desktop app's core/pad.gd).
 *
 * The Gamepad API is polled each frame while a pad is connected. A press becomes one of the
 * actions below and goes to the handlers registered with `onPad` (newest first; one returning
 * true takes it). If none does, the menus get the default: the d-pad and left stick move the
 * focus between buttons (in the open dialog, if there is one), A presses the focused button, B and
 * Menu send Escape (which closes dialogs and pauses the game).
 *
 * `usePad` says which device was used last ("mouse", "keyboard" or "pad") and which prompts to
 * show ("keyboard", "xbox" or "playstation"; the "buttonPrompts" setting can pin one). The mouse
 * pointer hides while a pad is in use.
 */

export type PadAction = "left" | "right" | "up" | "down" | "select" | "confirm" | "back" | "favourite" | "react" | "chat" | "hud" | "pause";
export type PromptStyle = "keyboard" | "xbox" | "playstation";
export type InputKind = "mouse" | "keyboard" | "pad";

/** Each action: what it does, and its glyph for the keyboard, Xbox and PlayStation (public/glyphs). */
export const ACTIONS: Record<PadAction | "move" | "accept" | "cancel", { label: string; glyph: [string, string, string] }> = {
  left: { label: "Previous", glyph: ["left", "dpad_left", "dpad_left"] },
  right: { label: "Next", glyph: ["right", "dpad_right", "dpad_right"] },
  up: { label: "Up", glyph: ["up", "dpad_up", "dpad_up"] },
  down: { label: "Down", glyph: ["down", "dpad_down", "dpad_down"] },
  select: { label: "Pick card", glyph: ["space", "a", "cross"] },
  confirm: { label: "Play / crown", glyph: ["enter", "y", "triangle"] },
  back: { label: "Clear / back", glyph: ["backspace", "b", "circle"] },
  favourite: { label: "Favourite", glyph: ["f", "x", "square"] },
  react: { label: "React", glyph: ["r", "lb", "l1"] },
  chat: { label: "Chat", glyph: ["c", "rb", "r1"] },
  hud: { label: "Action bar", glyph: ["tab", "view", "create"] },
  pause: { label: "Menu", glyph: ["esc", "menu", "options"] },
  move: { label: "Move", glyph: ["left_right", "dpad_left_right", "dpad_left_right"] },
  accept: { label: "Press", glyph: ["enter", "a", "cross"] },
  cancel: { label: "Back", glyph: ["esc", "b", "circle"] },
};
export type GlyphName = keyof typeof ACTIONS;

const STYLES: PromptStyle[] = ["keyboard", "xbox", "playstation"];
const DEADZONE = 0.5;
const REPEAT_DELAY = 380; // a held direction repeats after this (ms)...
const REPEAT_EVERY = 110; // ...this often

// the standard mapping's button numbers
const BUTTONS: [number, PadAction][] = [
  [0, "select"], // A / Cross
  [1, "back"], // B / Circle
  [2, "favourite"], // X / Square
  [3, "confirm"], // Y / Triangle
  [4, "react"], // LB / L1
  [5, "chat"], // RB / R1
  [8, "hud"], // View / Create
  [9, "pause"], // Menu / Options
  [12, "up"],
  [13, "down"],
  [14, "left"],
  [15, "right"],
];

interface PadState {
  input: InputKind;
  padStyle: "xbox" | "playstation";
  connected: number;
}

export const usePad = create<PadState>(() => ({ input: "mouse", padStyle: "xbox", connected: 0 }));

/** The prompts to show now. */
export function promptStyle(pinned: string, s: PadState): PromptStyle {
  if (STYLES.includes(pinned as PromptStyle)) return pinned as PromptStyle;
  return s.input === "pad" ? s.padStyle : "keyboard";
}
export function usePromptStyle(): PromptStyle {
  const pinned = useSettings((s) => s.buttonPrompts);
  const st = usePad();
  return promptStyle(pinned, st);
}

/** "xbox" or "playstation", from the id the pad reports (Sony's vendor id is 054c). Other pads use the Xbox layout. */
export function styleOf(id: string): "xbox" | "playstation" {
  const n = id.toLowerCase();
  if (/xbox|045e|xinput/.test(n)) return "xbox"; // ("Xbox Wireless Controller": not Sony's plain "Wireless Controller")
  return /054c|playstation|dualsense|dualshock|sony|\bps[345]\b|wireless controller/.test(n) ? "playstation" : "xbox";
}

export function glyphUrl(name: GlyphName, style: PromptStyle): string | null {
  const g = ACTIONS[name].glyph[STYLES.indexOf(style)];
  return g ? `${import.meta.env.BASE_URL}glyphs/${style}/${g}.svg` : null;
}

// ---------------------------------------------------------------- handlers

type Handler = (a: PadAction) => boolean | void;
const handlers: Handler[] = [];

/** Takes pad actions (return true when handled). Returns the unsubscribe. */
export function onPad(h: Handler): () => void {
  handlers.unshift(h);
  return () => {
    const i = handlers.indexOf(h);
    if (i >= 0) handlers.splice(i, 1);
  };
}

export function emit(a: PadAction) {
  for (const h of [...handlers]) if (h(a)) return;
  menuDefault(a);
}

// ---------------------------------------------------------------- which device

function setInput(kind: InputKind) {
  if (usePad.getState().input === kind) return;
  usePad.setState({ input: kind });
  document.body.classList.toggle("pad-input", kind === "pad");
}

let mouseMoved = 0;
function listen() {
  window.addEventListener("keydown", (e) => e.isTrusted && setInput("keyboard"), true);
  window.addEventListener("pointerdown", (e) => e.isTrusted && setInput("mouse"), true);
  window.addEventListener(
    "pointermove",
    (e) => {
      if (usePad.getState().input === "mouse") return;
      // a nudge isn't enough: the pad player might have bumped the desk
      mouseMoved += Math.abs(e.movementX) + Math.abs(e.movementY);
      if (mouseMoved > 24) setInput("mouse");
    },
    true,
  );
  window.addEventListener("gamepadconnected", (e) => {
    usePad.setState({ connected: usePad.getState().connected + 1, padStyle: styleOf(e.gamepad.id) });
    loop();
  });
  window.addEventListener("gamepaddisconnected", () => usePad.setState({ connected: Math.max(0, usePad.getState().connected - 1) }));
}

// ---------------------------------------------------------------- polling

const held = new Map<string, number>(); // what's down, and when it next repeats
let running = false;

function loop() {
  if (running) return;
  running = true;
  const tick = () => {
    const pads = navigator.getGamepads?.() ?? [];
    const pad = [...pads].find((p) => p && p.connected);
    if (!pad) {
      running = false;
      held.clear();
      return;
    }
    poll(pad);
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
}

function poll(pad: Gamepad) {
  const now = performance.now();
  const down = new Set<PadAction>();
  for (const [i, a] of BUTTONS) if (pad.buttons[i]?.pressed) down.add(a);
  const [x = 0, y = 0] = pad.axes;
  if (x < -DEADZONE) down.add("left");
  if (x > DEADZONE) down.add("right");
  if (y < -DEADZONE) down.add("up");
  if (y > DEADZONE) down.add("down");
  for (const k of [...held.keys()]) if (!down.has(k as PadAction)) held.delete(k);
  for (const a of down) {
    const next = held.get(a);
    const dir = a === "left" || a === "right" || a === "up" || a === "down";
    if (next === undefined) {
      held.set(a, dir ? now + REPEAT_DELAY : Infinity);
      press(pad, a);
    } else if (now >= next) {
      held.set(a, now + REPEAT_EVERY);
      press(pad, a);
    }
  }
}

function press(pad: Gamepad, a: PadAction) {
  mouseMoved = 0;
  const style = styleOf(pad.id);
  if (style !== usePad.getState().padStyle) usePad.setState({ padStyle: style });
  setInput("pad");
  emit(a);
}

// ---------------------------------------------------------------- menus

const FOCUSABLE = 'button:not([disabled]), a[href], input:not([disabled]):not([type="hidden"]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

/** Where the menu focus belongs: the open dialog, else a part of the screen that asked (data-pad-scope), else the page. */
export function padScope(): HTMLElement {
  const dialogs = document.querySelectorAll<HTMLElement>(".modal-bg, [role=dialog]");
  if (dialogs.length) return dialogs[dialogs.length - 1];
  const scopes = document.querySelectorAll<HTMLElement>("[data-pad-scope]");
  if (scopes.length) return scopes[scopes.length - 1];
  return document.body;
}

function focusables(root: HTMLElement): HTMLElement[] {
  return [...root.querySelectorAll<HTMLElement>(FOCUSABLE)].filter((el) => {
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== "hidden";
  });
}

export function focusEl(el: HTMLElement | null | undefined) {
  if (!el) return;
  el.focus({ preventScroll: false, focusVisible: true } as FocusOptions);
  el.scrollIntoView?.({ block: "nearest", inline: "nearest" });
}

/** Focuses the first control in the scope when the focus isn't in it. True if it moved. */
export function focusFirst(root = padScope()): boolean {
  const cur = document.activeElement as HTMLElement | null;
  if (cur && cur !== document.body && root.contains(cur)) return false;
  focusEl(focusables(root)[0]);
  return true;
}

/** Moves the focus to the nearest control in a direction. */
export function moveFocus(dir: "left" | "right" | "up" | "down", root = padScope()) {
  if (focusFirst(root)) return;
  const cur = document.activeElement as HTMLElement;
  const a = cur.getBoundingClientRect();
  const ax = a.left + a.width / 2;
  const ay = a.top + a.height / 2;
  let best: HTMLElement | null = null;
  let bestScore = Infinity;
  for (const el of focusables(root)) {
    if (el === cur) continue;
    const b = el.getBoundingClientRect();
    const bx = b.left + b.width / 2;
    const by = b.top + b.height / 2;
    const dx = bx - ax;
    const dy = by - ay;
    const along = dir === "left" ? -dx : dir === "right" ? dx : dir === "up" ? -dy : dy;
    const across = dir === "left" || dir === "right" ? Math.abs(dy) : Math.abs(dx);
    if (along <= 1) continue;
    const score = along + across * 2.5;
    if (score < bestScore) {
      bestScore = score;
      best = el;
    }
  }
  if (best) focusEl(best);
}

function escape() {
  const target = (document.activeElement as HTMLElement | null) ?? document.body;
  target.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", code: "Escape", bubbles: true, cancelable: true }));
}

function menuDefault(a: PadAction) {
  if (a === "up" || a === "down" || a === "left" || a === "right") moveFocus(a);
  else if (a === "select") {
    if (focusFirst()) return;
    const el = document.activeElement as HTMLElement | null;
    if (!el || el === document.body) return;
    if (el instanceof HTMLInputElement && (el.type === "text" || el.type === "search")) return;
    el.click();
  } else if (a === "back" || a === "pause") escape();
}

// ---------------------------------------------------------------- rumble

/** A short buzz (if the "rumble" setting is on and a pad is in use). */
export function rumble(weak: number, strong: number, ms: number) {
  if (usePad.getState().input !== "pad" || !useSettings.getState().rumble) return;
  for (const p of navigator.getGamepads?.() ?? []) {
    const act = (p as (Gamepad & { vibrationActuator?: { playEffect?: (t: string, o: object) => Promise<unknown> } }) | null)?.vibrationActuator;
    act?.playEffect?.("dual-rumble", { duration: ms, weakMagnitude: weak, strongMagnitude: strong }).catch(() => {});
  }
}

if (typeof window !== "undefined") {
  listen();
  if ((navigator.getGamepads?.() ?? []).some((p) => p?.connected)) loop();
}
