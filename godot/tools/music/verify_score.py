#!/usr/bin/env python3
"""Checks the built score: loop length, seam, levels, gaps, one-shot tails. Exit 1 on a failure."""
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from build_score import STEMS, OUT, SR, loop_samples  # noqa: E402


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype="<f4").reshape(-1, 2).astype(np.float64)


def d(v):
    return 20 * np.log10(max(v, 1e-9))


def main():
    names = list(STEMS) + ["layer_blackout"]
    fails = 0
    mix = None
    print(f"{'stem':22} {'samples':>8} {'sec':>7} {'exp':>8} {'peak':>6} {'rms':>6} {'seam':>5} {'minbar':>7} {'KB':>5}")
    for n in names:
        path = os.path.join(OUT, n + ".ogg")
        x = decode(path)
        loop = n not in STEMS or STEMS[n]["loop"]
        spec = STEMS.get(n, dict(bpm=128, bars=12, loop=True))
        exp = loop_samples(spec["bpm"], spec["bars"]) if loop else 0
        peak, rms = d(np.max(np.abs(x))), d(np.sqrt(np.mean(x ** 2)))
        ok = peak < -1.0
        seam = ""
        minbar = ""
        if loop:
            ok &= len(x) == exp
            mono = x.mean(axis=1)
            jump = abs(mono[0] - mono[-1])
            dif = np.abs(np.diff(mono))
            ref = np.percentile(dif, 99.9) + 1e-9
            ratio = jump / ref
            seam = f"{ratio:.2f}" if ratio < 1.5 else "hit"
            onset = abs(mono[-1]) < 0.02 and jump <= dif.max()
            ok &= ratio < 1.5 or onset
            bar = len(x) // spec["bars"]
            bars = [d(np.sqrt(np.mean(x[i * bar:(i + 1) * bar] ** 2))) for i in range(spec["bars"])]
            minbar = f"{min(bars):.1f}"
            if n in ("layer_pad", "layer_keys", "layer_bass", "layer_tension", "layer_blackout", "layer_drumroll",
                     "layer_tick", "layer_lead", "loop_sudden_death", "loop_pause", "loop_results", "layer_drums_full") and min(bars) < -60:
                ok = False
            if n in ("layer_drums_full", "layer_bass") or n.startswith("layer_") and n not in ("layer_blackout",):
                if mix is None:
                    mix = np.zeros_like(x)
        else:
            tail = d(np.sqrt(np.mean(x[-2000:] ** 2)))
            ok &= tail < -60 and abs(x[0]).max() < 0.05
            seam = f"t{tail:.0f}"
        if not ok:
            fails += 1
        kb = os.path.getsize(path) // 1024
        print(f"{n:22} {len(x):8d} {len(x) / SR:7.3f} {exp or '-':>8} {peak:6.1f} {rms:6.1f} {seam:>5} {minbar:>7} {kb:5d} {'ok' if ok else 'FAIL'}")
        if loop and n.startswith("layer_") and n != "layer_blackout":
            mix = (mix if mix is not None else 0) + x
    full = mix
    print(f"sum of every layer: peak {d(np.max(np.abs(full))):.1f} dBFS, rms {d(np.sqrt(np.mean(full ** 2))):.1f} dBFS")
    keep = ["layer_bass", "layer_keys", "layer_pad", "layer_drums_full", "layer_lead"]
    s = sum(decode(os.path.join(OUT, k + ".ogg")) for k in keep)
    print(f"building stack ({', '.join(keep)}): peak {d(np.max(np.abs(s))):.1f}, rms {d(np.sqrt(np.mean(s ** 2))):.1f}")
    print(f"total bytes {sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT)) / 1e6:.2f} MB")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
