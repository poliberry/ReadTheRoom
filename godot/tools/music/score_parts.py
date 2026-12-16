"""Note data for every stem. Pitches are MIDI numbers (C4 = 60); LMMS keys are 12 lower."""
import random
from lmmsgen import Track, voice, drumvoice, osc, env, STEP, TICKS_BAR

SWING = 3
rng = random.Random(4417)


def t(step, bar=0, swing=SWING, jitter=0):
    """Tick position of a 16th step inside a bar."""
    off = swing if int(step) % 2 == 1 else 0
    return bar * TICKS_BAR + int(step) * STEP + off + (rng.randint(-jitter, jitter) if jitter else 0)


def note(midi, step, bar, length16, vel=100, swing=SWING, jitter=0):
    return (midi - 12, max(t(step, bar, swing, jitter), 0), int(length16 * STEP), max(1, min(int(vel), 127)))


def drum(step, bar, vel=100, swing=SWING, key=69, length16=2):
    return (key - 12, t(step, bar, swing), length16 * STEP, max(1, min(int(vel), 127)))


# D minor lounge, 90 BPM, 8 bars: Dm9 | Dm9 | Gm9 | C9 | Fmaj9 | Bbmaj9 | Em7b5 A7b9 | Dm9
ROOTS = [38, 38, 43, 48, 41, 46, 40, 38]
ROOTS2 = {6: 45}
VOICE = [
    [53, 57, 60, 64],
    [53, 57, 60, 64],
    [58, 62, 65, 69],
    [58, 62, 64, 67],
    [57, 60, 64, 67],
    [62, 65, 69, 72],
    [55, 58, 62, 65],
    [53, 57, 60, 64],
]
VOICE2 = {6: [61, 64, 67, 70], 1: [55, 59, 60, 64]}

COMP = [
    [(0, 2), (3, 2), (6, 2), (10, 3), (13, 2)],
    [(0, 3), (5, 2), (8, 2), (11, 2), (14, 2)],
]


def keys(bars=8, vel=84):
    out = []
    for b in range(bars):
        pat = COMP[b % 2]
        for i, (s, ln) in enumerate(pat):
            v = VOICE[b]
            if b in VOICE2 and s >= 8:
                v = VOICE2[b]
            acc = vel + (8 if i in (0, 3) else -4)
            for j, m in enumerate(v):
                out.append(note(m, s, b, ln, acc + rng.randint(-5, 5), jitter=1))
                out[-1] = (out[-1][0], out[-1][1] + j, out[-1][2], out[-1][3])
    return [Track("keys", voice("rhodes"), out, vol=100, pan=-12, envelope=env(rel=0.25))]


def bass(bars=8, vel=100):
    out = []
    for b in range(bars):
        r = ROOTS[b]
        nxt = ROOTS[(b + 1) % bars]
        if b % 2 == 0:
            seq = [(0, 0, 3), (3, 0, 1), (6, 12, 2), (8, 0, 2), (10, 7, 2), (12, 0, 2)]
        else:
            seq = [(0, 0, 2), (2, 12, 1), (5, 0, 2), (8, 7, 2), (10, 10, 2), (12, 12, 2)]
        for s, iv, ln in seq:
            m = r + iv
            if b in ROOTS2 and s >= 8:
                m = ROOTS2[b] + (iv if iv < 12 else iv - 12)
            while m > 52:
                m -= 12
            out.append(note(m, s, b, ln, vel - (14 if iv else 0) + rng.randint(-6, 6)))
        appr = nxt + (1 if b % 2 else -1)
        while appr > 52:
            appr -= 12
        out.append(note(appr, 14, b, 2, vel - 18))
    return [Track("bass", voice("bass"), out, vol=105, envelope=env(rel=0.08))]


