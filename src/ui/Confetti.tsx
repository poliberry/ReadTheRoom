import { useEffect, useRef } from "react";
import { useSettings } from "../lib/settings";

const COLORS = ["#e8472b", "#e9b23a", "#fbf8f1", "#2f8f83", "#16130f"];

/** Paper-scrap confetti: flat rectangles that flutter as they fall. */
export function Confetti() {
  const ref = useRef<HTMLCanvasElement>(null);
  const reduce = useSettings((s) => s.reduceMotion);
  useEffect(() => {
    if (reduce) return;
    const canvas = ref.current!;
    const ctx = canvas.getContext("2d")!;
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const resize = () => {
      canvas.width = window.innerWidth * dpr;
      canvas.height = window.innerHeight * dpr;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    };
    resize();
    const W = window.innerWidth;
    const H = window.innerHeight;
    const parts = Array.from({ length: 140 }, (_, i) => {
      const fromLeft = i % 2 === 0;
      return {
        x: fromLeft ? -10 : W + 10,
        y: H * (0.55 + Math.random() * 0.25),
        vx: (fromLeft ? 1 : -1) * (6 + Math.random() * 10),
        vy: -(10 + Math.random() * 12),
        r: Math.random() * Math.PI,
        vr: (Math.random() - 0.5) * 0.25,
        flip: Math.random() * Math.PI,
        w: 8 + Math.random() * 8,
        h: 5 + Math.random() * 5,
        c: COLORS[i % COLORS.length],
      };
    });
    let raf = 0;
    const start = performance.now();
    const frame = (t: number) => {
      ctx.clearRect(0, 0, W, H);
      const fade = Math.max(0, 1 - (t - start) / 4200);
      for (const p of parts) {
        p.vy = Math.min(p.vy + 0.32, 3.2);
        p.vx *= 0.975;
        p.x += p.vx + Math.sin(p.flip) * 0.8;
        p.y += p.vy;
        p.r += p.vr;
        p.flip += 0.12;
        ctx.save();
        ctx.globalAlpha = fade;
        ctx.translate(p.x, p.y);
        ctx.rotate(p.r);
        ctx.scale(1, Math.cos(p.flip));
        ctx.fillStyle = p.c;
        ctx.strokeStyle = "#16130f";
        ctx.lineWidth = 1.5;
        ctx.fillRect(-p.w / 2, -p.h / 2, p.w, p.h);
        ctx.strokeRect(-p.w / 2, -p.h / 2, p.w, p.h);
        ctx.restore();
      }
      if (fade > 0) raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);
    window.addEventListener("resize", resize);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener("resize", resize);
    };
  }, [reduce]);
  if (reduce) return null;
  return <canvas ref={ref} className="confetti" />;
}
