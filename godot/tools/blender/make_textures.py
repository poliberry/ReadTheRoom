"""Makes the table's tiling surface textures (felt, leather, wood) with numpy, into
godot/table/models/tex/. All are generated from filtered noise (periodic, so they tile):

    python3 godot/tools/blender/make_textures.py && godot --headless --import --path godot

  felt_normal.png     matted wool fibres (tangent-space normal map)
  leather_normal.png  pebbled leather grain with fine creases (normal map)
  wood.png            straight-grained hardwood: R = tone (multiplied by the theme's colour),
                      G = roughness variation, B = pore/streak mask; the grain runs along U

and the room's (tools/blender/make_room.py models it):

  damask.png          wallpaper: R = the printed motif (half-drop repeat), G = paper texture
  rug.png             the rug under the table, as masks the theme colours: R = border bands,
                      G = ornament, B = wear
  city.png            the night outside the window (sRGB, drawn emissive)
  paintings.png       four pictures for the frames, 2 x 2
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


def blur(a, r):
    """Gaussian blur (periodic), radius r pixels, on a 2D or 3D array."""
    h, w = a.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    k = np.exp(-2 * (np.pi * r) ** 2 * (fx ** 2 + fy ** 2))
    if a.ndim == 2:
        return np.real(np.fft.ifft2(np.fft.fft2(a) * k))
    return np.dstack([np.real(np.fft.ifft2(np.fft.fft2(a[..., c]) * k)) for c in range(a.shape[2])])


def damask():
    # a flower-and-scroll motif mirrored left-right, in a half-drop repeat: one tile holds a full
    # motif in the middle and quarter motifs at the corners
    w, h = 256, 512
    y, x = np.mgrid[0:h, 0:w].astype(float)

    def motif(cx, cy):
        dx = np.abs(x - cx) / 128.0  # mirrored
        dy = (y - cy) / 256.0
        r = np.hypot(dx, dy * 0.9)
        a = np.arctan2(dy, dx + 1e-9)
        flower = r < 0.16 + 0.07 * np.cos(6 * a)
        heart = np.hypot(dx * 1.3, dy + 0.02) < 0.06
        stem = (np.abs(dx - 0.03 * np.sin(dy * 9)) < 0.012) & (np.abs(dy) < 0.42)
        # scrolls: two curling leaves either side, above and below
        out = np.zeros_like(r, bool)
        for sy in (-1, 1):
            lx, ly = dx - 0.22, dy - sy * 0.26
            lr = np.hypot(lx, ly * 1.4)
            out |= (lr < 0.13) & (lr > 0.08 + 0.025 * np.cos(np.arctan2(ly, lx) * 3)) & (lx * sy * ly < 0.012)
            out |= np.hypot(dx - 0.1, dy - sy * 0.4) < 0.035
        return (flower & ~heart) | stem | out

    m = motif(128, 256)
    for cx, cy in ((0, 0), (256, 0), (0, 512), (256, 512)):
        m |= motif(cx, cy)
    mask = blur(m.astype(float), 1.2)
    paper = noise(h, w, 40, 120) * 0.5 + noise(h, w, 4, 12) * 0.5
    img = np.dstack([np.clip(mask, 0, 1), np.clip(0.5 + paper * 0.5, 0, 1), np.zeros_like(mask)])
    save("damask.png", (img * 255).round().astype(np.uint8))


def rug():
    w, h = 1024, 768
    y, x = np.mgrid[0:h, 0:w].astype(float)
    u = (x + 0.5) / w
    v = (y + 0.5) / h
    # distance in from the nearest edge, in rug-heights
    edge = np.minimum(np.minimum(u, 1 - u) * w / h, np.minimum(v, 1 - v))
    bands = np.zeros_like(u)
    bands[edge < 0.15] = 0.55  # the main border
    bands[(edge > 0.02) & (edge < 0.035)] = 1.0  # guard stripes
    bands[(edge > 0.135) & (edge < 0.15)] = 1.0
    orn = np.zeros_like(u)
    # a running vine in the border
    t = np.where(np.minimum(u, 1 - u) * w / h < np.minimum(v, 1 - v), v * h / w * 14, u * 18)
    d = np.where(np.minimum(u, 1 - u) * w / h < np.minimum(v, 1 - v), np.minimum(u, 1 - u) * w / h, np.minimum(v, 1 - v))
    vine = np.abs(d - 0.085 - 0.025 * np.sin(t * np.pi * 2)) < 0.008
    flowers = np.hypot((np.mod(t, 1.0) - 0.5) * 0.07, d - 0.085) < 0.022
    orn[(edge > 0.035) & (edge < 0.135) & (vine | flowers)] = 1.0
    # the medallion and the corner pieces on the field
    cx, cy = (u - 0.5) * w / h, v - 0.5
    r = np.hypot(cx * 0.8, cy)
    a = np.arctan2(cy, cx)
    med = (r < 0.17 + 0.03 * np.cos(8 * a)) & ~((r > 0.1) & (r < 0.12)) & ~(r < 0.04)
    lob = np.hypot(np.abs(cx) * 0.8, np.abs(cy) - 0.22) < 0.04
    orn[med | (lob & (np.abs(cx) < 0.05))] = 1.0
    for sx in (-1, 1):
        for sy in (-1, 1):
            kx = sx * cx - (0.5 * w / h - 0.15)
            ky = sy * cy - 0.35
            rr = np.hypot(kx, ky)
            orn[(edge > 0.15) & (rr < 0.17) & (rr > 0.13 + 0.02 * np.cos(np.arctan2(ky, kx) * 6))] = 1.0
    # an allover lattice on the field, faint
    lattice = (np.abs(np.sin((cx + cy) * 40)) < 0.12) | (np.abs(np.sin((cx - cy) * 40)) < 0.12)
    orn = np.maximum(orn, np.where((edge > 0.16) & lattice & (r > 0.2), 0.35, 0.0))
    orn = np.clip(blur(orn, 0.8), 0, 1)
    wear = np.clip(0.5 + noise(h, w, 2, 8) * 0.5 + noise(h, w, 60, 200) * 0.3, 0, 1)
    wear = np.maximum(wear, np.clip(1 - r * 2.4, 0, 1) * 0.6)  # walked on most round the table
    img = np.dstack([bands, orn, wear])
    save("rug.png", (np.clip(img, 0, 1) * 255).round().astype(np.uint8))


def city():
    w, h = 1024, 512
    y, x = np.mgrid[0:h, 0:w].astype(float)
    v = y / h
    sky = np.dstack([0.02 + 0.30 * v ** 3, 0.03 + 0.14 * v ** 3, 0.07 + 0.05 * v ** 2])  # sodium glow low down
    sky += blur(np.dstack([noise(h, w, 2, 6)] * 3), 4) * 0.012
    img = sky.copy()
    r = np.random.default_rng(11)

    def layer(base, gap, hmin, hmax, tone, lit, win, soft):
        top = np.full(w, h, float)
        lights = np.zeros((h, w, 3))
        xx = 0
        while xx < w:
            bw = int(r.integers(gap // 2, gap * 2))
            bh = r.uniform(hmin, hmax) * h
            top[xx:xx + bw] = h - base * h - bh
            # windows: a grid on each building, some lit warm, a few cool
            for wy in np.arange(h - base * h - bh + win * 2, h - base * h - win, win * 2.2):
                for wx in np.arange(xx + win, xx + bw - win, win * 2.0):
                    if r.random() < lit:
                        c = np.array([1.0, 0.72, 0.38]) if r.random() < 0.8 else np.array([0.65, 0.8, 1.0])
                        c = c * r.uniform(0.35, 1.0)
                        y0, x0 = int(wy), int(wx)
                        lights[y0:y0 + max(1, int(win)), x0:x0 + max(1, int(win * 0.9))] = c
            if r.random() < 0.2:  # a red beacon on the roof
                lights[max(0, int(top[xx] - 3)):int(top[xx]), xx + bw // 2:xx + bw // 2 + 3] = [1.0, 0.1, 0.05]
            xx += bw + int(r.integers(0, 3))
        body = (y >= top[None, :].repeat(h, 0)).astype(float)
        body = blur(body, soft) if soft else body
        lights = blur(lights, soft * 0.7) * 1.4 if soft else lights
        return body, lights, tone

    # far to near: each nearer layer darker and sharper
    for base, gap, hmin, hmax, tone, lit, win, soft in (
            (0.18, 18, 0.12, 0.34, [0.06, 0.06, 0.1], 0.25, 2, 1.2),
            (0.08, 30, 0.10, 0.45, [0.03, 0.03, 0.05], 0.3, 3, 0.8),
            (0.0, 60, 0.15, 0.32, [0.012, 0.012, 0.02], 0.2, 5, 2.5)):
        body, lights, tone = layer(base, gap, hmin, hmax, tone, lit, win, soft)
        img = img * (1 - body[..., None]) + np.array(tone) * body[..., None] + lights
    # out-of-focus street lights below the sill
    for i in range(26):
        cx, cy, rad = r.uniform(0, w), r.uniform(0.86, 1.0) * h, r.uniform(5, 14)
        c = np.array([1.0, 0.62, 0.25]) if r.random() < 0.75 else np.array([0.5, 0.7, 1.0])
        disc = np.clip(rad - np.hypot(x - cx, y - cy), 0, 1.5) / 1.5
        img += disc[..., None] * c * r.uniform(0.2, 0.5)
    img = np.clip(img, 0, 1) ** (1 / 2.2)  # stored sRGB
    save("city.png", (img * 255).round().astype(np.uint8))


def paintings():
    s = 512
    y, x = np.mgrid[0:s, 0:s].astype(float) / s
    r = np.random.default_rng(23)
    strokes = lambda k: blur(np.dstack([noise(s, s, 8, 40, (1.0, 3.0))] * 3), 1.0) * k

    # a river at dusk: warm sky, dark hills, the light on the water
    a = np.dstack([0.85 - 0.5 * y, 0.5 - 0.35 * y, 0.32 - 0.1 * y])
    hills = y > 0.5 + 0.08 * np.sin(x * 7) + 0.04 * np.sin(x * 19 + 1)
    a[hills] = [0.12, 0.1, 0.08]
    water = y > 0.72
    a[water] = np.dstack([0.5 - 0.3 * y, 0.3 - 0.15 * y, 0.2 + 0 * y])[water]
    glint = water & (np.abs(x - 0.62) < 0.02 + 0.08 * (y - 0.72)) & (np.sin(y * 300) > 0.2)
    a[glint] = [0.95, 0.75, 0.45]
    a += np.hypot(x - 0.62, y - 0.4)[..., None] < 0.05
    a = np.clip(a + strokes(0.06), 0, 1)

    # colour fields, softly bleeding into each other
    b = np.zeros((s, s, 3))
    b[:] = [0.55, 0.12, 0.08]
    b[y < 0.38] = [0.85, 0.55, 0.15]
    b[y > 0.72] = [0.12, 0.08, 0.08]
    b = blur(b, 6) + strokes(0.05)

    # a big ace of hearts, an old print
    c = np.dstack([0.93 - 0.05 * y, 0.88 - 0.05 * y, 0.76 - 0.04 * y])
    hx, hy = (x - 0.5) * 2.4, -(y - 0.52) * 2.4
    heart = (hx ** 2 + hy ** 2 - 0.45) ** 3 - hx ** 2 * hy ** 3 < 0
    c[heart] = [0.72, 0.12, 0.1]
    for cx, cy, sgn in ((0.12, 0.13, 1), (0.88, 0.87, -1)):
        lx, ly = (x - cx) * sgn, (y - cy) * sgn
        ltr = ((np.abs(np.abs(lx) - (ly + 0.06) * 0.45) < 0.012) & (ly > -0.06) & (ly < 0.06)) | ((np.abs(ly - 0.015) < 0.01) & (np.abs(lx) < 0.03))
        c[ltr] = [0.72, 0.12, 0.1]
    border = (np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y)) > 0.04) & (np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y)) < 0.048)
    c[border] = [0.3, 0.25, 0.2]
    c = np.clip(c * (0.9 + 0.1 * noise(s, s, 2, 6)[..., None]) + strokes(0.015), 0, 1)

    # a deco sunburst
    d = np.zeros((s, s, 3))
    ang = np.arctan2(y - 0.95, x - 0.5)
    ray = np.sin(ang * 24) > 0
    d[:] = [0.07, 0.12, 0.14]
    d[ray] = [0.1, 0.2, 0.22]
    sun = np.hypot(x - 0.5, y - 0.95) < 0.32
    d[sun] = [0.85, 0.62, 0.25]
    d[np.hypot(x - 0.5, y - 0.95) < 0.24] = [0.93, 0.78, 0.42]
    d = np.clip(d + strokes(0.03), 0, 1)

    atlas = np.zeros((s * 2, s * 2, 3))
    atlas[:s, :s], atlas[:s, s:], atlas[s:, :s], atlas[s:, s:] = a, b, c, d
    save("paintings.png", (np.clip(atlas, 0, 1) ** (1 / 2.2) * 255).round().astype(np.uint8))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    felt()
    leather()
    wood()
    damask()
    rug()
    city()
    paintings()
