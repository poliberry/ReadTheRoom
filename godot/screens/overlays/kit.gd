extends RefCounted
## Small pieces the dialogs share: dividers, link buttons, flat tiles, display numbers, keyboard keys, dropdowns.


## A settings line with 10px padding above and below.
static func row(title: String, hint: String, control: Control) -> Control:
	var r := UI.setting_row(title, hint, control)
	r.get_child(0).add_theme_constant_override("separation", 0)
	return UI.margin(r, 0, 8, 0, 8)


## A setting whose control is too wide to sit beside its name (a long segmented control): name and hint, the control under them.
static func wide_row(title: String, hint: String, control: Control) -> Control:
	var col := UI.vbox(8)
	var r := UI.setting_row(title, hint, Control.new())
	r.get_child(0).add_theme_constant_override("separation", 0)
	col.add_child(r)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(control)
	return UI.margin(col, 0, 8, 0, 8)


## A faint 2px ink line with 2px around it.
static func divider() -> Control:
	var r := ColorRect.new()
	r.color = Color(UI.INK, 0.1)
	r.custom_minimum_size.y = 2
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return UI.margin(r, 0, 2, 0, 2)


## Red underlined link text.
static func link(text: String, color := UI.ACCENT, size := 15) -> LinkButton:
	var b := LinkButton.new()
	b.text = text
	b.underline = LinkButton.UNDERLINE_MODE_ALWAYS
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UI.font(800))
	b.add_theme_font_size_override("font_size", size)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(st, color)
	b.add_theme_constant_override("underline_spacing", 3)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## A flat tile: card stock with a faint ink border.
static func tile_box(padding := 16.0, radius := 14) -> StyleBoxFlat:
	return UI.pad(UI.box(UI.CARD, radius, 2, Color(UI.INK, 0.14)), padding, padding) as StyleBoxFlat


static func tile(padding := 16.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", tile_box(padding))
	return p


## Archivo condensed, heavy, uppercase (big numbers).
static func display(text: String, size: int, color := UI.INK) -> Label:
	var l := UI.label(text.to_upper(), size, 860, color, 72)
	return l


## A small icon tinted with a colour.
static func icon(name: String, size: int, color: Color) -> TextureRect:
	var t := TextureRect.new()
	t.texture = UI.icon(name)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(size, size)
	t.modulate = color
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## A button with its icon before the text (UI.button puts it after).
static func icon_first(b: Button) -> Button:
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


## A little outlined key.
static func kbd(text: String, color := UI.MUTED) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UI.pad(UI.box(Color(0, 0, 0, 0), 5, 2, Color(color, 0.7)), 6, 2)  # clear of the 2px border
	p.add_theme_stylebox_override("panel", sb)
	var l := UI.label(text, 11, 800, Color(color, 0.7))
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


## The small square icon button on paper.
static func small_icon_button(icon_name: String, tip: String) -> Button:
	var b := UI.icon_button(icon_name, tip, true, 28)
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(st).duplicate()
		sb.set_corner_radius_all(8)
		UI.pad(sb, 7, 7)
		b.add_theme_stylebox_override(st, sb)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## A dropdown on paper: an OptionButton with the input look and a down chevron.
static func select(items: Array, selected := 0) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_ALL
	o.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	o.fit_to_longest_item = false
	for it in items:
		o.add_item(str(it))
	o.select(selected)
	var normal := UI.pad(UI.field_box(), 14, 11)
	var focus := UI.pad(UI.field_box(true), 14, 11)
	focus.content_margin_bottom = 11
	o.add_theme_stylebox_override("normal", normal)
	o.add_theme_stylebox_override("hover", normal)
	o.add_theme_stylebox_override("pressed", focus)
	o.add_theme_stylebox_override("hover_pressed", focus)
	o.add_theme_stylebox_override("focus", UI._focus_ring())
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		o.add_theme_color_override(st, UI.INK)
	o.add_theme_font_override("font", UI.font(600))
	o.add_theme_font_size_override("font_size", 16)
	o.add_theme_icon_override("arrow", _arrow())
	o.add_theme_constant_override("arrow_margin", 12)
	var pop := o.get_popup()
	pop.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 10, 2, UI.EDGE), 4, 4))
	pop.add_theme_stylebox_override("hover", UI.box(Color(UI.INK, 0.08), 6))
	pop.add_theme_color_override("font_color", UI.INK)
	pop.add_theme_color_override("font_hover_color", UI.INK)
	pop.add_theme_font_override("font", UI.font(600))
	pop.add_theme_font_size_override("font_size", 15)
	pop.add_theme_constant_override("v_separation", 8)
	return o


static var _arrow_tex: Texture2D


## The select's chevron, drawn in ink (OptionButton draws its arrow icon untinted).
static func _arrow() -> Texture2D:
	if _arrow_tex:
		return _arrow_tex
	var src: Image = UI.icon("chevron-down").get_image()
	src.resize(16, 16, Image.INTERPOLATE_LANCZOS)
	for y in src.get_height():
		for x in src.get_width():
			var c := src.get_pixel(x, y)
			src.set_pixel(x, y, Color(UI.INK, c.a))
	_arrow_tex = ImageTexture.create_from_image(src)
	return _arrow_tex


## A field: small caps label over a control.
static func field(title: String, control: Control) -> VBoxContainer:
	var f := UI.vbox(6)
	var l := UI.label(title.to_upper(), 12, 800, UI.MUTED)
	l.add_theme_font_override("font", UI.font(800, 100, 1))
	f.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.add_child(control)
	return f


## A Control that calls draw(control) to paint itself (for one-off drawings).
class Painted extends Control:
	var paint: Callable

	func _init(size: Vector2, fn: Callable) -> void:
		custom_minimum_size = size
		paint = fn
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		paint.call(self)
