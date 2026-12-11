#!/usr/bin/env python3
"""Button glyphs for the controls hints: keyboard keys, an Xbox-style pad and a PlayStation-style pad.

Draws every glyph as an SVG, in the game's look (paper and ink keycaps, dark pad buttons with the
usual face-button colours), with labels set in Archivo and turned into paths, so the files need no
font to show. Writes the same files for both clients:

  godot/ui/glyphs/<set>/<name>.svg   (loaded by godot/ui/glyph.gd)
  public/glyphs/<set>/<name>.svg     (loaded by src/ui/Glyph.tsx)

and a contact sheet, assets/glyphs/sheet.html. Run from the repository root:

  pip install fonttools brotli
  python3 assets/glyphs/make_glyphs.py

The shapes are drawn here from scratch: plain button shapes and symbols, no console makers' logos.
"""
from __future__ import annotations

import math
import os
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parents[2]
FONT = ROOT / "godot/fonts/archivo.woff2"
OUTS = [ROOT / "godot/ui/glyphs", ROOT / "public/glyphs"]

INK = "#16130f"
INK_2 = "#26211b"
PAPER = "#f3ede2"
CARD = "#fbf8f1"
MUTED = "#7c7468"

# Pad buttons: a dark body with a lighter rim and a darker lift underneath.
PAD = "#23272e"
PAD_RIM = "#3a414c"
PAD_LIFT = "#0d0f12"
PAD_TEXT = "#eef1f5"

# ---------------------------------------------------------------- text as paths

_fonts: dict[tuple[int, int], TTFont] = {}


def _font(weight: int, width: int) -> TTFont:
    key = (weight, width)
    if key not in _fonts:
        f = TTFont(str(FONT))
        _fonts[key] = instancer.instantiateVariableFont(f, {"wght": weight, "wdth": width})
    return _fonts[key]


def text_width(s: str, size: float, weight=800, width=100) -> float:
    f = _font(weight, width)
    upm = f["head"].unitsPerEm
    cmap = f.getBestCmap()
    hmtx = f["hmtx"]
    return sum(hmtx[cmap[ord(ch)]][0] for ch in s) * size / upm


def text_path(s: str, size: float, cx: float, cy: float, weight=800, width=100) -> str:
    """The outline of `s` at `size` px, centred on (cx, cy) by its capital height."""
    f = _font(weight, width)
    upm = f["head"].unitsPerEm
    cmap = f.getBestCmap()
    gs = f.getGlyphSet()
    hmtx = f["hmtx"]
    cap = getattr(f["OS/2"], "sCapHeight", 0) or upm * 0.7
    k = size / upm
    x = cx - text_width(s, size, weight, width) / 2
    base = cy + cap * k / 2
    pen = SVGPathPen(gs)
    for ch in s:
        name = cmap[ord(ch)]
        gs[name].draw(TransformPen(pen, (k, 0, 0, -k, x, base)))
        x += hmtx[name][0] * k
    return pen.getCommands()


def fit_text(s: str, cx: float, cy: float, max_w: float, size: float, fill: str, weight=800) -> str:
    """Text that fits in max_w: condensed first, then smaller."""
    width = 100
    while text_width(s, size, weight, width) > max_w and width > 75:
        width -= 5
    while text_width(s, size, weight, width) > max_w and size > 8:
        size -= 1
    return f'<path d="{text_path(s, size, cx, cy, weight, width)}" fill="{fill}"/>'


# ---------------------------------------------------------------- shapes


def svg(w: int, h: int, body: str) -> str:
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{body}</svg>\n'


def rrect(x, y, w, h, r, fill, stroke=None, sw=0) -> str:
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}"{s}/>'


def circle(cx, cy, r, fill, stroke=None, sw=0) -> str:
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}"{s}/>'


def keycap(label: str | None, w: int = 64, icon: str = "") -> str:
    """A paper keycap with an ink edge and a lift, like the game's buttons."""
    h = 64
    body = rrect(3, 7, w - 6, h - 10, 11, INK)  # the lift
    body += rrect(3, 3, w - 6, h - 10, 11, CARD, INK, 3)
    if label:
        size = 26 if len(label) == 1 else 19
        body += fit_text(label, w / 2, 3 + (h - 10) / 2, w - 22, size, INK)
    body += icon
    return svg(w, h, body)