def pad(bars=8):
    out = []
    holds = {0: 2, 2: 1, 3: 1, 4: 1, 5: 1, 7: 1}
    for b, span in holds.items():
        for m in [ROOTS[b] + 12] + VOICE[b]:
            out.append((m - 12, b * TICKS_BAR, span * TICKS_BAR, 78))
    for m in [ROOTS[6]] + VOICE[6]:
        out.append((m - 12, 6 * TICKS_BAR, TICKS_BAR // 2, 78))
    for m in [45] + VOICE2[6]:
        out.append((m - 12, 6 * TICKS_BAR + TICKS_BAR // 2, TICKS_BAR // 2, 78))
    return [Track("pad", voice("pad"), out, vol=95, envelope=env(att=0.02, rel=0.9))]


LEAD = {
    0: [(2, 69, 2), (4, 72, 2), (6, 74, 5), (12, 75, 1), (13, 74, 3)],
    1: [(2, 72, 2), (4, 69, 3), (8, 67, 2), (10, 69, 2), (12, 72, 4)],
    2: [(0, 70, 3), (4, 74, 2), (6, 72, 2), (8, 70, 4), (14, 69, 2)],
    3: [(0, 67, 2), (2, 70, 2), (4, 72, 4), (10, 70, 2), (12, 67, 2), (14, 64, 2)],
    4: [(2, 72, 2), (4, 69, 2), (6, 72, 2), (8, 76, 6)],
    5: [(2, 74, 2), (4, 77, 2), (6, 76, 2), (8, 74, 4), (14, 72, 2)],
    6: [(0, 67, 3), (4, 70, 2), (6, 67, 2), (8, 73, 4), (12, 76, 2), (14, 75, 2)],
    7: [(0, 74, 6), (8, 72, 2), (10, 69, 2), (12, 65, 4)],
}


def lead(vel=96):
    out = []
    for b, ph in LEAD.items():
        for s, m, ln in ph:
            out.append(note(m, s, b, ln, vel + rng.randint(-8, 6), jitter=1))
    return [Track("lead", voice("trumpet"), out, vol=100, pan=14, envelope=env(att=0.01, rel=0.18))]


def drums_soft():
    kick, side, shk = "kick_soft", "sidestick", "shaker"
    k, s, h = [], [], []
    for b in range(8):
        for st in ([0, 10] if b % 2 == 0 else [0, 7, 10]):
            k.append(drum(st, b, 70 + rng.randint(-6, 4)))
        for st in (4, 12):
            s.append(drum(st, b, 62 + rng.randint(-6, 6)))
        for st in range(0, 16, 2):
            h.append(drum(st, b, (66 if st % 4 == 0 else 46) + rng.randint(-6, 6)))
    return [
        Track("kick", drumvoice(kick), k, vol=100),
        Track("side", drumvoice(side), s, vol=95),
        Track("shaker", drumvoice(shk), h, vol=80),
    ]


def drums_full():
    kk, sn, cl, hh, ho = ("kick_deep", "snare", "clap", "hat", "hat_open")
    k, s, c, h, o, tm = [], [], [], [], [], []
    for b in range(8):
        ks = [0, 6, 10] if b % 2 == 0 else [0, 3, 10, 13]
        for st in ks:
            k.append(drum(st, b, 110 - (10 if st in (3, 13) else 0) + rng.randint(-5, 5)))
        for st in (4, 12):
            s.append(drum(st, b, 108 + rng.randint(-4, 4)))
            c.append(drum(st, b, 60))
        for st in (7, 15):
            s.append(drum(st, b, 38 + rng.randint(-5, 5)))
        for st in range(16):
            v = 84 if st % 4 == 0 else (66 if st % 2 == 0 else 44)
            h.append(drum(st, b, v + rng.randint(-6, 6)))
        if b % 2 == 1:
            o.append(drum(14, b, 80))
    for st, m in ((12, 64), (13, 62), (14, 59), (15, 57)):
        tm.append(drum(st, 7, 96, key=m + 12))
    s.append(drum(14, 7, 90))
    s.append(drum(15, 7, 96))
    return [
        Track("kick", drumvoice(kk), k, vol=105),
        Track("snare", drumvoice(sn), s, vol=95),
        Track("clap", drumvoice(cl), c, vol=60),
        Track("hat", drumvoice(hh), h, vol=62),
        Track("open", drumvoice(ho), o, vol=60),
        Track("tom", drumvoice("tom_mid"), tm, vol=85),
    ]


def perc():
    shk, clv, wood, tom = "shaker", "clav", "wood", "conga"
    a, c, w, g = [], [], [], []
    for b in range(8):
        for st in range(16):
            a.append(drum(st, b, (74 if st % 4 == 2 else 40) + rng.randint(-6, 6)))
        for st in ([3, 6, 10, 13] if b % 2 == 0 else [2, 6, 11, 14]):
            c.append(drum(st, b, 82, key=69))
        for st in ([8] if b % 2 == 0 else [0, 9]):
            w.append(drum(st, b, 70, key=64))
        for st in ([12, 15] if b % 4 == 1 else [11]):
            g.append(drum(st, b, 66, key=81))
    return [
        Track("shaker", drumvoice(shk), a, vol=85),
        Track("clav", drumvoice(clv), c, vol=85),
        Track("wood", drumvoice(wood), w, vol=90),
        Track("conga", drumvoice(tom), g, vol=75),
    ]


def tension():
    out = []
    sets = [[50, 56, 60, 63], [49, 55, 59, 63], [47, 53, 58, 62], [50, 56, 58, 65]]
    for i, ch in enumerate(sets):
        for m in ch:
            out.append((m - 12, i * 2 * TICKS_BAR, 2 * TICKS_BAR, 80))
    drone = [(14, 0, 4 * TICKS_BAR, 100), (13, 4 * TICKS_BAR, 4 * TICKS_BAR, 100)]
    hb = []
    for b in range(8):
        for st, v in ((0, 100), (2, 70), (8, 80), (10, 56)):
            hb.append(drum(st, b, v, swing=0, key=57, length16=3))
    return [
        Track("strings", voice("tremolo"), out, vol=95, pan=0, envelope=env(att=0.05, rel=1.0)),
        Track("drone", osc(waves=(2, 3, 0), vols=(90, 40, 40), fine=(6, 9, 0)),
              drone, vol=90, envelope=env(att=0.4, rel=1.2, cut=260, ftype=7)),
        Track("heart", drumvoice("tom_low"), hb, vol=100),
    ]


def tick():
    out, tk = [], []
    for b in range(8):
        steps = range(0, 16, 2)
        if b in (3, 7):
            steps = list(range(0, 8, 2)) + list(range(8, 16, 1))
        for st in steps:
            hi = st % 4 == 0
            out.append(drum(st, b, 105 if hi else 70, swing=0, key=69 if hi else 74, length16=1))
        for st in (0, 8):
            tk.append(drum(st, b, 90, swing=0, key=57, length16=2))
    return [Track("clav", drumvoice("clav"), out, vol=100),
            Track("tock", drumvoice("wood"), tk, vol=70)]


def drumroll():
    out, acc = [], []
    for b in range(8):
        lvl = 1 - abs(b - 4) / 4.0
        for st in range(16):
            for sub in (0, 6):
                v = 36 + 66 * (lvl ** 1.4) + (14 if st % 4 == 0 and sub == 0 else 0)
                pos = b * TICKS_BAR + st * STEP + sub
                out.append((57, pos, 6, int(min(v + rng.randint(-5, 5), 127))))
        acc.append(drum(0, b, 30 + 70 * lvl, swing=0, key=57, length16=4))
    return [Track("roll", drumvoice("snare_short"), out, vol=100),
            Track("floor", drumvoice("tom_low"), acc, vol=90)]


# sudden death: 120 BPM, D phrygian ostinato, 8 bars
SD_ROOTS = [38, 38, 38, 38, 39, 39, 38, 37]


def sd_bass():
    out = []
    for b, r in enumerate(SD_ROOTS):
        for st in range(0, 16, 2):
            m = r - 12 + (12 if st in (6, 14) else 0) + (1 if (b == 3 and st == 14) else 0)
            out.append(note(m + 12, st, b, 2 if st % 4 else 3, 100 if st % 4 == 0 else 80, swing=0))
    return [Track("bass", osc(waves=(2, 3, 0), vols=(100, 60, 0), fine=(8, 5, 0)), out, vol=100,
                  envelope=env(att=0.005, dec=0.18, sus=0.55, rel=0.06, cut=900, res=1.4, ftype=7))]


def sd_stabs():
    out = []
    chords = {0: [62, 65, 69], 1: [62, 65, 69], 2: [62, 65, 69], 3: [61, 65, 68], 4: [63, 67, 70], 5: [63, 66, 70],
              6: [62, 65, 69], 7: [61, 64, 68]}
    for b, ch in chords.items():
        for st in ([0, 3, 6, 10] if b % 2 == 0 else [0, 2, 6, 8, 11]):
            for m in ch:
                out.append(note(m, st, b, 1, 100 if st == 0 else 82, swing=0))
    horn = []
    for b in (3, 7):
        for st, m in ((12, 74), (14, 73)):
            horn.append(note(m, st, b, 2, 105, swing=0))
    return [Track("stabs", voice("strings"), out, vol=100, envelope=env(rel=0.1)),
            Track("horn", voice("brass"), horn, vol=100, envelope=env(rel=0.15))]


def sd_drums():
    k, s, h, tm = [], [], [], []
    for b in range(8):
        for st in (0, 4, 8, 12):
            k.append(drum(st, b, 112, swing=0))
        for st in (4, 12):
            s.append(drum(st, b, 112, swing=0))
        for st in range(16):
            h.append(drum(st, b, 80 if st % 4 == 0 else (62 if st % 2 == 0 else 44), swing=0))
        if b % 2 == 1:
            for st in (10, 11):
                s.append(drum(st, b, 70, swing=0))
    for st, m in ((12, 64), (13, 61), (14, 58), (15, 55)):
        tm.append(drum(st, 7, 105, swing=0, key=m + 12))
    return [Track("kick", drumvoice("kick_hard"), k, vol=105),
            Track("snare", drumvoice("snare_hard"), s, vol=100),
            Track("hat", drumvoice("hat"), h, vol=62),
            Track("tom", drumvoice("tom_mid"), tm, vol=90)]


# pause: 80 BPM, soft Dm9 / Gm9 / Fmaj9 / A7 loop in 8 bars
P_CH = [([53, 57, 60, 64], 38), ([53, 57, 60, 64], 38), ([58, 62, 65, 69], 43), ([58, 62, 65, 69], 43),
        ([57, 60, 64, 67], 41), ([57, 60, 64, 67], 41), ([61, 64, 67, 70], 45), ([55, 59, 62, 65], 43)]


def pause_music():
    ep, bs, vb, sh = [], [], [], []
    for b, (v, r) in enumerate(P_CH):
        for i, m in enumerate(v):
            ep.append(note(m, i * 2, b, 8, 66 - i * 3, swing=2))
        ep.append(note(v[3] + 12, 12, b, 2, 54, swing=2))
        bs.append(note(r, 0, b, 6, 78, swing=2))
        bs.append(note(r + 7, 8, b, 4, 62, swing=2))
        for st in range(0, 16, 4):
            sh.append(drum(st, b, 38 if st % 8 else 50, swing=2))
    mel = [(0, 0, 69, 3), (0, 6, 72, 3), (1, 4, 74, 8), (2, 0, 70, 4), (3, 6, 74, 6), (4, 0, 76, 6), (5, 8, 72, 4),
           (6, 0, 73, 4), (6, 8, 76, 4), (7, 0, 74, 12)]
    for b, st, m, ln in mel:
        vb.append(note(m, st, b, ln, 72, swing=2))
    return [Track("ep", voice("rhodes"), ep, vol=95, pan=-10, envelope=env(rel=0.5)),
            Track("bass", voice("bass"), bs, vol=95, envelope=env(rel=0.15)),
            Track("vibes", voice("vibes"), vb, vol=90, pan=14, envelope=env(rel=0.6)),
            Track("shaker", drumvoice("shaker"), sh, vol=70)]


# results: 100 BPM, F major lounge groove
R_CH = [([57, 60, 64, 67], 41), ([62, 65, 69, 72], 38), ([58, 62, 65, 69], 43), ([58, 62, 64, 67], 48),
        ([57, 60, 64, 67], 41), ([62, 65, 69, 72], 46), ([58, 62, 65, 68], 43), ([57, 60, 64, 67], 48)]


def results_music():
    ep, bs, ld, k, s, h = [], [], [], [], [], []
    for b, (v, r) in enumerate(R_CH):
        for st, ln in COMP[b % 2]:
            for j, m in enumerate(v):
                x = note(m, st, b, ln, 80 + rng.randint(-5, 5), jitter=1)
                ep.append((x[0], x[1] + j, x[2], x[3]))
        for st, iv, ln in ([(0, 0, 3), (4, 0, 1), (6, 12, 2), (8, 7, 2), (10, 0, 2), (14, 12, 1)] if b % 2 == 0
                           else [(0, 0, 2), (3, 0, 1), (6, 7, 2), (8, 12, 2), (11, 7, 2), (14, 0, 2)]):
            bs.append(note(r + iv - (12 if r + iv > 50 else 0), st, b, ln, 98 - (10 if iv else 0)))
        for st in ([0, 6, 10] if b % 2 == 0 else [0, 3, 10]):
            k.append(drum(st, b, 104))
        for st in (4, 12):
            s.append(drum(st, b, 100))
        for st in range(16):
            h.append(drum(st, b, (76 if st % 4 == 0 else (60 if st % 2 == 0 else 40)) + rng.randint(-5, 5)))
    mel = [(0, 0, 72, 3), (0, 4, 76, 3), (0, 8, 79, 6), (1, 2, 77, 2), (1, 4, 74, 4), (1, 10, 72, 4),
           (2, 0, 74, 3), (2, 4, 77, 3), (2, 8, 81, 6), (3, 4, 79, 2), (3, 6, 77, 2), (3, 8, 76, 6),
           (4, 0, 72, 3), (4, 4, 76, 3), (4, 8, 81, 6), (5, 2, 79, 2), (5, 4, 77, 4), (5, 10, 74, 4),
           (6, 0, 74, 2), (6, 2, 77, 2), (6, 4, 80, 4), (6, 10, 79, 2), (6, 12, 77, 3), (7, 0, 76, 3),
           (7, 4, 72, 3), (7, 8, 69, 8)]
    for b, st, m, ln in mel:
        ld.append(note(m, st, b, ln, 92, jitter=1))
    return [Track("ep", voice("rhodes"), ep, vol=95, pan=-12, envelope=env(rel=0.25)),
            Track("bass", voice("bass"), bs, vol=105, envelope=env(rel=0.08)),
            Track("lead", voice("vibes"), ld, vol=100, pan=14, envelope=env(rel=0.4)),
            Track("kick", drumvoice("kick_soft"), k, vol=100),
            Track("snare", drumvoice("snare_soft"), s, vol=90),
            Track("hat", drumvoice("hat"), h, vol=58)]


# stings, 90 BPM unless noted (one bar = 192 ticks)
def sting_event():
    run = [note(m, st, 0, 2, 78 + 4 * i, swing=0) for i, (st, m) in enumerate(((0, 62), (2, 65), (4, 68), (6, 71), (8, 74), (10, 77)))]
    cl = [note(m, 12, 0, 8, 104, swing=0) for m in (50, 56, 62, 65, 68)]
    return [Track("celesta", voice("celesta"), run, vol=100, envelope=env(rel=0.4)),
            Track("hit", voice("brass"), cl, vol=100, envelope=env(rel=0.6)),
            Track("swell", drumvoice("swell"), [drum(0, 0, 100, swing=0, key=57, length16=14)], vol=90),
            Track("kick", drumvoice("kick_hard"), [drum(12, 0, 120, swing=0)], vol=105),
            Track("crash", drumvoice("crash"), [drum(12, 0, 96, swing=0)], vol=80)]


def sting_triumph():
    mel = [note(m, st, 0, ln, 100, swing=0) for st, m, ln in ((0, 69, 2), (2, 74, 2), (4, 78, 2), (6, 81, 2), (8, 86, 16))]
    ch = [note(m, 8, 0, 16, 100, swing=0) for m in (50, 57, 62, 66, 69)]
    return [Track("brass", voice("brass"), mel, vol=100, envelope=env(att=0.01, rel=0.5)),
            Track("chord", voice("strings"), ch, vol=95, envelope=env(att=0.02, rel=0.9)),
            Track("vibes", voice("vibes"), [note(m + 12, st, 0, 2, 88, swing=0) for st, m in ((0, 69), (2, 74), (4, 78), (6, 81), (8, 86))], vol=90, envelope=env(rel=0.6)),
            Track("kick", drumvoice("kick_deep"), [drum(0, 0, 110, swing=0), drum(8, 0, 120, swing=0)], vol=105),
            Track("crash", drumvoice("crash"), [drum(8, 0, 100, swing=0)], vol=85),
            Track("snare", drumvoice("snare"), [drum(4, 0, 90, swing=0), drum(6, 0, 96, swing=0), drum(7, 0, 100, swing=0)], vol=90)]


def sting_triumph_game():
    mel = [note(m, st, 0, ln, 102, swing=0) for st, m, ln in
           ((0, 62, 2), (2, 66, 2), (4, 69, 2), (6, 74, 2), (8, 78, 2), (10, 81, 2), (12, 86, 4), (16, 85, 2), (18, 86, 2), (20, 90, 4), (24, 93, 24))]
    ch = [note(m, 24, 0, 24, 100, swing=0) for m in (38, 50, 57, 62, 66, 69)]
    ch2 = [note(m, 12, 0, 12, 96, swing=0) for m in (50, 57, 62, 66)]
    choir = [note(m, 24, 0, 30, 90, swing=0) for m in (62, 66, 69, 74)]
    return [Track("brass", voice("brass"), mel, vol=100, envelope=env(att=0.01, rel=0.6)),
            Track("chord", voice("strings"), ch + ch2, vol=95, envelope=env(att=0.02, rel=1.0)),
            Track("choir", voice("choir"), choir, vol=95, envelope=env(att=0.1, rel=1.2)),
            Track("timp", drumvoice("tom_mid"), [note(38, st, 0, 4, 110, swing=0) for st in (0, 4, 8, 12, 16, 20, 24)], vol=100),
            Track("kick", drumvoice("kick_deep"), [drum(s, 0, 112, swing=0) for s in (0, 8, 16, 24)], vol=105),
            Track("crash", drumvoice("crash"), [drum(24, 0, 100, swing=0), drum(12, 0, 80, swing=0)], vol=85),
            Track("snare", drumvoice("snare"), [drum(s, 0, 70 + 3 * (s - 16), swing=0) for s in (16, 18, 20, 21, 22, 23)], vol=90),
            Track("clap", drumvoice("clap"), [drum(s, 0, 90, swing=0) for s in (28, 32, 36, 40)], vol=70)]


def sting_steal():
    walk = [note(m, st, 0, 2, 92, swing=0) for st, m in ((0, 62), (2, 61), (4, 60), (6, 59), (8, 58))]
    return [Track("pizz", voice("pizz"), walk + [note(46, 10, 0, 2, 100, swing=0)], vol=100, envelope=env(rel=0.2)),
            Track("trumpet", voice("trumpet"), [note(76, 12, 0, 1, 90, swing=0), note(75, 13, 0, 1, 90, swing=0), note(74, 14, 0, 6, 100, swing=0)], vol=100, envelope=env(rel=0.2)),
            Track("click", drumvoice("clav"), [drum(s, 0, 80, swing=0) for s in (1, 3, 5, 7, 9)], vol=70),
            Track("cash", voice("vibes"), [note(m, 12, 0, 2, 80, swing=0) for m in (86, 91)], vol=70, envelope=env(rel=0.7))]


def sting_bankrupt():
    bone = [note(m, st, 0, ln, 102, swing=0) for st, m, ln in ((0, 62, 3), (4, 61, 3), (8, 60, 3), (12, 59, 12))]
    return [Track("bone", voice("trombone"), bone, vol=100, envelope=env(att=0.02, rel=0.3)),
            Track("tuba", voice("tuba"), [note(38, 12, 0, 12, 105, swing=0)], vol=100, envelope=env(rel=0.4)),
            Track("thud", drumvoice("kick_long"), [drum(12, 0, 120, swing=0)], vol=105),
            Track("crash", drumvoice("crash"), [drum(12, 0, 60, swing=0)], vol=70),
            Track("rim", drumvoice("rim"), [drum(s, 0, 70, swing=0, key=60) for s in (0, 4, 8)], vol=70)]


def sting_match_point():
    roll = [(57, 96 + st * 6, 6, 40 + st * 4) for st in range(0, 16)]
    roll += [(57, 96 + st * 6 + 3, 3, 36 + st * 4) for st in range(0, 16)]
    return [Track("strings", voice("tremolo"), [note(m, 0, 0, 16, 84, swing=0) for m in (50, 56, 62, 65)] + [note(m, 8, 0, 16, 90, swing=0) for m in (51, 57, 63, 66)],
                  vol=100, envelope=env(att=0.05, rel=0.8)),
            Track("roll", drumvoice("snare_short"), roll, vol=95),
            Track("tom", drumvoice("tom_low"), [drum(0, 0, 110, swing=0), drum(8, 0, 100, swing=0), drum(12, 0, 105, swing=0)], vol=100),
            Track("crash", drumvoice("crash"), [drum(16, 0, 100, swing=0)], vol=85)]
