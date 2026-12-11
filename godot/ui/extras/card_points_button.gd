class_name CardPointsButton
extends Button
## The web's <CardPointsButton> (src/ui/WriteCard.tsx): a small "Write a card" button with your
## Card Points in a mustard pill. It keeps the count up to date from Room by itself.
##   var b := CardPointsButton.new()        # .btn.sm (on paper)
##   var b := CardPointsButton.new(true)    # .btn.sm.dark (on the felt)
##   b.pressed.connect(func(): Nav.show_modal(WriteCardModal.new()))

var dark := false
var _count: Label
var _pill: PanelContainer
var _base_right := 0.0


func _init(is_dark := false) -> void:
	dark = is_dark
	tooltip_text = "Write a custom card with Card Points"
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# take UI.button's look (.btn.sm, the edit icon drawn before the label)
	var b := UI.button("Write a card", "dark" if dark else "card", "sm", "edit")
	text = b.text
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		add_theme_stylebox_override(st, b.get_theme_stylebox(st).duplicate())
	_base_right = get_theme_stylebox("normal").content_margin_right
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_disabled_color"]:
		add_theme_color_override(k, b.get_theme_color(k))
	add_theme_font_override("font", b.get_theme_font("font"))
	add_theme_font_size_override("font_size", b.get_theme_font_size("font_size"))
	b.free()

	# .cp-count: a 22px mustard pill, 900 weight
	_pill = PanelContainer.new()
	_pill.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.MUSTARD, 7), 6, 0))
	_pill.custom_minimum_size = Vector2(22, 22)
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count = UI.label("0", 12, 900, UI.INK)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill.add_child(_count)
	add_child(_pill)
	resized.connect(_place)
	_pill.resized.connect(_fit)


func _ready() -> void:
	Room.updated.connect(refresh)
	refresh()
	# make room for the pill even when the count never changes from its starting "0"
	_pill.reset_size()
	_fit()


## Shows the current Card Points (called on every room update).
func refresh() -> void:
	var n := str(int(Room.me().get("cardPoints", 0)))
	if _count.text != n:
		_count.text = n
		_pill.reset_size()
		_fit()


## Room on the right for the pill: the 10px gap of .btn, then the pill.
func _fit() -> void:
	var want := _base_right + 10 + _pill.size.x
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb: StyleBox = get_theme_stylebox(st)
		if sb.content_margin_right != want:
			sb.content_margin_right = want
	update_minimum_size()
	_place()


func _place() -> void:
	var face := 0.0
	if not disabled:
		match get_draw_mode():
			DRAW_HOVER:
				face = -2.0
			DRAW_PRESSED, DRAW_HOVER_PRESSED:
				face = 3.0
	_pill.position = Vector2(size.x - _pill.size.x - _base_right, (size.y - _pill.size.y) / 2 + face).round()


func _draw() -> void:
	_place()
	# the 16px edit icon before the label
	var mode := {DRAW_NORMAL: "normal", DRAW_HOVER: "hover", DRAW_PRESSED: "pressed", DRAW_HOVER_PRESSED: "hover_pressed", DRAW_DISABLED: "disabled"}
	var sb: StyleBox = get_theme_stylebox(mode.get(get_draw_mode(), "normal"))
	var f := get_theme_font("font")
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
	var tx := sb.content_margin_left + (size.x - sb.content_margin_left - sb.content_margin_right - tw) / 2.0
	var cy := sb.content_margin_top + (size.y - sb.content_margin_top - sb.content_margin_bottom) / 2.0
	var fg := UI.PAPER if dark else UI.INK
	draw_texture_rect(UI.icon("edit"), Rect2(tx - 10 - 16, cy - 8, 16, 16), false, Color(fg, 0.6) if disabled else fg)
