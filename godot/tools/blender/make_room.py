"""Models the card room round the table in Blender, bakes its lighting with Cycles, and exports it into
godot/table/models/:

    pip install bpy numpy pillow
    python3 godot/tools/blender/make_textures.py    # damask, rug, city and paintings first
    python3 godot/tools/blender/make_room.py        # a few minutes: most of it is the bake
    godot --headless --import --path godot

Units: 1 = a card's width (63 mm), as on the table; the baize is at y = 0 and the floor 9 below. Coordinates
here are written as Godot's (x right, y up, z toward the player) and turned into Blender's on the way in.

  room.glb         Shell (walls, panelling, floor, ceiling, rug, window, door), Furniture (bar, bookcase and books,
                   chairs, lamps, frames), Detail (cushions, a pile of books; dropped on low quality), TableBase
                   (the pedestal under the table; lit live, not baked). Material slots are only names:
                   table/room_set.gd gives them shaders. UV1 is box-mapped in units (paintings, the rug and
                   the window 0..1); UV2 is the lightmap's.
  bottles.glb      Bottle0..3 and a rocks glass, each with Glass and Liquid slots, for the bar's MultiMeshes
  tex/room_light.png  the baked light on UV2, one light group per channel (normalised, gamma 2.2): R the lamp over
                   the table, G the wall lights, bar and floor lamp, B the room's dim fill, A the window.
                   room_set.gd mixes them, so the table lamp can go red or out on its own.
  room_props.json  where the bottles stand and where the lights are (for glows), and each channel's scale
"""
import json
import math
import os
import random

import bpy  # first: bmesh and mathutils come with it
import bmesh
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "table", "models"))
LIGHTMAP = int(os.environ.get("ROOM_LIGHTMAP", "2048"))
SAMPLES = int(os.environ.get("ROOM_SAMPLES", "96"))

# the room, in Godot coordinates
FLOOR = -9.0
CEIL = 32.0
BACK, FRONT = -34.0, 30.0  # wall planes (z)
LEFT, RIGHT = -36.0, 36.0  # (x)
DADO = FLOOR + 14.5  # top of the panelling
PICTURE_RAIL = CEIL - 5.0
WINDOW = {"z0": -14.0, "z1": 4.0, "y0": FLOOR + 14.0, "y1": FLOOR + 34.5}
DOOR = {"z0": -2.0, "z1": 12.0, "y1": FLOOR + 33.0}
BAR = {"x0": -26.0, "x1": -4.0, "depth": 7.5, "top": FLOOR + 14.5, "shelves": [FLOOR + 23.5, FLOOR + 31.0]}
BOOKCASE = {"z0": -32.5, "z1": -21.5, "depth": 5.5, "top": FLOOR + 36.0}
LAMP_Y = 12.2  # the bottom of the shade over the table (out of the game camera's view)


def G(x, y, z):
    """A Godot point as Blender's."""
    return Vector((x, -z, y))


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


