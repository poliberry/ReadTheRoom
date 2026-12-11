class_name DockPop
extends Control
## A DockButton with a pop-out beside it (the web's .pop-wrap): the base of ChatDock, EmoteButton
## and ExtrasButton. Subclasses build the pop-out in _build_pop(). In the game's side dock
## ("hud", the bar along the top) it opens below the button; in the lobby it opens above.
## The node itself is just the button's size, so it drops into a VBox slot.

var button: DockButton
var placement := "hud"
var close_outside := true  ## click anywhere else closes it (the web's useOutside)
var is_open := false
var _pop: Control


func _init(icon_name: String, tip: String, where := "hud") -> void:
	placement = where
	button = DockButton.new(icon_name, tip, where == "lobby")
	add_child(button)
	custom_minimum_size = button.custom_minimum_size
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(func(): set_open(not is_open))


## Builds the pop-out (a Control that sizes itself). Called each time it opens.
func _build_pop() -> Control:
	return Control.new()


func set_open(want: bool) -> void:
	if want == is_open:
		return
	is_open = want
	button.on = want
	if is_instance_valid(_pop):
		_pop.queue_free()
		_pop = null
	if want:
		_pop = _build_pop()
		_pop.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(_pop)
		_pop.resized.connect(_place)
		_pop.reset_size()
		_place()
		_rise(_pop)
	_opened(want)


## Hook for subclasses: after opening or closing.
func _opened(_now_open: bool) -> void:
	pass


## Puts the pop-out by the button (hud: below, left-aligned; lobby: above, right-aligned),
## kept inside the window.
func _place() -> void:
	if not is_instance_valid(_pop):
		return
	var s := _pop.size
	var b := custom_minimum_size
	var p := Vector2(0, b.y + 10) if placement == "hud" else Vector2(b.x - s.x, -12 - s.y)
	# stay 20px inside the window
	var vp := get_viewport_rect().size
	var g := global_position + p
	g.y = clampf(g.y, 20, maxf(20, vp.y - 20 - s.y))
	g.x = clampf(g.x, 10, maxf(10, vp.x - 10 - s.x))
	_pop.position = (g - global_position).round()
	_pop.set_meta("home_y", _pop.position.y)


## The web's `rise` keyframes: fade up from 14px lower.
func _rise(c: Control, dur := 0.18) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	c.modulate.a = 0.0
	var y := c.position.y
	c.position.y = y + (-10 if placement == "hud" else 14)  # out of the button
	var tw := c.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, dur)
	tw.tween_property(c, "position:y", y, dur)


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	# Esc / B closes it, and the focus goes back to its button
	if event.is_action_pressed("ui_cancel") and Nav.modals().is_empty():
		get_viewport().set_input_as_handled()
		set_open(false)
		if Pad.last_input != "mouse":
			button.grab_focus()
		return
	if not close_outside:
		return
	if event is InputEventMouseButton and event.pressed:
		var at: Vector2 = event.position
		if button.get_global_rect().has_point(at):
			return
		if is_instance_valid(_pop) and _pop.get_global_rect().has_point(at):
			return
		set_open(false)


## The text box of a .chat-input row: padding 8px 10px, 14px text, with the web's focus look.
static func small_input(placeholder: String, max_length: int, value := "") -> LineEdit:
	var e := UI.text_input(placeholder, value, max_length)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", 14)
	e.add_theme_stylebox_override("normal", UI.pad(UI.box(UI.PAPER, 10, 2, Color(UI.INK, 0.2)), 10, 8))
	e.add_theme_stylebox_override("read_only", UI.pad(UI.box(UI.PAPER, 10, 2, Color(UI.INK, 0.2)), 10, 8))
	e.add_theme_stylebox_override("focus", UI.pad(UI.box(UI.PAPER, 10, 2, UI.INK, 3), 10, 8))
	focus_ring(e)
	return e


## The browser's :focus-visible outline (3px mustard, 2px out) around a focused text box.
static func focus_ring(c: Control, radius := 10) -> void:
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.set_border_width_all(3)
	ring.border_color = UI.MUSTARD
	ring.set_corner_radius_all(radius + 5)
	ring.set_expand_margin_all(5)
	ring.anti_aliasing = true
	c.draw.connect(func():
		if c.has_focus():
			c.draw_style_box(ring, Rect2(Vector2.ZERO, c.size)))
	c.focus_entered.connect(c.queue_redraw)
	c.focus_exited.connect(c.queue_redraw)


## A paper panel (.paper) with the given padding, for pop-outs.
static func paper_panel(padding: int, width: float) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UI.pad(UI.box(UI.CARD, 20, 2, UI.INK, 6), padding, padding)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 20
	sb.shadow_offset = Vector2(0, 14)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = width
	return p
