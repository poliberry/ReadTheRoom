"""Models the Chaos props in Blender and exports them as .glb into godot/table/models/.

    pip install bpy                     # Blender as a Python module
    python3 godot/tools/blender/make_chaos_props.py
    godot --headless --import --path godot

Units: 1 = a card's width, as on the table. Materials are named slots; table/chaos_set.gd gives
them their Godot materials.

  chaos_tray.glb  the lacquered tray the Chaos deck sits in: Tray (slots TrayBody, TrayLining), Corners (Brass)
  bomb.glb        Hot Potato's bomb: Bomb (slots BombBody, BombCap), Fuse (FuseCord; UV v runs 0 at the cap to 1 at the tip)
"""
import math
import os

import bpy  # first: bmesh and mathutils come with it
import bmesh
from mathutils import Vector

from make_table_props import export, new_object, reset

# The fuse's path (a quadratic Bezier), in Godot's axes (y up). table/chaos_set.gd has the same
# three points, to keep the spark on the burning end.
FUSE = [(0.0, 0.76, 0.0), (0.02, 1.14, 0.0), (0.36, 1.04, 0.06)]


def chaos_tray():
    reset()
    w, h, wall, tall, floor = 1.26, 1.66, 0.075, 0.2, 0.035
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(w, h, tall), verts=bm.verts[:])
    bmesh.ops.translate(bm, vec=(0, 0, tall / 2), verts=bm.verts[:])
    top = max(bm.faces, key=lambda f: f.calc_center_median().z)
    inner = bmesh.ops.inset_region(bm, faces=[top], thickness=wall)
    well = bmesh.ops.extrude_face_region(bm, geom=[top])
    moved = [v for v in well["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=(0, 0, -(tall - floor)), verts=moved)
    bm.faces.ensure_lookup_table()
    # the well (its floor and walls) is lined; the rest is lacquer
    for f in bm.faces:
        c = f.calc_center_median()
        inside = abs(c.x) < w / 2 - wall * 0.9 and abs(c.y) < h / 2 - wall * 0.9 and c.z < tall - 0.001
        f.material_index = 1 if inside else 0
    bmesh.ops.bevel(bm, geom=[e for e in bm.edges if all(f.material_index == 0 for f in e.link_faces)], offset=0.014, segments=3, affect="EDGES")
    for f in bm.faces:
        f.smooth = True
    obj = new_object("Tray", bm, ["TrayBody", "TrayLining"])
    mod = obj.modifiers.new("wn", "WEIGHTED_NORMAL")
    mod.keep_sharp = True

    # brass caps wrapped over the four corners
    bm = bmesh.new()
    cap, t = 0.2, 0.012
    for sx in (-1, 1):
        for sy in (-1, 1):
            for along_x in (True, False):
                part = bmesh.ops.create_cube(bm, size=1.0)["verts"]
                size = (cap, t, tall * 0.62) if along_x else (t, cap, tall * 0.62)
                bmesh.ops.scale(bm, vec=size, verts=part)
                x = sx * (w / 2 - cap / 2 + t) if along_x else sx * (w / 2 + t / 2)
                y = sy * (h / 2 + t / 2) if along_x else sy * (h / 2 - cap / 2 + t)
                bmesh.ops.translate(bm, vec=(x, y, tall * 0.5), verts=part)
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.004, segments=2, affect="EDGES")
    new_object("Corners", bm, ["Brass"])
    export("chaos_tray.glb")


def bezier(t):
    a, b, c = (Vector((p[0], -p[2], p[1])) for p in FUSE)  # Godot (x, y, z) -> Blender (x, -z, y)
    return (1 - t) ** 2 * a + 2 * (1 - t) * t * b + t * t * c


def bomb():
    reset()
    r = 0.36
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=20, radius=r)
    bmesh.ops.translate(bm, vec=(0, 0, r), verts=bm.verts[:])
    # the collar the fuse comes out of
    collar = bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=0.105, radius2=0.095, depth=0.1)["verts"]
    bmesh.ops.translate(bm, vec=(0, 0, 2 * r + 0.015), verts=collar)
    for f in bm.faces:
        f.smooth = True
        f.material_index = 1 if f.calc_center_median().z > 2 * r - 0.03 and math.hypot(f.calc_center_median().x, f.calc_center_median().y) < 0.12 else 0
    new_object("Bomb", bm, ["BombBody", "BombCap"])

    # the fuse: a cord swept along the curve
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    steps, sides, rad = 28, 8, 0.024
    rings = []
    for i in range(steps + 1):
        t = i / steps
        p = bezier(t)
        ahead = (bezier(min(1.0, t + 0.01)) - bezier(max(0.0, t - 0.01))).normalized()
        side = ahead.cross(Vector((0, 1, 0))).normalized()
        up = side.cross(ahead).normalized()
        rings.append([bm.verts.new(p + (side * math.cos(math.tau * s / sides) + up * math.sin(math.tau * s / sides)) * rad) for s in range(sides)])
    for i in range(steps):
        for s in range(sides):
            n = (s + 1) % sides
            f = bm.faces.new([rings[i][s], rings[i][n], rings[i + 1][n], rings[i + 1][s]])
            f.smooth = True
            vs = [i / steps, i / steps, (i + 1) / steps, (i + 1) / steps]
            us = [s / sides, (s + 1) / sides, (s + 1) / sides, s / sides]
            for k, loop in enumerate(f.loops):
                loop[uv].uv = (us[k], vs[k])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    new_object("Fuse", bm, ["FuseCord"])
    export("bomb.glb")


if __name__ == "__main__":
    chaos_tray()
    bomb()