class Part:
    """One exported object: a bmesh with named material slots, box-mapped UVs and vertex colours."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.col = self.bm.loops.layers.color.new("Col")
        self.done = self.bm.faces.layers.int.new("done")  # 1 once a primitive's faces are finished
        self.slots = []

    def slot(self, s):
        if s not in self.slots:
            self.slots.append(s)
        return self.slots.index(s)

    def mark(self):
        # (bmesh ops reuse freed slots, so new faces aren't always at the end: they're found by their "done" flag)
        return 0

    def finish(self, start, slot, color=(1, 1, 1), uv_scale=1.0, uv="box", smooth=False):
        """Sets slot, colour and UVs on every face made since the last finish(), and returns them."""
        idx = self.slot(slot)
        c = (color[0], color[1], color[2], 1.0)
        faces = self._since(start)
        for f in faces:
            f[self.done] = 1
            f.material_index = idx
            f.smooth = smooth
            n = f.normal
            ax = max(range(3), key=lambda i: abs(n[i]))
            for loop in f.loops:
                p = loop.vert.co
                loop[self.col] = c
                if uv == "box":
                    # in Godot terms: walls facing x map (z, y), facing z map (x, y), floors map (x, z)
                    if ax == 0:
                        loop[self.uv].uv = (-p.y * uv_scale * (1 if n[0] < 0 else -1), p.z * uv_scale)
                    elif ax == 1:
                        loop[self.uv].uv = (p.x * uv_scale * (1 if n[1] < 0 else -1), p.z * uv_scale)
                    else:
                        loop[self.uv].uv = (p.x * uv_scale, p.y * uv_scale)
        return faces

    def box(self, slot, lo, hi, bevel=0.0, color=(1, 1, 1), uv_scale=1.0, rot_y=0.0, pivot=None, segs=1):
        """An axis-aligned box from Godot corner lo to hi (turned rot_y about pivot, or its own centre)."""
        start = self.mark()
        lo, hi = Vector(lo), Vector(hi)
        size = hi - lo
        # bevelled on its own and merged in, so the bevel can't touch anything else
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        bmesh.ops.scale(tmp, vec=(size.x, size.z, size.y), verts=tmp.verts[:])
        if bevel > 0:
            bmesh.ops.bevel(tmp, geom=tmp.edges[:], offset=min(bevel, min(size) * 0.45), segments=segs, affect="EDGES")
        mesh = bpy.data.meshes.new("tmp")
        tmp.to_mesh(mesh)
        tmp.free()
        self.bm.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
        verts = list({v for f in self._since() for v in f.verts})
        c = (lo + hi) / 2
        m = Matrix.Translation(G(*c))
        if rot_y:
            p = G(*(pivot if pivot is not None else c))
            m = Matrix.Translation(p) @ Matrix.Rotation(rot_y, 4, "Z") @ Matrix.Translation(-p) @ m
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self.finish(start, slot, color, uv_scale, smooth=bevel > 0 and segs > 1)

    def lathe(self, slot, profile, at, segs=24, color=(1, 1, 1), uv_scale=1.0, cap=False, smooth=True, scale=(1, 1), outward=True):
        """Spins (radius, height) points round a vertical axis at Godot point `at` (scale squashes it x/z).
        Faces point away from the axis, or toward it with outward=False (the inside of a shade)."""
        start = self.mark()
        rings = []
        for r, h in profile:
            if r < 1e-6:
                v = self.bm.verts.new(G(at[0], at[1] + h, at[2]))
                rings.append([v] * segs)
                continue
            ring = []
            for s in range(segs):
                a = math.tau * s / segs
                ring.append(self.bm.verts.new(G(at[0] + math.cos(a) * r * scale[0], at[1] + h, at[2] + math.sin(a) * r * scale[1])))
            rings.append(ring)
        for i in range(len(rings) - 1):
            for s in range(segs):
                t = (s + 1) % segs
                vs = []
                for v in (rings[i][s], rings[i][t], rings[i + 1][t], rings[i + 1][s]):
                    if v not in vs:
                        vs.append(v)
                if len(vs) >= 3:
                    try:
                        self.bm.faces.new(vs)
                    except ValueError:
                        pass
        if cap:
            for ring in (rings[0], rings[-1]):
                if len(set(ring)) > 2:
                    try:
                        self.bm.faces.new(ring)
                    except ValueError:
                        pass
        # face them all one way: vote on which side of the axis the normals point
        faces = self._since(start)
        axis = G(*at)
        vote = 0.0
        for f in faces:
            f.normal_update()
            c = f.calc_center_median()
            radial = Vector((c.x - axis.x, c.y - axis.y, 0.0))
            vote += f.normal.dot(radial)
        if (vote < 0) == outward:
            bmesh.ops.reverse_faces(self.bm, faces=faces)
        faces = self.finish(start, slot, color, uv_scale, uv="none", smooth=smooth)
        # u round, v up, in units
        for f in faces:
            for loop in f.loops:
                p = loop.vert.co
                loop[self.uv].uv = (math.atan2(p.y + at[2], p.x - at[0]) / math.tau * segs * 0.25, p.z * uv_scale)
        return faces

    def _since(self, start=0):
        """The faces made since the last finish()."""
        return [f for f in self.bm.faces if not f[self.done]]

    def tube(self, slot, a, b, r, segs=10, color=(1, 1, 1)):
        """A cylinder from Godot point a to b."""
        start = self.mark()
        a, b = Vector(a), Vector(b)
        d = b - a
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=d.length)
        z = G(*d).normalized()
        rot = Vector((0, 0, 1)).rotation_difference(z).to_matrix().to_4x4()
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(G(*((a + b) / 2))) @ rot, verts=res["verts"])
        return self.finish(start, slot, color, smooth=True)

    def quad(self, slot, corners, uvs, color=(1, 1, 1)):
        """A single face through Godot points, with its own UVs."""
        start = self.mark()
        f = self.bm.faces.new([self.bm.verts.new(G(*p)) for p in corners])
        self.finish(start, slot, color, uv="none")
        for loop, uv in zip(f.loops, uvs):
            loop[self.uv].uv = uv
        return f

    def shape(self, slot, verts, faces, at, rot_y=0.0, subdiv=0, color=(1, 1, 1), uv_scale=1.0):
        """A closed mesh from Godot points (relative to `at`, turned rot_y about it) and faces of indices, smooth
        shaded. With subdiv the points are a cage that Catmull-Clark rounds off that many times: a soft shape (a
        cushion) from a few dozen points. Normals are worked out here, so the faces may be wound either way."""
        start = self.mark()
        mesh = bpy.data.meshes.new("tmp")
        mesh.from_pydata([G(*v) for v in verts], [], faces)
        if subdiv:
            obj = bpy.data.objects.new("tmp", mesh)
            bpy.context.scene.collection.objects.link(obj)
            mod = obj.modifiers.new("subdiv", "SUBSURF")
            mod.levels = mod.render_levels = subdiv
            smooth = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
            bpy.data.objects.remove(obj)
            bpy.data.meshes.remove(mesh)
            mesh = smooth
        self.bm.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
        new = self._since()
        bmesh.ops.recalc_face_normals(self.bm, faces=new)
        # (recalc only makes them agree: a thin shape like a scatter cushion can come out inside out, which the
        # signed volume shows)
        mid = sum((f.calc_center_median() for f in new), Vector()) / len(new)
        if sum(f.normal.dot(f.calc_center_median() - mid) * f.calc_area() for f in new) < 0:
            bmesh.ops.reverse_faces(self.bm, faces=new)
        verts = list({v for f in new for v in f.verts})
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(G(*at)) @ Matrix.Rotation(rot_y, 4, "Z"), verts=verts)
        return self.finish(start, slot, color, uv_scale, smooth=True)

    def cull(self):
        """Drops faces nobody can see (backs against a wall, bottoms on the floor, anything outside the room), so the
        lightmap's texels go where they show. The window's reveal, sashes and the view outside are kept."""
        dead = []
        eps = 0.06
        for f in self.bm.faces:
            if self.slots[f.material_index] in ("City", "Glass"):
                continue
            c = f.calc_center_median()
            n = f.normal
            x, y, z = c.x, c.z, -c.y  # Godot's
            nx, ny, nz = n.x, n.z, -n.y
            in_window = x < LEFT + 0.5 and WINDOW["z0"] - 1.3 < z < WINDOW["z1"] + 1.3 and WINDOW["y0"] - 1.1 < y < WINDOW["y1"] + 1.5
            in_door = x > RIGHT - 0.5 and DOOR["z0"] - 1.5 < z < DOOR["z1"] + 1.5 and y < DOOR["y1"] + 1.5
            outside = x < LEFT - eps or x > RIGHT + eps or z < BACK - eps or z > FRONT + eps or y < FLOOR - eps or y > CEIL + eps
            backs = ((abs(x - LEFT) < eps and nx < -0.9) or (abs(x - RIGHT) < eps and nx > 0.9) or (abs(z - BACK) < eps and nz < -0.9)
                     or (abs(z - FRONT) < eps and nz > 0.9) or (abs(y - FLOOR) < eps and ny < -0.9) or (abs(y - CEIL) < eps and ny > 0.9))
            if (outside and not in_window and not in_door) or backs:
                dead.append(f)
        bmesh.ops.delete(self.bm, geom=dead, context="FACES")

    def build(self):
        self.cull()
        mesh = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        self.bm.to_mesh(mesh)
        self.bm.free()
        for s in self.slots:
            m = bpy.data.materials.get(s) or bpy.data.materials.new(s)
            mesh.materials.append(m)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj


# ---------------------------------------------------------------------------------------------------------------
# the shell


def walls(p):
    """Four walls: skirting, raised-panel wainscot to the dado rail, paper above to the picture rail, a plain frieze
    and a cornice. The left wall leaves a hole for the window, the right one for the door."""
    WT = 1.0  # thickness behind the plane

    def wall_runs(axis, plane, inward, lo, hi, holes):
        """Spans of a wall between holes: [(a0, a1, y_from, y_to)] pieces of the full height."""
        pieces = []
        edges = [lo] + [v for h in holes for v in (h[0], h[1])] + [hi]
        for i in range(0, len(edges), 2):
            pieces.append((edges[i], edges[i + 1], FLOOR, CEIL))
        for h in holes:
            if h[2] > FLOOR:
                pieces.append((h[0], h[1], FLOOR, h[2]))
            pieces.append((h[0], h[1], h[3], CEIL))
        return pieces

    def slab(axis, plane, inward, a0, a1, y0, y1, depth, slot, **kw):
        if a1 - a0 < 1e-3 or y1 - y0 < 1e-3:
            return
        d0, d1 = (plane, plane + inward * depth) if inward > 0 else (plane + inward * depth, plane)
        if axis == "z":  # a wall at z = plane, running along x
            p.box(slot, (a0, y0, min(d0, d1)), (a1, y1, max(d0, d1)), **kw)
        else:
            p.box(slot, (min(d0, d1), y0, a0), (max(d0, d1), y1, a1), **kw)

    win = (WINDOW["z0"] - 1.2, WINDOW["z1"] + 1.2, WINDOW["y0"] - 1.0, WINDOW["y1"] + 1.4)
    door = (DOOR["z0"] - 1.4, DOOR["z1"] + 1.4, FLOOR, DOOR["y1"] + 1.4)
    specs = [
        ("z", BACK, 1, LEFT, RIGHT, []),
        ("z", FRONT, -1, LEFT, RIGHT, []),
        ("x", LEFT, 1, BACK, FRONT, [(WINDOW["z0"], WINDOW["z1"], WINDOW["y0"], WINDOW["y1"])]),
        ("x", RIGHT, -1, BACK, FRONT, [(DOOR["z0"], DOOR["z1"], FLOOR, DOOR["y1"])]),
    ]
    for axis, plane, inward, lo, hi, holes in specs:
        # the plaster behind everything (lies a little behind the plane)
        for a0, a1, y0, y1 in wall_runs(axis, plane, inward, lo, hi, holes):
            slab(axis, plane - inward * WT, inward, a0, a1, max(y0, DADO), min(y1, PICTURE_RAIL), WT, "Paper", uv_scale=1 / 16.0)
            slab(axis, plane - inward * WT, inward, a0, a1, max(y0, PICTURE_RAIL), y1, WT, "Plaster", uv_scale=1 / 16.0)
            slab(axis, plane - inward * WT, inward, a0, a1, y0, min(y1, DADO), WT, "PanelWood", uv_scale=1 / 24.0)
        surround = [win] if axis == "x" and plane == LEFT else [door] if axis == "x" else []
        # panelling: rails, stiles and raised fields, between any openings
        spans = []
        edges = [lo] + [v for h in surround for v in (h[0], h[1])] + [hi]
        for i in range(0, len(edges), 2):
            spans.append((edges[i], edges[i + 1]))
        for a0, a1 in spans:
            n = max(1, round((a1 - a0) / 11.0))
            step = (a1 - a0) / n
            slab(axis, plane, inward, a0, a1, FLOOR, FLOOR + 1.3, 0.35, "Trim", uv_scale=1 / 24.0)  # skirting
            slab(axis, plane, inward, a0, a1, FLOOR + 1.3, FLOOR + 2.6, 0.18, "PanelWood", uv_scale=1 / 24.0)  # bottom rail
            slab(axis, plane, inward, a0, a1, DADO - 1.6, DADO - 0.5, 0.18, "PanelWood", uv_scale=1 / 24.0)  # top rail
            slab(axis, plane, inward, a0, a1, DADO - 0.5, DADO, 0.55, "Trim", uv_scale=1 / 24.0, bevel=0.15)  # dado cap
            for k in range(n + 1):
                c = a0 + k * step
                slab(axis, plane, inward, max(a0, c - 0.6), min(a1, c + 0.6), FLOOR + 2.6, DADO - 1.6, 0.18, "PanelWood", uv_scale=1 / 24.0)
            for k in range(n):
                f0, f1 = a0 + k * step + 1.2, a0 + (k + 1) * step - 1.2
                slab(axis, plane, inward, f0, f1, FLOOR + 3.4, DADO - 2.4, 0.28, "PanelWood", uv_scale=1 / 24.0, bevel=0.35)
            slab(axis, plane, inward, a0, a1, PICTURE_RAIL - 0.45, PICTURE_RAIL, 0.3, "Trim", uv_scale=1 / 24.0, bevel=0.1)
            slab(axis, plane, inward, a0, a1, CEIL - 1.6, CEIL, 0.9, "Trim", uv_scale=1 / 24.0, bevel=0.6, segs=3)  # cornice
        # under the window: panelling up to the sill
        if axis == "x" and plane == LEFT:
            a0, a1 = win[0], win[1]
            slab(axis, plane, inward, a0, a1, FLOOR, FLOOR + 1.3, 0.35, "Trim", uv_scale=1 / 24.0)
            slab(axis, plane, inward, a0, a1, FLOOR + 3.4, WINDOW["y0"] - 2.4, 0.28, "PanelWood", uv_scale=1 / 24.0, bevel=0.35)
            slab(axis, plane, inward, a0, a1, CEIL - 1.6, CEIL, 0.9, "Trim", uv_scale=1 / 24.0, bevel=0.6, segs=3)
        if axis == "x" and plane == RIGHT:
            slab(axis, plane, inward, door[0], door[1], CEIL - 1.6, CEIL, 0.9, "Trim", uv_scale=1 / 24.0, bevel=0.6, segs=3)
            slab(axis, plane, inward, door[0], door[1], PICTURE_RAIL - 0.45, PICTURE_RAIL, 0.3, "Trim", uv_scale=1 / 24.0)


def window(p):
    x = LEFT
    z0, z1, y0, y1 = WINDOW["z0"], WINDOW["z1"], WINDOW["y0"], WINDOW["y1"]
    # the reveal (the wall's depth round the opening), the sill and the architrave
    p.box("Plaster", (x - 3.0, y0 - 0.2, z0 - 0.2), (x - 0.0, y0, z1 + 0.2), uv_scale=1 / 16.0)
    p.box("Plaster", (x - 3.0, y1, z0 - 0.2), (x - 0.0, y1 + 0.2, z1 + 0.2), uv_scale=1 / 16.0)
    p.box("Plaster", (x - 3.0, y0, z0 - 0.2), (x, y1, z0), uv_scale=1 / 16.0)
    p.box("Plaster", (x - 3.0, y0, z1), (x, y1, z1 + 0.2), uv_scale=1 / 16.0)
    p.box("Trim", (x - 0.4, y0 - 0.9, z0 - 1.6), (x + 1.3, y0, z1 + 1.6), bevel=0.15)  # sill
    for a, b in (((z0 - 1.2, z0), None), ((z1, z1 + 1.2), None)):
        p.box("Trim", (x, y0, a[0]), (x + 0.3, y1 + 1.2, a[1]), bevel=0.08)
    p.box("Trim", (x, y1, z0 - 1.2), (x + 0.3, y1 + 1.4, z1 + 1.2), bevel=0.08)
    # sashes: a frame and glazing bars, set back in the reveal
    fx = x - 1.6
    p.box("Trim", (fx - 0.3, y0, z0), (fx + 0.3, y0 + 0.8, z1))
    p.box("Trim", (fx - 0.3, y1 - 0.8, z0), (fx + 0.3, y1, z1))
    p.box("Trim", (fx - 0.3, y0, z0), (fx + 0.3, y1, z0 + 0.8))
    p.box("Trim", (fx - 0.3, y0, z1 - 0.8), (fx + 0.3, y1, z1))
    mid = (y0 + y1) / 2
    p.box("Trim", (fx - 0.4, mid - 0.45, z0), (fx + 0.4, mid + 0.45, z1))  # the meeting rail
    for k in (1, 2):
        zz = z0 + (z1 - z0) * k / 3
        p.box("Trim", (fx - 0.15, y0, zz - 0.18), (fx + 0.15, y1, zz + 0.18))
    for yy in ((y0 + mid) / 2, (mid + y1) / 2):
        p.box("Trim", (fx - 0.15, yy - 0.18, z0), (fx + 0.15, yy + 0.18, z1))
    # the night outside, a little way beyond the glass, so it shifts as the camera moves
    cz0, cz1 = z0 - 22.0, z1 + 22.0
    cy0, cy1 = y0 - 16.0, y1 + 12.0
    cx = x - 16.0
    p.quad("City", [(cx, cy0, cz1), (cx, cy0, cz0), (cx, cy1, cz0), (cx, cy1, cz1)], [(0, 0), (1, 0), (1, 1), (0, 1)])
    # glass: a faint sheen in front of it
    p.quad("Glass", [(fx, y0, z1), (fx, y0, z0), (fx, y1, z0), (fx, y1, z1)], [(0, 0), (1, 0), (1, 1), (0, 1)])


def door(p):
    x = RIGHT
    z0, z1, y1 = DOOR["z0"], DOOR["z1"], DOOR["y1"]
    p.box("Plaster", (x, FLOOR, z0 - 0.2), (x + 2.0, y1, z0), uv_scale=1 / 16.0)
    p.box("Plaster", (x, FLOOR, z1), (x + 2.0, y1, z1 + 0.2), uv_scale=1 / 16.0)
    p.box("Plaster", (x, y1, z0), (x + 2.0, y1 + 0.2, z1), uv_scale=1 / 16.0)
    for a in ((z0 - 1.4, z0), (z1, z1 + 1.4)):
        p.box("Trim", (x - 0.35, FLOOR, a[0]), (x, y1 + 1.4, a[1]), bevel=0.1)
    p.box("Trim", (x - 0.35, y1, z0 - 1.4), (x, y1 + 1.4, z1 + 1.4), bevel=0.1)
    # a four-panel door, shut
    dx = x + 0.9
    p.box("DoorWood", (dx - 0.35, FLOOR, z0), (dx + 0.35, y1, z1), uv_scale=1 / 24.0)
    for (a0, a1) in ((z0 + 1.4, (z0 + z1) / 2 - 0.7), ((z0 + z1) / 2 + 0.7, z1 - 1.4)):
        for (b0, b1) in ((FLOOR + 2.5, FLOOR + 14.0), (FLOOR + 16.5, y1 - 1.6)):
            p.box("DoorWood", (dx - 0.6, b0, a0), (dx, b1, a1), bevel=0.3, uv_scale=1 / 24.0)
    faces = p.lathe("Brass", [(0.0, 0.0), (0.35, 0.0), (0.4, 0.15), (0.12, 0.3), (0.3, 0.7), (0.32, 0.9), (0.0, 1.0)],
                    (0, 0, 0), segs=12)
    # (lathed upright at the origin; laid on its side onto the door)
    knob = list({v for f in faces for v in f.verts})
    bmesh.ops.transform(p.bm, matrix=Matrix.Translation(G(dx - 0.6, FLOOR + 15.5, z0 + 1.6)) @ Matrix.Rotation(math.pi / 2, 4, "Y"), verts=knob)


def floor_and_ceiling(p):
    p.quad("Floor", [(LEFT, FLOOR, FRONT), (RIGHT, FLOOR, FRONT), (RIGHT, FLOOR, BACK), (LEFT, FLOOR, BACK)],
           [(LEFT, -FRONT), (RIGHT, -FRONT), (RIGHT, -BACK), (LEFT, -BACK)])
    p.quad("Ceiling", [(LEFT, CEIL, BACK), (RIGHT, CEIL, BACK), (RIGHT, CEIL, FRONT), (LEFT, CEIL, FRONT)],
           [(0, 0), (1, 0), (1, 1), (0, 1)])
    # a plaster rose where the lamp hangs
    p.lathe("Plaster", [(5.0, 0.0), (4.6, -0.25), (3.6, -0.35), (3.0, -0.6), (1.8, -0.7), (1.2, -1.0), (0.0, -1.1)],
            (0, CEIL, 0.6), segs=32)
    # the rug under the table: a thin slab, its top mapped 0..1 for the pattern
    rx, rz = 20.0, 15.0
    p.box("RugEdge", (-rx, FLOOR, -rz), (rx, FLOOR + 0.16, rz), bevel=0.06)
    p.quad("Rug", [(-rx + 0.06, FLOOR + 0.17, rz - 0.06), (rx - 0.06, FLOOR + 0.17, rz - 0.06),
                   (rx - 0.06, FLOOR + 0.17, -rz + 0.06), (-rx + 0.06, FLOOR + 0.17, -rz + 0.06)],
           [(0, 1), (1, 1), (1, 0), (0, 0)])


# ---------------------------------------------------------------------------------------------------------------
# furniture


def bar(p, d):
    """A sideboard against the back wall with shelves of bottles over it, lit from under each shelf."""
    x0, x1, depth, top = BAR["x0"], BAR["x1"], BAR["depth"], BAR["top"]
    z = BACK
    p.box("BarWood", (x0 + 0.4, FLOOR, z + 0.5), (x1 - 0.4, FLOOR + 1.2, z + depth - 0.6), uv_scale=1 / 24.0)  # plinth
    p.box("BarWood", (x0, FLOOR + 1.2, z + 0.2), (x1, top - 0.8, z + depth - 0.3), bevel=0.2, uv_scale=1 / 24.0)
    p.box("BarTop", (x0 - 0.6, top - 0.8, z + 0.2), (x1 + 0.6, top, z + depth + 0.4), bevel=0.25, segs=2, uv_scale=1 / 24.0)
    n = 3
    w = (x1 - x0) / n
    for k in range(n):
        a0, a1 = x0 + k * w + 0.6, x0 + (k + 1) * w - 0.6
        p.box("BarWood", (a0, FLOOR + 2.2, z + depth - 0.3), (a1, top - 1.8, z + depth), bevel=0.15, uv_scale=1 / 24.0)
        p.box("BarWood", (a0 + 1.0, FLOOR + 3.2, z + depth), (a1 - 1.0, top - 2.8, z + depth + 0.25), bevel=0.3, uv_scale=1 / 24.0)
        p.tube("Brass", ((a0 + a1) / 2 - 1.2, top - 3.6, z + depth + 0.25), ((a0 + a1) / 2 + 1.2, top - 3.6, z + depth + 0.25), 0.12, 8)
        for sx in (-1.2, 1.2):
            p.tube("Brass", ((a0 + a1) / 2 + sx, top - 3.6, z + depth), ((a0 + a1) / 2 + sx, top - 3.6, z + depth + 0.3), 0.1, 6)
    # a smoked mirror behind the shelves, and the shelves on brass brackets
    s0, s1 = BAR["shelves"]
    p.box("Trim", (x0 + 0.5, top, z), (x1 - 0.5, s1 + 4.5, z + 0.35), uv_scale=1 / 24.0)
    p.box("Mirror", (x0 + 1.3, top + 0.3, z + 0.35), (x1 - 1.3, s1 + 3.7, z + 0.45))
    for s in (s0, s1):
        p.box("BarWood", (x0 + 0.8, s - 0.55, z + 0.4), (x1 - 0.8, s, z + 4.0), bevel=0.12, uv_scale=1 / 24.0)
        p.box("Strip", (x0 + 1.4, s - 0.62, z + 0.7), (x1 - 1.4, s - 0.55, z + 1.4))
        for bx in (x0 + 2.5, (x0 + x1) / 2, x1 - 2.5):
            p.box("Brass", (bx - 0.15, s - 2.0, z + 0.4), (bx + 0.15, s - 0.55, z + 3.0))
    p.box("Strip", (x0 + 1.4, top + 0.02, z + 0.6), (x1 - 1.4, top + 0.1, z + 0.9))  # a glow along the back of the top
    # bottles: three rows (on the top, on each shelf); room_set.gd draws them as MultiMeshes
    rng = random.Random(5)
    liquors = [(0.42, 0.2, 0.06), (0.55, 0.3, 0.08), (0.25, 0.32, 0.12), (0.7, 0.55, 0.2), (0.6, 0.1, 0.08),
               (0.82, 0.8, 0.72), (0.3, 0.12, 0.05), (0.2, 0.4, 0.3)]
    for y, gap, kinds in ((top, 1.0, (0, 1, 2, 3)), (s0, 0.5, (0, 1, 2, 3)), (s1, 0.4, (0, 1, 2, 3))):
        xx = x0 + 2.0
        while xx < x1 - 2.0:
            kind = rng.choice(kinds)
            width = (1.3, 1.1, 1.6, 1.25)[kind]
            if y == top and x0 + 8 < xx < x0 + 14:  # leave room for the glasses and a tray
                xx = x0 + 14
                continue
            zz = z + (rng.uniform(1.6, 2.4) if y != top else rng.uniform(2.0, 3.6))
            d["bottles"].append({"kind": kind, "at": [round(xx + width / 2, 3), y, round(zz, 3)], "yaw": round(rng.uniform(0, 6.28), 3),
                                 "color": rng.choice(liquors), "fill": round(rng.uniform(0.35, 0.92), 3)})
            xx += width + rng.uniform(0.1, 0.6) + gap * rng.random()
    for k in range(4):
        d["bottles"].append({"kind": 4, "at": [x0 + 9.0 + (k % 2) * 1.5, top, z + 3.2 + (k // 2) * 1.6], "yaw": 0.0,
                             "color": (0.9, 0.9, 0.9), "fill": 0.0})
    p.box("Brass", (x0 + 8.2, top, z + 2.3), (x0 + 12.4, top + 0.12, z + 5.8), bevel=0.05)  # the tray under them
    d["lights"].append({"kind": "strip", "from": [x0 + 1.4, s0 - 0.6, z + 1.0], "to": [x1 - 1.4, s0 - 0.6, z + 1.0]})
    d["lights"].append({"kind": "strip", "from": [x0 + 1.4, s1 - 0.6, z + 1.0], "to": [x1 - 1.4, s1 - 0.6, z + 1.0]})


def bookcase(p, detail):
    """Floor-to-near-ceiling shelves in the back-left corner, against the left wall."""
    z0, z1, depth, top = BOOKCASE["z0"], BOOKCASE["z1"], BOOKCASE["depth"], BOOKCASE["top"]
    x = LEFT
    p.box("BarWood", (x, FLOOR, z0), (x + depth, FLOOR + 1.6, z1), uv_scale=1 / 24.0)
    p.box("BarWood", (x, FLOOR, z0 - 0.6), (x + depth + 0.3, top, z0), uv_scale=1 / 24.0)
    p.box("BarWood", (x, FLOOR, z1), (x + depth + 0.3, top, z1 + 0.6), uv_scale=1 / 24.0)
    p.box("BarWood", (x - 0.2, top, z0 - 1.0), (x + depth + 0.8, top + 1.0, z1 + 1.0), bevel=0.25, uv_scale=1 / 24.0)
    p.box("Trim", (x, FLOOR + 1.6, z0), (x + 0.3, top, z1), uv_scale=1 / 24.0)  # back board
    shelves = [FLOOR + 1.6 + k * 5.6 for k in range(7)]
    rng = random.Random(9)
    covers = [(0.36, 0.08, 0.07), (0.1, 0.15, 0.28), (0.13, 0.22, 0.14), (0.55, 0.42, 0.25), (0.75, 0.68, 0.55),
              (0.08, 0.07, 0.06), (0.45, 0.25, 0.1), (0.5, 0.12, 0.1), (0.22, 0.28, 0.32)]
    for i, s in enumerate(shelves):
        if i:
            p.box("BarWood", (x + 0.3, s - 0.45, z0), (x + depth + 0.1, s, z1), uv_scale=1 / 24.0)
        if i == len(shelves) - 1 or s + 4.5 > top:
            break
        zz = z0 + 0.15
        end = z1 - (5.0 if i == 3 else 0.15)  # (room on shelf 3 for a pile lying flat)
        lean = None
        while zz < end - 0.4:
            th = rng.uniform(0.32, 0.8)
            hh = rng.uniform(3.0, 4.6) if rng.random() > 0.12 else rng.uniform(4.6, 5.0)
            dd = rng.uniform(2.6, 3.8)
            col = rng.choice(covers)
            col = tuple(c * rng.uniform(0.8, 1.15) for c in col)
            if rng.random() < 0.06 and zz < end - 6:  # a gap, with a book leaning into it
                lean = (zz, hh, th, dd, col)
                zz += rng.uniform(1.6, 2.6)
                continue
            if zz + th > end:
                break
            p.box("Books", (x + 0.4, s, zz), (x + 0.4 + dd, s + hh, zz + th), color=col, bevel=0.05)
            # a gilt band near the top of some spines
            if rng.random() < 0.45:
                p.box("Books", (x + 0.38 + dd, s + hh * 0.78, zz + 0.04), (x + 0.45 + dd, s + hh * 0.84, zz + th - 0.04), color=(0.75, 0.58, 0.28))
            zz += th + rng.uniform(0.0, 0.05)
            if rng.random() < 0.03:
                zz += rng.uniform(1.0, 3.0)
        if lean:
            lz, hh, th, dd, col = lean
            p.box("Books", (x + 0.4, s, lz), (x + 0.4 + dd, s + hh, lz + th), color=col, bevel=0.05)
    # a few books lying flat on the top shelf's end, and a small brass globe-ish ornament
    for k in range(4):
        detail.box("Books", (x + 0.6, shelves[3] + k * 0.42, z1 - 4.5 + k * 0.05), (x + 4.0 - k * 0.2, shelves[3] + (k + 1) * 0.42 - 0.02, z1 - 0.8 - k * 0.1),
                   color=rng.choice(covers), bevel=0.04)


# ---------------------------------------------------------------------------------------------------------------
# the leather furniture: the frame's upholstery is a section swept round the seat (one piece, so the back flows into
# the arms), its ends closed by flat arm fronts; cushions are subdivided cages, so nothing has a hard box corner.


def spline(points, counts):
    """Points round a closed centripetal Catmull-Rom spline through 2D `points`, counts[i] of them on the span from
    point i to the next. Two sections with the same counts match point for point, so they can be blended."""
    P = [Vector(q) for q in points]
    n = len(P)
    out = []
    for i in range(n):
        p0, p1, p2, p3 = P[i - 1], P[i], P[(i + 1) % n], P[(i + 2) % n]
        t1 = max((p1 - p0).length ** 0.5, 1e-4)
        t2 = t1 + max((p2 - p1).length ** 0.5, 1e-4)
        t3 = t2 + max((p3 - p2).length ** 0.5, 1e-4)
        for k in range(counts[i]):
            t = t1 + (t2 - t1) * k / counts[i]
            a1 = (t1 - t) / t1 * p0 + t / t1 * p1
            a2 = (t2 - t) / (t2 - t1) * p1 + (t - t1) / (t2 - t1) * p2
            a3 = (t3 - t) / (t3 - t2) * p2 + (t - t2) / (t3 - t2) * p3
            b1 = (t2 - t) / t2 * a1 + t / t2 * a2
            b2 = (t3 - t) / (t3 - t1) * a2 + (t - t1) / (t3 - t1) * a3
            out.append((t2 - t) / (t2 - t1) * b1 + (t - t1) / (t2 - t1) * b2)
    return out


def u_path(a, zb, zf, rc, step):
    """The plan of a seat's arms and back, along the foot of their inside face: back from the front of the left arm
    (x = -a, z = zf), round a corner of radius rc, along the back (z = zb) and forward down the right arm. rc = a
    makes the back one half-circle (a tub chair). [(x, z, nx, nz)], n pointing away from the seat."""
    pieces = [("line", (-a, zf), (-a, zb + rc), (-1.0, 0.0)), ("arc", (-a + rc, zb + rc), math.pi, 1.5 * math.pi),
              ("line", (-a + rc, zb), (a - rc, zb), (0.0, -1.0)), ("arc", (a - rc, zb + rc), 1.5 * math.pi, 2 * math.pi),
              ("line", (a, zb + rc), (a, zf), (1.0, 0.0))]
    pts = []
    for kind, p, q, r in pieces:  # a line from p to q facing r, or an arc round p from angle q to r
        if kind == "line":
            n = round(math.dist(p, q) / step)
            pts += [(p[0] + (q[0] - p[0]) * k / n, p[1] + (q[1] - p[1]) * k / n, r[0], r[1]) for k in range(n)]
        elif rc > 1e-6:
            n = max(2, round(rc * (r - q) / step))
            pts += [(p[0] + rc * math.cos(th), p[1] + rc * math.sin(th), math.cos(th), math.sin(th))
                    for th in (q + (r - q) * k / n for k in range(n))]
    return pts + [(a, zf, 1.0, 0.0)]


def upholster(path, section, tuft=None, panel=None):
    """Sweeps a closed section of (w, y) points round a plan path from u_path(): w away from the seat, y up from the
    floor, running clockwise (up the inside face, over the top, down the outside, back under). section(t) is the
    section at t = 0..1 along the path; tuft(u, v, U) pushes the leather out (+) or in (-) along its normal, at u along
    the path from its middle (U long) and v round the section from the foot of the inside face. The two ends are
    closed by arm fronts: panel gives their middle (w, y), a dome out of the face and pleats fanning from the middle
    across the part of the outline above pleat_y. Returns verts, faces and the arm fronts' outlines (for piping)."""
    us = [0.0]
    for i in range(1, len(path)):
        us.append(us[-1] + math.dist(path[i - 1][:2], path[i][:2]))
    U = us[-1]
    verts, faces, rings, secs = [], [], [], []
    for i, (x, z, nx, nz) in enumerate(path):
        sec = section(us[i] / U)
        ring, v = [], 0.0
        for j, q in enumerate(sec):
            v += (q - sec[j - 1]).length if j else 0.0
            t = sec[(j + 1) % len(sec)] - sec[j - 1]
            d = tuft(us[i] - U / 2, v, U) / t.length if tuft else 0.0
            w, y = q.x - t.y * d, q.y + t.x * d  # (-t.y, t.x): out of the leather, for a clockwise section
            ring.append(len(verts))
            verts.append(Vector((x + nx * w, y, z + nz * w)))
        rings.append(ring)
        secs.append(sec)
    m = len(rings[0])
    for i in range(len(rings) - 1):
        for j in range(m):
            faces.append((rings[i][j], rings[i + 1][j], rings[i + 1][(j + 1) % m], rings[i][(j + 1) % m]))
    outlines = []
    for end, other in ((0, 1), (-1, -2)):
        x, z, nx, nz = path[end]
        ahead = Vector((path[end][0] - path[other][0], 0.0, path[end][1] - path[other][1])).normalized()
        cw, cy = panel["middle"]
        mid = Vector((x + nx * cw, cy, z + nz * cw))
        prev = rings[end]
        outlines.append([verts[k] for k in prev])
        steps = 5
        for k in range(1, steps):
            s = 1 - k / steps
            cur = []
            for j, idx in enumerate(rings[end]):
                y = secs[end][j].y
                pleat = panel["pleats"] * (j % 2) * min(1.0, max(0.0, (y - panel["pleat_y"]) / 0.6)) * math.sin(math.pi * s)
                cur.append(len(verts))
                verts.append(mid + (verts[idx] - mid) * s + ahead * (panel["dome"] * (1 - s * s) + pleat))
            faces += [(prev[j], cur[j], cur[(j + 1) % m], prev[(j + 1) % m]) for j in range(m)]
            prev = cur
        verts.append(mid + ahead * panel["dome"])
        faces += [(prev[j], len(verts) - 1, prev[(j + 1) % m]) for j in range(m)]
    return verts, faces, outlines


