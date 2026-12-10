class_name Stepper
extends PanelContainer
## − value + (the web's .stepper).

signal changed(value: int)

var value := 0
var lo := 0
var hi := 100
var step := 1
var format := Callable()  ## optional func(int) -> String
var _minus: Button
var _plus: Button
var _label: Label


func _init(start: int, min_value: int, max_value: int, step_by := 1, fmt := Callable()) -> void:
	value = start
	lo = min_value
	hi = max_value
	step = step_by
	format = fmt
	size_flags_horizontal = Control.SIZE_SHRINK_END
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_theme_stylebox_override("panel", UI.box(UI.CARD, 10, 2, UI.INK))
	var row := UI.hbox(0)
	add_child(row)
	_minus = _btn("minus", -1)
	row.add_child(_minus)
	var mid := PanelContainer.new()
	var line := StyleBoxFlat.new()
	line.bg_color = Color(0, 0, 0, 0)
	line.border_color = UI.INK
	line.border_width_left = 2
	line.border_width_right = 2
	mid.add_theme_stylebox_override("panel", line)
	_label = UI.label("", 15, 850, UI.INK)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.custom_minimum_size = Vector2(58, 34)
	mid.add_child(_label)
	row.add_child(mid)
	_plus = _btn("plus", 1)
	row.add_child(_plus)
	set_value(start)


func _btn(icon_name: String, dir: int) -> Button:
	var b := Button.new()
	b.icon = UI.icon(icon_name)
	b.custom_minimum_size = Vector2(34, 34)
	b.set_meta("sfx", "none")
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var inset := 9
	b.add_theme_stylebox_override("normal", UI.pad(StyleBoxEmpty.new(), inset, inset))
	b.add_theme_stylebox_override("hover", UI.pad(UI.box(UI.PAPER, 0), inset, inset))
	b.add_theme_stylebox_override("pressed", UI.pad(UI.box(UI.PAPER.darkened(0.05), 0), inset, inset))
	b.add_theme_stylebox_override("disabled", UI.pad(StyleBoxEmpty.new(), inset, inset))
	b.add_theme_stylebox_override("focus", UI._focus_ring())
	for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(st, UI.INK)
	b.add_theme_color_override("icon_disabled_color", Color(UI.INK, 0.3))
	b.pressed.connect(func():
		set_value(clampi(value + dir * step, lo, hi))
		Sfx.play("tick")
		changed.emit(value))
	return b


## Shows a value (without emitting `changed`).
func set_value(v: int) -> void:
	value = v
	_label.text = format.call(v) if format.is_valid() else str(v)
	_minus.disabled = v <= lo
	_plus.disabled = v >= hi


func set_enabled(on: bool) -> void:
	modulate.a = 1.0 if on else 0.6
	_minus.disabled = not on or value <= lo
	_plus.disabled = not on or value >= hi
