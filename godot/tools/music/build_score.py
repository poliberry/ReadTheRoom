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
import fx  # noqa: E402
import score_parts as P  # noqa: E402
from lmmsgen import project, TICKS_BAR  # noqa: E402

SR = 44100
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "audio", "music", "score"))
MMP = os.path.join(HERE, "mmp")

# name: dict(b builder, bpm, bars, loop, wet reverb mix, rt reverb rt60 s, level, pump (depth, tau s), delay (beats, mix, feedback))
# level is the target RMS in dBFS for loops (peak capped at -3) or the peak in dBFS for one-shots.
# pump is a kick-synced gain dip on the melodic group (a side-chain); the drum group never ducks.
def S(b, bpm, bars, loop, wet, rt, level, pump=None, delay=None):
    return dict(b=b, bpm=bpm, bars=bars, loop=loop, wet=wet, rt=rt, level=level, pump=pump, delay=delay)


STEMS = {
    "layer_pad": S(P.pad, 128, 12, True, 0.30, 2.2, -28, pump=(0.62, 0.17)),
    "layer_keys": S(P.keys, 128, 12, True, 0.18, 1.2, -27, pump=(0.5, 0.15), delay=(0.75, 0.22, 0.45)),
    "layer_bass": S(P.bass, 128, 12, True, 0.0, 0.0, -26, pump=(0.25, 0.09)),
    "layer_lead": S(P.lead, 128, 12, True, 0.22, 1.5, -28, pump=(0.18, 0.12), delay=(0.75, 0.3, 0.5)),
    "layer_drums_soft": S(P.drums_soft, 128, 12, True, 0.10, 0.8, -32),
    "layer_drums_full": S(P.drums_full, 128, 12, True, 0.08, 0.7, -27),
    "layer_percussion": S(P.perc, 128, 12, True, 0.10, 0.8, -34),
    "layer_tension": S(P.tension, 128, 12, True, 0.25, 2.4, -27, pump=(0.4, 0.2)),
    "layer_tick": S(P.tick, 128, 12, True, 0.05, 0.5, -33),
    "layer_drumroll": S(P.drumroll, 128, 12, True, 0.12, 1.0, -28),
    "loop_sudden_death": S(lambda: P.sd_bass() + P.sd_stabs() + P.sd_drums(), 140, 8, True, 0.12, 1.0, -24, pump=(0.4, 0.1)),
    "loop_pause": S(P.pause_music, 100, 8, True, 0.25, 1.6, -27, pump=(0.5, 0.2)),
    "loop_results": S(P.results_music, 126, 16, True, 0.15, 1.2, -26, pump=(0.4, 0.12), delay=(0.75, 0.15, 0.4)),
    "sting_event": S(P.sting_event, 128, 1, False, 0.25, 1.6, -3),
    "sting_triumph_round": S(P.sting_triumph, 128, 1, False, 0.25, 1.8, -3),
    "sting_triumph_game": S(P.sting_triumph_game, 128, 4, False, 0.28, 2.4, -3),
    "sting_steal": S(P.sting_steal, 128, 1, False, 0.22, 1.2, -3),
    "sting_bankrupt": S(P.sting_bankrupt, 128, 1, False, 0.25, 1.5, -3),
    "sting_match_point": S(P.sting_match_point, 128, 2, False, 0.22, 1.4, -3),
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


def render(name, tracks, bpm, bars, work):
    """Renders each track group on its own; returns {group: stereo array}."""
    os.makedirs(MMP, exist_ok=True)
    groups = sorted({t.grp for t in tracks})
    out = {}
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    for g in groups:
        mmp = os.path.join(MMP, name + ".mmp") if len(groups) == 1 else os.path.join(work, f"{name}_{g}.mmp")
        with open(mmp, "w") as f:
            f.write(project(tracks, bpm, bars * TICKS_BAR, only=g if len(groups) > 1 else None))
        wav = os.path.join(work, f"{name}_{g}.wav")
        for attempt in range(3):
            r = subprocess.run(["lmms", "--allowroot", "-r", mmp, "-f", "wav", "-a", "-s", str(SR), "-o", wav],
                               env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if r.returncode == 0:
                break
        else:
            raise RuntimeError("lmms failed on " + mmp)
        out[g] = read_wav(wav)
    if len(groups) > 1:
        with open(os.path.join(MMP, name + ".mmp"), "w") as f:
            f.write(project(tracks, bpm, bars * TICKS_BAR))
    return out


def pump(x, bpm, depth, tau):
    """Side-chain style gain dip on every beat: ducks to 1 - depth just before the beat and swells back over tau."""
    beat = SR * 60.0 / bpm
    ph = np.mod(np.arange(len(x)), beat) / SR
    lead = 0.004
    dip = np.maximum(np.exp(-ph / tau), np.clip((ph - (beat / SR - lead)) / lead, 0, 1))
    return x * (1.0 - depth * dip)[:, None]


def echo(x, samples, mix, fb, circular, taps=5):
    """Ping-pong echo: each repeat swaps channels."""
    y = x.copy()
    for k in range(1, taps + 1):
        d = samples * k
        src = np.roll(x, d, axis=0) if circular else np.vstack([np.zeros((d, 2)), x])[:len(x)]
        if not circular and d >= len(x):
            break
        if k % 2:
            src = src[:, ::-1]
        y += src * mix * fb ** (k - 1)
    return y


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
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", "-fflags", "+bitexact", "-flags:a", "+bitexact", ogg], check=True)


def process(name, spec, work):
    """One stem: LMMS render per group, loop fold, reverb, side-chain pump, numpy extras, level. Returns the final array."""
    bpm, bars, loop = spec["bpm"], spec["bars"], spec["loop"]
    P.rng.seed(4417)
    P.NP_HITS.clear()
    tracks = spec["b"]()
    hits = list(P.NP_HITS)
    parts = render(name, tracks, bpm, bars, work)
    n_render = max(len(v) for v in parts.values())
    if hits:
        parts.setdefault("d", np.zeros((n_render, 2)))
        cache = {}
        for kind, bar, step, vel in hits:
            kk = cache.setdefault(kind, fx.kick(**P.KICKS[kind]))
            fx.place(parts["d"], kk * (0.55 * (vel / 127.0) ** 1.5), P.at(bpm, bar, step))
    extra = P.EXTRAS.get(name)
    if extra:
        parts["x"] = extra(bpm, n_render)
    if loop:
        L = loop_samples(bpm, bars)
    else:
        L = int(STING_SECONDS[name] * SR)
    mix = np.zeros((L, 2))
    for g, x in parts.items():
        if loop:
            x = fold(x, L)
            if g == "m" and spec["delay"]:
                beats, m, fb = spec["delay"]
                x = echo(x, int(round(beats * SR * 60 / bpm)), m, fb, True)
            x = reverb(highpass(x), spec["wet"], spec["rt"], True)
            if g == "m" and spec["pump"]:
                x = pump(x, bpm, *spec["pump"])
        else:
            x = x[:L] if len(x) >= L else np.vstack([x, np.zeros((L - len(x), 2))])
            if g == "m" and spec["delay"]:
                beats, m, fb = spec["delay"]
                x = echo(x, int(round(beats * SR * 60 / bpm)), m, fb, False)
            x = reverb(highpass(x), spec["wet"], spec["rt"], False)[:L]
        mix += x
    if not loop:
        mix[:int(0.003 * SR)] *= np.linspace(0, 1, int(0.003 * SR))[:, None]
        fade = int(0.6 * SR)
        mix[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 2
    return level(mix, spec["level"], loop)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("names", nargs="*")
    ap.add_argument("--mmp-only", action="store_true")
    ap.add_argument("--work", default=None)
    a = ap.parse_args()
    names = a.names or list(STEMS)
    os.makedirs(OUT, exist_ok=True)
    if a.work:
        os.makedirs(a.work, exist_ok=True)
        run(names, a.work, a)
    else:
        with tempfile.TemporaryDirectory(prefix="rtr_score_") as work:
            run(names, work, a)


def run(names, work, a):
    if a.mmp_only:
        os.makedirs(MMP, exist_ok=True)
        for n in names:
            spec = STEMS[n]
            P.rng.seed(4417)
            open(os.path.join(MMP, n + ".mmp"), "w").write(project(spec["b"](), spec["bpm"], spec["bars"] * TICKS_BAR))
        return
    done = {}
    for n in [s for s in STEMS if s in names or (s in BLACKOUT_FROM and "layer_blackout" in names)]:
        x = process(n, STEMS[n], work)
        done[n] = x
        if n in names:
            write_wav(os.path.join(work, n + "_final.wav"), x)
            encode(os.path.join(work, n + "_final.wav"), os.path.join(OUT, n + ".ogg"))
            print("built", n, flush=True)
    if "layer_blackout" in names or not a.names:
        mix = sum(done[k] * w for k, w in zip(BLACKOUT_FROM, (1.0, 0.9, 0.9, 1.0)))
        y = level(lowpass(mix, 380.0), -27, True)
        write_wav(os.path.join(work, "layer_blackout_final.wav"), y)
        encode(os.path.join(work, "layer_blackout_final.wav"), os.path.join(OUT, "layer_blackout.ogg"))
        print("built layer_blackout")


if __name__ == "__main__":
    main()
