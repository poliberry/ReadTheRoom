#!/usr/bin/env python3
"""Game-moment sound effects in a club/EDM voice, synthesized with numpy (no samples).

    python3 gen_sfx.py                all restyled sounds -> ../../audio/sfx/*.ogg
    python3 gen_sfx.py deal play ...  only these

The interface sounds (hover, click, back, toggle_*, tab, slide*, type, tick) are not made here: they are the short, quiet
recordings from tools/audio_export and stay as they are. Durations and levels follow the sounds this replaces (TARGETS).
"""
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "music"))
import fx  # noqa: E402

SR = fx.SR
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "audio", "sfx"))

# name: (length s, target RMS dBFS, peak ceiling dBFS). Lengths and RMS are those of the previous recordings; a few of the
# quietest are raised (see README.txt).
TARGETS = {
    "deal": (0.443, -48.8, -22.0), "card": (0.167, -47.1, -22.0), "play": (0.207, -40.7, -18.5), "point": (0.157, -42.8, -20.0),
    "lose": (0.317, -40.4, -20.0), "notify": (0.717, -40.7, -19.0), "confirm": (0.427, -39.4, -17.5), "denied": (0.207, -41.4, -19.0),
    "open": (0.197, -38.2, -16.0), "close": (0.137, -44.3, -22.0), "select": (0.120, -46.0, -22.0), "win": (0.777, -34.3, -14.0),
    "yourTurn": (0.627, -37.8, -16.5),
    "effect_airhorn": (1.310, -26.2, -9.0), "effect_applause": (2.616, -44.0, -20.0), "effect_crickets": (2.525, -47.0, -25.0),
    "effect_drumroll": (1.944, -33.2, -6.0), "effect_rimshot": (0.816, -29.3, -7.0), "effect_trombone": (2.561, -29.1, -15.0),
}

# F minor / Ab major pitches
F5, AB5, C6, EB6, F6, AB6, C7 = 698.46, 830.61, 1046.5, 1244.5, 1396.9, 1661.2, 2093.0


# ---- building blocks -------------------------------------------------------------------------------------------------
def mono(x):
    return x.mean(axis=1) if x.ndim == 2 else x


def lowpass(x, hz, order=4):
    f = np.fft.rfft(x)
    fr = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(f / (1 + (fr / hz) ** order), len(x))


def highpass(x, hz, order=4):
    f = np.fft.rfft(x)
    fr = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(f * (1 - 1 / (1 + (fr / hz) ** order)), len(x))


def band_noise(dur, fc, width=1.0, seed=1, decay=None):
    """Noise through a band around fc (width in octaves), with a fast exponential decay."""
    n = int(dur * SR)
    nz = np.random.default_rng(seed).standard_normal(n)
    y = fx.stft_filter(nz, lambda tc, fr: np.exp(-np.log(np.maximum(fr[None, :], 1) / fc) ** 2 / (2 * (width * 0.5) ** 2)) * np.ones((len(tc), 1)), win=1024)
    t = np.arange(n) / SR
    y *= np.exp(-t / (decay or dur / 3)) * np.minimum(t / 0.002, 1)
    return y / max(np.abs(y).max(), 1e-9)


