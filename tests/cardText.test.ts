import { describe, expect, it } from "vitest";
import { ELLIPSIS, layoutCardText } from "../src/three/cardText";

// every character 10 wide
const measure = (s: string) => s.length * 10;

describe("card text layout", () => {
  it("wraps at word boundaries without changing anything that fits", () => {
    expect(layoutCardText("Hot dog water.", measure, 100, 5)).toEqual(["Hot dog", "water."]);
    expect(layoutCardText("  spaced   out  ", measure, 100, 5)).toEqual(["spaced out"]);
  });

  it("breaks a word too long for a line across lines, with a hyphen", () => {
    expect(layoutCardText("a Supercalifragilistic word", measure, 80, 9)).toEqual(["a", "Superca-", "lifragi-", "listic", "word"]);
  });

  it("breaks a hyphenated word after one of its own hyphens", () => {
    expect(layoutCardText("A hand-me-down mattress.", measure, 100, 9)).toEqual(["A hand-me-", "down", "mattress."]);
    expect(layoutCardText("well-known", measure, 200, 9)).toEqual(["well-known"]);
    expect(layoutCardText("x - y", measure, 200, 9)).toEqual(["x - y"]);
  });

  it("keeps at least 2 letters before a break and 3 after it", () => {
    expect(layoutCardText("hyperventilating.", measure, 160, 9)).toEqual(["hyperventilat-", "ing."]);
    expect(layoutCardText("abcdefgh!!!", measure, 90, 9)).toEqual(["abcde-", "fgh!!!"]);
    expect(layoutCardText("personality.", measure, 110, 9)).toEqual(["personal-", "ity."]);
  });

  it("cuts off what doesn't fit with an ellipsis", () => {
    const lines = layoutCardText("one two three four five six", measure, 90, 2);
    expect(lines).toEqual(["one two", "three" + ELLIPSIS]);
    expect(lines.every((l) => measure(l) <= 90)).toBe(true);
  });

  it("trims a full last line to make room for the ellipsis", () => {
    const lines = layoutCardText("abcdefghi jklmnopqr stu", measure, 90, 2);
    expect(lines).toEqual(["abcdefghi", "jklmnopq" + ELLIPSIS]);
  });

  it("cuts the last line back to a whole word for the ellipsis", () => {
    expect(layoutCardText("aaa bbbb cc dd", measure, 80, 1)).toEqual(["aaa" + ELLIPSIS]);
  });

  it("always shows at least one line", () => {
    expect(layoutCardText("one two", measure, 30, 0)).toEqual(["on" + ELLIPSIS]);
  });
});
