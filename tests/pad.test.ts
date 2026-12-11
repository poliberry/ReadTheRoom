import { describe, expect, it } from "vitest";
import { ACTIONS, promptStyle, styleOf } from "../src/lib/prompts";

describe("controller prompts", () => {
  it("tells PlayStation pads from the rest by name", () => {
    expect(styleOf("DualSense Wireless Controller (STANDARD GAMEPAD Vendor: 054c Product: 0ce6)")).toBe("playstation");
    expect(styleOf("Wireless Controller (STANDARD GAMEPAD Vendor: 054c Product: 09cc)")).toBe("playstation"); // DualShock 4
    expect(styleOf("PS5 Controller")).toBe("playstation");
    // Xbox pads say "Wireless Controller" too
    expect(styleOf("Xbox Wireless Controller (STANDARD GAMEPAD Vendor: 045e Product: 0b13)")).toBe("xbox");
    expect(styleOf("Xbox 360 Controller (XInput STANDARD GAMEPAD)")).toBe("xbox");
    // anything else uses the Xbox layout (the standard mapping)
    expect(styleOf("8BitDo Pro 2 (STANDARD GAMEPAD Vendor: 2dc8)")).toBe("xbox");
  });

  it("follows the device used last unless the setting pins a style", () => {
    const st = (input: "mouse" | "keyboard" | "pad", padStyle: "xbox" | "playstation" = "xbox") => ({ input, padStyle, connected: 1 });
    expect(promptStyle("auto", st("mouse"))).toBe("keyboard");
    expect(promptStyle("auto", st("keyboard"))).toBe("keyboard");
    expect(promptStyle("auto", st("pad", "playstation"))).toBe("playstation");
    expect(promptStyle("xbox", st("pad", "playstation"))).toBe("xbox");
    expect(promptStyle("playstation", st("mouse"))).toBe("playstation");
  });

  it("has a glyph for every action in all three styles, matching the Godot client's", async () => {
    const fs = await import("node:fs");
    const sets = ["keyboard", "xbox", "playstation"];
    for (const [name, a] of Object.entries(ACTIONS))
      a.glyph.forEach((g, i) => {
        expect(fs.existsSync(`public/glyphs/${sets[i]}/${g}.svg`), `${name}: ${sets[i]}/${g}`).toBe(true);
        expect(fs.existsSync(`godot/ui/glyphs/${sets[i]}/${g}.svg`), `${name}: godot ${sets[i]}/${g}`).toBe(true);
      });
  });
});
