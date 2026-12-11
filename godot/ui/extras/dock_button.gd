class_name DockButton
extends Button
## The web's round .dock-btn (src/styles.css): the 46px buttons down the table's left edge that
## open chat, emotes and extras. `on` while its pop-out is open; `set_badge("3")` shows the red
## unread count. big = true is the lobby's 56px ink chat button (.chat-dock.lobby .dock-btn).

var on := false:
	set(v):
		on = v
		_style()
var _icon: Texture2D
var _icon_size := 20
var _big := false
var _badge: PanelContainer
var _badge_label: Label


func _init(icon_name: String, tip: String, big := false) -> void:
	_icon = UI.icon(icon_name)
	_big = big
	tooltip_text = tip
	var d := 56 if big else 42
	custom_minimum_size = Vector2(d, d)
	size = Vector2(d, d)
	pivot_offset = Vector2(d, d) / 2
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mouse_entered.connect(func(): _hover(true))
	mouse_exited.connect(func(): _hover(false))
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	_style()

	# .badge: top -5, right -5, accent pill with an ink ring
	_badge = PanelContainer.new()
	_badge.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.ACCENT, 999, 2, UI.INK), 5, 0))
	_badge.custom_minimum_size = Vector2(20, 20)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_label = UI.label("", 11, 900, Color.WHITE)
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge.add_child(_badge_label)
	_badge.visible = false
	add_child(_badge)
	_badge.resized.connect(_place_badge)


func _style() -> void:
	var bg := Color(14 / 255.0, 19 / 255.0, 26 / 255.0, 0.86)
	if _big:
		bg = UI.INK
	var edge := Color(UI.PAPER, 0.18)
	if on:
		# (the web's lobby rule outranks .on's background, so the lobby button stays ink)
		bg = UI.INK if _big else UI.CARD
		edge = UI.INK
	var r := int(custom_minimum_size.x / 2)
	var normal := UI.box(bg, r, 2, edge)
	# box-shadow: 0 4px 14px rgba(0,0,0,.3)
	normal.shadow_color = Color(0, 0, 0, 0.3)
	normal.shadow_size = 7
	normal.shadow_offset = Vector2(0, 4)
	var hover: StyleBoxFlat = normal.duplicate()
	if not on:
		hover.border_color = Color(UI.PAPER, 0.45)
	add_theme_stylebox_override("normal", normal)
	for st in ["hover", "pressed", "hover_pressed"]:
		add_theme_stylebox_override(st, hover)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	queue_redraw()


func _hover(inside: bool) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector2.ONE * (1.06 if inside else 1.0), 0.12)


func _draw() -> void:
	# the keyboard / controller focus: a mustard ring (not for mouse clicks)
	if has_focus() and Pad.last_input != "mouse":
		draw_arc(size / 2, size.x / 2 + 4, 0, TAU, 48, UI.MUSTARD, 3.0, true)
	var s := Vector2(_icon_size, _icon_size)
	# .on turns the icon ink; on the lobby's ink button (as on the web) it then hides while open
	draw_texture_rect(_icon, Rect2((size - s) / 2, s), false, UI.INK if on else UI.PAPER)


## The unread count ("" hides it).
func set_badge(text: String) -> void:
	var was := _badge.visible
	_badge.visible = text != ""
	_badge_label.text = text
	_badge.reset_size()
	_place_badge()
	if _badge.visible and not was and not Prefs.get_value("reduceMotion"):
		# the web's pop: spring in from nothing
		_badge.pivot_offset = _badge.size / 2
		_badge.scale = Vector2(0.3, 0.3)
		create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(_badge, "scale", Vector2.ONE, 0.3)


func _place_badge() -> void:
	_badge.position = Vector2(custom_minimum_size.x + 5 - _badge.size.x, -5)
	_badge.pivot_offset = _badge.size / 2
