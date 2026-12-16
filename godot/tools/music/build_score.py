#!/usr/bin/env python3
"""Builds the Read The Room score: .mmp sources -> LMMS render -> loop fold, reverb, level -> ogg.

    python3 build_score.py                 all stems
    python3 build_score.py layer_bass ...  only these
    python3 build_score.py --mmp-only      write the .mmp files and stop
"""
import argparse
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import score_parts as P  # noqa: E402
from lmmsgen import project, TICKS_BAR  # noqa: E402

SR = 44100
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "audio", "music", "score"))
MMP = os.path.join(HERE, "mmp")

# name: (builder, bpm, bars, loop, reverb wet, rt60 s, level)
# level is the target RMS in dBFS for loops (peak capped at -3) or the peak in dBFS for one-shots
STEMS = {
    "layer_pad": (P.pad, 90, 8, True, 0.30, 2.2, -27),
    "layer_keys": (P.keys, 90, 8, True, 0.22, 1.4, -27),
    "layer_bass": (P.bass, 90, 8, True, 0.0, 0.0, -26),
    "layer_lead": (P.lead, 90, 8, True, 0.30, 1.6, -28),
    "layer_drums_soft": (P.drums_soft, 90, 8, True, 0.10, 0.9, -32),
    "layer_drums_full": (P.drums_full, 90, 8, True, 0.08, 0.8, -28),
    "layer_percussion": (P.perc, 90, 8, True, 0.10, 0.9, -33),
    "layer_tension": (P.tension, 90, 8, True, 0.25, 2.4, -27),
    "layer_tick": (P.tick, 90, 8, True, 0.05, 0.5, -33),
    "layer_drumroll": (P.drumroll, 90, 8, True, 0.12, 1.0, -28),
    "loop_sudden_death": (lambda: P.sd_bass() + P.sd_stabs() + P.sd_drums(), 120, 8, True, 0.12, 1.0, -24),
    "loop_pause": (P.pause_music, 80, 8, True, 0.25, 1.6, -27),
    "loop_results": (P.results_music, 100, 8, True, 0.15, 1.2, -26),
    "sting_event": (P.sting_event, 90, 1, False, 0.25, 1.6, -3),
    "sting_triumph_round": (P.sting_triumph, 90, 1, False, 0.25, 1.8, -3),
    "sting_triumph_game": (P.sting_triumph_game, 90, 3, False, 0.28, 2.4, -3),
    "sting_steal": (P.sting_steal, 90, 1, False, 0.22, 1.2, -3),
    "sting_bankrupt": (P.sting_bankrupt, 90, 1, False, 0.25, 1.5, -3),
    "sting_match_point": (P.sting_match_point, 90, 2, False, 0.22, 1.4, -3),
}
# one-shot lengths in seconds (tail faded to silence)
STING_SECONDS = {"sting_event": 2.6, "sting_triumph_round": 3.2, "sting_triumph_game": 7.5,
                 "sting_steal": 2.0, "sting_bankrupt": 3.0, "sting_match_point": 4.0}
BLACKOUT_FROM = ["layer_bass", "layer_keys", "layer_pad", "layer_drums_soft"]


def loop_samples(bpm, bars):
    spb = SR * 60 / bpm
    n = spb * 4 * bars
    assert abs(n - round(n)) < 1e-6, (bpm, bars, n)
    return int(round(n))


def read_wav(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype="<f4").reshape(-1, 2).astype(np.float64)


