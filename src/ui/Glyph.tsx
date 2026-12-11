import { ACTIONS, glyphUrl, usePromptStyle, type GlyphName, type PromptStyle } from "../lib/pad";

/** A button glyph for an action, in the prompts in use (keyboard, Xbox or PlayStation) or a pinned style. */
export function Glyph({ name, size = 22, style }: { name: GlyphName; size?: number; style?: PromptStyle }) {
  const current = usePromptStyle();
  const url = glyphUrl(name, style ?? current);
  if (!url) return null;
  return <img className="glyph" src={url} alt={ACTIONS[name].label} draggable={false} style={{ height: size }} />;
}

/** A glyph and what it does: [A] Pick card. */
export function GlyphHint({ name, text, size = 22 }: { name: GlyphName; text?: string; size?: number }) {
  return (
    <span className="glyph-hint">
      <Glyph name={name} size={size} />
      {text ?? ACTIONS[name].label}
    </span>
  );
}
