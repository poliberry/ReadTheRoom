class_name Confetti
extends Control
## The web's <Confetti>: paper-scrap confetti, flat rectangles that flutter as they fall, shot in
## from both sides. Add it over everything; it frees itself when it has faded (about 4 seconds).
##   add_child(Confetti.new())

const COLORS := [Color("#e8472b"), Color("#e9b23a"), Color("#fbf8f1"), Color("#2f8f83"), Color("#16130f")]
const LIFE := 4.2

var _parts: Array = []
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if Prefs.get_value("reduceMotion"):
		queue_free()
		return
	var vp := get_viewport_rect().size
	for i in 140:
		var from_left := i % 2 == 0
		_parts.append({
			"x": -10.0 if from_left else vp.x + 10,
			"y": vp.y * (0.55 + randf() * 0.25),
			"vx": (1.0 if from_left else -1.0) * (6 + randf() * 10),
			"vy": -(10 + randf() * 12),
			"r": randf() * PI,
			"vr": (randf() - 0.5) * 0.25,
			"flip": randf() * PI,
			"w": 8 + randf() * 8,
			"h": 5 + randf() * 5,
			"c": COLORS[i % COLORS.size()],
		})


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFE:
		queue_free()
		return
	# the web steps once per frame at 60 fps; scale the steps to this frame's length
	var k := delta * 60.0
	for p in _parts:
		p.vy = minf(p.vy + 0.32 * k, 3.2)
		p.vx *= pow(0.975, k)
		p.x += (p.vx + sin(p.flip) * 0.8) * k
		p.y += p.vy * k
		p.r += p.vr * k
		p.flip += 0.12 * k
	queue_redraw()


func _draw() -> void:
	var fade := maxf(0.0, 1.0 - _t / LIFE)
	for p in _parts:
		draw_set_transform(Vector2(p.x, p.y), p.r, Vector2(1, cos(p.flip)))
		var rect := Rect2(-p.w / 2, -p.h / 2, p.w, p.h)
		draw_rect(rect, Color(p.c, fade))
		draw_rect(rect, Color(UI.INK, fade), false, 1.5)
	draw_set_transform(Vector2.ZERO)