def piping(loop, r, segs=6):
    """A welt round a closed loop of points (the cord sewn into a seam): verts and faces of a thin torus."""
    verts, faces = [], []
    m = len(loop)
    centre = sum(loop, Vector()) / m
    for j in range(m):
        t = (loop[(j + 1) % m] - loop[j - 1]).normalized()
        a = (loop[j] - centre).cross(t).cross(t).normalized()
        b = t.cross(a)
        verts += [loop[j] + (a * math.cos(math.tau * s / segs) + b * math.sin(math.tau * s / segs)) * r for s in range(segs)]
    for j in range(m):
        k = (j + 1) % m
        faces += [(j * segs + s, j * segs + (s + 1) % segs, k * segs + (s + 1) % segs, k * segs + s) for s in range(segs)]
    return verts, faces


def soft_box(lo, hi, r, cuts=(2, 1, 2), shape=None):
    """The cage of a cushion: a box gridded with a loop r in from every edge (so Catmull-Clark rounds the edges to
    about r) and cuts[i] spans between. shape(p, (u, v, w)) moves each point (u, v, w = 0..1 across the box)."""
    def ticks(a, b, n):
        return [a] + [a + r + (b - a - 2 * r) * k / n for k in range(n + 1)] + [b]
    xs, ys, zs = ticks(lo[0], hi[0], cuts[0]), ticks(lo[1], hi[1], cuts[1]), ticks(lo[2], hi[2], cuts[2])
    n = (len(xs) - 1, len(ys) - 1, len(zs) - 1)
    verts, index = [], {}

    def vid(i, j, k):
        if (i, j, k) not in index:
            index[(i, j, k)] = len(verts)
            q = Vector((xs[i], ys[j], zs[k]))
            uvw = tuple((q[c] - lo[c]) / (hi[c] - lo[c]) for c in range(3))
            verts.append(shape(q, uvw) if shape else q)
        return index[(i, j, k)]

    faces = []
    for ax in range(3):
        a1, a2 = [c for c in range(3) if c != ax]
        for side in (0, n[ax]):
            for i in range(n[a1]):
                for j in range(n[a2]):
                    quad = []
                    for di, dj in ((0, 0), (1, 0), (1, 1), (0, 1)):
                        ijk = [0, 0, 0]
                        ijk[ax], ijk[a1], ijk[a2] = side, i + di, j + dj
                        quad.append(vid(*ijk))
                    faces.append(quad)
    return verts, faces


