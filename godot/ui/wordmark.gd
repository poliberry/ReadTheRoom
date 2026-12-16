class_name Wordmark
extends VBoxContainer
## The "READ THE ROOM" logo: two big condensed lines with a red "THE" badge (one line if inline).


func _init(size := 124, inline := false) -> void:
	add_theme_constant_override("separation", int(-size * 0.2))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", int(size * (0.1 if inline else 0.06)))
	top.add_child(_word("READ", size))
	# an ink-edged red stamp, tipped 4° anticlockwise and lifted a little.
	# Containers undo a child's rotation, so the stamp sits in a plain holder that takes its place.
	var fs := int(size * 0.42)
	var badge := PanelContainer.new()
	var edge := maxi(2, int(round(size * 0.025)))
	var s := UI.shadow(UI.box(UI.ACCENT, int(fs * 0.12), edge, UI.EDGE), int(size * 0.1), int(size * 0.04), 0.4)
	s.content_margin_left = fs * 0.18 + edge
	s.content_margin_right = fs * 0.18 + edge
	s.content_margin_top = fs * 0.04 + edge
	s.content_margin_bottom = edge
	badge.add_theme_stylebox_override("panel", s)
	badge.add_child(UI.label("THE", fs, 860, UI.CARD, 72))
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(badge)
	var fit := func():
		var m := badge.get_combined_minimum_size()
		badge.size = m
		holder.custom_minimum_size = m
		badge.pivot_offset = m / 2
		# one line: midway between READ and ROOM, level with the letters; two lines: tucked up by READ
		badge.position = Vector2(0, -fs * 0.06) if inline else Vector2(size * 0.02, -fs * 0.18)
		badge.rotation_degrees = -4
	badge.minimum_size_changed.connect(fit)
	fit.call()
	top.add_child(holder)
	add_child(top)
	if inline:
		top.add_child(_word("ROOM", size))
	else:
		add_child(_word("ROOM", size))


func _word(text: String, size: int) -> Label:
	var l := UI.label(text, size, 860, UI.PAPER, 72)
	l.add_theme_constant_override("outline_size", 0)
	l.add_theme_color_override("font_shadow_color", Color(0.05, 0.03, 0.02, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", int(size * 0.05))
	return l
