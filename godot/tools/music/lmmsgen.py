"""Minimal LMMS project writer plus the synth presets. Everything is built from LMMS oscillators and Kicker."""
from xml.sax.saxutils import quoteattr

TICKS_BEAT = 48
TICKS_BAR = 192
STEP = 12


def env(att=0.0, dec=0.5, sus=1.0, rel=0.15, cut=None, res=0.5, ftype=0, hold=0.0):
    """Volume envelope plus an optional static low-pass (cut in Hz)."""
    wet = 0 if cut is None else 1
    return (
        f'<eldata fwet="{wet}" ftype="{ftype}" fres="{res}" fcut="{cut or 14000}">'
        f'<elvol lspd="0.1" ctlenvamt="0" lpdel="0" pdel="0" amt="1" hold="{hold}" syncmode="0" userwavefile="" '
        f'latt="0" sustain="{sus}" lamt="0" lshp="0" lspd_denominator="4" lspd_numerator="4" x100="0" '
        f'rel="{rel}" dec="{dec}" att="{att}"/></eldata>'
    )


def osc(waves=(2, 2, 2), vols=(100, 60, 0), coarse=(0, 0, 0), fine=(0, 7, 0)):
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
        a[f"modalgo{i}"] = 0
    body = " ".join(f"{k}={quoteattr(str(v))}" for k, v in a.items())
    return f'<instrument name="tripleoscillator"><tripleoscillator {body}/></instrument>'


class Track:
    def __init__(self, name, inst, notes, vol=100, pan=0, base=57, envelope=None):
        if isinstance(inst, tuple):
            inst, preset = inst
            envelope = envelope or preset
        self.name, self.inst, self.notes = name, inst, notes
        self.vol, self.pan, self.base = vol, pan, base
        self.envelope = envelope or env()

    def xml(self, length):
        notes = "".join(
            f'<note key="{k}" vol="{v}" pos="{p}" pan="0" len="{max(l, 1)}"/>' for k, p, l, v in sorted(self.notes, key=lambda n: n[1])
        )
        return (
            f'<track type="0" muted="0" name="{self.name}" solo="0">'
            f'<instrumenttrack pitch="0" vol="{self.vol}" fxch="0" pan="{self.pan}" basenote="{self.base}" usemasterpitch="1" pitchrange="1">'
            f"{self.inst}{self.envelope}"
            '<chordcreator chordrange="1" chord="0" chord-enabled="0"/>'
            '<arpeggiator arpdir="0" arpgate="100" arptime_denominator="4" syncmode="0" arp-enabled="0" arprange="2" arptime_numerator="4" arpmode="0" arp="8" arptime="158"/>'
            '<midiport inputchannel="0" fixedinputvelocity="-1" outputcontroller="0" outputchannel="1" fixedoutputvelocity="-1" readable="0" fixedoutputnote="-1" outputprogram="1" writable="0" basevelocity="127" inputcontroller="0"/>'
            '<fxchain numofeffects="0" enabled="0"/></instrumenttrack>'
            f'<pattern type="1" muted="0" steps="16" name="p" pos="0" len="{length}">{notes}</pattern></track>'
        )


def project(tracks, bpm, ticks):
    """ticks = musical length; one empty bar is added so release tails get rendered."""
    body = "".join(t.xml(ticks + TICKS_BAR) for t in tracks)
    return (
        '<?xml version="1.0"?>\n<!DOCTYPE lmms-project>\n'
        '<lmms-project type="song" version="1.0" creator="LMMS" creatorversion="1.2.2">\n'
        f'<head timesig_denominator="4" bpm="{bpm}" masterpitch="0" mastervol="100" timesig_numerator="4"/>\n'
        f'<song><trackcontainer type="song">{body}</trackcontainer>'
        '<track type="6" muted="0" name="Automation track" solo="0"><automationtrack/></track></song></lmms-project>\n'
    )


def kicker(start, end, decay, dist=0.4, click=0.3, gain=0.55, follow=False):
    f = int(follow)
    return (f'<instrument name="kicker"><kicker startfreq="{start}" endfreq="{end}" decay="{decay}" dist="{dist}" '
            f'distend="{dist}" gain="{gain}" env="0" noise="0" click="{click}" slope="0.06" startnote="{f}" endnote="{f}"/></instrument>')