def pillow(size, thick, n=6):
    """A scatter cushion facing +z: plump in the middle, flat to a seam at the edge, the corners pulled out to
    points as a stuffed one's are."""
    verts, faces, index = [], [], {}

    def vid(i, j, side):
        key = (i, j, 0 if i in (0, n) or j in (0, n) else side)
        if key not in index:
            u, v = i / n, j / n
            index[key] = len(verts)
            verts.append(Vector(((u - 0.5) * size * (1 - 0.12 * math.sin(math.pi * v)), (v - 0.5) * size * (1 - 0.12 * math.sin(math.pi * u)),
                                 key[2] * thick / 2 * (math.sin(math.pi * u) * math.sin(math.pi * v)) ** 0.6)))
        return index[key]

    for side in (1, -1):
        for i in range(n):
            for j in range(n):
                faces.append((vid(i, j, side), vid(i + 1, j, side), vid(i + 1, j + 1, side), vid(i, j + 1, side)))
    return verts, faces


def turn(x, z, a):
    """A Godot (x, z) offset turned by a about y, as Part.box's rot_y turns things."""
    return x * math.cos(a) + z * math.sin(a), -x * math.sin(a) + z * math.cos(a)


def feet(p, at, rot_y, spots):
    """Short turned feet (a bun on a collar) under a seat at furniture-local (x, z) spots."""
    for lx, lz in spots:
        dx, dz = turn(lx, lz, rot_y)
        p.lathe("BarWood", [(0.0, 0.0), (0.42, 0.0), (0.62, 0.18), (0.72, 0.48), (0.6, 0.78), (0.5, 0.88), (0.6, 0.94), (0.6, 1.0), (0.0, 1.0)],
                (at[0] + dx, FLOOR, at[2] + dz), segs=12)


