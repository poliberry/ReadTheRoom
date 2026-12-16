"""numpy synthesis for the parts LMMS is awkward at: risers, impacts, 808s, sweeps, zaps and the like.
Everything returns float64 stereo arrays (n, 2) at 44.1 kHz and is deterministic (seeded generators)."""
import numpy as np

SR = 44100


def _rng(seed):
    return np.random.default_rng(seed)


def tt(n):
    return np.arange(n) / SR


def stereo(x, width=0.0):
    """Mono -> stereo; a tiny Haas delay spreads it when width > 0 (in ms)."""
    if width <= 0:
        return np.stack([x, x], axis=1)
    d = int(width * SR / 1000)
    r = np.concatenate([np.zeros(d), x[:len(x) - d]])
    return np.stack([x, r], axis=1)


def place(buf, x, start):
    """Add x into buf at sample start (clipped to the buffer)."""
    if start >= len(buf):
        return
    s = max(start, 0)
    cut = s - start
    n = min(len(x) - cut, len(buf) - s)
    if n > 0:
        buf[s:s + n] += x[cut:cut + n]


def stft_filter(x, mask_fn, win=2048):
    """Apply a time-varying magnitude mask mask_fn(t_seconds, freqs) -> gains (frames, bins) with overlap-add."""
    hop = win // 4
    n = len(x)
    pad = np.concatenate([np.zeros(win), x, np.zeros(win)])
    w = np.sqrt(np.hanning(win + 1)[:win])
    frames = 1 + (len(pad) - win) // hop
    idx = np.arange(win)[None, :] + hop * np.arange(frames)[:, None]
    spec = np.fft.rfft(pad[idx] * w, axis=1)
    centres = (hop * np.arange(frames) + win / 2 - win) / SR
    gains = mask_fn(centres, np.fft.rfftfreq(win, 1 / SR))
    seg = np.fft.irfft(spec * gains, win, axis=1) * w
    out = np.zeros(len(pad))
    np.add.at(out, idx, seg)
    out /= 2.0
    return out[win:win + n]


def riser(dur, f0=300.0, f1=9000.0, curve=2.0, seed=1, gain=1.0, fall=False, pitch=None, width=True):
    """White noise whose high-pass corner sweeps f0 -> f1 while it swells; fall=True mirrors it in time."""
    n = int(dur * SR)
    r = _rng(seed)
    chans = []
    for c in range(2):
        nz = r.standard_normal(n)

        def mask(tc, fr, f0=f0, f1=f1):
            p = np.clip(tc / dur, 0, 1) ** 1.0
            fc = f0 * (f1 / f0) ** p
            return 1.0 / (1.0 + (fc[:, None] / np.maximum(fr[None, :], 1.0)) ** 4)

        chans.append(stft_filter(nz, mask))
    x = np.stack(chans, axis=1)
    p = np.linspace(0, 1, n)
    env = p ** curve
    x *= env[:, None]
    if pitch:
        # a rising sine under the noise: the "whoosh" gets a note
        ph = np.cumsum(pitch[0] * (pitch[1] / pitch[0]) ** p) / SR * 2 * np.pi
        x += stereo(np.sin(ph) * env * 0.5, 0.4)
    x[-int(0.004 * SR):] *= np.linspace(1, 0, int(0.004 * SR))[:, None]
    if fall:
        x = x[::-1]
    return x * gain / max(np.abs(x).max(), 1e-9)


def s808(freq, dur, glide=0.045, drive=2.2, gain=1.0, start_mul=2.6, slide_to=None, slide_at=0.5):
    """Tuned 808: a sine that drops from start_mul*freq to freq, soft-clipped for harmonics. slide_to bends the tail."""
    n = int(dur * SR)
    t = tt(n)
    f = freq + (freq * (start_mul - 1)) * np.exp(-t / glide)
    if slide_to:
        k = np.clip((t - slide_at * dur) / (0.25 * dur), 0, 1)
        f = f * (slide_to / freq) ** (k * k * (3 - 2 * k))
    ph = np.cumsum(f) / SR * 2 * np.pi
    env = np.exp(-t / (dur * 0.45)) * np.minimum(t / 0.003, 1.0)
    env[-int(0.02 * SR):] *= np.linspace(1, 0, int(0.02 * SR))
    y = np.tanh(drive * np.sin(ph)) * env
    return stereo(y * gain)


def impact(dur=1.8, f0=70.0, gain=1.0, seed=3, tail_noise=True):
    """Cinematic-club hit: sub boom with a downward pitch drop, a noise burst and a dark rumble tail."""
    n = int(dur * SR)
    t = tt(n)
    f = 38 + (f0 - 38) * np.exp(-t / 0.18)
    ph = np.cumsum(f) / SR * 2 * np.pi
    boom = np.sin(ph) * np.exp(-t / (dur * 0.33))
    r = _rng(seed)
    nz = r.standard_normal((n, 2))
    burst = stft_filter(nz[:, 0], lambda tc, fr: 1 / (1 + (fr[None, :] / 3500.0) ** 2) * np.ones((len(tc), 1)))
    burst = np.stack([burst, stft_filter(nz[:, 1], lambda tc, fr: 1 / (1 + (fr[None, :] / 3500.0) ** 2) * np.ones((len(tc), 1)))], axis=1)
    burst *= np.exp(-t / 0.25)[:, None] * 0.55
    click = np.exp(-t / 0.004) * np.sin(2 * np.pi * 180 * t) * 0.6
    y = stereo(np.tanh(1.6 * boom) * 0.9 + click) + burst
    if tail_noise:
        rum = stft_filter(nz[:, 0] * 0.5, lambda tc, fr: 1 / (1 + (fr[None, :] / 220.0) ** 4) * np.ones((len(tc), 1)))
        y += stereo(rum * np.exp(-t / (dur * 0.4)) * 1.2, 0.5)
    y[-int(0.03 * SR):] *= np.linspace(1, 0, int(0.03 * SR))[:, None]
    return y * gain / np.abs(y).max()


