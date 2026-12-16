class_name Seg
extends PanelContainer
## A segmented control (on paper) or dark tabs (on the felt).

signal changed(value: String)

var value := ""
var _buttons := {}
var _dark := false


func _init(options: Array, start := "", dark := false, block := false) -> void:
	_dark = dark
	value = start
	# a recessed tray; the picked option is a chip lying in it
	var bg := Color(UI.SLAB, 0.72) if dark else UI.PAPER.darkened(0.07)
	var edge := Color(UI.BRASS, 0.42) if dark else Color(UI.EDGE, 0.22)
	add_theme_stylebox_override("panel", UI.pad(UI.box(bg, 12, 2 if not dark else 1, edge), 4 if not dark else 5, 4 if not dark else 5))
	var row := UI.hbox(4)
	add_child(row)
	if not block:
		size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for o in options:
		var b := Button.new()
		b.text = str(o[1]).to_upper()
		b.focus_mode = Control.FOCUS_ALL
		b.set_meta("sfx", "none")
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", UI.font(800, 85, 1))
		b.add_theme_font_size_override("font_size", 13)
		if block:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v: String = str(o[0])
		b.pressed.connect(func(): select(v, true))
		row.add_child(b)
		_buttons[v] = b
	_style()


## Picks an option (emitting `changed` only when user is true).
func select(v: String, user := false) -> void:
	if v == value:
		return
	value = v
	_style()
	if user:
		Sfx.play("tab")  # tab sound
		changed.emit(v)


func _style() -> void:
	for v in _buttons:
		var b: Button = _buttons[v]
		var on: bool = v == value
		var fill := (UI.CARD if _dark else UI.INK) if on else Color(0, 0, 0, 0)
		var fg := (UI.INK if _dark else UI.CARD) if on else (UI.MUTED_2 if _dark else UI.INK_3.lerp(UI.MUTED, 0.45))
		var hover_fg := fg if on else (UI.CARD if _dark else UI.INK)
		var sb := UI.pad(UI.box(fill, 8, 1 if on else 0, UI.BRASS_LO if _dark else UI.BRASS), 16 if _dark else 14, 8)
		if on:
			UI.shadow(sb, 3, 1, 0.3)
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			b.add_theme_stylebox_override(st, sb if st != "focus" else UI._focus_ring())
		b.add_theme_color_override("font_color", fg)
		b.add_theme_color_override("font_focus_color", fg)
		b.add_theme_color_override("font_pressed_color", fg)
		b.add_theme_color_override("font_hover_color", hover_fg)
		b.add_theme_color_override("font_hover_pressed_color", hover_fg)