def seat_cushion(lo, hi, crown=0.3, back=None):
    """A seat cushion's cage: the top crowned, the front and sides bellied out. back(x) is the inside of a curved
    back at x: the cushion's back corners are pulled in to follow it."""
    def shape(q, uvw):
        u, v, w = uvw
        su, sv, sw = math.sin(math.pi * u), math.sin(math.pi * v), math.sin(math.pi * w)
        q = q + Vector((0.15 * sv * sw * (1 if u > 0.5 else -1) * (u in (0.0, 1.0)), crown * su * sw * (v == 1.0) - 0.06 * su * sw * (v == 0.0),
                        0.3 * su * sv * (w == 1.0)))
        if back:
            q.z = max(q.z, back(q.x))
        return q
    return soft_box(lo, hi, 0.8, (2, 1, 2), shape)


def place(verts, offset, yaw=0.0, lean=0.0, roll=0.0):
    """Points of a scatter cushion leant back by `lean`, rolled about its face's normal and turned, then moved."""
    m = Matrix.Translation(offset) @ Matrix.Rotation(yaw, 4, "Y") @ Matrix.Rotation(-lean, 4, "X") @ Matrix.Rotation(roll, 4, "Z")
    return [m @ v for v in verts]


def diamond_buttons(v0, rows, a, b, bulge=0.2, dimple=0.24):
    """Deep buttoning for upholster(): `rows` rows of buttons from v0 up, b apart, a apart along each row with every
    other row half a step over, so they make diamonds. The leather pillows up in each diamond and folds into a crease
    along the lines between buttons; above the top row the folds run straight on up over the roll. Fades out a
    little short of the arms' fronts."""
    def f(u, v, U):
        p, q = u / (a / 2), (v - v0) / b
        s, t = (p + q) / 2, (p - q) / 2
        pillow = math.sqrt(max(0.0, math.sin(math.pi * (s % 1.0)) * math.sin(math.pi * (t % 1.0))))
        near = 9.0
        for r in range(rows):
            pb = 2 * round((p - r) / 2) + r
            near = min(near, math.hypot((p - pb) * a / 2, (q - r) * b))
        out = max(-0.5 - q, q - (rows - 0.5), 0.0) * b
        d = bulge * pillow * math.exp(-(out / 0.5) ** 2) - dimple * math.exp(-(near / 0.4) ** 2)
        if q > rows - 1:
            top = 2 * round((p - rows + 1) / 2) + rows - 1  # the nearest top-row button's column
            d -= 0.12 * math.exp(-(((p - top) * a / 2) / 0.22) ** 2) * math.exp(-((q - rows + 1) * b) / 2.5) * min(1.0, (q - rows + 1) * 2)
        return d * min(1.0, max(0.0, (U / 2 - abs(u) - 0.8) / 1.2))
    return f


# A chesterfield's section, as (w, y): the inside face rakes back a little, rolls over into a scroll that overhangs
# the outside and curls back under itself, then the outside drops plumb to the floor. Dense where the buttons are.
SOFA_SECTION = [(0.0, 1.3), (0.0, 4.5), (0.12, 7.0), (0.38, 9.4), (0.7, 11.0), (1.2, 11.95), (2.1, 12.45), (3.05, 12.2), (3.55, 11.4),
                (3.4, 10.5), (2.85, 10.2), (2.5, 9.7), (2.55, 8.0), (2.6, 1.3), (2.35, 1.0), (0.25, 1.0)]
SOFA_COUNTS = [2, 3, 12, 8, 5, 4, 4, 3, 3, 2, 2, 2, 3, 2, 2, 2]


def chesterfield(p, detail, cx, cz, rot_y, width=24.0):
    """A two-seat chesterfield: the back and arms one height, rolled outward in a continuous scroll, deep-buttoned
    inside with the leather pleated between the buttons, pleated scroll fronts, two crowned seat cushions."""
    at, hw, hd = (cx, FLOOR, cz), width / 2, 4.75
    sec = spline(SOFA_SECTION, SOFA_COUNTS)
    reach = max(q.x for q in sec)
    a, zb = hw - reach, -hd + reach  # the inside faces' feet
    v0 = 0.0  # the bottom row of buttons, a hand above the cushions
    for j in range(1, len(sec)):
        if sec[j].y > 7.9:
            break
        v0 += (sec[j] - sec[j - 1]).length
    tuft = diamond_buttons(v0, rows=4, a=2.5, b=1.15)
    verts, faces, fronts = upholster(u_path(a, zb, hd, 1.4, 0.28), lambda t: sec, tuft,
                                     dict(middle=(2.3, 11.2), dome=0.3, pleats=0.14, pleat_y=10.4))
    p.shape("Leather", verts, faces, at, rot_y)
    for loop in fronts:
        p.shape("Leather", *piping(loop, 0.13), at, rot_y)
    # the seat's apron and the cushions on it, a finger's gap between them
    p.shape("Leather", *soft_box((-a - 0.3, 1.0, zb - 0.5), (a + 0.3, 4.6, hd), 0.6, (3, 1, 2),
                                 lambda q, uvw: q + Vector((0, 0, 0.2 * math.sin(math.pi * uvw[0]) * (uvw[2] == 1.0)))), at, rot_y, subdiv=1)
    for k in (-1, 1):
        x0, x1 = sorted((k * (a + 0.1), k * 0.07))
        p.shape("Leather", *seat_cushion((x0, 4.5, zb - 0.1), (x1, 7.0, hd + 0.3), crown=0.35), at, rot_y, subdiv=2)
    feet(p, at, rot_y, [(sx * (hw - 1.3), sz * (hd - 1.1)) for sx in (-1, 1) for sz in (-1, 1)])
    # two cushions thrown in the corners
    for sx, roll in ((-1, 0.12), (1, -0.18)):
        verts, faces = pillow(4.3, 1.7)
        detail.shape("Cushion", place(verts, Vector((sx * (a - 2.6), 7.0 + 1.9, zb + 1.35)), yaw=-sx * 0.12, lean=0.3, roll=roll), faces, at, rot_y, subdiv=1)