def reverse_crash(dur=1.6, seed=5, gain=1.0):
    """A cymbal-ish noise swell that ends abruptly on the beat."""
    n = int(dur * SR)
    r = _rng(seed)
    out = []
    for c in range(2):
        nz = r.standard_normal(n)
        out.append(stft_filter(nz, lambda tc, fr: 1 / (1 + (2500.0 / np.maximum(fr[None, :], 1)) ** 3) * np.ones((len(tc), 1))))
    x = np.stack(out, axis=1)
    p = np.linspace(0, 1, n)
    x *= (p ** 2.2)[:, None]
    return x * gain / max(np.abs(x).max(), 1e-9)


def zap(dur=0.25, f0=4000.0, f1=300.0, gain=1.0, wave="saw"):
    """Laser-style pitch sweep."""
    n = int(dur * SR)
    p = np.linspace(0, 1, n)
    f = f0 * (f1 / f0) ** p
    ph = np.cumsum(f) / SR
    y = (2 * (ph % 1.0) - 1) if wave == "saw" else np.sin(2 * np.pi * ph)
    y *= np.exp(-p * 4) * np.minimum(np.arange(n) / 80, 1)
    return stereo(y * gain, 0.3)


def fm_bell(freq, dur, gain=1.0, ratio=3.5, index=3.0, decay=None):
    """Glassy FM pluck for chimes and coin sounds."""
    n = int(dur * SR)
    t = tt(n)
    decay = decay or dur / 4
    ix = index * np.exp(-t / (decay * 0.7))
    y = np.sin(2 * np.pi * freq * t + ix * np.sin(2 * np.pi * freq * ratio * t)) * np.exp(-t / decay)
    y *= np.minimum(t / 0.002, 1)
    return stereo(y * gain, 0.2)


def supersaw(freq, dur, gain=1.0, detune=14.0, voices=7, cutoff=None, att=0.003, rel=0.08, sus=1.0, decay=None, seed=0):
    """Band-limited-ish saw stack (additive up to Nyquist/cutoff), stereo-spread."""
    n = int(dur * SR)
    t = tt(n)
    r = _rng(seed + int(freq))
    L = np.zeros(n)
    R = np.zeros(n)
    offs = np.linspace(-detune, detune, voices)
    for i, c in enumerate(offs):
        f = freq * 2 ** (c / 1200)
        ph0 = r.random()
        k = np.arange(1, int(min(cutoff or 9000, SR / 2 - 1000) / f) + 1)
        y = np.zeros(n)
        for h in k:
            y += np.sin(2 * np.pi * h * (f * t + ph0)) / h
        pan = (i / (voices - 1)) if voices > 1 else 0.5
        L += y * np.cos(pan * np.pi / 2)
        R += y * np.sin(pan * np.pi / 2)
    env = np.minimum(t / att, 1.0)
    if decay:
        env = env * (sus + (1 - sus) * np.exp(-t / decay))
    k = int(rel * SR)
    env[-k:] *= np.linspace(1, 0, k)
    y = np.stack([L, R], axis=1) * env[:, None]
    return y * gain / voices * 2.2


def clap(gain=1.0, seed=7, dur=0.25):
    n = int(dur * SR)
    r = _rng(seed)
    t = tt(n)
    env = np.zeros(n)
    for d in (0.0, 0.011, 0.023):
        k = int(d * SR)
        env[k:] += np.exp(-(t[:n - k]) / 0.006) * 0.8
    env += np.exp(-np.maximum(t - 0.03, 0) / 0.05) * (t > 0.03) * 0.9
    out = []
    for c in range(2):
        nz = r.standard_normal(n)
        out.append(stft_filter(nz, lambda tc, fr: np.exp(-np.log(np.maximum(fr[None, :], 1) / 1500.0) ** 2 / 1.1) * np.ones((len(tc), 1))))
    return np.stack(out, axis=1) * env[:, None] * gain / 3.0


def kick(dur=0.35, f0=210.0, f1=48.0, decay=0.11, drive=2.0, gain=1.0, click=0.5):
    n = int(dur * SR)
    t = tt(n)
    f = f1 + (f0 - f1) * np.exp(-t / 0.028)
    ph = np.cumsum(f) / SR * 2 * np.pi
    env = np.exp(-t / decay)
    y = np.tanh(drive * np.sin(ph)) * env
    y += click * np.exp(-t / 0.002) * np.sin(2 * np.pi * 1800 * t)
    y[-int(0.01 * SR):] *= np.linspace(1, 0, int(0.01 * SR))
    return stereo(y * gain)


def hat(dur=0.06, gain=1.0, seed=11, open_=False):
    n = int((0.3 if open_ else dur) * SR)
    t = tt(n)
    r = _rng(seed)
    nz = r.standard_normal(n)
    y = stft_filter(nz, lambda tc, fr: 1 / (1 + (6500.0 / np.maximum(fr[None, :], 1)) ** 4) * np.ones((len(tc), 1)))
    y *= np.exp(-t / (0.09 if open_ else 0.014))
    y[-int(0.005 * SR):] *= np.linspace(1, 0, int(0.005 * SR))
    return stereo(y * gain, 0.1)


def softclip(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)
