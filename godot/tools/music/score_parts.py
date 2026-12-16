"""Note data for every stem. Pitches are MIDI numbers (C4 = 60); LMMS keys are 12 lower.
The score is neon-club music: 128 BPM house in F minor for the game, with trap/EDM colours for the tense parts.
numpy extras (risers, 808s, impacts) are in the EXTRAS table at the bottom and are added by build_score.py."""
import itertools
import random

import numpy as np

import fx
from lmmsgen import Track, voice, drumvoice, osc, env, STEP, TICKS_BAR

SR = fx.SR
SWING = 0
rng = random.Random(4417)


def t(step, bar=0, swing=SWING, jitter=0):
    """Tick position of a 16th step inside a bar."""
    off = swing if int(step) % 2 == 1 else 0
    return bar * TICKS_BAR + int(step * STEP) + off + (rng.randint(-jitter, jitter) if jitter else 0)


def note(midi, step, bar, length16, vel=100, swing=SWING, jitter=0):
    return (midi - 12, max(t(step, bar, swing, jitter), 0), max(int(length16 * STEP), 1), max(1, min(int(vel), 127)))


def drum(step, bar, vel=100, swing=SWING, key=69, length16=2):
    return (key - 12, max(t(step, bar, swing), 0), max(int(length16 * STEP), 1), max(1, min(int(vel), 127)))


# ---- harmony -------------------------------------------------------------------------------------------------------
# pitch classes: C 0, Db 1, D 2, Eb 3, E 4, F 5, Gb 6, G 7, Ab 8, A 9, Bb 10, B 11
CHORDS = {
    "Fm": [5, 8, 0, 3], "Db": [1, 5, 8, 0], "Ab": [8, 0, 3, 7], "Eb": [3, 7, 10, 2], "C7": [0, 4, 7, 10], "Bbm": [10, 1, 5, 8],
    "Gb": [6, 10, 1, 5], "Fsus": [5, 10, 0, 3], "Fmaj": [5, 9, 0, 4], "Bb": [10, 2, 5, 9],
}
ROOT_NOTE = {"Fm": 41, "Db": 37, "Ab": 44, "Eb": 39, "C7": 36, "Bbm": 46, "Gb": 42, "Bb": 46, "Fmaj": 41}
# 12 bars: i VI III VII | i VI III V | iv i VI V
PROG = ["Fm", "Db", "Ab", "Eb", "Fm", "Db", "Ab", "C7", "Bbm", "Fm", "Db", "C7"]
BARS = 12


def voice_lead(names, lo, hi, first=None):
    """Chord voicings that move as little as possible between chords, inside [lo, hi]."""
    out = []
    prev = first
    for nm in names:
        pcs = CHORDS[nm]
        cand = {pc: [m for m in range(lo, hi + 1) if m % 12 == pc] for pc in pcs}
        if prev is None:
            base = lo + (hi - lo) // 3
            cur = sorted(min(cand[pc], key=lambda m: abs(m - base - 3 * i)) for i, pc in enumerate(pcs))
        else:
            best = None
            for perm in itertools.permutations(pcs):
                pick = [min(cand[pc], key=lambda m, p=p: abs(m - p)) for pc, p in zip(perm, prev)]
                if len(set(pick)) < len(pick):
                    continue
                cost = sum(abs(a - b) for a, b in zip(pick, prev))
                if best is None or cost < best[0]:
                    best = (cost, pick)
            cur = sorted(best[1])
        out.append(cur)
        prev = cur
    return out


# Kick drums are numpy (fx.kick): LMMS's Kicker sweeps its pitch too slowly for a club kick. The builders register hits
# here as (kind, bar, step, velocity); build_score.py renders them into the drum group.
NP_HITS = []
KICKS = {
    "club": dict(f0=210, f1=48, decay=0.115, drive=2.0, click=0.5),
    "punch": dict(f0=260, f1=52, decay=0.13, drive=2.6, click=0.6),
    "soft": dict(f0=150, f1=50, decay=0.09, drive=1.3, click=0.25),
    "hard": dict(f0=240, f1=44, decay=0.17, drive=3.0, click=0.6),
}


def kick_at(kind, bar, step, vel=100):
    NP_HITS.append((kind, bar, step, vel))


def beat_samples(bpm):
    return SR * 60.0 / bpm


def at(bpm, bar, step=0.0):
    """Sample index of a bar/16th position."""
    return int(round((bar * 16 + step) * beat_samples(bpm) / 4))