# (instrument, envelope) pairs. Pitched voices
VOICES = {
    "rhodes": (osc((0, 0, 1), (100, 26, 10), (0, 12, 24), (0, 3, 0)), env(0.002, 1.6, 0.12, 0.3, cut=3200, res=0.6)),
    "bass": (osc((2, 3, 0), (100, 55, 0), (0, -12, 0), (4, 6, 0)), env(0.004, 0.3, 0.55, 0.09, cut=650, res=1.1, ftype=7)),
    "pad": (osc((2, 2, 2), (100, 90, 70), (0, 0, 12), (9, 14, 6)), env(0.35, 0.5, 1.0, 0.9, cut=1500, res=0.5, ftype=7)),
    "trumpet": (osc((2, 3, 2), (100, 40, 30), (0, 0, 12), (3, 6, 0)), env(0.03, 0.2, 0.75, 0.15, cut=1700, res=1.3, ftype=7)),
    "strings": (osc((2, 2, 2), (100, 90, 60), (0, 0, 12), (8, 12, 5)), env(0.02, 0.4, 0.6, 0.12, cut=2400, res=0.4, ftype=7)),
    "tremolo": (osc((2, 2, 2), (100, 90, 60), (0, 0, 12), (10, 16, 8)), env(0.12, 0.5, 1.0, 1.0, cut=1900, res=0.5, ftype=7)),
    "vibes": (osc((0, 0, 0), (100, 28, 8), (0, 24, 36), (0, 2, 0)), env(0.002, 1.4, 0.0, 0.5, cut=6000)),
    "celesta": (osc((0, 0, 0), (100, 45, 15), (0, 12, 24), (0, 0, 0)), env(0.002, 0.9, 0.0, 0.4, cut=9000)),
    "brass": (osc((2, 2, 3), (100, 80, 40), (0, 0, 0), (4, 8, 0)), env(0.04, 0.2, 0.85, 0.2, cut=2600, res=0.9, ftype=7)),
    "choir": (osc((2, 1, 2), (80, 100, 50), (0, 12, 0), (6, 0, 12)), env(0.18, 0.5, 1.0, 1.2, cut=1200, res=0.6, ftype=7)),
    "trombone": (osc((2, 3, 2), (100, 50, 30), (0, 0, 0), (4, 7, 0)), env(0.06, 0.2, 0.85, 0.3, cut=1000, res=1.0, ftype=7)),
    "tuba": (osc((3, 2, 0), (100, 60, 0), (0, -12, 0), (3, 5, 0)), env(0.04, 0.3, 0.8, 0.4, cut=450, res=0.6, ftype=7)),
    "pizz": (osc((1, 2, 0), (100, 50, 0), (0, 0, 0), (3, 6, 0)), env(0.002, 0.28, 0.0, 0.1, cut=2800)),
    "sub": (osc((2, 3, 0), (90, 40, 40), (0, 0, 0), (6, 9, 0)), env(0.4, 0.5, 1.0, 1.2, cut=260, ftype=7)),
    "sdbass": (osc((2, 3, 0), (100, 60, 0), (0, 0, 0), (8, 5, 0)), env(0.005, 0.18, 0.55, 0.06, cut=900, res=1.4, ftype=7)),
}


def _noise(att, dec, rel, cut, ftype, tone=0, tone_coarse=0, res=0.5, hold=0.0):
    return (osc((6, 0 if tone else 6, 0), (100, tone, 0), (0, tone_coarse, 0), (0, 0, 0)),
            env(att, dec, 0.0, rel, cut=cut, res=res, ftype=ftype, hold=hold))


DRUMS = {
    "kick_soft": (kicker(110, 42, 330, 0.25, 0.2), env()),
    "kick_deep": (kicker(135, 38, 420, 0.35, 0.25), env()),
    "kick_hard": (kicker(190, 45, 300, 0.7, 0.5), env()),
    "kick_long": (kicker(100, 30, 800, 0.2, 0.1), env()),
    "tom_low": (kicker(110, 62, 380, 0.1, 0.1, 0.5), env()),
    "tom_mid": (kicker(175, 100, 300, 0.1, 0.1, 0.5, follow=True), env()),
    "conga": (kicker(330, 200, 160, 0.05, 0.1, 0.45, follow=True), env()),
    "snare": _noise(0.0, 0.14, 0.04, 2000, 2, tone=90, tone_coarse=-14, res=0.8),
    "snare_hard": _noise(0.0, 0.2, 0.05, 2400, 2, tone=90, tone_coarse=-12, res=0.8),
    "snare_soft": _noise(0.0, 0.1, 0.03, 1800, 2, tone=80, tone_coarse=-14, res=0.8),
    "snare_short": _noise(0.0, 0.05, 0.02, 1200, 1, tone=30, tone_coarse=-10),
    "sidestick": (osc((3, 6, 0), (100, 40, 0), (0, 0, 0), (0, 0, 0)), env(0.0, 0.035, 0.0, 0.02, cut=1500, ftype=1)),
    "rim": (osc((3, 6, 0), (100, 50, 0), (12, 0, 0), (0, 0, 0)), env(0.0, 0.03, 0.0, 0.02, cut=1500, ftype=1)),
    "clap": _noise(0.004, 0.12, 0.05, 1400, 2, res=1.2),
    "hat": _noise(0.0, 0.04, 0.02, 7000, 1),
    "hat_open": _noise(0.0, 0.3, 0.12, 6000, 1),
    "shaker": _noise(0.012, 0.07, 0.03, 5000, 1),
    "clav": (osc((3, 0, 0), (100, 0, 0), (12, 0, 0), (0, 0, 0)), env(0.0, 0.04, 0.0, 0.02, cut=1800, ftype=1)),
    "wood": (osc((1, 0, 0), (100, 30, 0), (12, 24, 0), (0, 0, 0)), env(0.0, 0.07, 0.0, 0.03)),
    "crash": _noise(0.0, 1.6, 0.4, 4500, 1),
    "swell": _noise(1.1, 0.4, 0.05, 4500, 1),
}


def voice(name):
    return VOICES[name][0], VOICES[name][1]


def drumvoice(name):
    return DRUMS[name][0], DRUMS[name][1]