def arrow(cx, cy, angle_deg, size=13, color=INK) -> str:
    """A solid arrow pointing at angle_deg (0 = right, 90 = down)."""
    a = math.radians(angle_deg)
    pts = [(size, 0), (-size * 0.2, -size * 0.85), (-size * 0.2, -size * 0.32), (-size, -size * 0.32), (-size, size * 0.32), (-size * 0.2, size * 0.32), (-size * 0.2, size * 0.85)]
    rot = [(cx + x * math.cos(a) - y * math.sin(a), cy + x * math.sin(a) + y * math.cos(a)) for x, y in pts]
    return f'<path d="M{" L".join(f"{x:.2f},{y:.2f}" for x, y in rot)} Z" fill="{color}"/>'


def pad_button(inner: str, r=27) -> str:
    """A round face button: dark body, rim, lift."""
    body = circle(32, 35, r, PAD_LIFT)
    body += circle(32, 31, r, PAD, PAD_RIM, 2.5)
    return svg(64, 64, body + inner)


def letter_button(letter: str, color: str) -> str:
    return pad_button(fit_text(letter, 32, 31, 40, 30, color, 900))


def shoulder(label: str, side: str, trigger: bool) -> str:
    """A bumper (wide, rounded top on its outer side) or a trigger (taller, rounded top)."""
    w, h = 88, 64
    if trigger:
        x, y, bw, bh = 16, 3, 56, 52
        d = f"M{x},{y + bh} L{x},{y + 18} Q{x},{y} {x + 18},{y} L{x + bw - 18},{y} Q{x + bw},{y} {x + bw},{y + 18} L{x + bw},{y + bh} Z"
    else:
        x, y, bw, bh = 5, 12, 78, 42
        big, small = 20, 8
        tl, tr = (big, small) if side == "l" else (small, big)
        d = f"M{x},{y + bh - 8} L{x},{y + tl} Q{x},{y} {x + tl},{y} L{x + bw - tr},{y} Q{x + bw},{y} {x + bw},{y + tr} L{x + bw},{y + bh - 8} Q{x + bw},{y + bh} {x + bw - 8},{y + bh} L{x + 8},{y + bh} Q{x},{y + bh} {x},{y + bh - 8} Z"
    body = f'<path d="{d}" fill="{PAD_LIFT}" transform="translate(0,4)"/>'
    body += f'<path d="{d}" fill="{PAD}" stroke="{PAD_RIM}" stroke-width="2.5"/>'
    body += fit_text(label, w / 2, y + bh / 2 + (3 if trigger else 0), bw - 18, 22, PAD_TEXT, 900)
    return svg(w, h, body)


def stick(label: str, pressed: bool = False) -> str:
    body = circle(32, 35, 27, PAD_LIFT)
    body += circle(32, 31, 27, PAD, PAD_RIM, 2.5)
    body += circle(32, 31, 19, "none", PAD_RIM, 2)
    if pressed:  # a press: arrows pushing in
        body += circle(32, 31, 19, "#4a5260")
    body += fit_text(label, 32, 31, 30, 20 if len(label) == 1 else 16, PAD_TEXT, 900)
    return svg(64, 64, body)


