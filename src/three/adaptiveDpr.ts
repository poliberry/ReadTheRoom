import { useFrame } from "@react-three/fiber";
import { useRef } from "react";
import { create } from "zustand";
import { qualityDpr, useSettings } from "../lib/settings";

/**
 * Adaptive render cost. On a machine that can't keep up (frames arriving slower than the scene asks
 * for them), the first slow window turns soft shadows off (the costliest effect, and losing them
 * doesn't blur anything); after that each slow window lowers the pixel ratio a quarter step, but never
 * below the screen's own resolution: under that the cards go soft, and card text has to stay sharp.
 * So only high-density screens lose resolution. After a long run of smooth frames resolution steps
 * back up (shadows stay off for the session, so it can't flip-flop). Fast machines never change at
 * all. Shared by the menu backdrop and the table.
 */
const MIN_DPR = 1;
const STEP = 0.25;
const WINDOW = 20; // frames per measurement

const deviceDpr = () => (typeof window === "undefined" ? 1 : window.devicePixelRatio || 1);
/** The most this quality setting allows on this display. */
export const maxDpr = (q: Parameters<typeof qualityDpr>[0]) => Math.min(qualityDpr(q)[1], Math.max(1, deviceDpr()));

export const useRenderScale = create<{ cap: number | null; noShadows: boolean }>(() => ({ cap: null, noShadows: false }));

/** Whether a scene should cast shadows right now (the quality setting allows it, and the governor hasn't turned them off). */
export function useShadows(allowed: boolean) {
  const off = useRenderScale((s) => s.noShadows);
  return allowed && !off;
}

/** The pixel ratio a Canvas should use right now. */
export function useDpr() {
  const quality = useSettings((s) => s.quality);
  const cap = useRenderScale((s) => s.cap);
  const max = maxDpr(quality);
  return cap == null ? max : Math.min(max, cap);
}

/**
 * Put inside a Canvas. `targetMs` is the frame interval the scene runs at when it animates
 * (16.7 for the table, 33 for the 30fps backdrop). Only back-to-back frames are measured: the
 * scenes render on demand, so gaps longer than `idleMs` are just idle time.
 */
export function AdaptiveDpr({ targetMs = 1000 / 60, idleMs = 250, shadows = false }: { targetMs?: number; idleMs?: number; shadows?: boolean }) {
  const quality = useSettings((s) => s.quality);
  const last = useRef(0);
  const gaps = useRef<number[]>([]);
  const goodWindows = useRef(0);
  useFrame(() => {
    const now = performance.now();
    const gap = now - last.current;
    last.current = now;
    if (gap > idleMs) return;
    const g = gaps.current;
    g.push(gap);
    if (g.length < WINDOW) return;
    g.sort((a, b) => a - b);
    const median = g[g.length >> 1];
    g.length = 0;
    const max = maxDpr(quality);
    const cur = Math.min(max, useRenderScale.getState().cap ?? max);
    if (median > targetMs * 1.7 && shadows) {
      goodWindows.current = 0;
      useRenderScale.setState({ noShadows: true });
    } else if (median > targetMs * 1.7 && cur > MIN_DPR) {
      goodWindows.current = 0;
      useRenderScale.setState({ cap: Math.max(MIN_DPR, cur - STEP) });
    } else if (median < targetMs * 1.15 && cur < max) {
      // be slower to scale up than down, so it doesn't oscillate
      if (++goodWindows.current >= 4) {
        goodWindows.current = 0;
        const next = Math.min(max, cur + STEP);
        useRenderScale.setState({ cap: next >= max ? null : next });
      }
    } else goodWindows.current = 0;
  });
  return null;
}