# A club chair's section at the arms (low, thick and rounded over) and at the middle of the back (taller, raked back,
# a rolled top); it blends from one to the other round the back's curve.
CHAIR_ARM = [(0.0, 1.3), (0.0, 4.5), (0.08, 7.5), (0.3, 9.6), (0.8, 10.6), (1.55, 11.0), (2.35, 10.9), (2.95, 10.3), (3.15, 9.2), (3.05, 6.5),
             (2.95, 1.3), (2.7, 1.0), (0.25, 1.0)]
CHAIR_BACK = [(0.0, 1.3), (0.0, 4.5), (0.35, 7.5), (0.85, 10.8), (1.25, 13.1), (1.9, 13.8), (2.7, 13.95), (3.35, 13.5), (3.55, 12.4), (3.35, 8.5),
              (3.05, 1.3), (2.8, 1.0), (0.25, 1.0)]
CHAIR_COUNTS = [2, 4, 5, 4, 4, 3, 3, 3, 3, 4, 2, 2, 2]


def armchair(p, detail, cx, cz, rot_y):
    """A club chair, turned toward the table: a low tub, the back one half-circle that sweeps down into thick
    rounded arms, a plump seat cushion, short feet."""
    at, hw, hd = (cx, FLOOR, cz), 6.75, 6.5
    arm, back = spline(CHAIR_ARM, CHAIR_COUNTS), spline(CHAIR_BACK, CHAIR_COUNTS)
    a = hw - max(q.x for q in arm)
    zb = -hd + max(q.x for q in back)
    path = u_path(a, zb, hd, a, 0.42)
    straight = hd - (zb + a)  # each arm's run before the back's curve
    total = 2 * straight + math.pi * a

    def section(t):
        u = t * total
        k = min(1.0, max(0.0, (u - straight) / (total - 2 * straight)))
        k = math.sin(math.pi * k) ** 2
        return [q.lerp(r, k) for q, r in zip(arm, back)]

    verts, faces, fronts = upholster(path, section, None, dict(middle=(1.55, 9.2), dome=0.22, pleats=0.0, pleat_y=99.0))
    p.shape("Leather", verts, faces, at, rot_y)
    for loop in fronts:
        p.shape("Leather", *piping(loop, 0.13), at, rot_y)

    def curve(x):
        return zb + a - math.sqrt(max(0.0, a * a - x * x)) - 0.1
    p.shape("Leather", *soft_box((-a - 0.3, 1.0, zb - 0.3), (a + 0.3, 4.5, hd), 0.6, (2, 1, 2),
                                 lambda q, uvw: q + Vector((0, 0, 0.2 * math.sin(math.pi * uvw[0]) * (uvw[2] == 1.0)))), at, rot_y, subdiv=2)
    p.shape("Leather", *seat_cushion((-a - 0.05, 4.4, zb - 0.1), (a + 0.05, 7.1, hd + 0.35), crown=0.35, back=curve), at, rot_y, subdiv=2)
    feet(p, at, rot_y, [(sx * (hw - 1.2), hd - 1.2) for sx in (-1, 1)] + [(sx * 3.6, zb + a - 3.6) for sx in (-1, 1)])
    verts, faces = pillow(4.4, 1.8)
    detail.shape("Cushion", place(verts, Vector((0.3, 7.1 + 2.0, zb + 1.5)), yaw=0.08, lean=0.32, roll=0.1), faces, at, rot_y, subdiv=1)


def floor_lamp(p, at, d):
    x, z = at
    p.lathe("Brass", [(0.0, 0.0), (2.2, 0.0), (2.2, 0.35), (1.4, 0.55), (0.35, 0.8), (0.0, 0.8)], (x, FLOOR, z), segs=20, cap=False)
    p.tube("Brass", (x, FLOOR + 0.8, z), (x, FLOOR + 22.0, z), 0.2, 8)
    sy = FLOOR + 21.0
    # a pleated drum shade, open top and bottom: lit from inside (the Shade slot glows)
    prof = [(3.6, 0.0), (2.4, 4.4)]
    p.lathe("Shade", prof, (x, sy, z), segs=24, smooth=True)
    p.lathe("Brass", [(0.2, 4.6), (0.0, 4.9)], (x, sy, z), segs=6)
    d["lights"].append({"kind": "lamp", "at": [x, sy + 2.0, z], "r": 3.4})


def sconce(p, at, facing, d):
    """A brass wall light with a small half-shade; facing is the wall's inward normal (x, z)."""
    x, y, z = at
    fx, fz = facing
    p.lathe("Brass", [(0.0, -1.6), (1.0, -1.6), (1.0, 1.6), (0.0, 1.6)], (x, y, z), segs=16, cap=False, scale=(0.35 if fx else 1.0, 1.0 if fx else 0.35))
    p.tube("Brass", (x, y - 0.6, z), (x + fx * 2.6, y + 0.4, z + fz * 2.6), 0.13, 6)
    sx, sz = x + fx * 2.8, z + fz * 2.8
    p.lathe("Shade", [(1.7, 0.0), (1.0, 2.4)], (sx, y + 0.6, sz), segs=18)
    d["lights"].append({"kind": "sconce", "at": [sx, y + 1.8, sz], "r": 1.6})


def pendant(p, d):
    """The lamp over the table: a ceiling rose, a rod, a dark metal dome lit white inside."""
    x, z = 0.0, 0.6
    p.tube("LampMetal", (x, LAMP_Y + 3.2, z), (x, CEIL, z), 0.12, 8)
    k = 0.78  # a 40 cm dome
    prof = [(4.2 * k, 0.0), (4.25 * k, 0.15), (3.9 * k, 1.2 * k), (3.0 * k, 2.4 * k), (1.6 * k, 3.1 * k), (0.5 * k, 3.3 * k), (0.35, 3.8 * k), (0.0, 3.85 * k)]
    p.lathe("LampMetal", prof, (x, LAMP_Y, z), segs=40)
    inner = [(4.1 * k, 0.05), (3.8 * k, 1.15 * k), (2.9 * k, 2.3 * k), (1.5 * k, 3.0 * k), (0.0, 3.2 * k)]
    p.lathe("ShadeInside", inner, (x, LAMP_Y, z), segs=40, outward=False)
    p.lathe("Bulb", [(0.0, 0.6), (0.6, 1.0), (0.7, 1.4), (0.35, 1.9), (0.0, 2.0)], (x, LAMP_Y, z), segs=16)
    p.lathe("Brass", [(4.3 * k, -0.05), (4.3 * k, 0.2), (4.15 * k, 0.2), (4.15 * k, -0.05)], (x, LAMP_Y, z), segs=40)  # the rim
    d["lights"].append({"kind": "pendant", "at": [x, LAMP_Y + 1.2, z], "r": 3.3})