def write_wav(path, x):
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def render(name, builder, bpm, bars, work):
    mmp = os.path.join(MMP, name + ".mmp")
    os.makedirs(MMP, exist_ok=True)
    P.rng.seed(4417)
    with open(mmp, "w") as f:
        f.write(project(builder(), bpm, bars * TICKS_BAR))
    wav = os.path.join(work, name + ".wav")
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    for attempt in range(3):
        r = subprocess.run(["lmms", "--allowroot", "-r", mmp, "-f", "wav", "-a", "-s", str(SR), "-o", wav],
                           env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if r.returncode == 0:
            break
    else:
        raise RuntimeError("lmms failed on " + mmp)
    return mmp, read_wav(wav)


def fold(x, n):
    """Wrap everything past n samples (release tails) back onto the start."""
    y = np.zeros((n, 2))
    for s in range(0, len(x), n):
        seg = x[s:s + n]
        y[:len(seg)] += seg
    return y


def impulse(rt60, n, seed=9):
    r = np.random.default_rng(seed)
    t = np.arange(n) / SR
    ir = r.standard_normal((n, 2)) * np.exp(-6.9 * t / rt60)[:, None]
    ir[:int(0.012 * SR)] *= np.linspace(0, 1, int(0.012 * SR))[:, None]
    f = np.fft.rfft(ir, axis=0)
    fr = np.fft.rfftfreq(n, 1 / SR)
    ir = np.fft.irfft(f / (1 + (fr / 4500.0) ** 2)[:, None], n, axis=0)
    return ir / np.sqrt(np.sum(ir ** 2, axis=0))


def reverb(x, wet, rt60, circular):
    if wet <= 0:
        return x
    ir = impulse(rt60, int(rt60 * 1.1 * SR))
    if circular:
        n = len(x)
        pad = np.zeros((n, 2))
        pad[:len(ir)] = ir
        w = np.fft.irfft(np.fft.rfft(x, axis=0) * np.fft.rfft(pad, axis=0), n, axis=0)
        # impulse is unit energy; scale the wet path so it sits under the dry signal
        return x + wet * 4.0 * w
    n = len(x) + len(ir)
    w = np.fft.irfft(np.fft.rfft(x, n, axis=0) * np.fft.rfft(ir, n, axis=0), n, axis=0)
    out = np.zeros((n, 2))
    out[:len(x)] = x
    return out + wet * 4.0 * w


def highpass(x, hz=28.0):
    f = np.fft.rfft(x, axis=0)
    fr = np.fft.rfftfreq(len(x), 1 / SR)
    g = 1 / (1 + (hz / np.maximum(fr, 1e-3)) ** 4)
    return np.fft.irfft(f * g[:, None], len(x), axis=0)


def lowpass(x, hz):
    f = np.fft.rfft(x, axis=0)
    fr = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(f / (1 + (fr / hz) ** 4)[:, None], len(x), axis=0)


def db(v):
    return 20 * np.log10(max(v, 1e-9))


def level(x, target, loop):
    peak = np.max(np.abs(x))
    rms = np.sqrt(np.mean(x ** 2))
    if loop:
        g = 10 ** (target / 20) / rms
        g = min(g, 10 ** (-3 / 20) / peak)
    else:
        g = 10 ** (target / 20) / peak
    return x * g


def encode(wav, ogg):
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", ogg], check=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("names", nargs="*")
    ap.add_argument("--mmp-only", action="store_true")
    ap.add_argument("--work", default=None)
    a = ap.parse_args()
    names = a.names or list(STEMS)
    work = a.work or tempfile.mkdtemp(prefix="rtr_score_")
    os.makedirs(OUT, exist_ok=True)
    if a.mmp_only:
        os.makedirs(MMP, exist_ok=True)
        for n in names:
            b, bpm, bars, *_ = STEMS[n]
            P.rng.seed(4417)
            open(os.path.join(MMP, n + ".mmp"), "w").write(project(b(), bpm, bars * TICKS_BAR))
        return
    dry = {}
    for n in [s for s in STEMS if s in names or (s in BLACKOUT_FROM and "layer_blackout" in names)]:
        b, bpm, bars, loop, wet, rt, lv = STEMS[n]
        _, x = render(n, b, bpm, bars, work)
        if loop:
            L = loop_samples(bpm, bars)
            x = fold(x, L)
            x = reverb(highpass(x), wet, rt, True)
        else:
            sec = STING_SECONDS[n]
            n_out = int(sec * SR)
            x = x[:n_out] if len(x) >= n_out else np.vstack([x, np.zeros((n_out - len(x), 2))])
            x = reverb(highpass(x), wet, rt, False)[:n_out]
            fade = int(0.6 * SR)
            x[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 2
        dry[n] = x
        if n in names:
            write_wav(os.path.join(work, n + "_final.wav"), level(x, lv, loop))
            encode(os.path.join(work, n + "_final.wav"), os.path.join(OUT, n + ".ogg"))
            print("built", n, flush=True)
    if "layer_blackout" in names or not a.names:
        mix = sum(dry[k] * w for k, w in zip(BLACKOUT_FROM, (1.0, 0.9, 0.9, 1.0)))
        mix = lowpass(mix, 380.0)
        y = level(mix, -27, True)
        write_wav(os.path.join(work, "layer_blackout_final.wav"), y)
        encode(os.path.join(work, "layer_blackout_final.wav"), os.path.join(OUT, "layer_blackout.ogg"))
        print("built layer_blackout")


if __name__ == "__main__":
    main()
