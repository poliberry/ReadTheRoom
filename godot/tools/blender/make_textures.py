"""Makes the table's tiling surface textures (felt, leather, wood) with numpy, into
godot/table/models/tex/. All are generated from filtered noise (periodic, so they tile):

    python3 godot/tools/blender/make_textures.py && godot --headless --import --path godot

  felt_normal.png     matted wool fibres (tangent-space normal map)
  leather_normal.png  pebbled leather grain with fine creases (normal map)
  wood.png            straight-grained hardwood: R = tone (multiplied by the theme's colour),
                      G = roughness variation, B = pore/streak mask; the grain runs along U
"""
import os

import numpy as np
from PIL import Image

OUT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "table", "models", "tex"))
rng = np.random.default_rng(7)


def noise(h, w, lo, hi, stretch=(1.0, 1.0)):
    """Band-passed white noise, periodic in both directions. lo..hi are in cycles per image;
    stretch scales the frequency axes (y, x): (4, 1) makes features 4x longer along x."""
    f = np.fft.fft2(rng.standard_normal((h, w)))
    fy = np.fft.fftfreq(h)[:, None] * h * stretch[0]
    fx = np.fft.fftfreq(w)[None, :] * w * stretch[1]
    r = np.hypot(fy, fx)
    band = np.exp(-((r - (lo + hi) / 2) / ((hi - lo) / 2 + 1e-6)) ** 2)
    n = np.real(np.fft.ifft2(f * band))
    return n / (np.abs(n).max() + 1e-9)


def normal_map(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.dstack([-dx, -dy, np.ones_like(height)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return ((n * 0.5 + 0.5) * 255).round().astype(np.uint8)


def save(name, arr):
    Image.fromarray(arr).save(os.path.join(OUT, name), optimize=True)
    print("wrote", name, arr.shape)


def felt():
    s = 512
    # short fibres lying every which way: fine noise stretched along a few directions, plus pilling
    h = noise(s, s, 60, 140) * 0.6
    h += noise(s, s, 30, 120, (3.0, 1.0)) * 0.5 + noise(s, s, 30, 120, (1.0, 3.0)) * 0.5
    h += noise(s, s, 6, 18) * 0.5
    save("felt_normal.png", normal_map(h, 1.6))


def leather():
    s = 512
    # pebbles: ridged mid-frequency noise (creases between rounded cells), with finer pores
    a = noise(s, s, 14, 30)
    b = noise(s, s, 20, 44)
    cells = 1.0 - np.minimum(np.abs(a), np.abs(b)) ** 0.6
    h = -cells * 1.0 + noise(s, s, 70, 150) * 0.12 + noise(s, s, 2, 6) * 0.5
    save("leather_normal.png", normal_map(h, 2.2))


def wood():
    h, w = 512, 1024
    y = np.linspace(0, 1, h, endpoint=False)[:, None]
    warp = noise(h, w, 1, 4, (1.0, 0.35)) * 0.9 + noise(h, w, 3, 9, (1.0, 0.2)) * 0.25
    rings = 0.5 + 0.5 * np.sin(np.pi * 2 * (y * 9 + warp))  # growth bands, wandering
    rings = rings ** 1.6
    streak = noise(h, w, 40, 160, (1.0, 0.04))  # long fine fibres along U
    pores = np.clip(noise(h, w, 60, 200, (1.0, 0.08)) * 2.2 - 0.9, 0, 1)  # dark open pores
    cloud = noise(h, w, 1, 3)
    tone = 0.74 + 0.20 * rings + 0.07 * streak + 0.08 * cloud - 0.22 * pores
    rough = 0.55 + 0.25 * pores - 0.12 * rings + 0.06 * streak
    img = np.dstack([np.clip(tone, 0, 1), np.clip(rough, 0, 1), np.clip(pores, 0, 1)])
    save("wood.png", (img * 255).round().astype(np.uint8))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    felt()
    leather()
    wood()
