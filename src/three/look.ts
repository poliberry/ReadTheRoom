// Card + table appearance: colour themes, card fonts and card layouts. Textures are keyed by
// the current look, so changing it redraws cards on the fly (old textures age out of the cache).
import { create } from "zustand";

export interface CardColors {
  bg: string;
  fg: string;
  edge: string;
  footer: string;
}
export interface CardTheme {
  name: string;
  prompt: CardColors;
  response: CardColors;
  /** card backs */
  backPrompt: string;
  backResponse: string;
  backInk: string;
  backAccent: string;
  grain: number;
  glow: string; // selection glow
  corner?: number; // card corner radius (default 0.075; Skyline is square-cornered)
  font?: string; // font that goes with the theme, picked along with it
}

export const CARD_THEMES = {
  classic: {
    name: "Classic",
    prompt: { bg: "#e8472b", fg: "#fbf8f1", edge: "#b8361f", footer: "rgba(251,248,241,0.85)" },
    response: { bg: "#fbf8f1", fg: "#16130f", edge: "#e4dccb", footer: "rgba(22,19,15,0.55)" },
    backPrompt: "#e8472b",
    backResponse: "#16130f",
    backInk: "#fbf8f1",
    backAccent: "#e8472b",
    grain: 0.06,
    glow: "#e8472b",
  },
  ink: {
    name: "Ink",
    prompt: { bg: "#1a1714", fg: "#f6f1e7", edge: "#0d0b09", footer: "rgba(246,241,231,0.6)" },
    response: { bg: "#f6f1e7", fg: "#1a1714", edge: "#d9d1c2", footer: "rgba(26,23,20,0.5)" },
    backPrompt: "#1a1714",
    backResponse: "#2b2620",
    backInk: "#f6f1e7",
    backAccent: "#c9a227",
    grain: 0.05,
    glow: "#c9a227",
  },
  pastel: {
    name: "Pastel",
    prompt: { bg: "#8f7cf0", fg: "#ffffff", edge: "#7262cf", footer: "rgba(255,255,255,0.8)" },
    response: { bg: "#fff4ea", fg: "#3b2f4a", edge: "#f1dccb", footer: "rgba(59,47,74,0.5)" },
    backPrompt: "#8f7cf0",
    backResponse: "#f59fb5",
    backInk: "#ffffff",
    backAccent: "#ffd66b",
    grain: 0.03,
    glow: "#f59fb5",
  },
  neon: {
    name: "Neon",
    prompt: { bg: "#ff2e88", fg: "#120d1c", edge: "#c41b66", footer: "rgba(18,13,28,0.7)" },
    response: { bg: "#120d1c", fg: "#e8ff59", edge: "#2a2040", footer: "rgba(232,255,89,0.55)" },
    backPrompt: "#ff2e88",
    backResponse: "#120d1c",
    backInk: "#e8ff59",
    backAccent: "#29e0ff",
    grain: 0.0,
    glow: "#29e0ff",
  },
  kraft: {
    name: "Kraft",
    prompt: { bg: "#2f5d50", fg: "#f5ecd7", edge: "#234539", footer: "rgba(245,236,215,0.75)" },
    response: { bg: "#d9bb8c", fg: "#2a1d10", edge: "#b99a6b", footer: "rgba(42,29,16,0.55)" },
    backPrompt: "#2f5d50",
    backResponse: "#8a6a43",
    backInk: "#f5ecd7",
    backAccent: "#e0a040",
    grain: 0.16,
    glow: "#e0a040",
  },
  ocean: {
    name: "Ocean",
    prompt: { bg: "#1f6fb2", fg: "#ffffff", edge: "#17578c", footer: "rgba(255,255,255,0.8)" },
    response: { bg: "#eef6fb", fg: "#0e2a3d", edge: "#cfe2ee", footer: "rgba(14,42,61,0.5)" },
    backPrompt: "#1f6fb2",
    backResponse: "#0e2a3d",
    backInk: "#eef6fb",
    backAccent: "#5fd3c6",
    grain: 0.03,
    glow: "#5fd3c6",
  },
  // After the "Skyline" theme on aquahuskywx.me: white panels, square corners, Roboto Mono,
  // near-black ink and a deep teal accent (colours taken from the site's computed styles).
  skyline: {
    name: "Skyline",
    prompt: { bg: "#007595", fg: "#ffffff", edge: "#005a72", footer: "rgba(255,255,255,0.75)" },
    response: { bg: "#ffffff", fg: "#090b0c", edge: "#e3e7e8", footer: "#007595" },
    backPrompt: "#007595",
    backResponse: "#090b0c",
    backInk: "#ffffff",
    backAccent: "#1aa6c8",
    grain: 0.035,
    glow: "#1aa6c8",
    corner: 0.012,
    font: "robotoMono",
  },
} satisfies Record<string, CardTheme>;
export type CardThemeId = keyof typeof CARD_THEMES;

