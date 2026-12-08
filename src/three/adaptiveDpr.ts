import { useFrame } from "@react-three/fiber";
import { useRef } from "react";
import { create } from "zustand";
import { qualityDpr, useSettings } from "../lib/settings";

/**
 * Adaptive render resolution. On a machine that can't keep up (frames arriving slower than the scene
 * asks for them), each slow window lowers the pixel ratio a quarter step; after a long run of smooth
 * frames it steps back up. Fast machines never leave the quality setting's full resolution, so the
 * look only changes where it would otherwise stutter. Shared by the menu backdrop and the table.
 */
const MIN_DPR = 0.75;
const STEP = 0.25;
const WINDOW = 20; // frames per measurement

const deviceDpr = () => (typeof window === "undefined" ? 1 : window.devicePixelRatio || 1);
/** The most this quality setting allows on this display. */
export const maxDpr = (q: Parameters<typeof qualityDpr>[0]) => Math.min(qualityDpr(q)[1], Math.max(1, deviceDpr()));

export const useRenderScale = create<{ cap: number | null }>(() => ({ cap: null }));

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
export function AdaptiveDpr({ targetMs = 1000 / 60, idleMs = 250 }: { targetMs?: number; idleMs?: number }) {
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
    if (median > targetMs * 1.7 && cur > MIN_DPR) {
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
