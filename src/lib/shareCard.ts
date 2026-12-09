// Turn a winning round into a square image to share: the prompt with the winning answers filled
// in, on a black card, with who played it. Drawn on a canvas, so it works offline and needs no server.

export interface ShareRound {
  prompt: string;
  answers: string[];
  winnerName: string;
  judgeName?: string;
}

const SIZE = 1080;

function segments(prompt: string, answers: string[]) {
  const clean = answers.map((a) => a.replace(/\.$/, ""));
  if (!prompt.includes("_")) return [{ t: prompt + " ", b: false }, { t: answers.join(" / "), b: true }];
  const out: { t: string; b: boolean }[] = [];
  prompt.split(/_+/).forEach((piece, i) => {
    if (i > 0) out.push({ t: clean[i - 1] ?? "____", b: true });
    if (piece) out.push({ t: piece, b: false });
  });
  return out;
}

/** Lay words out in lines, keeping each word's bold flag. */
function layout(ctx: CanvasRenderingContext2D, segs: { t: string; b: boolean }[], width: number, size: number) {
  const words: { w: string; b: boolean }[] = [];
  for (const s of segs) for (const w of s.t.split(/(\s+)/)) if (w) words.push({ w, b: s.b });
  const lines: { w: string; b: boolean }[][] = [[]];
  let x = 0;
  for (const word of words) {
    ctx.font = `${word.b ? 900 : 700} ${size}px "Archivo Variable", "Archivo", system-ui, sans-serif`;
    const wd = ctx.measureText(word.w).width;
    if (/^\s+$/.test(word.w)) {
      if (x > 0) {
        lines[lines.length - 1].push(word);
        x += wd;
      }
      continue;
    }
    if (x + wd > width && x > 0) {
      const last = lines[lines.length - 1];
      while (last.length && /^\s+$/.test(last[last.length - 1].w)) last.pop();
      lines.push([]);
      x = 0;
    }
    lines[lines.length - 1].push(word);
    x += wd;
  }
  return lines;
}

export async function renderShareImage(r: ShareRound): Promise<Blob> {
  await document.fonts?.ready;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = SIZE;
  const ctx = canvas.getContext("2d")!;
  // table
  ctx.fillStyle = "#1b2a3a";
  ctx.fillRect(0, 0, SIZE, SIZE);
  const g = ctx.createRadialGradient(SIZE / 2, SIZE / 2, 100, SIZE / 2, SIZE / 2, SIZE * 0.75);
  g.addColorStop(0, "rgba(255,255,255,0.06)");
  g.addColorStop(1, "rgba(0,0,0,0.35)");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, SIZE, SIZE);
  // card
  const pad = 110;
  const cw = SIZE - pad * 2;
  const ch = SIZE - pad * 2 - 40;
  ctx.save();
  ctx.translate(pad, pad - 10);
  ctx.rotate(-0.012);
  ctx.fillStyle = "rgba(0,0,0,0.35)";
  roundRect(ctx, 10, 18, cw, ch, 36);
  ctx.fill();
  ctx.fillStyle = "#16130f";
  roundRect(ctx, 0, 0, cw, ch, 36);
  ctx.fill();
  ctx.strokeStyle = "rgba(243,237,226,0.18)";
  ctx.lineWidth = 3;
  ctx.stroke();
  // text, shrinking until it fits
  const segs = segments(r.prompt, r.answers);
  const inner = cw - 120;
  let size = 76;
  let lines = layout(ctx, segs, inner, size);
  while (lines.length * size * 1.22 > ch - 260 && size > 30) {
    size -= 4;
    lines = layout(ctx, segs, inner, size);
  }
  ctx.textBaseline = "top";
  let y = 70;
  for (const line of lines) {
    let x = 60;
    for (const w of line) {
      ctx.font = `${w.b ? 900 : 700} ${size}px "Archivo Variable", "Archivo", system-ui, sans-serif`;
      ctx.fillStyle = w.b ? "#e9b23a" : "#fbf8f1";
      ctx.fillText(w.w, x, y);
      x += ctx.measureText(w.w).width;
    }
    y += size * 1.22;
  }
  // footer
  ctx.font = `800 34px "Archivo Variable", "Archivo", system-ui, sans-serif`;
  ctx.fillStyle = "#e8472b";
  ctx.fillText(`🏆 ${r.winnerName}`, 60, ch - 150);
  if (r.judgeName) {
    ctx.font = `700 26px "Archivo Variable", "Archivo", system-ui, sans-serif`;
    ctx.fillStyle = "rgba(243,237,226,0.55)";
    ctx.fillText(`picked by ${r.judgeName}`, 60, ch - 104);
  }
  ctx.font = `900 30px "Archivo Variable", "Archivo", system-ui, sans-serif`;
  ctx.fillStyle = "rgba(243,237,226,0.85)";
  ctx.fillText("READ THE ROOM", 60, ch - 58);
  ctx.restore();
  return new Promise((ok, fail) => canvas.toBlob((b) => (b ? ok(b) : fail(new Error("Couldn't make the image."))), "image/png"));
}

function roundRect(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

/**
 * Share a round as an image: the system share sheet where there is one (phones), otherwise copy
 * the image to the clipboard, otherwise download it. Returns what happened, for a toast.
 */
export async function shareRound(r: ShareRound): Promise<string> {
  const blob = await renderShareImage(r);
  const file = new File([blob], "read-the-room.png", { type: "image/png" });
  const nav = navigator as Navigator & { canShare?: (d: ShareData) => boolean };
  if (nav.share && nav.canShare?.({ files: [file] })) {
    try {
      await nav.share({ files: [file], title: "Read The Room" });
      return "Shared!";
    } catch (e) {
      if ((e as Error).name === "AbortError") return "";
    }
  }
  try {
    if (typeof ClipboardItem !== "undefined" && navigator.clipboard?.write) {
      await navigator.clipboard.write([new ClipboardItem({ "image/png": blob })]);
      return "Image copied. Paste it anywhere.";
    }
  } catch {
    /* fall back to a download */
  }
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = "read-the-room.png";
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
  return "Image saved.";
}
