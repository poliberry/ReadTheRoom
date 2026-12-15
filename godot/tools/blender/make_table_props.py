"""Models the table's props in Blender and exports them as .glb into godot/table/models/.

Everything is built procedurally, so the models can be regenerated (and changed) from this file:

    pip install bpy numpy pillow        # Blender as a Python module
    python3 godot/tools/blender/make_table_props.py
    godot --headless --import --path godot

Units: 1 = a card's width (63 mm), as on the table. The materials are only named slots here;
table/table_set.gd gives them their Godot materials (so they follow the table theme).

  table_rail.glb  Pad (padded leather rail), Wood (racetrack rim and apron), Inlay (brass ring)
  chip.glb        one poker chip: slots ChipBody, ChipInsert, ChipInlay
  tumbler.glb     Glass, Liquid, Ice
  deck_box.glb    a tuck box: slots BoxCard, BoxLid
"""
import math
import os
import random

import bpy  # first: bmesh and mathutils come with it
import bmesh
from mathutils import Matrix, Vector

OUT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "table", "models"))


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
    return m


def new_object(name, bm, mats, smooth=True):
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(material(m))
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def lathe(bm, profile, segments, u_repeat=1.0, v_scale=None, mat=0, sharp=(), closed=False):
    """Spins a profile of (radius, height) points round the Y-up axis (Blender Z).
    UVs: u runs round the circle (u_repeat times), v along the profile by arc length (in units,
    times v_scale; or 0..1 when v_scale is None). `sharp` lists profile indices that keep a hard
    edge. `closed` joins the last profile point back to the first."""
    uv = bm.loops.layers.uv.verify()
    pts = list(profile) + ([profile[0]] if closed else [])
    length = [0.0]
    for a, b in zip(pts, pts[1:]):
        length.append(length[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    total = length[-1] or 1.0
    rings = []
    for i, (r, h) in enumerate(pts):
        if closed and i == len(pts) - 1:
            rings.append(rings[0])
            continue
        ring = []
        for s in range(segments):
            a = math.tau * s / segments
            ring.append(bm.verts.new((math.cos(a) * r, -math.sin(a) * r, h)) if r > 1e-6 or s == 0 else ring[0])
        rings.append(ring)
    for i in range(len(pts) - 1):
        v0 = length[i] * v_scale if v_scale else length[i] / total
        v1 = length[i + 1] * v_scale if v_scale else length[i + 1] / total
        for s in range(segments):
            t = (s + 1) % segments
            quad = [rings[i][s], rings[i][t], rings[i + 1][t], rings[i + 1][s]]
            verts = []
            for v in quad:
                if v not in verts:
                    verts.append(v)
            if len(verts) < 3:
                continue
            try:
                f = bm.faces.new(verts)
            except ValueError:
                continue
            f.material_index = mat
            f.smooth = True
            us = {0: s / segments, 1: (s + 1) / segments, 2: (s + 1) / segments, 3: s / segments}
            vs = {0: v0, 1: v0, 2: v1, 3: v1}
            for loop in f.loops:
                k = quad.index(loop.vert)
                loop[uv].uv = (us[k] * u_repeat, vs[k])
    bm.verts.index_update()
    for i in sharp:
        ring = rings[i]
        for s in range(segments):
            e = bm.edges.get((ring[s], ring[(s + 1) % segments]))
            if e:
                e.smooth = False


def arc(cx, cy, rx, ry, a0, a1, n):
    """Points on an ellipse from angle a0 to a1 (degrees, 0 = +radius, 90 = up)."""
    out = []
    for i in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * i / n)
        out.append((cx + math.cos(a) * rx, cy + math.sin(a) * ry))
    return out


def export(name):
    path = os.path.join(OUT, name)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
                              export_normals=True, export_texcoords=True, export_materials="EXPORT",
                              export_tangents=True, export_cameras=False, export_lights=False)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")


# ---- the rail: a padded leather ring on a wooden racetrack, a brass ring where it meets the felt ----
def table_rail():
    reset()
    seg = 192
    # The pad stays inside the old rail's outline (a tube of radius 0.2 round r = 6.35, centred
    # 0.03 up), which is what Card3D keeps cards clear of. A flattened top with a stitched welt
    # (a shallow groove) on the inner shoulder.
    pad = [(6.150, -0.02), (6.152, 0.03)]
    pad += arc(6.35, 0.03, 0.196, 0.185, 180, 128, 7)[1:]
    groove_at = len(pad)
    pad += [(6.238, 0.180), (6.246, 0.1795)]  # the welt
    pad += arc(6.35, 0.03, 0.196, 0.185, 118, 0, 16)
    pad += [(6.546, -0.02)]
    bm = bmesh.new()
    # u: leather grain repeats about every 1.3 units round the 40-unit rail; v in units
    lathe(bm, pad, seg, u_repeat=30.0, v_scale=1.0 / 1.33, sharp=(groove_at - 1, groove_at, groove_at + 1))
    new_object("Pad", bm, ["Leather"])

    # the wooden racetrack outside the pad, its rounded lip, and the apron down to the legs
    wood = [(6.535, 0.0), (6.55, 0.045)]
    wood += arc(6.58, 0.045, 0.03, 0.03, 180, 90, 4)[1:]
    wood += [(6.84, 0.075)]
    wood += arc(6.84, 0.0, 0.075, 0.075, 90, 0, 8)[1:]
    wood += [(6.915, -0.10), (6.88, -0.13), (6.86, -0.50)]
    wood += arc(6.80, -0.50, 0.06, 0.06, 0, -90, 5)[1:]
    wood += [(6.30, -0.56)]
    bm = bmesh.new()
    lathe(bm, wood, seg, u_repeat=10.0, v_scale=1.0 / 1.2, sharp=(1, len(wood) - 9, len(wood) - 8))
    new_object("Wood", bm, ["Wood"])

    # a thin brass ring let into the table where the felt ends
    inlay = [(6.085, 0.004), (6.090, 0.011), (6.142, 0.011), (6.152, 0.004)]
    bm = bmesh.new()
    lathe(bm, inlay, seg, u_repeat=40.0, sharp=(1, 2))
    new_object("Inlay", bm, ["Brass"])
    export("table_rail.glb")


