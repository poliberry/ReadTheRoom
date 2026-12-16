"""Minimal LMMS project writer plus the synth presets. Everything is built from LMMS oscillators and Kicker."""
from xml.sax.saxutils import quoteattr

TICKS_BEAT = 48
TICKS_BAR = 192
STEP = 12


def _el(tag, amt, att=0.0, dec=0.5, sus=1.0, rel=0.1, hold=0.0, lamt=0.0, lspd=0.1, lshp=0):
    return (
        f'<{tag} lspd="{lspd}" ctlenvamt="0" lpdel="0" pdel="0" amt="{amt}" hold="{hold}" syncmode="0" userwavefile="" '
        f'latt="0" sustain="{sus}" lamt="{lamt}" lshp="{lshp}" lspd_denominator="4" lspd_numerator="4" x100="0" '
        f'rel="{rel}" dec="{dec}" att="{att}"/>'
    )


def env(att=0.0, dec=0.5, sus=1.0, rel=0.15, cut=None, res=0.5, ftype=0, hold=0.0, fenv=None, wob=None):
    """Volume envelope plus an optional low-pass (cut in Hz).
    fenv = (amount, decay s): the cutoff opens by amount * 6000 Hz at the note start and falls back (pluck/acid).
    wob = (amount, period s): an LFO on the cutoff, restarting with every note."""
    wet = 0 if cut is None else 1
    cutel = ""
    if fenv or wob:
        a, d = fenv or (0.0, 0.1)
        lamt, per = (wob[0], wob[1]) if wob else (0.0, 1.0)
        cutel = _el("elcut", a, dec=d, sus=0.0, rel=0.1, lamt=lamt, lspd=round(per / 20.0, 5))
    return (
        f'<eldata fwet="{wet}" ftype="{ftype}" fres="{res}" fcut="{cut or 14000}">'
        f'<elvol lspd="0.1" ctlenvamt="0" lpdel="0" pdel="0" amt="1" hold="{hold}" syncmode="0" userwavefile="" '
        f'latt="0" sustain="{sus}" lamt="0" lshp="0" lspd_denominator="4" lspd_numerator="4" x100="0" '
        f'rel="{rel}" dec="{dec}" att="{att}"/>{cutel}</eldata>'
    )


def osc(waves=(2, 2, 2), vols=(100, 60, 0), coarse=(0, 0, 0), fine=(0, 7, 0), mod=(0, 0, 0)):
    a = {}
    for i in range(3):
        a[f"vol{i}"] = vols[i]
        a[f"wavetype{i}"] = waves[i]
        a[f"coarse{i}"] = coarse[i]
        a[f"finel{i}"] = -fine[i]
        a[f"finer{i}"] = fine[i]
        a[f"pan{i}"] = 0
        a[f"phoffset{i}"] = 0
        a[f"stphdetun{i}"] = 0
        a[f"userwavefile{i}"] = ""
    for i in (1, 2, 3):
        a[f"modalgo{i}"] = mod[i - 1]
    body = " ".join(f"{k}={quoteattr(str(v))}" for k, v in a.items())
    return f'<instrument name="tripleoscillator"><tripleoscillator {body}/></instrument>'


class Drum(tuple):
    """A drum preset: its tracks go to the 'd' group, which is never side-chained."""


class Track:
    def __init__(self, name, inst, notes, vol=100, pan=0, base=57, envelope=None, grp=None):
        if grp is None:
            grp = "d" if isinstance(inst, Drum) else "m"
        if isinstance(inst, tuple):
            inst, preset = inst
            envelope = envelope or preset
        self.name, self.inst, self.notes = name, inst, notes
        self.vol, self.pan, self.base = vol, pan, base
        self.grp = grp
        self.envelope = envelope or env()

    def xml(self, length, muted=False):
        notes = "".join(
            f'<note key="{k}" vol="{v}" pos="{p}" pan="0" len="{max(l, 1)}"/>' for k, p, l, v in sorted(self.notes, key=lambda n: n[1])
        )
        return (
            f'<track type="0" muted="{int(muted)}" name="{self.name}" solo="0">'
            f'<instrumenttrack pitch="0" vol="{self.vol}" fxch="0" pan="{self.pan}" basenote="{self.base}" usemasterpitch="1" pitchrange="1">'
            f"{self.inst}{self.envelope}"
            '<chordcreator chordrange="1" chord="0" chord-enabled="0"/>'
            '<arpeggiator arpdir="0" arpgate="100" arptime_denominator="4" syncmode="0" arp-enabled="0" arprange="2" arptime_numerator="4" arpmode="0" arp="8" arptime="158"/>'
            '<midiport inputchannel="0" fixedinputvelocity="-1" outputcontroller="0" outputchannel="1" fixedoutputvelocity="-1" readable="0" fixedoutputnote="-1" outputprogram="1" writable="0" basevelocity="127" inputcontroller="0"/>'
            '<fxchain numofeffects="0" enabled="0"/></instrumenttrack>'
            f'<pattern type="1" muted="0" steps="16" name="p" pos="0" len="{length}">{notes}</pattern></track>'
        )


