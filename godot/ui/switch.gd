class_name Switch
extends Button
## An on/off switch: a pill that fills red as a brass-rimmed knob slides right.

signal changed(on: bool)

var on := false:
	set(v):
		on = v
		set_pressed_no_signal(v)  # setting it from code doesn't count as a click
		_animate()
var _knob := 0.0  # 0 = off, 1 = on (animated)


func _init(start := false) -> void:
	toggle_mode = true
	set_meta("sfx", "none")  # plays its own on/off sound
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(48, 28)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_END
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	flat = true
	on = start
	_knob = 1.0 if start else 0.0
	toggled.connect(func(v: bool):
		on = v
		Sfx.play("toggle_on" if v else "toggle_off")
		changed.emit(v))


func _animate() -> void:
	if not is_inside_tree():
		_knob = 1.0 if on else 0.0
		queue_redraw()
		return
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(k: float):
		_knob = k
		queue_redraw(), _knob, 1.0 if on else 0.0, 0.2)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, Vector2(48, 28))
	r.position.y = (size.y - 28) / 2
	var k := clampf(_knob, 0, 1)
	var bg := UI.PAPER.darkened(0.12).lerp(UI.ACCENT, k)
	draw_style_box(UI.box(bg, 14, 2, UI.EDGE), r)
	var c := r.position + Vector2(14 + 20 * _knob, 14)
	draw_circle(c + Vector2(0, 1.5), 10, Color(0, 0, 0, 0.25), true, -1, true)
	draw_circle(c, 10, UI.EDGE, true, -1, true)
	draw_circle(c, 8.5, UI.BRASS, true, -1, true)
	draw_circle(c, 6.5, UI.INK_3.lerp(UI.CARD, k), true, -1, true)
	if has_focus() and get_viewport().gui_get_focus_owner() == self:
		draw_style_box(UI._focus_ring(), r)
	modulate.a = 0.5 if disabled else 1.0