def dpad(lit: str, style: str) -> str:
    """A d-pad with some arms lit ('u', 'd', 'l', 'r' in `lit`). Xbox style: one cross;
    PlayStation style: four separate pointed arms."""
    body = ""
    arms = {"u": -90, "d": 90, "l": 180, "r": 0}
    if style == "xbox":
        d = "M24,6 h16 a3,3 0 0 1 3,3 v14 h14 a3,3 0 0 1 3,3 v12 a3,3 0 0 1 -3,3 h-14 v14 a3,3 0 0 1 -3,3 h-16 a3,3 0 0 1 -3,-3 v-14 h-14 a3,3 0 0 1 -3,-3 v-12 a3,3 0 0 1 3,-3 h14 v-14 a3,3 0 0 1 3,-3 Z"
        body += f'<path d="{d}" fill="{PAD_LIFT}" transform="translate(0,3)"/>'
        body += f'<path d="{d}" fill="{PAD}" stroke="{PAD_RIM}" stroke-width="2.5"/>'
        for k, ang in arms.items():
            a = math.radians(ang)
            cx, cy = 32 + math.cos(a) * 17, 32 + math.sin(a) * 17
            body += arrow(cx, cy, ang, 6.5, PAD_TEXT if k in lit else "#59616e")
    else:
        for k, ang in arms.items():
            # a pointed arm, pointing in to the middle
            arm = "M-5,-9 h17 a3,3 0 0 1 3,3 v12 a3,3 0 0 1 -3,3 h-17 l-8,-9 Z"
            t = f"translate(32,32) rotate({ang}) translate(14,0)"
            body += f'<path d="{arm}" fill="{PAD_LIFT}" transform="translate(0,3) {t}"/>'
            on = k in lit
            body += f'<path d="{arm}" fill="{PAD_TEXT if on else PAD}" stroke="{PAD_RIM}" stroke-width="2.2" transform="{t}"/>'
            a = math.radians(ang)
            body += arrow(32 + math.cos(a) * 20, 32 + math.sin(a) * 20, ang, 5, PAD if on else "#59616e")
    return svg(64, 64, body)


def menu_button(kind: str) -> str:
    """Small round system buttons: three lines (menu / options), two squares (view), a share mark (create)."""
    body = circle(32, 35, 22, PAD_LIFT) + circle(32, 31, 22, PAD, PAD_RIM, 2.5)
    if kind == "lines":
        for dy in (-7, 0, 7):
            body += rrect(21, 31 + dy - 1.6, 22, 3.2, 1.6, PAD_TEXT)
    elif kind == "squares":
        body += rrect(19, 21, 17, 14, 3, "none", PAD_TEXT, 2.6)
        body += rrect(27, 27, 17, 14, 3, PAD, PAD_TEXT, 2.6)
    elif kind == "share":  # an arrow up out of a tray
        body += f'<path d="M24,30 v8 h16 v-8" fill="none" stroke="{PAD_TEXT}" stroke-width="2.8" stroke-linejoin="round" stroke-linecap="round"/>'
        body += arrow(32, 25, -90, 8, PAD_TEXT)
    return svg(64, 64, body)


def touchpad() -> str:
    body = rrect(6, 15, 76, 40, 10, PAD_LIFT) + rrect(6, 11, 76, 40, 10, PAD, PAD_RIM, 2.5)
    body += rrect(14, 18, 60, 26, 6, "#2c323b", PAD_RIM, 1.5)
    return svg(88, 64, body)


# PlayStation-style face symbols, drawn as strokes
PS_COLORS = {"cross": "#7fa7ea", "circle": "#ff6f6f", "square": "#e891d8", "triangle": "#3fcfa6"}


def ps_face(kind: str) -> str:
    c = PS_COLORS[kind]
    st = f'fill="none" stroke="{c}" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"'
    if kind == "cross":
        inner = f'<path d="M22,21 L42,41 M42,21 L22,41" {st}/>'
    elif kind == "circle":
        inner = f'<circle cx="32" cy="31" r="11" {st}/>'
    elif kind == "square":
        inner = f'<rect x="21.5" y="20.5" width="21" height="21" rx="1.5" {st}/>'
    else:
        inner = f'<path d="M32,19.5 L44,40.5 L20,40.5 Z" {st}/>'
    return pad_button(inner)


def mouse(button: str) -> str:
    body = rrect(14, 7, 36, 54, 18, INK) + rrect(14, 3, 36, 54, 18, CARD, INK, 3)
    body += f'<path d="M32,4 V24 M15,24 H49" stroke="{INK}" stroke-width="2.5"/>'
    if button == "left":
        body += f'<path d="M30.8,5.4 V22.8 H16.2 V21 A16.6,16.6 0 0 1 30.8,5.4 Z" fill="#e8472b"/>'
    elif button == "right":
        body += f'<path d="M33.2,5.4 V22.8 H47.8 V21 A16.6,16.6 0 0 0 33.2,5.4 Z" fill="#e8472b"/>'
    elif button == "wheel":
        body += rrect(29, 9, 6, 11, 3, "#e8472b", INK, 1.5)
    return svg(64, 64, body)


# ---------------------------------------------------------------- the sets


