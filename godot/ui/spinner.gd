class_name Spinner
extends Control
## The loading spinner: two little cards shuffling past each other.

var _t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(36, 36)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _process(d: float) -> void:
	_t += d
	queue_redraw()


func _draw() -> void:
	for i in 2:
		var p := fmod(_t / 0.9 + i * 0.5, 1.0)
		# shuffle: slide out to the side and back, tipping as it goes
		var s := sin(p * TAU)
		var off := Vector2(s * 8, -absf(s) * 3)
		var r := Rect2(Vector2(9, 4) + off, Vector2(18, 28))
		draw_set_transform(r.get_center(), s * 0.25, Vector2.ONE)
		draw_style_box(UI.shadow(UI.box(UI.ACCENT if i == 1 else UI.CARD, 4, 1, UI.EDGE), 4, 2, 0.4), Rect2(-r.size / 2, r.size))
	draw_set_transform(Vector2.ZERO)