export interface TableTheme {
  name: string;
  felt: [string, string, string]; // centre -> edge
  line: string;
  rim: string;
  body: string;
  floor: string;
  bg: string;
  css: [string, string]; // menu/screen gradient behind the 3D view
}

export const TABLE_THEMES = {
  navy: { name: "Navy baize", felt: ["#2a3c52", "#1d2b3c", "#141e2a"], line: "rgba(243,237,226,0.07)", rim: "#5a3422", body: "#3b2418", floor: "#0b1017", bg: "#0b1017", css: ["#1b2735", "#121a24"] },
  casino: { name: "Casino green", felt: ["#2f6b45", "#1f4d31", "#143322"], line: "rgba(243,237,226,0.08)", rim: "#4a2a1a", body: "#3a2014", floor: "#08100b", bg: "#08100b", css: ["#1b3526", "#11231a"] },
  burgundy: { name: "Burgundy", felt: ["#5e2533", "#431823", "#2b0f16"], line: "rgba(243,237,226,0.07)", rim: "#2e1a12", body: "#24140e", floor: "#120709", bg: "#120709", css: ["#341820", "#220f15"] },
  slate: { name: "Slate", felt: ["#3d434a", "#2b3036", "#1c1f23"], line: "rgba(243,237,226,0.06)", rim: "#1f1f22", body: "#18181a", floor: "#0c0d0f", bg: "#0c0d0f", css: ["#25292e", "#181b1f"] },
  midnight: { name: "Midnight", felt: ["#2e2552", "#1f1839", "#130f25"], line: "rgba(200,190,255,0.08)", rim: "#3a2a5a", body: "#1c1530", floor: "#09071a", bg: "#09071a", css: ["#1e1838", "#130f25"] },
  walnut: { name: "Bare walnut", felt: ["#7a5236", "#5c3b26", "#3e2718"], line: "rgba(255,230,200,0.05)", rim: "#3b2418", body: "#2c1b12", floor: "#0f0a07", bg: "#0f0a07", css: ["#3a2618", "#24170e"] },
} satisfies Record<string, TableTheme>;
export type TableThemeId = keyof typeof TABLE_THEMES;

export interface CardFont {
  name: string;
  family: string;
  weight: number;
  scale: number; // relative text size
  stretch?: boolean; // supports font-stretch (condensed footers)
  load?: () => Promise<unknown>;
}