def build() -> dict[str, dict[str, str]]:
    sets: dict[str, dict[str, str]] = {"keyboard": {}, "xbox": {}, "playstation": {}}
    kb = sets["keyboard"]
    for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
        kb[ch.lower()] = keycap(ch)
    for name, label, w in [("enter", "Enter", 104), ("esc", "Esc", 76), ("space", "Space", 128), ("tab", "Tab", 80), ("backspace", "Backspace", 140), ("shift", "Shift", 96), ("ctrl", "Ctrl", 80), ("alt", "Alt", 72)]:
        kb[name] = keycap(label, w)
    for name, ang in [("up", -90), ("down", 90), ("left", 180), ("right", 0)]:
        kb[name] = keycap(None, 64, arrow(32, 29.5, ang, 13))
    kb["left_right"] = keycap(None, 96, arrow(30, 29.5, 180, 11) + arrow(66, 29.5, 0, 11))
    kb["up_down"] = keycap(None, 96, arrow(30, 29.5, -90, 11) + arrow(66, 29.5, 90, 11))
    kb["mouse_left"] = mouse("left")
    kb["mouse_right"] = mouse("right")
    kb["mouse_wheel"] = mouse("wheel")
    kb["mouse"] = mouse("")

    xb = sets["xbox"]
    for letter, color in [("a", "#5dbb3f"), ("b", "#e5473d"), ("x", "#3f8ae0"), ("y", "#f0b72d")]:
        xb[letter] = letter_button(letter.upper(), color)
    xb["lb"] = shoulder("LB", "l", False)
    xb["rb"] = shoulder("RB", "r", False)
    xb["lt"] = shoulder("LT", "l", True)
    xb["rt"] = shoulder("RT", "r", True)
    xb["ls"] = stick("L")
    xb["rs"] = stick("R")
    xb["ls_press"] = stick("LS", True)
    xb["rs_press"] = stick("RS", True)
    xb["menu"] = menu_button("lines")
    xb["view"] = menu_button("squares")

    ps = sets["playstation"]
    for k in PS_COLORS:
        ps[k] = ps_face(k)
    ps["l1"] = shoulder("L1", "l", False)
    ps["r1"] = shoulder("R1", "r", False)
    ps["l2"] = shoulder("L2", "l", True)
    ps["r2"] = shoulder("R2", "r", True)
    ps["ls"] = stick("L")
    ps["rs"] = stick("R")
    ps["ls_press"] = stick("L3", True)
    ps["rs_press"] = stick("R3", True)
    ps["options"] = menu_button("lines")
    ps["create"] = menu_button("share")
    ps["touchpad"] = touchpad()

    for name, style in [("xbox", "xbox"), ("playstation", "ps")]:
        s = sets[name]
        for key, lit in [("dpad", ""), ("dpad_up", "u"), ("dpad_down", "d"), ("dpad_left", "l"), ("dpad_right", "r"), ("dpad_left_right", "lr"), ("dpad_up_down", "ud")]:
            s[key] = dpad(lit, style)
    return sets


def main() -> None:
    sets = build()
    for out in OUTS:
        for set_name, glyphs in sets.items():
            d = out / set_name
            d.mkdir(parents=True, exist_ok=True)
            for old in d.glob("*.svg"):
                if old.stem not in glyphs:
                    old.unlink()
            for name, data in glyphs.items():
                (d / f"{name}.svg").write_text(data)
    # contact sheet
    rows = []
    for set_name, glyphs in sets.items():
        cells = "".join(f'<figure><div>{data}</div><figcaption>{name}</figcaption></figure>' for name, data in glyphs.items())
        rows.append(f"<h2>{set_name}</h2><section>{cells}</section>")
    sheet = (
        "<!doctype html><meta charset=utf-8><title>Glyphs</title><style>"
        "body{background:#1b2735;color:#f3ede2;font:600 13px system-ui;padding:20px}"
        "section{display:flex;flex-wrap:wrap;gap:14px}figure{margin:0;text-align:center}"
        "figure div{height:64px;display:flex;align-items:end;justify-content:center}"
        "figcaption{opacity:.7;margin-top:4px}</style>" + "".join(rows)
    )
    (ROOT / "assets/glyphs/sheet.html").write_text(sheet)
    print(", ".join(f"{k}: {len(v)}" for k, v in sets.items()))


if __name__ == "__main__":
    main()