def picture(p, center, w, h, facing, quadrant):
    """A gilt frame with a picture from paintings.png (quadrant 0..3 of its 2 x 2)."""
    cx, cy, cz = center
    fx, fz = facing
    t = 0.9  # moulding width
    proud = 0.5
    # built facing +z at the origin, then placed: x along the wall, y up, z out
    faces = []
    for (x0, y0, x1, y1) in ((-w / 2, -h / 2, w / 2, -h / 2 + t), (-w / 2, h / 2 - t, w / 2, h / 2),
                             (-w / 2, -h / 2 + t, -w / 2 + t, h / 2 - t), (w / 2 - t, -h / 2 + t, w / 2, h / 2 - t)):
        faces += p.box("Gilt", (x0, y0, 0), (x1, y1, proud), bevel=0.18, segs=2)
    faces += p.box("Gilt", (-w / 2 + t, -h / 2 + t, 0), (w / 2 - t, h / 2 - t, 0.12))
    qx, qy = (quadrant % 2) * 0.5, 0.5 - (quadrant // 2) * 0.5
    m = 0.006
    faces.append(p.quad("Painting", [(-w / 2 + t, -h / 2 + t, 0.14), (w / 2 - t, -h / 2 + t, 0.14), (w / 2 - t, h / 2 - t, 0.14), (-w / 2 + t, h / 2 - t, 0.14)],
                        [(qx + m, qy + m), (qx + 0.5 - m, qy + m), (qx + 0.5 - m, qy + 0.5 - m), (qx + m, qy + 0.5 - m)]))
    verts = list({v for f in faces for v in f.verts})
    yaw = math.atan2(fx, fz)  # turns +z to face (fx, fz)
    bmesh.ops.transform(p.bm, matrix=Matrix.Translation(G(cx, cy, cz)) @ Matrix.Rotation(yaw, 4, "Z"), verts=verts)


def table_base(p):
    """The pedestal under the table: a turned column on four splayed feet. Lit live with the rail's wood."""
    col = [(1.6, -0.56), (1.6, -0.9), (1.1, -1.3), (0.95, -2.2), (1.25, -3.0), (0.9, -3.6), (0.75, -5.5),
           (0.95, -6.2), (1.5, -6.7), (1.6, -7.2), (0.0, -7.25)]
    p.lathe("TableWood", [(0.0, -0.56)] + col, (0, 0, 0), segs=28, uv_scale=1 / 1.2)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        start = p.mark()
        # a foot: a tapering, gently curved slab from the column to a pad on the floor
        n = 8
        prev = None
        for i in range(n + 1):
            t = i / n
            r = 1.0 + t * 5.2
            y = -6.2 - t * 2.2 + 1.3 * math.sin(t * math.pi) * 0.4
            hh = 1.5 - t * 0.7
            ww = 0.75 - t * 0.25
            ring = [Vector((r, y + hh / 2, -ww)), Vector((r, y + hh / 2, ww)), Vector((r, y - hh / 2, ww)), Vector((r, y - hh / 2, -ww))]
            ring = [p.bm.verts.new(G(v.x * math.cos(a) - v.z * math.sin(a), v.y, v.x * math.sin(a) + v.z * math.cos(a))) for v in ring]
            if prev:
                for j in range(4):
                    p.bm.faces.new([prev[j], prev[(j + 1) % 4], ring[(j + 1) % 4], ring[j]])
            else:
                p.bm.faces.new(list(reversed(ring)))
            prev = ring
        p.bm.faces.new(prev)
        bmesh.ops.recalc_face_normals(p.bm, faces=p._since())
        p.finish(start, "TableWood", uv_scale=1 / 1.2)


# ---------------------------------------------------------------------------------------------------------------
# bottles (exported on their own, for MultiMeshes)


def bottles():
    reset()
    shapes = {
        # a square-shouldered whisky bottle, a tall wine-ish bottle, a squat decanter, a gin bottle
        "Bottle0": [(0.0, 0.0), (0.58, 0.0), (0.62, 0.1), (0.62, 2.6), (0.5, 3.0), (0.22, 3.25), (0.2, 3.9), (0.25, 4.0), (0.0, 4.05)],
        "Bottle1": [(0.0, 0.0), (0.48, 0.0), (0.5, 0.1), (0.5, 2.8), (0.4, 3.4), (0.17, 3.9), (0.16, 4.9), (0.2, 5.0), (0.0, 5.05)],
        "Bottle2": [(0.0, 0.0), (0.68, 0.0), (0.78, 0.4), (0.8, 1.4), (0.6, 2.0), (0.25, 2.3), (0.23, 2.8), (0.45, 3.0), (0.4, 3.4), (0.0, 3.45)],
        "Bottle3": [(0.0, 0.0), (0.56, 0.0), (0.6, 0.12), (0.6, 2.9), (0.36, 3.3), (0.2, 3.5), (0.2, 4.1), (0.24, 4.2), (0.0, 4.25)],
        "Glass4": [(0.0, 0.0), (0.42, 0.0), (0.46, 0.1), (0.5, 1.05), (0.46, 1.05), (0.42, 0.2), (0.0, 0.2)],
    }
    for name, prof in shapes.items():
        p = Part(name)
        p.lathe("Glass", prof, (0, 0, 0), segs=16 if name != "Glass4" else 18)
        # the liquid: the same profile shrunk a little, up to the shoulder (the fill is cut in the shader)
        top = max(h for r, h in prof) * (0.62 if name != "Bottle2" else 0.5)
        liq = [(r * 0.9, h) for r, h in prof if h <= top]
        nxt = next((r, h) for r, h in prof if h > top)
        r_top = liq[-1][0] + (nxt[0] * 0.9 - liq[-1][0]) * (top - liq[-1][1]) / (nxt[1] - liq[-1][1])
        liq += [(r_top, top), (0.0, top)]
        if name != "Glass4":
            p.lathe("Liquid", liq, (0, 0.02, 0), segs=12)
        # a label on the bottles
        if name in ("Bottle0", "Bottle1", "Bottle3"):
            r0 = prof[3][0] + 0.012
            p.lathe("Label", [(r0, 0.8), (r0, 2.0)], (0, 0, 0), segs=16)
        p.build()
    export("bottles.glb")


# ---------------------------------------------------------------------------------------------------------------
# the bake


def bake_material(mat, img, albedo):
    """Gives a slot a plain Cycles material of about its real colour (for the light bounced off it) and the
    lightmap image as its active node, on the lightmap UV."""
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfDiffuse")
    bsdf.inputs["Color"].default_value = (*albedo, 1.0)
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    uv = nt.nodes.new("ShaderNodeUVMap")
    uv.uv_map = "lightmap"
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(uv.outputs[0], tex.inputs[0])
    nt.nodes.active = tex


ALBEDO = {
    "Floor": (0.12, 0.08, 0.05), "Rug": (0.2, 0.1, 0.08), "RugEdge": (0.2, 0.1, 0.08), "Paper": (0.18, 0.14, 0.1),
    "Plaster": (0.35, 0.3, 0.25), "Ceiling": (0.3, 0.26, 0.22), "PanelWood": (0.12, 0.07, 0.04), "Trim": (0.14, 0.09, 0.05),
    "DoorWood": (0.12, 0.07, 0.04), "BarWood": (0.1, 0.06, 0.035), "BarTop": (0.08, 0.05, 0.03), "Leather": (0.2, 0.08, 0.04),
    "Cushion": (0.3, 0.2, 0.12), "Books": (0.2, 0.12, 0.08), "Brass": (0.5, 0.35, 0.12), "Gilt": (0.5, 0.36, 0.14),
    "Painting": (0.35, 0.25, 0.18), "Mirror": (0.03, 0.03, 0.03), "Curtain": (0.2, 0.06, 0.05), "LampMetal": (0.05, 0.05, 0.05),
    "TableWood": (0.1, 0.06, 0.04),
}
EMISSIVE = ("City", "Glass", "Shade", "ShadeInside", "Bulb", "Strip")  # not lit by the bake


def add_light(kind, name, at, energy, color=(1.0, 0.75, 0.5), size=0.5, spot=None, aim=None, area=None):
    if area:
        ld = bpy.data.lights.new(name, "AREA")
        ld.shape = "RECTANGLE"
        ld.size, ld.size_y = area
    elif spot:
        ld = bpy.data.lights.new(name, "SPOT")
        ld.spot_size = spot[0]
        ld.spot_blend = spot[1]
        ld.shadow_soft_size = size
    else:
        ld = bpy.data.lights.new(name, "POINT")
        ld.shadow_soft_size = size
    ld.energy = energy
    ld.color = color
    ob = bpy.data.objects.new(name, ld)
    ob.location = G(*at)
    if aim is not None:
        d = (G(*aim) - G(*at)).normalized()
        ob.rotation_euler = Vector((0, 0, -1)).rotation_difference(d).to_euler()
    bpy.context.scene.collection.objects.link(ob)
    ob["group"] = kind
    return ob


def curtains(p):
    """Two velvet drapes either side of the window, hung from a brass pole, falling in folds to the floor."""
    x = LEFT + 1.4
    top = WINDOW["y1"] + 2.4
    p.tube("Brass", (x + 0.3, top + 0.6, WINDOW["z0"] - 6.6), (x + 0.3, top + 0.6, WINDOW["z1"] + 6.6), 0.32, 10)
    for z in (WINDOW["z0"] - 7.0, WINDOW["z1"] + 7.0):
        p.lathe("Brass", [(0.0, -0.7), (0.6, -0.5), (0.7, 0.0), (0.6, 0.5), (0.0, 0.7)], (x + 0.3, top + 0.6, z), segs=10)
    for side, (a0, a1) in enumerate(((WINDOW["z0"] - 6.2, WINDOW["z0"] + 1.4), (WINDOW["z1"] - 1.4, WINDOW["z1"] + 6.2))):
        start = p.mark()
        nu, nv = 48, 14
        folds = 9
        rows = []
        for j in range(nv + 1):
            v = j / nv
            y = FLOOR + (top - FLOOR) * v
            row = []
            for i in range(nu + 1):
                u = i / nu
                # gathered toward the outside at the bottom (tied back a little), folds deeper low down
                pull = 1.0 - 0.25 * (1 - v) * (1 - v)
                zz = (a0 + (a1 - a0) * u * pull) if side == 0 else (a1 - (a1 - a0) * (1 - u) * pull)
                depth = (0.55 + 0.35 * (1 - v)) * (0.5 + 0.5 * math.cos(u * folds * math.tau))
                xx = x + 0.6 + depth + (0.25 * (1 - v) ** 3)
                row.append(p.bm.verts.new(G(xx, y + (0.25 if j == 0 and (i % 2) else 0.0), zz)))
            rows.append(row)
        for j in range(nv):
            for i in range(nu):
                p.bm.faces.new([rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]])
        faces = p.finish(start, "Curtain", smooth=True, uv="none")
        for f in faces:
            for loop in f.loops:
                co = loop.vert.co
                loop[p.uv].uv = (-co.y / 8.0, co.z / 8.0)
        bmesh.ops.reverse_faces(p.bm, faces=faces)  # into the room


def build_room():
    reset()
    d = {"bottles": [], "lights": []}
    shell, furn, detail, base = Part("Shell"), Part("Furniture"), Part("Detail"), Part("TableBase")
    walls(shell)
    window(shell)
    door(shell)
    floor_and_ceiling(shell)
    curtains(shell)
    bar(furn, d)
    bookcase(furn, detail)
    chesterfield(furn, detail, 17.0, BACK + 5.4, 0.0)
    armchair(furn, detail, -23.5, -3.0, 1.2)
    floor_lamp(furn, (-29.0, -16.5), d)
    for sx in (-28.4, 0.0):
        sconce(furn, (sx, FLOOR + 27.0, BACK + 0.2), (0, 1), d)
    sconce(furn, (RIGHT - 0.2, FLOOR + 27.0, -14.0), (-1, 0), d)
    sconce(furn, (RIGHT - 0.2, FLOOR + 27.0, 22.0), (-1, 0), d)
    sconce(furn, (-12.0, FLOOR + 27.0, FRONT - 0.2), (0, -1), d)
    sconce(furn, (14.0, FLOOR + 27.0, FRONT - 0.2), (0, -1), d)
    pendant(furn, d)
    picture(furn, (17.0, FLOOR + 22.5, BACK + 0.25), 15.0, 10.5, (0, 1), 0)
    picture(furn, (RIGHT - 0.25, FLOOR + 22.0, -22.0), 8.5, 11.0, (-1, 0), 2)
    picture(furn, (-1.0, FLOOR + 22.0, FRONT - 0.25), 13.0, 9.0, (0, -1), 3)
    picture(furn, (LEFT + 0.25, FLOOR + 22.5, 16.0), 10.0, 13.0, (1, 0), 1)
    d["lights"].append({"kind": "window", "at": [LEFT - 1.0, (WINDOW["y0"] + WINDOW["y1"]) / 2, (WINDOW["z0"] + WINDOW["z1"]) / 2]})
    table_base(base)
    objs = [o.build() for o in (shell, furn, detail)]
    base_obj = base.build()
    return objs, base_obj, d


def lightmap_uvs(objs):
    """One atlas over every baked object, islands scaled to their size in the room. Smart project packs each
    object on its own (and a bake clears the image for each), so they're joined: split() parts them after."""
    for k, o in enumerate(objs):
        o.data.uv_layers.new(name="lightmap")
        att = o.data.attributes.new("part", "INT", "FACE")
        att.data.foreach_set("value", [k] * len(o.data.polygons))
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = joined.data.name = "Joined"  # (frees the parts' names for split())
    joined.data.uv_layers.active = joined.data.uv_layers["lightmap"]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(50), island_margin=0.002, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    return joined  # with the lightmap UV active: the bake writes through the active one


