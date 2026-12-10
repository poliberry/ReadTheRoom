class_name Wordmark
extends VBoxContainer
## The "READ THE ROOM" logo: two big condensed lines with a red "THE" badge.


func _init(size := 124) -> void:
	add_theme_constant_override("separation", int(-size * 0.2))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", int(size * 0.06))
	top.add_child(_word("READ", size))
	var badge := PanelContainer.new()
	var s := UI.pad(UI.box(UI.ACCENT, int(size * 0.06), 0), size * 0.07, size * 0.0)
	s.shadow_color = UI.INK
	s.shadow_size = 0
	s.border_width_bottom = int(size * 0.05)
	s.border_color = UI.INK
	badge.add_theme_stylebox_override("panel", s)
	badge.add_child(UI.label("THE", int(size * 0.36), 860, UI.CARD, 72))
	badge.rotation_degrees = -4
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(badge)
	add_child(top)
	add_child(_word("ROOM", size))


func _word(text: String, size: int) -> Label:
	var l := UI.label(text, size, 860, UI.PAPER, 72)
	l.add_theme_constant_override("outline_size", 0)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", int(size * 0.05))
	return l