# ---- the game loops: 128 BPM, 12 bars ------------------------------------------------------------------------------
def pad(bars=BARS):
    out = []
    for b, v in enumerate(voice_lead(PROG, 53, 73)):
        for m in v:
            out.append((m - 12, b * TICKS_BAR, TICKS_BAR, 80))
        out.append((ROOT_NOTE[PROG[b]] + 12 - 12, b * TICKS_BAR, TICKS_BAR, 60))
    return [Track("pad", voice("pad"), out, vol=95, envelope=env(att=0.25, rel=0.5, cut=1700, res=0.2, ftype=7))]


STAB_A = [2, 6, 10, 14]
STAB_B = [0, 3, 6, 10, 13]


def keys(bars=BARS, vel=88):
    out = []
    for b, v in enumerate(voice_lead(PROG, 58, 78)):
        pat = STAB_A if b % 2 == 0 else STAB_B
        if b % 4 == 3:
            pat = [2, 6, 10, 12, 14]
        for i, s in enumerate(pat):
            acc = vel + (10 if s % 4 == 2 else -2)
            ln = 1.6 if s not in (13, 12) else 2.5
            for m in v:
                out.append(note(m, s, b, ln, acc + rng.randint(-4, 4)))
    return [Track("stabs", voice("stab"), out, vol=100, pan=-10)]


def bass(bars=BARS, vel=100):
    out = []
    for b in range(bars):
        r = ROOT_NOTE[PROG[b]]
        nxt = ROOT_NOTE[PROG[(b + 1) % bars]]
        if b % 2 == 0:
            seq = [(2, 0, 3), (6, 0, 3), (10, 0, 3), (13, 12, 1), (14, 7, 2)]
        else:
            seq = [(2, 0, 3), (6, 0, 2), (7, 12, 1), (10, 0, 3), (14, 0, 2)]
        for s, iv, ln in seq:
            m = r + iv
            while m > 53:
                m -= 12
            out.append(note(m, s, b, ln, vel - (14 if iv else 0) + rng.randint(-5, 5)))
        if b % 4 == 3:
            appr = nxt - 1 if nxt > r else nxt + 1
            while appr > 53:
                appr -= 12
            out.append(note(appr, 15, b, 1, vel - 20))
    return [Track("bass", voice("bass"), out, vol=105)]


LEAD = {
    0: [(0, 77, 3), (3, 75, 1), (4, 72, 2), (6, 75, 2), (8, 77, 4), (12, 80, 2), (14, 79, 2)],
    1: [(0, 77, 2), (2, 75, 2), (4, 73, 2), (6, 72, 2), (8, 73, 4), (12, 77, 2), (14, 75, 2)],
    2: [(0, 75, 3), (3, 72, 1), (4, 75, 2), (6, 80, 2), (8, 79, 4), (12, 75, 2), (14, 72, 2)],
    3: [(0, 74, 3), (3, 75, 1), (4, 79, 2), (6, 77, 2), (8, 75, 6), (14, 74, 2)],
    4: [(0, 84, 3), (3, 80, 1), (4, 77, 2), (6, 80, 2), (8, 84, 4), (12, 87, 2), (14, 84, 2)],
    5: [(0, 85, 3), (3, 84, 1), (4, 80, 2), (6, 77, 2), (8, 80, 4), (12, 84, 2), (14, 80, 2)],
    6: [(0, 87, 3), (3, 84, 1), (4, 80, 2), (6, 84, 2), (8, 87, 4), (12, 84, 2), (14, 80, 2)],
    7: [(0, 79, 3), (3, 82, 1), (4, 84, 2), (6, 79, 2), (8, 76, 4), (12, 79, 2), (14, 82, 2)],
    8: [(0, 82, 3), (3, 80, 1), (4, 77, 2), (6, 73, 2), (8, 77, 4), (12, 80, 4)],
    9: [(0, 84, 3), (3, 80, 1), (4, 77, 2), (6, 80, 2), (8, 84, 4), (12, 80, 2), (14, 77, 2)],
    10: [(0, 85, 3), (3, 80, 1), (4, 77, 3), (8, 73, 2), (10, 77, 2), (12, 80, 4)],
    11: [(0, 79, 2), (2, 82, 2), (4, 79, 2), (6, 76, 2), (8, 72, 4), (12, 76, 2), (14, 79, 2)],
}


def lead(vel=96):
    out = []
    for b, ph in LEAD.items():
        for s, m, ln in ph:
            out.append(note(m, s, b, ln * 0.92, vel + rng.randint(-8, 6)))
    return [Track("lead", voice("lead"), out, vol=100, pan=8)]


