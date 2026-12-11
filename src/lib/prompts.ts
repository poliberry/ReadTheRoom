/**
 * Button prompts, without the browser: the actions and their glyphs, which kind of pad a name
 * means, and which prompts to show (used by src/lib/pad.ts; kept apart so the tests can load it).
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

export const STYLES: PromptStyle[] = ["keyboard", "xbox", "playstation"];

/** The prompts to show now. */
export function promptStyle(pinned: string, s: { input: InputKind; padStyle: "xbox" | "playstation" }): PromptStyle {
  if (STYLES.includes(pinned as PromptStyle)) return pinned as PromptStyle;
  return s.input === "pad" ? s.padStyle : "keyboard";
}
/** "xbox" or "playstation", from the id the pad reports (Sony's vendor id is 054c). Other pads use the Xbox layout. */
export function styleOf(id: string): "xbox" | "playstation" {
  const n = id.toLowerCase();
  if (/xbox|045e|xinput/.test(n)) return "xbox"; // ("Xbox Wireless Controller": not Sony's plain "Wireless Controller")
  return /054c|playstation|dualsense|dualshock|sony|\bps[345]\b|wireless controller/.test(n) ? "playstation" : "xbox";
}
