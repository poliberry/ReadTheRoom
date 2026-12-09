// Fonts installed on this computer: the desktop app asks its Rust side; browsers that support
// Local Font Access (Chrome, Edge) ask the browser, which shows a permission prompt once.
// Anywhere else this returns null and the picker lets people type a font name instead.

let cache: Promise<string[] | null> | null = null;

type LocalFont = { family: string };
type WithLocalFonts = Window & { queryLocalFonts?: () => Promise<LocalFont[]> };

export const canListFonts = () => "__TAURI_INTERNALS__" in window || typeof (window as WithLocalFonts).queryLocalFonts === "function";

export function systemFonts(): Promise<string[] | null> {
  return (cache ??= load().catch(() => ((cache = null), null)));
}

async function load(): Promise<string[] | null> {
  if ("__TAURI_INTERNALS__" in window) {
    const { invoke } = await import("@tauri-apps/api/core");
    return await invoke<string[]>("system_fonts");
  }
  const q = (window as WithLocalFonts).queryLocalFonts;
  if (!q) return null;
  const fonts = await q();
  const names = [...new Set(fonts.map((f) => f.family.trim()).filter((n) => n && !n.startsWith(".")))];
  return names.sort((a, b) => a.localeCompare(b, undefined, { sensitivity: "base" }));
}