def kicks4(bars, name, vel, skip=()):
    return [drum(s, b, vel + (6 if s == 0 else 0) + rng.randint(-3, 3)) for b in range(bars) for s in (0, 4, 8, 12) if (b, s) not in skip]


def drums_soft():
    sn, h, sh = [], [], []
    for b in range(BARS):
        for st in (0, 4, 8, 12):
            kick_at("soft", b, st, 72)
        for s in (4, 12):
            sn.append(drum(s, b, 58 + rng.randint(-5, 5)))
        for s in (2, 6, 10, 14):
            h.append(drum(s, b, 52 + rng.randint(-5, 5)))
        for s in range(16):
            sh.append(drum(s, b, 30 + (14 if s % 4 == 2 else 0) + rng.randint(-5, 5)))
    return [Track("snap", drumvoice("snap"), sn, vol=85),
            Track("hat", drumvoice("hat"), h, vol=60),
            Track("shaker", drumvoice("shaker"), sh, vol=55)]


def drums_full():
    drop = {(3, 12), (3, 13), (3, 14), (3, 15), (7, 12), (7, 13), (7, 14), (7, 15), (11, 8), (11, 9), (11, 10), (11, 11),
            (11, 12), (11, 13), (11, 14), (11, 15)}
    cl, sn, h, o, tm = [], [], [], [], []
    for b in range(BARS):
        for st in (0, 4, 8, 12):
            if (b, st) not in drop:
                kick_at("club", b, st, 112 + (6 if st == 0 else 0))
    for b in range(BARS):
        build = b in (3, 7, 11)
        for s in (4, 12):
            if b == 11 and s == 12:
                continue
            cl.append(drum(s, b, 104 + rng.randint(-3, 3)))
            sn.append(drum(s, b, 70))
        for s in (2, 6, 10, 14):
            if not (build and s >= 10):
                o.append(drum(s, b, 76 + rng.randint(-4, 4)))
        for s in range(16):
            if s % 2 == 0 and s % 4 != 2:
                v = 70
            elif s % 2 == 1:
                v = 40
            else:
                v = 50
            h.append(drum(s, b, v + rng.randint(-5, 5)))
        if build:
            first = 8 if b == 11 else 12
            n16 = 16 - first
            for i in range(n16 * 2 if b == 11 else n16):
                st = first + (i / 2.0 if b == 11 else i)
                sn.append(drum(st, b, 40 + 80 * (i / max(n16 * (2 if b == 11 else 1) - 1, 1)), key=69, length16=1))
    cr = [drum(0, 0, 96)]
    return [Track("clap", drumvoice("clap"), cl, vol=85),
            Track("snare", drumvoice("snare_roll"), sn, vol=80),
            Track("hat", drumvoice("hat"), h, vol=58),
            Track("open", drumvoice("hat_open"), o, vol=55),
            Track("crash", drumvoice("crash"), cr, vol=60)]


def perc():
    """Trap-style rolling hats over the house grid, plus rim and tom accents."""
    h, rm, tm = [], [], []
    for b in range(BARS):
        for s in range(0, 16, 2):
            h.append(drum(s, b, 54 + (22 if s % 8 == 0 else 0) + rng.randint(-6, 6)))
        if b % 2 == 1:
            for i in range(4):  # 32nd roll on the last beat
                h.append((57, t(14, b) + i * 6, 6, 60 + i * 14))
        if b % 4 == 3:
            for i in range(3):  # triplet roll
                h.append((57, t(10, b) + i * 16 + 8, 8, 52 + i * 16))
        for s in ([3, 7, 11] if b % 2 == 0 else [3, 6, 11, 15]):
            rm.append(drum(s, b, 84, key=64 + (s % 3) * 5))
        for s in ([10] if b % 2 == 0 else [9, 13]):
            tm.append(drum(s, b, 80, key=62 + (s % 4) * 4))
    return [Track("hat", drumvoice("hat"), h, vol=75),
            Track("rim", drumvoice("rim"), rm, vol=75),
            Track("tom", drumvoice("tom_mid"), tm, vol=70)]


