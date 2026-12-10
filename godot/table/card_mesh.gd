class_name CardMesh
## Rounded-corner card geometry, built once and shared by every card: a flat face (facing +Z,
## centred, w x h) and the rim around a card of a given thickness.

const CORNER := 0.075
const SEGMENTS := 16

static var _faces := {}
static var _rims := {}


static func outline(w: float, h: float, r := CORNER) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [Vector2(w / 2 - r, h / 2 - r), Vector2(-w / 2 + r, h / 2 - r), Vector2(-w / 2 + r, -h / 2 + r), Vector2(w / 2 - r, -h / 2 + r)]
	for c in 4:
		for s in SEGMENTS + 1:
			var a := (c + s / float(SEGMENTS)) * PI / 2
			pts.append(corners[c] + Vector2(cos(a), sin(a)) * r)
	return pts


## A flat rounded rectangle facing +Z.
static func face(w: float, h: float, r := CORNER) -> ArrayMesh:
	var key := "%.4f/%.4f/%.4f" % [w, h, r]
	if _faces.has(key):
		return _faces[key]
	var pts := outline(w, h, r)
	var idx := Geometry2D.triangulate_polygon(pts)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3(0, 0, 1))
	for p in pts:
		st.set_uv(Vector2(p.x / w + 0.5, 0.5 - p.y / h))
		st.add_vertex(Vector3(p.x, p.y, 0))
	# triangulate_polygon winds counter-clockwise; Godot's front faces are clockwise
	for i in range(0, idx.size(), 3):
		st.add_index(idx[i])
		st.add_index(idx[i + 2])
		st.add_index(idx[i + 1])
	var m := st.commit()
	_faces[key] = m
	return m


## The rounded edge of a card, thickness t.
static func rim(w: float, h: float, t: float, r := CORNER) -> ArrayMesh:
	var key := "%.4f/%.4f/%.4f/%.4f" % [w, h, t, r]
	if _rims.has(key):
		return _rims[key]
	var pts := outline(w, h, r)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var normal := Vector3((a + b).normalized().x, (a + b).normalized().y, 0)
		var edge := (b - a).normalized()
		normal = Vector3(edge.y, -edge.x, 0)
		var quad := [Vector3(a.x, a.y, t / 2), Vector3(b.x, b.y, t / 2), Vector3(b.x, b.y, -t / 2), Vector3(a.x, a.y, -t / 2)]
		for v in [0, 1, 2, 0, 2, 3]:  # clockwise seen from outside
			st.set_normal(normal)
			st.add_vertex(quad[v])
	var m := st.commit()
	_rims[key] = m
	return m


## A rounded-rectangle line of the given stroke width, centred on a w x h outline, facing +Z.
static func frame(w: float, h: float, r: float, stroke: float) -> ArrayMesh:
	var key := "frame %.4f/%.4f/%.4f/%.4f" % [w, h, r, stroke]
	if _faces.has(key):
		return _faces[key]
	var outer := outline(w + stroke, h + stroke, r + stroke / 2)
	var inner := outline(w - stroke, h - stroke, maxf(r - stroke / 2, 0.0001))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := outer.size()
	for i in n:
		var j := (i + 1) % n
		# clockwise as seen from +Z (Godot's front faces)
		for p in [outer[i], inner[j], outer[j], outer[i], inner[i], inner[j]]:
			st.set_normal(Vector3(0, 0, 1))
			st.add_vertex(Vector3(p.x, p.y, 0))
	var m := st.commit()
	_faces[key] = m
	return m


## A solid block with the card's rounded outline: the deck's stack of cards, t tall (along Z),
## its top face at z = t / 2.
static func block(w: float, h: float, t: float, r := CORNER) -> Array[ArrayMesh]:
	return [rim(w, h, t, r), face(w, h, r)]
