import { useFrame } from "@react-three/fiber";
import { useRef } from "react";
import { create } from "zustand";
import { qualityDpr, useSettings } from "../lib/settings";

/**
 * Adaptive render cost. A slow window first turns soft shadows off, then lowers the pixel ratio a quarter step
 * at a time, never below the screen's own resolution (card text must stay sharp). Smooth runs step resolution
 * back up; shadows stay off for the session so it cannot flip-flop. Shared by the menu backdrop and the table.
 */
const MIN_DPR = 1;
const STEP = 0.25;
const WINDOW = 20; // frames per measurement

const deviceDpr = () => (typeof window === "undefined" ? 1 : window.devicePixelRatio || 1);
export const maxDpr = (q: Parameters<typeof qualityDpr>[0]) => Math.min(qualityDpr(q)[1], Math.max(1, deviceDpr()));

export const useRenderScale = create<{ cap: number | null; noShadows: boolean }>(() => ({ cap: null, noShadows: false }));

export function useShadows(allowed: boolean) {
  const off = useRenderScale((s) => s.noShadows);
  return allowed && !off;
}

export function useDpr() {
  const quality = useSettings((s) => s.quality);
  const cap = useRenderScale((s) => s.cap);
  const max = maxDpr(quality);
  return cap == null ? max : Math.min(max, cap);
}

/**
 * Put inside a Canvas. `targetMs` is the frame interval when animating; scenes render on demand, so gaps
 * longer than `idleMs` are idle time and not measured.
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