# ---- a poker chip ----
def chip():
    reset()
    r, half = 0.31, 0.026
    seg = 48
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    # profile from the middle of the bottom face, round the rolled edge, to the middle of the top
    prof = [(0.0, -half), (0.19, -half), (0.195, -half + 0.004), (0.20, -half), (r - 0.012, -half)]
    prof += arc(r - 0.012, 0.0, 0.012, half, -90, 90, 6)[1:]
    prof += [(0.20, half), (0.195, half - 0.004), (0.19, half), (0.0, half)]
    lathe(bm, prof, seg)
    # slots: the inlay (inside the pressed ring), and eight edge inserts
    for f in bm.faces:
        c = f.calc_center_median()
        rad = math.hypot(c.x, c.y)
        ang = (math.degrees(math.atan2(c.y, c.x)) + 360.0) % 360.0
        if rad < 0.192:
            f.material_index = 2
        elif rad > 0.205 and (ang % 45.0) < 20.0:
            f.material_index = 1
        else:
            f.material_index = 0
        for loop in f.loops:
            loop[uv].uv = (loop.vert.co.x / (2 * r) + 0.5, loop.vert.co.y / (2 * r) + 0.5)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.link_faces[0].material_index != e.link_faces[1].material_index:
            pass  # colour changes on a smooth surface: keep the shading smooth across them
    new_object("Chip", bm, ["ChipBody", "ChipInsert", "ChipInlay"])
    export("chip.glb")


# ---- a whisky tumbler with ice ----
def tumbler():
    reset()
    seg = 40
    R, H, wall = 0.56, 1.25, 0.035
    base = 0.2  # a heavy base
    # outer wall up, over the lip, inner wall down, across the inside of the base
    prof = [(0.0, 0.0), (R * 0.80, 0.0)]
    prof += arc(R * 0.80, 0.05, R * 0.085, 0.05, -90, 0, 4)[1:]
    prof += [(R * 0.93, 0.45), (R, H - 0.02)]
    prof += arc(R - wall / 2, H - 0.02, wall / 2, 0.02, 0, 180, 6)[1:]
    prof += [(R * 0.93 - wall, 0.45), (R * 0.84 - wall, base + 0.04)]
    prof += arc(R * 0.84 - wall - 0.04, base + 0.04, 0.04, 0.04, 0, -90, 3)[1:]
    prof += [(0.0, base - 0.01)]
    bm = bmesh.new()
    lathe(bm, prof, seg)
    new_object("Glass", bm, ["Glass"])

    # two fingers of whisky: a slug filling the inside up to the surface
    top = base + 0.42
    r_at = lambda h: (R * 0.84 - wall) + ((R * 0.93 - wall) - (R * 0.84 - wall)) * (h - base) / (0.45 - base) if h < 0.45 else (R * 0.93 - wall) + (R - R * 0.93) * (h - 0.45) / (H - 0.47)
    liquid = [(0.0, base + 0.004), (r_at(base + 0.05) - 0.012, base + 0.004), (r_at(base + 0.05) - 0.004, base + 0.05), (r_at(top) - 0.004, top), (0.0, top)]
    bm = bmesh.new()
    lathe(bm, liquid, seg, sharp=(3,))
    new_object("Liquid", bm, ["Liquid"])

    # ice: two bevelled cubes, tipped, breaking the surface
    random.seed(4)
    for i, (x, y, s) in enumerate([(-0.12, 0.06, 0.30), (0.16, -0.10, 0.26)]):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=s)
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=s * 0.12, segments=2, affect="EDGES")
        rot = Matrix.Rotation(random.uniform(0.2, 0.6), 4, "X") @ Matrix.Rotation(random.uniform(0, 3), 4, "Z") @ Matrix.Rotation(random.uniform(0.2, 0.5), 4, "Y")
        bmesh.ops.transform(bm, matrix=Matrix.Translation((x, y, top - s * 0.15)) @ rot, verts=bm.verts[:])
        new_object("Ice%d" % i, bm, ["Ice"])
    export("tumbler.glb")


# ---- the game's tuck box ----
def deck_box():
    reset()
    w, h, d = 1.08, 1.50, 0.42  # a little bigger than a card, thick enough for a deck
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(w, h, d), verts=bm.verts[:])
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.012, segments=2, affect="EDGES")
    # the lid: the top fifth of the box is a second slot (the tuck flap's colour)
    for f in bm.faces:
        f.smooth = True
        f.material_index = 1 if f.calc_center_median().y > h * 0.5 - h * 0.14 else 0
    # split the long faces at the lid line so the colour break is straight
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, h * 0.5 - h * 0.16, 0), plane_no=(0, 1, 0))
    for f in bm.faces:
        f.material_index = 1 if f.calc_center_median().y > h * 0.5 - h * 0.16 else 0
    bmesh.ops.translate(bm, vec=(0, 0, d / 2), verts=bm.verts[:])
    obj = new_object("Box", bm, ["BoxCard", "BoxLid"])
    # flat-ish faces with soft bevels
    mod = obj.modifiers.new("wn", "WEIGHTED_NORMAL")
    mod.keep_sharp = True
    export("deck_box.glb")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    table_rail()
    chip()
    tumbler()
    deck_box()
