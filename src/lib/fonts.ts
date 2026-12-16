// Installed fonts: from the Rust side in the desktop app, or Local Font Access in Chrome/Edge.
// Elsewhere this returns null and the picker lets people type a name.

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