def project(tracks, bpm, ticks, only=None):
    """ticks = musical length; one empty bar is added so release tails get rendered.
    only = a track group to render; the other groups are muted."""
    body = "".join(t.xml(ticks + TICKS_BAR, muted=only is not None and t.grp != only) for t in tracks)
    return (
        '<?xml version="1.0"?>\n<!DOCTYPE lmms-project>\n'
        '<lmms-project type="song" version="1.0" creator="LMMS" creatorversion="1.2.2">\n'
        f'<head timesig_denominator="4" bpm="{bpm}" masterpitch="0" mastervol="100" timesig_numerator="4"/>\n'
        f'<song><trackcontainer type="song">{body}</trackcontainer>'
        '<track type="6" muted="0" name="Automation track" solo="0"><automationtrack/></track></song></lmms-project>\n'
    )


def kicker(start, end, decay, dist=0.4, click=0.3, gain=0.55, follow=False, slope=0.06):
    f = int(follow)
    return (f'<instrument name="kicker"><kicker startfreq="{start}" endfreq="{end}" decay="{decay}" dist="{dist}" '
            f'distend="{dist}" gain="{gain}" env="0" noise="0" click="{click}" slope="{slope}" startnote="{f}" endnote="{f}"/></instrument>')


# (instrument, envelope) pairs. Pitched voices.
# osc(waves, vols, coarse, fine cents per side, mod): wave 2 saw, 3 square, 0 sine, 1 triangle, 6 noise; mod 2 mixes the oscillators.
VOICES = {
    # detuned saw stacks; the left and right channels detune in opposite directions, which is the stereo spread
    "supersaw": (osc((2, 2, 2), (100, 100, 100), (0, 0, 0), (0, 11, 24), (2, 2, 2)),
                 env(0.003, 0.5, 0.8, 0.1, cut=3400, res=0.25, ftype=7)),
    "stab": (osc((2, 2, 2), (100, 100, 100), (0, 0, 0), (0, 12, 26), (2, 2, 2)),
             env(0.002, 0.2, 0.3, 0.07, cut=1500, res=0.3, ftype=7, fenv=(0.55, 0.14))),
    "pad": (osc((2, 2, 3), (100, 100, 40), (0, 0, -12), (0, 10, 22), (2, 2, 2)),
            env(0.3, 0.5, 1.0, 0.6, cut=1500, res=0.2, ftype=7)),
    "pluck": (osc((2, 3, 0), (100, 55, 0), (0, 0, 0), (0, 6, 0), (2, 2, 2)),
              env(0.001, 0.15, 0.0, 0.05, cut=1000, res=0.35, ftype=7, fenv=(0.5, 0.11))),
    "lead": (osc((2, 3, 2), (100, 40, 70), (0, 0, 12), (0, 9, 16), (2, 2, 2)),
             env(0.004, 0.3, 0.8, 0.14, cut=4200, res=0.3, ftype=7, fenv=(0.3, 0.2))),
    "bass": (osc((2, 0, 3), (100, 45, 30), (0, -12, 0), (3, 0, 5), (2, 2, 2)),
             env(0.002, 0.22, 0.65, 0.05, cut=1000, res=0.45, ftype=7, fenv=(0.3, 0.12))),
    "reese": (osc((2, 2, 0), (100, 100, 35), (0, 0, -12), (0, 22, 0), (2, 2, 2)),
              env(0.01, 0.3, 1.0, 0.08, cut=520, res=0.15, ftype=7, wob=(0.7, 0.469))),
    "dark_arp": (osc((2, 3, 0), (100, 50, 0), (0, 0, 0), (0, 10, 0), (2, 2, 2)),
                 env(0.001, 0.16, 0.0, 0.06, cut=700, res=0.4, ftype=7, fenv=(0.35, 0.12))),
    "bell": (osc((0, 0, 1), (100, 30, 10), (0, 19, 24), (0, 0, 0), (0, 0, 0)),
             env(0.001, 0.6, 0.0, 0.3, cut=9000)),
    "warm_keys": (osc((1, 0, 2), (100, 40, 12), (0, 12, 0), (0, 5, 8), (2, 2, 2)),
                  env(0.003, 0.5, 0.2, 0.2, cut=2400, res=0.2, ftype=7, fenv=(0.2, 0.2))),
    "siren": (osc((2, 3, 2), (100, 60, 60), (0, 0, 0), (0, 25, 40), (2, 2, 2)),
              env(0.002, 0.15, 0.6, 0.08, cut=1800, res=0.35, ftype=7, fenv=(0.35, 0.1))),
    "womp": (osc((2, 3, 0), (100, 60, 80), (0, 0, -12), (0, 10, 0), (2, 2, 2)),
             env(0.01, 0.3, 1.0, 0.1, cut=450, res=0.12, ftype=7, wob=(0.9, 0.234))),
}


