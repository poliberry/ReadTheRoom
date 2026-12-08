import * as THREE from "three";

// Card art is drawn on canvases (bundled Archivo font) so text wraps per card and stays crisp.
export const CARD_W = 1;
export const CARD_H = 1.4;
const TEX_W = 500;
const TEX_H = 700;
const FONT = `"Archivo Variable", "Archivo", "Helvetica Neue", Arial, sans-serif`;

const cache = new Map<string, THREE.CanvasTexture>();

export type CardKind = "prompt" | "response";

const INK = "#16130f";
const STOCK = "#fbf8f1";
const ACCENT = "#e8472b";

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

function makeCanvas() {
  const c = document.createElement("canvas");
  c.width = TEX_W;
  c.height = TEX_H;
  return c;
}

function setStretch(ctx: CanvasRenderingContext2D, stretch: CanvasFontStretch) {
  const c = ctx;
  if ("fontStretch" in c) c.fontStretch = stretch;
}

/** Small typeset brand mark used on card faces. */
function footer(ctx: CanvasRenderingContext2D, color: string, pad: number) {
  ctx.save();
  setStretch(ctx, "condensed");
  ctx.font = `850 21px ${FONT}`;
  ctx.fillStyle = color;
  ctx.textBaseline = "alphabetic";
  const y = TEX_H - 52;
  ctx.fillRect(pad, y - 16, 14, 14);
  ctx.fillText("READ THE ROOM", pad + 22, y - 1);
  ctx.restore();
}

/** Face texture with the card's text. */
export function faceTexture(kind: CardKind, text: string, pick = 1, narrow = false): THREE.CanvasTexture {
  const key = `${kind}|${pick}|${narrow ? 1 : 0}|${text}`;
  const hit = cache.get(key);
  if (hit) return hit;
  const canvas = makeCanvas();
  const ctx = canvas.getContext("2d")!;
  const prompt = kind === "prompt";
  const fg = prompt ? STOCK : INK;

  base(ctx, prompt ? ACCENT : STOCK, prompt ? 0.08 : 0.05);

  const pad = 44;
  // In a fanned hand only the left part of each card is visible, so wrap narrower there.
  const maxW = narrow ? TEX_W * 0.58 - pad : TEX_W - pad * 2;
  const blank = "\u2009__________";
  const display = prompt ? text.replace(/_/g, blank) : text;
  const maxH = TEX_H - 190;
  let size = narrow ? 44 : 50;
  let lines: string[] = [];
  for (; size >= 24; size -= 2) {
    ctx.font = `780 ${size}px ${FONT}`;
    lines = wrap(ctx, display, maxW);
    const widest = Math.max(...lines.map((l) => ctx.measureText(l).width));
    if (lines.length * size * 1.18 <= maxH && widest <= maxW + 2) break;
  }
  ctx.fillStyle = fg;
  ctx.textBaseline = "top";
  lines.forEach((l, i) => ctx.fillText(l, pad, 48 + i * size * 1.18));

  footer(ctx, prompt ? "rgba(251,248,241,0.85)" : "rgba(22,19,15,0.55)", pad);

  if (prompt && pick > 1) {
    ctx.save();
    setStretch(ctx, "condensed");
    ctx.font = `900 26px ${FONT}`;
    const label = `PICK ${pick}`;
    const w = ctx.measureText(label).width + 30;
    const x = TEX_W - pad - w;
    const y = TEX_H - 84;
    ctx.fillStyle = STOCK;
    roundRect(ctx, x, y, w, 44, 10);
    ctx.fill();
    ctx.fillStyle = INK;
    ctx.textBaseline = "middle";
    ctx.fillText(label, x + 15, y + 23);
    ctx.restore();
  }

  const tex = finish(canvas);
  cache.set(key, tex);
  return tex;
}

/** Shared card-back texture: big stacked wordmark. */
export function backTexture(kind: CardKind): THREE.CanvasTexture {
  const key = `back|${kind}`;
  const hit = cache.get(key);
  if (hit) return hit;
  const canvas = makeCanvas();
  const ctx = canvas.getContext("2d")!;
  const prompt = kind === "prompt";
  const bg = prompt ? ACCENT : INK;
  const fg = STOCK;
  base(ctx, bg, prompt ? 0.1 : 0.0);

  // inset frame
  ctx.strokeStyle = prompt ? "rgba(251,248,241,0.55)" : "rgba(251,248,241,0.22)";
  ctx.lineWidth = 4;
  roundRect(ctx, 26, 26, TEX_W - 52, TEX_H - 52, 22);
  ctx.stroke();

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
  // "THE" stamp
  ctx.font = `900 44px ${FONT}`;
  const tw = ctx.measureText("THE").width + 26;
  ctx.fillStyle = prompt ? INK : ACCENT;
  roundRect(ctx, -tw / 2, -20, tw, 52, 8);
  ctx.fill();
  ctx.fillStyle = fg;
  ctx.fillText("THE", 0, 22);
  ctx.font = `900 132px ${FONT}`;
  ctx.fillText("ROOM", 0, 138);
  ctx.restore();

  // corner pips
  ctx.fillStyle = prompt ? "rgba(251,248,241,0.8)" : ACCENT;
  for (const [x, y] of [
    [52, 52],
    [TEX_W - 66, TEX_H - 66],
  ])
    ctx.fillRect(x, y, 14, 14);

  const tex = finish(canvas);
  cache.set(key, tex);
  return tex;
}

let geoCache: { face: THREE.ShapeGeometry; edge: THREE.ExtrudeGeometry } | null = null;

/** Rounded-rect geometry with UVs mapped 0..1 across the card face. */
export function cardGeometry() {
  if (geoCache) return geoCache;
  const r = 0.075;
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
  geoCache = { face, edge };
  return geoCache;
}