def saw_add(freq, dur, detune=(0.0,), cut=6000.0, bend=None, vib=None):
    """Additive saw stack. freq may bend by a factor over the note (bend) and wobble (vib = depth in cents, rate Hz)."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = np.full(n, float(freq))
    if bend:
        f = f * bend ** (t / dur)
    if vib:
        f = f * 2 ** (vib[0] * np.minimum(t / (dur * 0.5), 1) * np.sin(2 * np.pi * vib[1] * t) / 1200)
    nh = max(int(min(cut, SR / 2 - 500) / float(np.min(f))), 1)
    y = np.zeros(n)
    for c in detune:
        ph = np.cumsum(f * 2 ** (c / 1200)) / SR * 2 * np.pi
        for h in range(1, nh + 1):
            y += np.sin(h * ph) / h
    return y / len(detune)


def env_ad(n, att=0.002, dec=0.1, rel=0.01):
    t = np.arange(n) / SR
    e = np.exp(-t / dec) * np.minimum(t / att, 1)
    k = min(int(rel * SR), n)
    e[-k:] *= np.linspace(1, 0, k)
    return e


def pluck(freq, dur, dec=0.09, gain=1.0, cut=7000.0, detune=(-9, 0, 9), bright=0.5):
    """A saw pluck whose brightness dies away with the note (two layers: a bright short one and a mellow one)."""
    n = int(dur * SR)
    a = saw_add(freq, dur, detune, cut) * env_ad(n, 0.001, dec * 0.4)
    b = saw_add(freq, dur, detune, min(cut, 2200.0)) * env_ad(n, 0.001, dec)
    return (bright * a + (1 - bright) * b) * gain


def tone(freq, dur, gain=1.0, dec=None, glide=None):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = freq * (glide ** (t / dur)) if glide else np.full(n, freq)
    ph = np.cumsum(f) / SR * 2 * np.pi
    return np.sin(ph) * env_ad(n, 0.002, dec or dur / 3, 0.01) * gain


def put(buf, x, t0):
    x = mono(x)
    s = int(round(t0 * SR))
    n = min(len(x), len(buf) - s)
    if n > 0 and s >= 0:
        buf[s:s + n] += x[:n]


def echo(x, delay_s, mix, fb=0.5, taps=4):
    y = x.copy()
    d = int(delay_s * SR)
    for k in range(1, taps + 1):
        if k * d >= len(x):
            break
        y[k * d:] += x[:len(x) - k * d] * mix * fb ** (k - 1)
    return y


def room(x, rt60=0.35, wet=0.2, seed=5):
    n = int(rt60 * 1.2 * SR)
    t = np.arange(n) / SR
    ir = np.random.default_rng(seed).standard_normal(n) * np.exp(-6.9 * t / rt60)
    ir = lowpass(ir, 5000, 2)
    ir /= np.sqrt(np.sum(ir ** 2))
    m = len(x) + n
    w = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)[:len(x)]
    return x + wet * 4.0 * w


def thump(f0=160.0, f1=52.0, dur=0.12, gain=1.0, drive=1.6):
    return mono(fx.kick(dur, f0, f1, dur / 4, drive, gain, 0.15))


# ---- the sounds ----------------------------------------------------------------------------------------------------
def deal(n):
    y = np.zeros(n)
    notes = [F5, AB5, C6, EB6, F6, AB6]
    for i, f in enumerate(notes):
        t0 = i * 0.058
        put(y, band_noise(0.04, 2400 + i * 260, 1.4, seed=10 + i, decay=0.012) * 0.8, t0)
        put(y, tone(f, 0.05, 0.25, 0.02), t0)
    put(y, thump(120, 50, 0.14, 0.55), 0.3)
    return y


def card(n):
    y = np.zeros(n)
    put(y, band_noise(0.09, 2600, 1.6, seed=21, decay=0.03) * 0.9, 0.0)
    put(y, tone(1800, 0.02, 0.5, 0.006), 0.0)
    put(y, pluck(C6, 0.09, 0.04, 0.35), 0.015)
    return y


def play(n):
    y = np.zeros(n)
    put(y, thump(170, 55, 0.13, 0.9), 0.0)
    put(y, band_noise(0.1, 1700, 1.5, seed=31, decay=0.035) * 0.8, 0.0)
    put(y, mono(fx.zap(0.1, 500, 2200, 0.3, "sine")) , 0.07)
    return y


def point(n):
    y = np.zeros(n)
    put(y, pluck(C6, 0.1, 0.05, 0.8), 0.0)
    put(y, pluck(1568.0, 0.12, 0.06, 0.8), 0.055)
    put(y, mono(fx.fm_bell(3136.0, 0.1, 0.25, 3.0, 2.0, 0.04)), 0.055)
    return y


def lose(n):
    y = np.zeros(n)
    m = int(0.28 * SR)
    w = saw_add(300, 0.28, (-10, 0, 10), 3000, bend=0.38)
    w = lowpass(w, 1100, 2) * env_ad(m, 0.004, 0.14, 0.03)
    put(y, w, 0.0)
    put(y, tone(120, 0.28, 0.5, 0.12, glide=0.4), 0.0)
    return y


def notify(n):
    y = np.zeros(n)
    put(y, mono(fx.fm_bell(AB6, 0.5, 0.9, 3.5, 2.5, 0.16)), 0.0)
    put(y, mono(fx.fm_bell(C7, 0.55, 0.8, 3.5, 2.5, 0.18)), 0.085)
    y = echo(y, 0.19, 0.32, 0.5, 3)
    return room(y, 0.4, 0.12)


def confirm(n):
    y = np.zeros(n)
    put(y, band_noise(0.02, 3400, 1.2, seed=41, decay=0.006) * 0.6, 0.0)
    put(y, thump(200, 80, 0.06, 0.35), 0.0)
    for f in (AB5, C6, EB6):
        put(y, pluck(f, 0.25, 0.1, 0.55), 0.02)
    put(y, mono(fx.fm_bell(C7, 0.35, 0.6, 3.5, 2.5, 0.12)), 0.1)
    return room(echo(y, 0.16, 0.25, 0.5, 2), 0.3, 0.1)


def denied(n):
    y = np.zeros(n)
    for i, f in enumerate((196.0, 174.6)):
        m = int(0.09 * SR)
        w = saw_add(f, 0.09, (-14, 0, 14), 2400)
        w = np.tanh(2.0 * lowpass(w, 900, 2)) * env_ad(m, 0.002, 0.07, 0.01)
        put(y, w, i * 0.095)
    return y


def sweep(n, up, dur, f0, f1, seed):
    nz = np.random.default_rng(seed).standard_normal(int(dur * SR))
    p = np.linspace(0, 1, len(nz))
    y = fx.stft_filter(nz, lambda tc, fr: np.exp(-np.log(np.maximum(fr[None, :], 1) / (f0 * (f1 / f0) ** np.clip(tc / dur, 0, 1))[:, None]) ** 2 / 0.8), win=1024)
    y *= (p if up else (1 - p)) ** 0.7
    return y / max(np.abs(y).max(), 1e-9)


def open_(n):
    y = np.zeros(n)
    put(y, sweep(n, True, 0.17, 600, 3200, 51) * 0.9, 0.0)
    put(y, tone(170, 0.14, 0.4, 0.06, glide=1.7), 0.0)
    put(y, thump(130, 60, 0.07, 0.4), 0.13)
    return y


def close(n):
    y = np.zeros(n)
    put(y, sweep(n, False, 0.11, 3000, 700, 52) * 0.9, 0.0)
    put(y, thump(150, 62, 0.07, 0.5), 0.0)
    return y


def select(n):
    y = np.zeros(n)
    put(y, band_noise(0.03, 3200, 1.3, seed=61, decay=0.01) * 0.6, 0.0)
    put(y, pluck(C6, 0.08, 0.035, 0.6), 0.0)
    return y


def win(n):
    y = np.zeros(n)
    for i, f in enumerate((AB5, C6, EB6, AB6)):
        put(y, pluck(f, 0.18, 0.08, 0.7), 0.07 * i)
    chord = sum(pluck(f, 0.5, 0.25, 0.6) for f in (AB5, C6, EB6, AB6, C7 / 2 * 2))
    put(y, chord, 0.3)
    put(y, mono(fx.fm_bell(AB6 * 2, 0.45, 0.5, 3.5, 2.5, 0.15)), 0.3)
    put(y, thump(200, 55, 0.2, 0.7), 0.3)
    put(y, sweep(n, True, 0.28, 800, 9000, 71) * 0.4, 0.0)
    return room(echo(y, 0.234, 0.2, 0.5, 2), 0.5, 0.14)


def your_turn(n):
    y = np.zeros(n)
    put(y, thump(180, 60, 0.1, 0.5), 0.0)
    put(y, pluck(AB5, 0.3, 0.14, 0.7), 0.0)
    put(y, pluck(EB6, 0.35, 0.16, 0.7), 0.117)
    put(y, mono(fx.fm_bell(EB6 * 2, 0.4, 0.35, 3.5, 2.5, 0.14)), 0.117)
    return room(echo(y, 0.234, 0.3, 0.5, 2), 0.45, 0.12)


def airhorn(n):
    """Club air horn: three stabs of a detuned saw stack, the last one long and dipping, plus a fall at the end."""
    y = np.zeros(n)
    for i, (t0, d) in enumerate(((0.0, 0.17), (0.2, 0.17), (0.4, 0.87))):
        m = int(d * SR)
        f = 466.2
        parts = saw_add(f, d, (-22, -8, 8, 22), 3200, bend=0.97 if i == 2 else 0.995)
        parts += 0.55 * saw_add(f * 1.5, d, (-6, 6), 2400, bend=0.97 if i == 2 else 0.995)
        parts += 0.5 * saw_add(f / 2, d, (-5, 5), 1200)
        w = np.tanh(1.8 * parts / 2) * env_ad(m, 0.012, 10.0, 0.05)
        if i == 2:
            w *= np.concatenate([np.ones(m // 3), np.linspace(1, 0.8, m - m // 3)])
        put(y, w, t0)
    put(y, thump(120, 40, 0.3, 0.7), 0.0)
    put(y, mono(fx.zap(0.25, 900, 120, 0.25, "sine")), 1.05)
    return room(y, 0.4, 0.1)


def applause(n):
    y = np.zeros(n)
    r = np.random.default_rng(81)
    for i in range(260):
        d = r.random() ** 1.5 * 2.2
        put(y, band_noise(0.04, 900 + r.random() * 2600, 1.6, seed=100 + i, decay=0.012) * (0.25 + 0.6 * r.random()), d)
    swell = sweep(n, True, 0.35, 500, 6000, 82)
    put(y, swell * 0.3, 0.0)
    y += np.pad(lowpass(np.random.default_rng(83).standard_normal(n), 1800, 2) * 0.03 * np.exp(-np.arange(n) / SR / 1.2), (0, 0))
    chord = sum(pluck(f, 0.5, 0.2, 0.5) for f in (AB5, C6, EB6, AB6))
    put(y, chord, 0.35)
    put(y, thump(180, 52, 0.2, 0.6), 0.35)
    return room(y, 0.6, 0.14)


def crickets(n):
    """Record-stop, then crickets."""
    y = np.zeros(n)
    m = int(0.45 * SR)
    t = np.arange(m) / SR
    f = 330.0 * np.exp(-t / 0.09)
    ph = np.cumsum(f) / SR * 2 * np.pi
    w = sum(np.sin(h * ph) / h for h in (1, 2, 3, 4)) * np.exp(-t / 0.18) * 0.5
    put(y, w, 0.0)
    put(y, band_noise(0.3, 6000, 2.0, seed=91, decay=0.08) * 0.25, 0.0)
    for g in range(5):
        for k in range(3):
            c = tone(4400, 0.035, 0.6, 0.02) * (1 + 0.5 * np.sin(2 * np.pi * 90 * np.arange(int(0.035 * SR)) / SR))
            put(y, c, 0.62 + g * 0.38 + k * 0.06 + (g % 2) * 0.08)
    return y


def drumroll(n):
    """Accelerating snare roll under a riser, then the drop: kick, sub, clap and a long crash."""
    y = np.zeros(n)
    t = 0.0
    i = 0
    while t < 1.5:
        p = t / 1.5
        v = 0.25 + 0.75 * p ** 1.3
        put(y, band_noise(0.07, 2300, 1.4, seed=200 + i, decay=0.03) * v * 0.8, t)
        put(y, tone(190, 0.05, 0.3 * v, 0.02), t)
        t += 0.13 - 0.095 * p
        i += 1
    put(y, mono(fx.riser(1.5, 300, 9000, 1.8, seed=210, gain=0.5)), 0.0)
    put(y, mono(fx.kick(0.4, 220, 46, 0.14, 2.2, 1.0, 0.5)), 1.5)
    put(y, mono(fx.s808(46.2, 0.43, gain=0.8)), 1.5)
    put(y, mono(fx.clap(1.0, 211)) * 2.0, 1.5)
    put(y, mono(fx.hat(0.3, 1.0, 212, True)) * 0.5, 1.5)
    return y


def rimshot(n):
    """Ba-dum-tss: kick, low 808 tom, clap and crash."""
    y = np.zeros(n)
    put(y, mono(fx.kick(0.25, 210, 55, 0.1, 2.0, 1.0, 0.5)), 0.0)
    put(y, mono(fx.s808(98.0, 0.3, glide=0.05, gain=0.9)), 0.17)
    put(y, mono(fx.clap(1.0, 221)) * 2.2, 0.36)
    put(y, mono(fx.hat(0.4, 1.0, 222, True)) * 0.6, 0.36)
    put(y, band_noise(0.45, 7000, 2.0, seed=223, decay=0.18) * 0.35, 0.36)
    return y


def trombone(n):
    """Sad trombone as a wah bass: four falling saw notes whose filter opens and closes, the last one bending down."""
    y = np.zeros(n)
    spec = ((311.1, 0.0, 0.38), (293.7, 0.4, 0.38), (277.2, 0.8, 0.38), (261.6, 1.2, 1.3))
    for i, (f, t0, d) in enumerate(spec):
        last = i == 3
        w = saw_add(f, d, (-12, 0, 12), 3500, bend=0.9 if last else 0.985, vib=(22, 6.0) if last else None)
        w += 0.8 * tone(f / 2, d, 1.0, 10.0)
        put(y, w * env_ad(len(w), 0.03, 10.0, 0.06), t0)
    cut = np.zeros(n)
    tt = np.arange(n) / SR
    for f, t0, d in spec:
        k = np.clip((tt - t0) / d, 0, 1)
        cut += np.sin(np.pi * k) ** 1.5 * ((tt >= t0) & (tt < t0 + d))
    y = fx.stft_filter(y, lambda tc, fr: 1.0 / (1.0 + (fr[None, :] / (350 + 2200 * np.interp(tc, tt, cut))[:, None]) ** 4), win=1024)
    return np.tanh(1.4 * y)


MAKERS = {"deal": deal, "card": card, "play": play, "point": point, "lose": lose, "notify": notify, "confirm": confirm,
          "denied": denied, "open": open_, "close": close, "select": select, "win": win, "yourTurn": your_turn,
          "effect_airhorn": airhorn, "effect_applause": applause, "effect_crickets": crickets, "effect_drumroll": drumroll,
          "effect_rimshot": rimshot, "effect_trombone": trombone}


def finish(x, name):
    """Highpass, level to the target RMS (peak-capped), fade the end."""
    length, rms, ceiling = TARGETS[name]
    n = int(round(length * SR))
    x = x[:n] if len(x) >= n else np.concatenate([x, np.zeros(n - len(x))])
    x = highpass(x, 30.0, 2)
    k = min(int(0.04 * SR), n // 4)
    x[-k:] *= np.linspace(1, 0, k) ** 2
    g = 10 ** (rms / 20) / max(np.sqrt(np.mean(x ** 2)), 1e-9)
    g = min(g, 10 ** (ceiling / 20) / max(np.abs(x).max(), 1e-9))
    return x * g


def write_ogg(x, path):
    with tempfile.TemporaryDirectory() as d:
        wav = os.path.join(d, "x.wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "4", "-fflags", "+bitexact", "-flags:a", "+bitexact", path], check=True)


def main():
    names = sys.argv[1:] or list(MAKERS)
    for name in names:
        n = int(round(TARGETS[name][0] * SR)) + int(0.5 * SR)
        x = finish(MAKERS[name](n), name)
        write_ogg(x, os.path.join(OUT, name + ".ogg"))
        print(f"{name:16} {len(x) / SR:.3f} s  peak {20 * np.log10(np.abs(x).max()):6.1f}  rms {20 * np.log10(np.sqrt(np.mean(x ** 2))):6.1f}")


if __name__ == "__main__":
    main()
