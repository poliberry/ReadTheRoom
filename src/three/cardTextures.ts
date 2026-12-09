import * as THREE from "three";
import { currentLook } from "./look";
import { qualityDpr, useSettings } from "../lib/settings";

// Card art is drawn on canvases (bundled Archivo font) so text wraps per card and stays crisp.
export const CARD_W = 1;
export const CARD_H = 1.4;
// Card art is laid out on a 500x700 grid, then rendered at `texScale()` times that size.
const TEX_W = 500;
const TEX_H = 700;

/**
 * How many texture pixels per layout unit: enough that the biggest card on screen is drawn about
 * 1:1 in device pixels (sharp text, no blurry downscaling), and no more (less GPU memory on small
 * or low-density screens). Rounded to steps of 0.2 so a window resize rarely redraws anything.
 */
export function texScale(): number {
  if (typeof window === "undefined") return 1;
  const dpr = Math.min(window.devicePixelRatio || 1, qualityDpr(useSettings.getState().quality)[1]);
  const need = window.innerHeight * dpr * 0.34; // device pixels across the largest card (the pinned/choosing prompt)
  return Math.min(2, Math.max(0.6, Math.ceil((need / TEX_W) * 5 - 0.05) / 5));
}
const FONT = `"Archivo Variable", "Archivo", "Helvetica Neue", Arial, sans-serif`;

// Face textures are ref-counted: cards on screen hold their texture, and textures nobody uses
// stay in a small LRU (so a card that comes back doesn't redraw) before being freed on the GPU.
const cache = new Map<string, THREE.CanvasTexture>();
const refs = new Map<string, number>();
const idle = new Set<string>(); // unreferenced face textures, oldest first
// Keep roughly the same GPU memory in the idle cache whatever the texture scale.
const idleMax = () => Math.max(12, Math.round(48 / texScale() ** 2));

function park(key: string) {
  idle.delete(key);
  idle.add(key);
  while (idle.size > idleMax()) {
    const old = idle.values().next().value as string;
    idle.delete(old);
    cache.get(old)?.dispose();
    cache.delete(old);
  }
}

/** Mark a face texture as in use (pair with releaseFace). */
export function retainFace(key: string) {
  refs.set(key, (refs.get(key) ?? 0) + 1);
  idle.delete(key);
}

export function releaseFace(key: string) {
  const n = (refs.get(key) ?? 1) - 1;
  if (n > 0) return void refs.set(key, n);
  refs.delete(key);
  if (cache.has(key)) park(key);
}

export const faceKey = (kind: CardKind, text: string, pick = 1, narrow = false, pack = "") =>
  `${currentLook().id}|${texScale()}|${kind}|${pick}|${narrow ? 1 : 0}|${pack}|${text}`;

export type CardKind = "prompt" | "response";


