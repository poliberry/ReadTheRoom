// How a card's words are laid out: one size, wrapped to the card's width, a word too long for a
// line broken across lines (with a hyphen), and anything past the last line that fits cut off
// with "…".
// The Godot client lays out the same way (godot/table/card_text.gd).

export const ELLIPSIS = "\u2026";
/** The text size on hand cards (in 500-wide card pixels, before the font's own scale). */
export const HAND_SIZE = 36;
const HYPHEN = "-";
const MIN_HEAD = 2;
const MIN_TAIL = 3;
/** How many letters and digits a piece has. */
const letters = (s: string) => s.replace(/[^\p{L}\p{N}]/gu, "").length;

/** Lines for `text` at a fixed size. `measure` gives a string's width; at most `maxLines` lines. */
export function layoutCardText(text: string, measure: (s: string) => number, maxWidth: number, maxLines: number): string[] {
  const words = text.split(/\s+/).filter(Boolean);
  const lines: string[] = [];
  let line = "";
  for (const word of words) {
    // a word's own hyphens ("hand-me-down") are places it may break, as in a browser
    const parts = word.split(/(?<=-)(?=.)/);
    parts.forEach((part, i) => {
      const test = line ? line + (i === 0 ? " " : "") + part : part;
      if (measure(test) <= maxWidth) {
        line = test;
        return;
      }
      if (line) lines.push(line);
      // a piece wider than the card: break it with a hyphen where it reaches the edge
      let rest = part;
      while (measure(rest) > maxWidth && rest.length > 1) {
        let n = rest.length - 1;
        while (n > 1 && measure(rest.slice(0, n) + HYPHEN) > maxWidth) n--;
        // as a typesetter would: at least 2 letters before the hyphen and 3 after it
        // (not counting punctuation), so no "personalit-y."
        while (n > MIN_HEAD && letters(rest.slice(n)) < MIN_TAIL && letters(rest) >= MIN_HEAD + MIN_TAIL) n--;
        const piece = rest.slice(0, n);
        lines.push(n > 1 && /[\p{L}\p{N}]$/u.test(piece) ? piece + HYPHEN : piece);
        rest = rest.slice(n);
      }
      line = rest;
    });
  }
  if (line) lines.push(line);
  if (lines.length <= maxLines) return lines;
  return truncate(lines, measure, maxWidth, Math.max(1, maxLines));
}

function truncate(lines: string[], measure: (s: string) => number, maxWidth: number, maxLines: number): string[] {
  const kept = lines.slice(0, maxLines);
  let last = kept[maxLines - 1];
  // drop whole words to make room while there are several, else letters
  while (last.length > 0 && measure(last.trimEnd() + ELLIPSIS) > maxWidth) {
    const space = last.trimEnd().lastIndexOf(" ");
    last = space > 0 ? last.slice(0, space) : last.slice(0, -1);
  }
  kept[maxLines - 1] = last.trimEnd() + ELLIPSIS;
  return kept;
}