def tension():
    """Dark: Reese drone with a flat second, a muted minor arp, a heartbeat of low toms."""
    drone = [(29 - 12 + 12, 0, 4 * TICKS_BAR, 100), (29, 4 * TICKS_BAR, 4 * TICKS_BAR, 100),
             (30, 8 * TICKS_BAR, 2 * TICKS_BAR, 100), (29, 10 * TICKS_BAR, 2 * TICKS_BAR, 100)]
    drone = [(m - 12 + 12, p, ln, v) for m, p, ln, v in drone]
    arp = []
    cyc = [53, 56, 60, 54, 56, 60, 53, 62]  # F Ab C Gb Ab C F D: the Gb and the D rub against the chord
    for b in range(BARS):
        base = 0 if b < 8 else -5 if b == 8 else 0
        for i, s in enumerate(range(0, 16, 2)):
            m = cyc[(i + (b // 4)) % 8] + base
            arp.append(note(m, s + (1 if i % 2 else 0) * 0, b, 1.5, 62 + (16 if i % 4 == 0 else 0) + rng.randint(-4, 4)))
    hb = []
    for b in range(BARS):
        for st, v in ((0, 100), (2, 70), (8, 84), (10, 56)):
            hb.append(drum(st, b, v, key=57, length16=3))
    return [Track("drone", voice("reese"), drone, vol=100),
            Track("arp", voice("dark_arp"), arp, vol=80, pan=-12),
            Track("heart", drumvoice("tom_low"), hb, vol=100)]


def tick():
    out, tk = [], []
    for b in range(BARS):
        steps = list(range(0, 16, 2))
        if b % 4 == 3:
            steps = list(range(0, 8, 2)) + list(range(8, 16, 1))
        for s in steps:
            hi = s % 4 == 0
            out.append(drum(s, b, 108 if hi else 66, key=69 if hi else 74, length16=1))
        for s in (0, 8):
            tk.append(drum(s, b, 92, key=57, length16=2))
    return [Track("tick", drumvoice("tick"), out, vol=100),
            Track("blip", drumvoice("blip"), tk, vol=70)]


def drumroll():
    out = []
    half = BARS / 2.0
    for b in range(BARS):
        lvl = 1 - abs(b + 0.5 - half) / half
        for s in range(16):
            for sub in (0, 6):
                v = 34 + 70 * (lvl ** 1.3) + (14 if s % 4 == 0 and sub == 0 else 0)
                out.append((57, b * TICKS_BAR + s * STEP + sub, 6, int(min(v + rng.randint(-5, 5), 127))))
        for s in (0, 4, 8, 12):
            kick_at("soft", b, s, 24 + 74 * lvl)
    return [Track("roll", drumvoice("snare_roll"), out, vol=100)]


# ---- sudden death: 140 BPM trap/EDM, F phrygian, 8 bars ----------------------------------------------------------
SD_ROOTS = [29, 29, 29, 30, 29, 29, 32, 30]  # F F F Gb F F Ab Gb (MIDI, F1 = 29)
SD_BARS = 8


def sd_bass():
    out = []
    for b, r in enumerate(SD_ROOTS):
        for s, ln in ((0, 3), (3, 1), (6, 2), (8, 3), (11, 1), (14, 2)):
            m = r + 12 + (12 if s in (6, 14) and b % 2 else 0)
            out.append(note(m + 12, s, b, ln, 104 if s in (0, 8) else 82))
    return [Track("reese", voice("reese"), out, vol=95)]


def sd_stabs():
    stabs, horn = [], []
    chords = {0: "Fm", 1: "Fm", 2: "Fm", 3: "Gb", 4: "Fm", 5: "Fm", 6: "Ab", 7: "Gb"}
    vs = voice_lead([chords[b] for b in range(SD_BARS)], 62, 80)
    for b, ch in enumerate(vs):
        for s in ([0, 3, 6, 10] if b % 2 == 0 else [0, 2, 6, 8, 11]):
            for m in ch:
                stabs.append(note(m, s, b, 1, 100 if s == 0 else 80))
    for b in (3, 7):
        for s, m in ((12, 77), (13, 78), (14, 77), (15, 75)):
            horn.append(note(m, s, b, 1, 105))
    return [Track("stabs", voice("siren"), stabs, vol=82), Track("alarm", voice("lead"), horn, vol=95, pan=10)]


def sd_drums():
    cl, h, tm = [], [], []
    for b in range(SD_BARS):
        for s in ((0, 7, 8, 11) if b % 2 == 0 else (0, 6, 8, 10, 14)):
            kick_at("hard", b, s, 114 if s in (0, 8) else 96)
        for s in (4, 12):
            cl.append(drum(s, b, 112))
        for s in range(16):
            h.append(drum(s, b, 78 if s % 4 == 0 else (60 if s % 2 == 0 else 42)))
        if b % 2 == 1:
            for i in range(4):
                h.append((57, t(12, b) + i * 12 + 6, 6, 50 + i * 18))
    for st, m in ((12, 64), (13, 61), (14, 58), (15, 55)):
        tm.append(drum(st, 7, 108, key=m + 12))
    return [Track("clap", drumvoice("clap"), cl, vol=100),
            Track("hat", drumvoice("hat"), h, vol=60),
            Track("tom", drumvoice("tom_mid"), tm, vol=90)]


# ---- pause: 100 BPM deep house, 8 bars ----------------------------------------------------------------------------
P_PROG = ["Fm", "Db", "Ab", "Eb", "Fm", "Db", "Bbm", "C7"]
P_BARS = 8


def pause_music():
    pd, ar, bs, sh = [], [], [], []
    vs = voice_lead(P_PROG, 55, 72)
    for b, v in enumerate(vs):
        for m in v:
            pd.append((m - 12, b * TICKS_BAR, TICKS_BAR, 62))
        for i, s in enumerate((0, 3, 6, 8, 11, 14)):
            ar.append(note(v[(i * 2 + b) % 4] + 12, s, b, 1.5, 62 + (12 if i % 3 == 0 else 0)))
        bs.append(note(ROOT_NOTE[P_PROG[b]] - 12 if ROOT_NOTE[P_PROG[b]] > 40 else ROOT_NOTE[P_PROG[b]], 0, b, 6, 80))
        bs.append(note(ROOT_NOTE[P_PROG[b]], 10, b, 4, 64))
        for s in (0, 4, 8, 12):
            kick_at("soft", b, s, 66)
        for s in (2, 6, 10, 14):
            sh.append(drum(s, b, 48 + rng.randint(-4, 4)))
    return [Track("pad", voice("pad"), pd, vol=85, envelope=env(att=0.4, rel=0.7, cut=1100, res=0.15, ftype=7)),
            Track("pluck", voice("warm_keys"), ar, vol=85, pan=12, envelope=env(0.003, 0.4, 0.1, 0.15, cut=1800, res=0.2, ftype=7, fenv=(0.2, 0.2))),
            Track("bass", voice("bass"), bs, vol=95, envelope=env(0.004, 0.4, 0.8, 0.1, cut=500, res=0.3, ftype=7)),
            Track("hat", drumvoice("hat"), sh, vol=55)]


# ---- results: 126 BPM, 16 bars, Ab major -------------------------------------------------------------------------
R_PROG = ["Ab", "Eb", "Fm", "Db"] * 4
R_BARS = 16
CHORDS.update({"RAb": [8, 0, 3, 7], "REb": [3, 7, 10, 2]})
R_ROOT = {"Ab": 44, "Eb": 39, "Fm": 41, "Db": 37}
R_MEL = {
    0: [(0, 80, 3), (4, 84, 2), (6, 87, 2), (8, 84, 4), (12, 80, 2), (14, 79, 2)],
    1: [(0, 82, 3), (4, 79, 2), (6, 82, 2), (8, 86, 4), (12, 82, 4)],
    2: [(0, 80, 3), (4, 84, 2), (6, 87, 2), (8, 89, 4), (12, 87, 2), (14, 84, 2)],
    3: [(0, 84, 2), (2, 82, 2), (4, 80, 2), (6, 77, 2), (8, 80, 8)],
}


def results_music():
    st, bs, ar, ld, cl, h, o = [], [], [], [], [], [], []
    vs = voice_lead(R_PROG, 58, 78)
    for b, v in enumerate(vs):
        pat = [2, 6, 10, 14] if b % 2 == 0 else [0, 3, 6, 10, 13]
        if b >= 4:
            for s in pat:
                for m in v:
                    st.append(note(m, s, b, 1.6, 90 + (8 if s % 4 == 2 else 0)))
        r = R_ROOT[R_PROG[b]]
        for s, iv, ln in ([(2, 0, 3), (6, 0, 3), (10, 0, 3), (14, 7, 2)] if b % 2 == 0 else [(2, 0, 3), (6, 0, 2), (7, 12, 1), (10, 0, 3), (14, 0, 2)]):
            m = r + iv
            while m > 53:
                m -= 12
            bs.append(note(m, s, b, ln, 98 - (12 if iv else 0)))
        if b >= 8 or b % 4 >= 2:
            for i, s in enumerate(range(16)):
                if b < 8 and s % 2:
                    continue
                ar.append(note(v[(i * 3 + b) % 4] + 12, s, b, 1, 56 + (18 if s % 4 == 0 else 0)))
        for s in (0, 4, 8, 12):
            if not (b == 15 and s == 12):
                kick_at("club", b, s, 108)
        for s in (4, 12):
            if not (b in (7, 15) and s == 12):
                cl.append(drum(s, b, 100))
        for s in range(16):
            h.append(drum(s, b, 74 if s % 4 == 0 else (58 if s % 2 == 0 else 38)))
        for s in (2, 6, 10, 14):
            o.append(drum(s, b, 70))
    for b in range(8, 16):
        ph = R_MEL[b % 4]
        for s, m, ln in ph:
            ld.append(note(m + (12 if b >= 12 and m < 84 else 0), s, b, ln * 0.92, 96))
    roll = []
    for i in range(16):
        roll.append(drum(8 + i / 2.0, 15, 40 + 5 * i, key=69, length16=1))
    return [Track("stabs", voice("stab"), st, vol=92, pan=-10),
            Track("bass", voice("bass"), bs, vol=105),
            Track("arp", voice("pluck"), ar, vol=82, pan=14),
            Track("lead", voice("lead"), ld, vol=95, pan=6),
            Track("clap", drumvoice("clap"), cl, vol=90),
            Track("hat", drumvoice("hat"), h, vol=55),
            Track("open", drumvoice("hat_open"), o, vol=50),
            Track("roll", drumvoice("snare_roll"), roll, vol=75)]


# ---- stings, 128 BPM (one bar = 1.875 s, 16 steps) ---------------------------------------------------------------
def sting_event():
    """Chaos card flip: a glitchy rising arp, a riser, a drop with a low hit."""
    run = [note(m, st, 0, 1, 76 + 4 * i) for i, (st, m) in enumerate(((0, 65), (1, 68), (2, 72), (3, 75), (4, 77), (5, 80), (6, 84), (7, 87)))]
    run += [note(m, 8 + 0.5 * i, 0, 0.5, 100 - i * 2) for i, m in enumerate((87, 84, 87, 84, 87, 84))]
    kick_at("punch", 0, 12, 120)
    return [Track("arp", voice("pluck"), run, vol=100, pan=-6),
            Track("hit", voice("stab"), [note(m, 12, 0, 4, 108) for m in (53, 60, 65, 68)], vol=100, envelope=env(0.002, 0.5, 0.0, 0.3, cut=2500, res=0.3, ftype=7, fenv=(0.5, 0.2))),
            Track("snare", drumvoice("snare_roll"), [drum(8 + i / 2.0, 0, 40 + 12 * i, length16=1) for i in range(8)], vol=75)]


def sting_triumph():
    """Round win: bright Ab-major arp up into a big supersaw chord with a kick and a clap."""
    for st, v in ((0, 110), (4, 100), (8, 124)):
        kick_at("club", 0, st, v)
    mel = [note(m, st, 0, 1.5, 98) for st, m in ((0, 68), (1.5, 72), (3, 75), (4.5, 80), (6, 84))]
    ch = [note(m, 8, 0, 16, 104) for m in (56, 63, 67, 72, 75)]
    return [Track("arp", voice("pluck"), mel, vol=100, pan=-8, envelope=env(0.001, 0.2, 0.0, 0.1, cut=1600, res=0.3, ftype=7, fenv=(0.4, 0.15))),
            Track("chord", voice("supersaw"), ch, vol=100, envelope=env(0.004, 0.4, 0.8, 0.5, cut=3600, res=0.2, ftype=7, fenv=(0.4, 0.4))),
            Track("bell", voice("bell"), [note(m, 8, 0, 6, 70) for m in (92, 96)], vol=60),
            Track("clap", drumvoice("clap"), [drum(8, 0, 110)], vol=85),
            Track("roll", drumvoice("snare_roll"), [drum(4 + i / 2.0, 0, 40 + 10 * i, length16=1) for i in range(8)], vol=75)]


def sting_triumph_game():
    """Game win, four bars: a roll and riser build, then the drop (chords, bass, kicks, hook), a long final chord."""
    prog = ["Ab", "Db", "Ab"]
    chords, bass_, claps = [], [], []
    vs = voice_lead(prog, 58, 76)
    for i, nm in enumerate(prog):
        bar = 1 + i
        last = i == 2
        for m in vs[i]:
            chords.append(note(m, 0, bar, 16, 100))
        r = R_ROOT[nm] if R_ROOT[nm] < 46 else R_ROOT[nm] - 12
        for s_, ln in ((2, 3), (6, 3), (10, 3), (14, 2)) if not last else ((0, 8),):
            bass_.append(note(r, s_, bar, ln, 100))
        for s_ in ((0, 4, 8, 12) if not last else (0,)):
            kick_at("club", bar, s_, 118 if s_ == 0 else 108)
        if not last:
            claps += [drum(4, bar, 100), drum(12, bar, 100)]
    hook = [(0, 84, 3), (4, 87, 2), (6, 89, 2), (8, 87, 4), (12, 84, 4)]
    lead_ = [note(m, s_, 1, ln, 100) for s_, m, ln in hook]
    lead_ += [note(m, s_, 2, ln, 100) for s_, m, ln in [(0, 85, 3), (4, 84, 2), (6, 80, 2), (8, 82, 4), (12, 84, 4)]]
    lead_ += [note(m, 0, 3, 14, 104) for m in (96, 91)]
    roll = [drum(i / 2.0, 0, 30 + 3.3 * i, length16=1) for i in range(32)]
    return [Track("chord", voice("supersaw"), chords, vol=88, envelope=env(0.004, 0.5, 0.8, 0.5, cut=3200, res=0.2, ftype=7)),
            Track("bass", voice("bass"), bass_, vol=100),
            Track("lead", voice("lead"), lead_, vol=95, pan=6),
            Track("clap", drumvoice("clap"), claps, vol=90),
            Track("roll", drumvoice("snare_roll"), roll, vol=75),
            Track("hat", drumvoice("hat"), [drum(s_, 1 + i, 56) for i in range(2) for s_ in range(2, 16, 4)], vol=60),
            Track("crash", drumvoice("crash"), [drum(0, 1, 100)], vol=70)]


def sting_steal():
    """Steal: sneaky chromatic pizzicato steps down, a pitch-drop and a coin chime."""
    walk = [note(m, st, 0, 1, 92) for st, m in ((0, 65), (1.5, 64), (3, 63), (4.5, 62), (6, 61))]
    return [Track("pluck", voice("pluck"), walk + [note(53, 8, 0, 2, 100)], vol=100, pan=-6),
            Track("blip", drumvoice("tick"), [drum(s, 0, 80, key=69, length16=1) for s in (0.75, 2.25, 3.75, 5.25, 6.75)], vol=70),
            Track("coin", voice("bell"), [note(m, 9, 0, 3, 80) for m in (88, 93)], vol=75)]


def sting_bankrupt():
    """Bankrupt: a 'womp womp' descending wobble bass and a sub drop."""
    bone = [note(m, st, 0, ln, 104) for st, m, ln in ((0, 53, 3), (4, 51, 3), (8, 49, 3), (12, 46, 14))]
    return [Track("womp", voice("womp"), bone, vol=100, pan=0),
            Track("saw", voice("supersaw"), [note(m, 12, 0, 14, 80) for m in (58, 61, 65)], vol=60, envelope=env(0.02, 0.5, 0.7, 0.5, cut=900, res=0.2, ftype=7))]


def sting_match_point():
    """Match point: the riser winds up under a roll; one big stab on the downbeat of bar two."""
    kick_at("punch", 1, 0, 124)
    pulse = [note(m, 0, 0, 16, 90) for m in (53, 60)] + [note(m, 8, 0, 16, 96) for m in (54, 61)]
    roll = [(57, 96 + st * 6, 6, 36 + st * 4) for st in range(0, 32)]
    hit = [note(m, 0, 1, 10, 108) for m in (53, 60, 65, 68, 72)]
    return [Track("pulse", voice("supersaw"), pulse, vol=70, envelope=env(0.4, 0.5, 1.0, 0.1, cut=800, res=0.2, ftype=7)),
            Track("roll", drumvoice("snare_roll"), roll, vol=90),
            Track("tom", drumvoice("tom_low"), [drum(s, 0, 100 + s) for s in (0, 4, 8, 12, 14)], vol=95),
            Track("stab", voice("supersaw"), hit, vol=95, envelope=env(0.003, 0.6, 0.0, 0.4, cut=3600, res=0.2, ftype=7, fenv=(0.4, 0.3))),
            Track("crash", drumvoice("crash"), [drum(0, 1, 100)], vol=75)]


# ---- numpy extras: name -> fn(bpm, n_samples) returning an (n, 2) array ----------------------------------------------
def _buf(n):
    return np.zeros((n, 2))


def x_tension(bpm, n):
    y = _buf(n)
    for ph in range(3):
        d = at(bpm, 2.0)
        fx.place(y, fx.riser(d / SR, 200, 6000, 1.8, seed=20 + ph, gain=0.55), at(bpm, ph * 4 + 2))
    return y


def x_drumroll(bpm, n):
    y = _buf(n)
    half = at(bpm, BARS / 2.0)
    up = fx.riser(half / SR, 250, 8000, 1.6, seed=31, gain=0.8)
    fx.place(y, up, 0)
    fx.place(y, up[::-1] * 0.8, half)
    return y


def x_sd(bpm, n):
    y = _buf(n)
    for b in range(SD_BARS):
        f = 440.0 * 2 ** ((SD_ROOTS[b] + 12 - 69) / 12)
        fx.place(y, fx.s808(f, 0.55, gain=0.7, drive=3.2), at(bpm, b, 0))
        fx.place(y, fx.s808(f, 0.45, gain=0.6, drive=3.2), at(bpm, b, 8))
        if b % 2 == 1:
            fx.place(y, fx.s808(f * 1.5, 0.25, gain=0.5, drive=3.0), at(bpm, b, 14))
    fx.place(y, fx.riser(at(bpm, 1.0) / SR, 400, 9000, 1.6, seed=41, gain=0.7), at(bpm, 7))
    fx.place(y, fx.impact(1.4, 90, gain=0.9, seed=43), 0)
    return y


def x_results(bpm, n):
    y = _buf(n)
    fx.place(y, fx.impact(1.6, 80, gain=0.9, seed=51), 0)
    fx.place(y, fx.riser(at(bpm, 2.0) / SR, 400, 10000, 1.5, seed=52, gain=0.6), at(bpm, 14))
    fx.place(y, fx.riser(at(bpm, 1.0) / SR, 400, 9000, 1.5, seed=53, gain=0.5), at(bpm, 6))
    return y


def x_event(bpm, n):
    y = _buf(n)
    fx.place(y, fx.riser(at(bpm, 0.75) / SR, 250, 9000, 1.7, seed=61, gain=0.8), 0)
    for i, (s, f0, f1) in enumerate(((2, 5200, 700), (5, 4200, 500), (9, 6000, 900))):
        fx.place(y, fx.zap(0.22, f0, f1, gain=0.4), at(bpm, 0, s))
    fx.place(y, fx.impact(1.3, 85, gain=1.0, seed=62), at(bpm, 0, 12))
    return y


def x_triumph(bpm, n):
    y = _buf(n)
    fx.place(y, fx.riser(at(bpm, 0.5) / SR, 400, 10000, 1.6, seed=71, gain=0.6), 0)
    fx.place(y, fx.impact(1.4, 78, gain=0.85, seed=72), at(bpm, 0, 8))
    return y


def x_triumph_game(bpm, n):
    y = _buf(n)
    fx.place(y, fx.riser(at(bpm, 1.0) / SR, 250, 11000, 1.7, seed=81, gain=0.8), 0)
    fx.place(y, fx.impact(2.4, 75, gain=1.0, seed=82), at(bpm, 1))
    for b in (2, 3):
        fx.place(y, fx.riser(at(bpm, 0.25) / SR, 800, 12000, 2.0, seed=83 + b, gain=0.35), at(bpm, b, 12))
    return y


def x_steal(bpm, n):
    y = _buf(n)
    fx.place(y, fx.zap(0.5, 1800, 120, gain=0.5, wave="sine"), at(bpm, 0, 8))
    fx.place(y, fx.s808(87.3, 0.6, gain=0.8), at(bpm, 0, 8))
    return y


def x_bankrupt(bpm, n):
    y = _buf(n)
    fx.place(y, fx.s808(46.2, 2.2, glide=0.08, gain=1.0, slide_to=34.6, slide_at=0.3), at(bpm, 0, 12))
    fx.place(y, fx.zap(0.9, 700, 80, gain=0.35, wave="sine"), at(bpm, 0, 12))
    return y


def x_match_point(bpm, n):
    y = _buf(n)
    fx.place(y, fx.riser(at(bpm, 1.0) / SR, 200, 10000, 1.8, seed=91, gain=0.9, pitch=(110, 880)), 0)
    fx.place(y, fx.impact(2.2, 80, gain=1.0, seed=92), at(bpm, 1))
    fx.place(y, fx.s808(43.65, 1.5, gain=0.9), at(bpm, 1))
    return y


EXTRAS = {
    "layer_tension": x_tension,
    "layer_drumroll": x_drumroll,
    "loop_sudden_death": x_sd,
    "loop_results": x_results,
    "sting_event": x_event,
    "sting_triumph_round": x_triumph,
    "sting_triumph_game": x_triumph_game,
    "sting_steal": x_steal,
    "sting_bankrupt": x_bankrupt,
    "sting_match_point": x_match_point,
}