def split(joined, names):
    """The joined room back into its parts, by the "part" each face came from."""
    out = []
    for k, name in enumerate(names):
        bm = bmesh.new()
        bm.from_mesh(joined.data)
        layer = bm.faces.layers.int.get("part")
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[layer] != k], context="FACES")
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        for m in joined.data.materials:
            mesh.materials.append(m)
        mesh.attributes.remove(mesh.attributes["part"])
        mesh.uv_layers.active = mesh.uv_layers["UVMap"]
        mesh.uv_layers["UVMap"].active_render = True
        o = bpy.data.objects.new(name, mesh)  # (the parts' own objects went in the join, so the names are free)
        bpy.context.scene.collection.objects.link(o)
        out.append(o)
    bpy.data.objects.remove(joined)
    return out


def bake(objs, base_obj, d):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = SAMPLES
    scene.cycles.max_bounces = 4
    scene.cycles.diffuse_bounces = 3
    scene.cycles.use_denoising = False
    world = bpy.data.worlds.new("World")
    scene.world = world
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0, 0, 0, 1)

    # occluders that aren't exported here: the table top (with the base) and the cushion-less window glass
    occ = Part("Occluder")
    occ.lathe("Occ", [(0.0, 0.08), (6.9, 0.08), (6.9, -0.56), (0.0, -0.56)], (0, 0, 0), segs=48, cap=True)
    occ_obj = occ.build()
    occ_obj.data.materials[0].diffuse_color = (0.1, 0.06, 0.04, 1)
    base_obj.hide_render = False

    img = bpy.data.images.new("lm", LIGHTMAP, LIGHTMAP, alpha=True, float_buffer=True)
    for o in objs + [base_obj, occ_obj]:
        for m in o.data.materials:
            if m.name in EMISSIVE:
                # glowing things and the view outside neither take light nor block much of it
                nt = m.node_tree
                nt.nodes.clear()
                out = nt.nodes.new("ShaderNodeOutputMaterial")
                tr = nt.nodes.new("ShaderNodeBsdfTransparent")
                nt.links.new(tr.outputs[0], out.inputs[0])
                if o in objs:
                    uv = nt.nodes.new("ShaderNodeUVMap")
                    uv.uv_map = "lightmap"
                    tex = nt.nodes.new("ShaderNodeTexImage")
                    tex.image = img
                    nt.links.new(uv.outputs[0], tex.inputs[0])
                    nt.nodes.active = tex
            elif o in objs:
                bake_material(m, img, ALBEDO.get(m.name, (0.2, 0.15, 0.1)))
            else:
                m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.08, 0.05, 0.03, 1)
    # the curtains are thin cloth: both sides catch light
    # lights, by group (channel)
    lamp_at = (0.0, LAMP_Y + 1.2, 0.6)
    lights = []
    # R: the lamp over the table. Its pool on the table, the light off the baize up under it, and the little that
    # escapes through the top of the shade onto the ceiling.
    lights.append(add_light("lamp", "Lamp", lamp_at, 60000, (1.0, 0.86, 0.68), size=1.5, spot=(math.radians(110), 0.5), aim=(0, 0, 0.6)))
    lights.append(add_light("lamp", "LampUp", (0.0, LAMP_Y + 3.4, 0.6), 1200, (1.0, 0.8, 0.55), size=0.4, spot=(math.radians(60), 0.8), aim=(0, CEIL, 0.6)))
    lights.append(add_light("lamp", "Baize", (0.0, 0.3, 0.5), 3000, (0.45, 0.5, 0.45), area=(9.0, 9.0), aim=(0, 10, 0.5)))
    # G: the wall lights (up and down out of each shade), the floor lamp, the bar's strips, the picture light
    for L in d["lights"]:
        at = L.get("at")
        if L["kind"] == "sconce":
            lights.append(add_light("warm", "SconceUp", (at[0], at[1] + 0.6, at[2]), 900, (1.0, 0.7, 0.42), size=0.6, spot=(math.radians(120), 0.6), aim=(at[0], at[1] + 10, at[2])))
            lights.append(add_light("warm", "SconceDown", (at[0], at[1] - 1.0, at[2]), 700, (1.0, 0.7, 0.42), size=0.6, spot=(math.radians(130), 0.6), aim=(at[0], at[1] - 10, at[2])))
            lights.append(add_light("warm", "SconceGlow", at, 220, (1.0, 0.7, 0.45), size=1.2))
        elif L["kind"] == "lamp":
            lights.append(add_light("warm", "FloorLampDown", (at[0], at[1] - 2.0, at[2]), 4500, (1.0, 0.72, 0.45), size=1.5, spot=(math.radians(125), 0.5), aim=(at[0], FLOOR, at[2])))
            lights.append(add_light("warm", "FloorLampUp", (at[0], at[1] + 1.5, at[2]), 2500, (1.0, 0.72, 0.45), size=1.2, spot=(math.radians(95), 0.6), aim=(at[0], CEIL, at[2])))
            lights.append(add_light("warm", "FloorLampGlow", at, 500, (1.0, 0.72, 0.45), size=2.5))
        elif L["kind"] == "strip":
            a, b = Vector(L["from"]), Vector(L["to"])
            lights.append(add_light("warm", "Strip", tuple((a + b) / 2), 900, (1.0, 0.68, 0.38), area=((b - a).length, 0.6), aim=((a + b) / 2 - Vector((0, 10, 0)))))
    lights.append(add_light("warm", "BarTopGlow", ((BAR["x0"] + BAR["x1"]) / 2, BAR["top"] + 0.4, BACK + 0.8), 500, (1.0, 0.68, 0.38),
                            area=(BAR["x1"] - BAR["x0"] - 3, 0.4), aim=((BAR["x0"] + BAR["x1"]) / 2, BAR["top"] + 10, BACK + 1.6)))
    lights.append(add_light("warm", "PictureLight", (17.0, FLOOR + 29.5, BACK + 2.5), 900, (1.0, 0.75, 0.5), area=(12.0, 0.5), aim=(17.0, FLOOR + 20.0, BACK)))
    # B: moonlight and the city through the window, and a dim even fill so no corner is pure black
    wz = (WINDOW["z0"] + WINDOW["z1"]) / 2
    wy = (WINDOW["y0"] + WINDOW["y1"]) / 2
    lights.append(add_light("window", "Window", (LEFT - 0.5, wy, wz), 9000, (0.55, 0.65, 1.0),
                            area=(WINDOW["y1"] - WINDOW["y0"], WINDOW["z1"] - WINDOW["z0"]), aim=(LEFT + 10, wy - 6, wz)))
    lights.append(add_light("cool", "Fill", (0.0, CEIL - 2.0, 0.0), 14000, (1.0, 0.92, 0.82), area=(60, 56), aim=(0, FLOOR, 0)))

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    channels = {}
    scale = {}
    for group in ("lamp", "warm", "cool", "window"):
        for L in lights:
            L.hide_render = L["group"] != group
        print("baking", group, "...", flush=True)
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"DIRECT", "INDIRECT"}, margin=6, margin_type="EXTEND", use_clear=True,
                            target="IMAGE_TEXTURES")
        px = np.empty(LIGHTMAP * LIGHTMAP * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(LIGHTMAP, LIGHTMAP, 4)
        lum = px[..., :3].mean(axis=2)  # light colour is given back in Godot
        channels[group] = (lum, px[..., 3])
    return channels


def denoise(lum, cover):
    """A soft blur that stays inside the baked islands (normalised by coverage), to take the grain off."""
    from numpy.fft import fft2, ifft2, fftfreq
    h, w = lum.shape
    fy = fftfreq(h)[:, None]
    fx = fftfreq(w)[None, :]
    k = np.exp(-2 * (np.pi * 1.1) ** 2 * (fx ** 2 + fy ** 2))
    c = (cover > 0.5).astype(np.float32)
    num = np.real(ifft2(fft2(lum * c) * k))
    den = np.real(ifft2(fft2(c) * k))
    out = np.where(den > 1e-3, num / np.maximum(den, 1e-3), lum)
    return np.where(c > 0, out, lum)


def save_lightmap(channels, d):
    from PIL import Image
    planes = []
    d["scale"] = {}
    for group in ("lamp", "warm", "cool", "window"):
        lum, cover = channels[group]
        lum = denoise(np.maximum(lum, 0), cover)
        # the brightest 1% (right by the bulbs) clips: the rest gets the range
        top = float(np.percentile(lum[cover > 0.5], 99.0)) or 1.0
        d["scale"][group] = top
        planes.append(np.clip(lum / top, 0, 1) ** (1 / 2.2))  # more levels in the dark
    img = np.dstack(planes)[::-1]  # Blender's rows run bottom-up
    img[..., 3] = np.where(np.dstack(planes)[::-1][..., :3].max(axis=2) > 0, np.maximum(img[..., 3], 1 / 255), img[..., 3])  # (no 0 alpha: PNG would drop the colour)
    Image.fromarray((img * 255).round().astype(np.uint8)).save(os.path.join(OUT, "tex", "room_light.png"), optimize=True)
    print("wrote room_light.png", d["scale"])


def export(name):
    path = os.path.join(OUT, name)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True, export_normals=True,
                              export_texcoords=True, export_materials="EXPORT", export_tangents=False, export_cameras=False,
                              export_lights=False, export_vertex_color="ACTIVE", use_selection=False)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")


if __name__ == "__main__":
    os.makedirs(os.path.join(OUT, "tex"), exist_ok=True)
    bottles()
    objs, base_obj, d = build_room()
    names = [o.name for o in objs]
    joined = lightmap_uvs(objs)
    channels = bake([joined], base_obj, d)
    split(joined, names)
    save_lightmap(channels, d)
    # export only the room: the lights and occluder go, and the bake's node trees (only the slot names matter)
    for o in list(bpy.data.objects):
        if o.type != "MESH" or o.name == "Occluder":
            bpy.data.objects.remove(o)
    for m in bpy.data.materials:
        m.node_tree.nodes.clear()
    export("room.glb")
    with open(os.path.join(OUT, "room_props.json"), "w") as f:
        json.dump(d, f, indent=1)
    print("wrote room_props.json")