def _noise(att, dec, rel, cut, ftype, tone=0, tone_coarse=0, res=0.5, hold=0.0):
    return (osc((6, 0 if tone else 6, 0), (100, tone, 0), (0, tone_coarse, 0), (0, 0, 0)),
            env(att, dec, 0.0, rel, cut=cut, res=res, ftype=ftype, hold=hold))


DRUMS = {
    "kick_club": (kicker(215, 46, 330, 0.5, 0.45, 0.62), env()),
    "kick_punch": (kicker(260, 50, 250, 0.6, 0.55, 0.6), env()),
    "kick_soft": (kicker(130, 48, 260, 0.15, 0.2, 0.55), env()),
    "kick_long": (kicker(100, 30, 900, 0.2, 0.1), env()),
    "kick_hard": (kicker(230, 44, 420, 0.7, 0.5), env()),
    "tom_low": (kicker(110, 55, 380, 0.15, 0.1, 0.5), env()),
    "tom_mid": (kicker(190, 100, 280, 0.2, 0.15, 0.5, follow=True), env()),
    "blip": (kicker(1500, 700, 40, 0.0, 0.0, 0.3), env()),
    "snare": _noise(0.0, 0.17, 0.05, 2300, 2, tone=70, tone_coarse=-12, res=0.9),
    "snare_roll": _noise(0.0, 0.07, 0.03, 2500, 2, tone=40, tone_coarse=-8, res=0.8),
    "snare_soft": _noise(0.0, 0.1, 0.03, 1900, 2, tone=60, tone_coarse=-14, res=0.8),
    "snap": (osc((3, 6, 0), (100, 35, 0), (0, 0, 0), (0, 0, 0)), env(0.0, 0.03, 0.0, 0.015, cut=2200, ftype=2, res=0.8)),
    "rim": (osc((3, 6, 0), (100, 50, 0), (12, 0, 0), (0, 0, 0)), env(0.0, 0.03, 0.0, 0.02, cut=1800, ftype=1)),
    "clap": _noise(0.003, 0.13, 0.05, 1500, 2, res=1.3),
    "hat": _noise(0.0, 0.035, 0.015, 7500, 1),
    "hat_open": _noise(0.0, 0.22, 0.1, 6500, 1),
    "shaker": _noise(0.01, 0.06, 0.03, 5500, 1),
    "tick": (osc((3, 0, 0), (100, 0, 0), (24, 0, 0), (0, 0, 0)), env(0.0, 0.03, 0.0, 0.015, cut=3000, ftype=1)),
    "crash": _noise(0.0, 1.5, 0.4, 5000, 1),
}


def voice(name):
    return VOICES[name][0], VOICES[name][1]


def drumvoice(name):
    return Drum((DRUMS[name][0], DRUMS[name][1]))