function roundRect(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

function wrap(ctx: CanvasRenderingContext2D, text: string, maxWidth: number): string[] {
  const words = text.split(/\s+/);
  const lines: string[] = [];
  let line = "";
  for (const w of words) {
    const test = line ? `${line} ${w}` : w;
    if (ctx.measureText(test).width > maxWidth && line) {
      lines.push(line);
      line = w;
    } else line = test;
  }
  if (line) lines.push(line);
  return lines;
}

let grain: HTMLCanvasElement | null = null;
/** Subtle paper fibre noise, shared by every card. */
function paperGrain() {
  if (grain) return grain;
  grain = document.createElement("canvas");
  grain.width = TEX_W;
  grain.height = TEX_H;
  const g = grain.getContext("2d")!;
  const img = g.createImageData(TEX_W, TEX_H);
  for (let i = 0; i < img.data.length; i += 4) {
    const v = Math.random() * 255;
    img.data[i] = img.data[i + 1] = img.data[i + 2] = v;
    img.data[i + 3] = 255;
  }
  g.putImageData(img, 0, 0);
  return grain;
}

function base(ctx: CanvasRenderingContext2D, color: string, grainAlpha: number) {
  ctx.fillStyle = color;
  ctx.fillRect(0, 0, TEX_W, TEX_H);
  ctx.save();
  ctx.globalAlpha = grainAlpha;
  ctx.globalCompositeOperation = "multiply";
  ctx.drawImage(paperGrain(), 0, 0);
  ctx.restore();
}

function finish(canvas: HTMLCanvasElement) {
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 8;
  tex.generateMipmaps = true;
  tex.minFilter = THREE.LinearMipmapLinearFilter;
  return tex;
}

/** A card-sized canvas at the current texture scale; draw on it in 500x700 layout units. */
function makeCanvas() {
  const s = texScale();
  const c = document.createElement("canvas");
  c.width = Math.round(TEX_W * s);
  c.height = Math.round(TEX_H * s);
  c.getContext("2d")!.setTransform(c.width / TEX_W, 0, 0, c.height / TEX_H, 0, 0);
  return c;
}

function setStretch(ctx: CanvasRenderingContext2D, stretch: CanvasFontStretch) {
  const c = ctx;
  if ("fontStretch" in c) c.fontStretch = stretch;
}

const packLabel = (pack: string) => pack.replace(/^read the room\s*[:\-–—]\s*/i, "").trim();

/** Small typeset mark on card faces: the card's pack (or the game's name). */
function footer(ctx: CanvasRenderingContext2D, color: string, pad: number, lift = 0, pack = "", maxW = TEX_W) {
  ctx.save();
  setStretch(ctx, "condensed");
  ctx.font = `850 21px ${FONT}`;
  ctx.fillStyle = color;
  ctx.textBaseline = "alphabetic";
  const y = TEX_H - 52 - lift;
  ctx.fillRect(pad, y - 16, 14, 14);
  // the card's pack in place of the brand mark (the game's own packs drop the "Read The Room:" prefix)
  let label = (packLabel(pack) || "Read The Room").toUpperCase();
  while (label.length > 1 && ctx.measureText(label).width > maxW - 22) label = label.slice(0, -2) + "…";
  ctx.fillText(label, pad + 22, y - 1);
  ctx.restore();
}

/** Face texture with the card's text, drawn in the current look (theme, font, layout). */
export function faceTexture(kind: CardKind, text: string, pick = 1, narrow = false, pack = ""): THREE.CanvasTexture {
  const key = faceKey(kind, text, pick, narrow, pack);
  const hit = cache.get(key);
  if (hit) return hit;
  const look = currentLook();
  const { font, style } = look;
  const colors = kind === "prompt" ? look.theme.prompt : look.theme.response;
  const canvas = makeCanvas();
  const ctx = canvas.getContext("2d")!;
  const prompt = kind === "prompt";

  base(ctx, colors.bg, style === "minimal" ? 0 : look.theme.grain);

  const pad = style === "framed" ? 62 : 44;
  if (style === "framed") {
    ctx.strokeStyle = colors.fg;
    ctx.globalAlpha = 0.5;
    ctx.lineWidth = 4;
    roundRect(ctx, 28, 28, TEX_W - 56, TEX_H - 56, (look.theme.corner ?? 0.075) > 0.03 ? 18 : 2);
    ctx.stroke();
    ctx.globalAlpha = 1;
  }
  // In a fanned hand only the left part of each card is visible, so wrap narrower there.
  const maxW = narrow ? TEX_W * 0.58 - pad : TEX_W - pad * 2;
  const blank = "\u2009__________";
  const display = prompt ? text.replace(/_/g, blank) : text;
  const footerSpace = style === "minimal" ? 90 : 190;
  const maxH = TEX_H - footerSpace;
  const centered = style === "centered";
  let size = Math.round((narrow ? 44 : centered ? 58 : 50) * font.scale);
  const minSize = Math.round(24 * font.scale);
  const lh = font.scale > 1.1 ? 1.08 : 1.18;
  let lines: string[] = [];
  for (; size >= minSize; size -= 2) {
    ctx.font = `${font.weight} ${size}px ${font.family}`;
    lines = wrap(ctx, display, maxW);
    const widest = Math.max(...lines.map((l) => ctx.measureText(l).width));
    if (lines.length * size * lh <= maxH && widest <= maxW + 2) break;
  }
  ctx.fillStyle = colors.fg;
  ctx.textBaseline = "top";
  if (centered && !narrow) {
    ctx.textAlign = "center";
    const top = (TEX_H - 70 - lines.length * size * lh) / 2;
    lines.forEach((l, i) => ctx.fillText(l, TEX_W / 2, top + i * size * lh));
    ctx.textAlign = "left";
  } else lines.forEach((l, i) => ctx.fillText(l, pad, (style === "framed" ? 62 : 48) + i * size * lh));

  if (style !== "minimal") footer(ctx, colors.footer, pad, style === "framed" ? 10 : 0, pack, narrow ? TEX_W * 0.58 - pad : TEX_W - pad * 2 - (prompt && pick > 1 ? 150 : 0));
  else if (pack) {
    // minimal cards have no brand mark: just the pack, small
    ctx.save();
    ctx.font = `700 19px ${FONT}`;
    ctx.fillStyle = colors.footer;
    ctx.globalAlpha = 0.8;
    ctx.fillText(packLabel(pack).toUpperCase(), pad, TEX_H - 44);
    ctx.restore();
  }

  if (prompt && pick > 1) {
    ctx.save();
    setStretch(ctx, "condensed");
    ctx.font = `900 26px ${FONT}`;
    const label = `PICK ${pick}`;
    const w = ctx.measureText(label).width + 30;
    const x = TEX_W - pad - w;
    const y = TEX_H - 84 - (style === "framed" ? 10 : 0);
    ctx.fillStyle = colors.fg;
    roundRect(ctx, x, y, w, 44, 10);
    ctx.fill();
    ctx.fillStyle = colors.bg;
    ctx.textBaseline = "middle";
    ctx.fillText(label, x + 15, y + 23);
    ctx.restore();
  }

  const tex = finish(canvas);
  cache.set(key, tex);
  if (!refs.has(key)) park(key);
  return tex;
}

const backs = new Map<string, THREE.CanvasTexture>();

/** Shared card-back texture in the current card theme: big stacked wordmark. */
export function backTexture(kind: CardKind): THREE.CanvasTexture {
  const look = currentLook();
  const key = `back|${kind}|${texScale()}|${look.theme.name}`;
  const hit = backs.get(key);
  if (hit) return hit;
  // only the current theme's backs are kept
  for (const [k, t] of backs) if (!k.endsWith(`|${look.theme.name}`)) (t.dispose(), backs.delete(k));
  const t = look.theme;
  const canvas = makeCanvas();
  const ctx = canvas.getContext("2d")!;
  const prompt = kind === "prompt";
  const bg = prompt ? t.backPrompt : t.backResponse;
  const fg = t.backInk;
  const stamp = prompt ? t.backResponse : t.backAccent;
  base(ctx, bg, t.grain * 1.4);

  // inset frame
  ctx.strokeStyle = fg;
  ctx.globalAlpha = prompt ? 0.55 : 0.22;
  ctx.lineWidth = 4;
  roundRect(ctx, 26, 26, TEX_W - 52, TEX_H - 52, (t.corner ?? 0.075) > 0.03 ? 22 : 2);
  ctx.stroke();
  ctx.globalAlpha = 1;

  // stacked wordmark
  ctx.save();
  setStretch(ctx, "condensed");
  ctx.fillStyle = fg;
  ctx.textAlign = "center";
  ctx.textBaseline = "alphabetic";
  ctx.translate(TEX_W / 2, TEX_H / 2);
  ctx.rotate(-0.06);
  ctx.font = `900 132px ${FONT}`;
  ctx.fillText("READ", 0, -40);
  ctx.font = `900 44px ${FONT}`;
  const tw = ctx.measureText("THE").width + 26;
  ctx.fillStyle = stamp === bg ? t.backAccent : stamp;
  roundRect(ctx, -tw / 2, -20, tw, 52, 8);
  ctx.fill();
  ctx.fillStyle = fg;
  ctx.fillText("THE", 0, 22);
  ctx.font = `900 132px ${FONT}`;
  ctx.fillText("ROOM", 0, 138);
  ctx.restore();

  // corner pips
  ctx.fillStyle = prompt ? fg : t.backAccent;
  ctx.globalAlpha = prompt ? 0.8 : 1;
  for (const [x, y] of [
    [52, 52],
    [TEX_W - 66, TEX_H - 66],
  ])
    ctx.fillRect(x, y, 14, 14);
  ctx.globalAlpha = 1;

  const tex = finish(canvas);
  backs.set(key, tex);
  return tex;
}

const geoCache = new Map<number, { face: THREE.ShapeGeometry; edge: THREE.ExtrudeGeometry }>();

/** Rounded-rect geometry with UVs mapped 0..1 across the card face (corner radius per card theme). */
export function cardGeometry(r = currentLook().theme.corner ?? 0.075) {
  const hit = geoCache.get(r);
  if (hit) return hit;
  const w = CARD_W;
  const h = CARD_H;
  const shape = new THREE.Shape();
  shape.moveTo(-w / 2 + r, -h / 2);
  shape.lineTo(w / 2 - r, -h / 2);
  shape.quadraticCurveTo(w / 2, -h / 2, w / 2, -h / 2 + r);
  shape.lineTo(w / 2, h / 2 - r);
  shape.quadraticCurveTo(w / 2, h / 2, w / 2 - r, h / 2);
  shape.lineTo(-w / 2 + r, h / 2);
  shape.quadraticCurveTo(-w / 2, h / 2, -w / 2, h / 2 - r);
  shape.lineTo(-w / 2, -h / 2 + r);
  shape.quadraticCurveTo(-w / 2, -h / 2, -w / 2 + r, -h / 2);

  const face = new THREE.ShapeGeometry(shape, 6);
  const pos = face.attributes.position;
  const uv = face.attributes.uv;
  for (let i = 0; i < pos.count; i++) {
    uv.setXY(i, (pos.getX(i) + w / 2) / w, (pos.getY(i) + h / 2) / h);
  }
  uv.needsUpdate = true;

  const edge = new THREE.ExtrudeGeometry(shape, { depth: 0.012, bevelEnabled: false, curveSegments: 6 });
  edge.translate(0, 0, -0.006);
  const g = { face, edge };
  geoCache.set(r, g);
  return g;
}