export const CARD_FONTS = {
  archivo: { name: "Archivo", family: '"Archivo Variable", "Archivo", Arial, sans-serif', weight: 780, scale: 1, stretch: true },
  bricolage: { name: "Bricolage", family: '"Bricolage Grotesque Variable", Arial, sans-serif', weight: 720, scale: 1, load: () => import("@fontsource-variable/bricolage-grotesque/index.css") },
  fraunces: { name: "Fraunces", family: '"Fraunces Variable", Georgia, serif', weight: 650, scale: 1, load: () => import("@fontsource-variable/fraunces/index.css") },
  caveat: { name: "Caveat", family: '"Caveat", "Comic Sans MS", cursive', weight: 700, scale: 1.2, load: () => import("@fontsource/caveat/700.css") },
  robotoMono: { name: "Roboto Mono", family: '"Roboto Mono Variable", ui-monospace, monospace', weight: 600, scale: 0.88, load: () => import("@fontsource-variable/roboto-mono/index.css") },
  mono: { name: "JetBrains Mono", family: '"JetBrains Mono Variable", ui-monospace, monospace', weight: 700, scale: 0.86, load: () => import("@fontsource-variable/jetbrains-mono/index.css") },
} satisfies Record<string, CardFont>;
export type CardFontId = keyof typeof CARD_FONTS;

/** Font settings are a CARD_FONTS id, or "system:<family>" for a font installed on this computer. */
export const SYSTEM_FONT = "system:";
export const systemFontName = (id: string) => (id.startsWith(SYSTEM_FONT) ? cleanFamily(id.slice(SYSTEM_FONT.length)) : null);
const cleanFamily = (name: string) => name.replace(/["\\;{}<>]/g, "").replace(/\s+/g, " ").trim().slice(0, 100);

/** The font for a setting value; unknown ids fall back to Archivo. */
export function fontFor(id: string): CardFont {
  const name = systemFontName(id);
  if (name) return { name, family: `"${name}", "Archivo Variable", Arial, sans-serif`, weight: 700, scale: 1 };
  return CARD_FONTS[id as CardFontId] ?? CARD_FONTS.archivo;
}

export const CARD_STYLES = {
  classic: { name: "Classic", hint: "Text top-left, brand mark at the bottom" },
  framed: { name: "Framed", hint: "A printed border around the text" },
  centered: { name: "Centred", hint: "Big text in the middle" },
  minimal: { name: "Minimal", hint: "Just the words" },
} as const;
export type CardStyleId = keyof typeof CARD_STYLES;

export interface Look {
  id: string;
  theme: CardTheme;
  font: CardFont;
  style: CardStyleId;
  table: TableTheme;
  tableId: TableThemeId;
}

const make = (t: CardThemeId, f: string, st: CardStyleId, tb: TableThemeId): Look => ({
  id: `${t}.${f}.${st}`,
  theme: CARD_THEMES[t] ?? CARD_THEMES.classic,
  font: fontFor(f),
  style: st in CARD_STYLES ? st : "classic",
  table: TABLE_THEMES[tb] ?? TABLE_THEMES.navy,
  tableId: tb in TABLE_THEMES ? tb : "navy",
});

/** The current look. Components subscribe to re-render (and re-texture) when it changes. */
export const useLook = create<Look>(() => make("classic", "archivo", "classic", "navy"));
export const currentLook = () => useLook.getState();

const fontReady = new Map<string, Promise<void>>();
function loadFont(f: CardFont) {
  let p = fontReady.get(f.family);
  if (!p) {
    p = (async () => {
      await f.load?.();
      await Promise.race([document.fonts.load(`${f.weight} 40px ${f.family}`), new Promise((r) => setTimeout(r, 3000))]);
    })().catch(() => {});
    fontReady.set(f.family, p);
  }
  return p;
}

/** Switch look (after the card font has loaded, so cards never draw in a fallback font). */
export async function setLook(o: { cardTheme: string; cardFont: string; cardStyle: string; tableTheme: string }) {
  const next = make(o.cardTheme as CardThemeId, o.cardFont, o.cardStyle as CardStyleId, o.tableTheme as TableThemeId);
  await loadFont(next.font);
  const cur = useLook.getState();
  if (cur.id !== next.id || cur.tableId !== next.tableId) useLook.setState(next, true);
  const root = document.documentElement.style;
  root.setProperty("--felt", next.table.css[0]);
  root.setProperty("--felt-2", next.table.css[1]);
}
