extends Control
## The main menu: play against bots, quick match, create or join a room.

var _menu: VBoxContainer
var _busy := false


func _ready() -> void:
	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, {"left": 64, "right": 28, "top": 18, "bottom": 28}[side])
	add_child(root)

	var layout := VBoxContainer.new()
	root.add_child(layout)
	layout.add_child(_top_bar())

	var body := UI.vbox(22)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_child(body)
	body.add_child(Wordmark.new(124))

	_menu = UI.vbox(14)
	_menu.custom_minimum_size.x = 420
	_menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_menu.add_child(_menu_button("bot", "Play vs bots", "Just you and the bots", true, _play_bots))
	_menu.add_child(_menu_button("bolt", "Quick match", "Join a public game", false, _quick))
	_menu.add_child(_menu_button("door", "Create room", "Play with friends", false, _create))
	_menu.add_child(_menu_button("hash", "Join with code", "Enter a room code", false, _join_prompt))
	body.add_child(_menu)

	var version := UI.label("v" + str(ProjectSettings.get_setting("application/config/version")), 12, 700, Color(UI.PAPER, 0.4))
	layout.add_child(version)


func _top_bar() -> Control:
	var bar := UI.hbox(10)
	bar.add_child(UI.spacer())
	var settings := UI.icon_button("gear", "Settings")
	settings.pressed.connect(func(): _main().toast("Settings are coming soon."))
	bar.add_child(settings)
	bar.add_child(_profile_chip())
	return bar


func _profile_chip() -> Control:
	var me := Auth.me
	var chip := Button.new()
	chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var st := UI.pad(UI.box(UI.SLAB, 14, 2, Color(UI.PAPER, 0.16)), 10, 8)
	chip.add_theme_stylebox_override("normal", st)
	chip.add_theme_stylebox_override("hover", UI.pad(UI.box(Color(UI.SLAB, 0.95), 14, 2, Color(UI.PAPER, 0.4)), 10, 8))
	chip.add_theme_stylebox_override("pressed", st)
	var row := UI.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(UI.avatar(me, 36))
	var text := UI.vbox(0)
	text.add_child(UI.label(str(me.get("name", "")), 15, 800, UI.PAPER))
	var wins := int(me.get("gamesWon", 0))
	var games := int(me.get("gamesPlayed", 0))
	text.add_child(UI.label("%d wins · %d games" % [wins, games], 12, 600, Color(UI.PAPER, 0.6)))
	row.add_child(text)
	for c in row.get_children():
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(row)
	chip.custom_minimum_size = Vector2(190, 56)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10
	row.offset_right = -10
	chip.tooltip_text = "Sign out"
	chip.pressed.connect(func(): Auth.sign_out())
	return chip


## A big menu row: icon tile, title and subtitle, chevron (.menu-btn).
func _menu_button(icon_name: String, title: String, sub: String, primary: bool, action: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(420, 78)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := UI.ACCENT if primary else UI.CARD
	var fg := UI.CARD if primary else UI.INK
	b.add_theme_stylebox_override("normal", UI.box(bg, 14, 2, UI.INK, 4))
	b.add_theme_stylebox_override("hover", UI.box(bg.lightened(0.05), 14, 2, UI.INK, 6))
	b.add_theme_stylebox_override("pressed", UI.box(bg.darkened(0.06), 14, 2, UI.INK, 1))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var row := UI.hbox(16)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -18
	row.offset_bottom = -4
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tile := PanelContainer.new()
	tile.custom_minimum_size = Vector2(52, 52)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD if primary else UI.INK, 12), 13, 13))
	var ic := TextureRect.new()
	ic.texture = UI.icon(icon_name) if ResourceLoader.exists("res://icons/%s.svg" % icon_name) else UI.icon("chevron")
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.modulate = UI.ACCENT if primary else UI.CARD
	tile.add_child(ic)
	row.add_child(tile)
	var text := UI.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_child(UI.label(title.to_upper(), 21, 850, fg, 80))
	text.add_child(UI.label(sub, 13, 600, Color(fg, 0.75)))
	row.add_child(text)
	var chev := TextureRect.new()
	chev.texture = UI.icon("chevron")
	chev.custom_minimum_size = Vector2(18, 18)
	chev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chev.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chev.modulate = Color(fg, 0.5)
	row.add_child(chev)
	for c in [tile, ic, text, chev]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in text.get_children():
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	b.pressed.connect(action)
	return b


func _main() -> Node:
	return get_tree().root.get_node("Main")


func _run(job: Callable) -> void:
	if _busy:
		return
	_busy = true
	_menu.modulate.a = 0.6
	var err: String = await job.call()
	_busy = false
	if is_instance_valid(_menu):
		_menu.modulate.a = 1.0
	if err:
		_main().toast(err, true)


## Bots-only games run on the server as a private room with three bots.
func _play_bots() -> void:
	_run(func() -> String:
		var err: String = await Room.create(false)
		if err:
			return err
		for i in 3:
			await Room.add_bot()
		return "")


func _quick() -> void:
	_run(func() -> String: return await Room.quick_match())


func _create() -> void:
	_run(func() -> String: return await Room.create(false))


func _join_prompt() -> void:
	var dlg := JoinDialog.new()
	add_child(dlg)
	dlg.joined.connect(func(code: String): _run(func() -> String: return await Room.join(code)))


## "Join with code": a small sheet with one field.
class JoinDialog:
	extends Control
	signal joined(code: String)

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		var shade := ColorRect.new()
		shade.color = Color(0, 0, 0, 0.55)
		shade.set_anchors_preset(Control.PRESET_FULL_RECT)
		shade.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: queue_free())
		add_child(shade)
		var p := UI.paper(26)
		p.custom_minimum_size.x = 380
		p.set_anchors_preset(Control.PRESET_CENTER)
		p.grow_horizontal = Control.GROW_DIRECTION_BOTH
		p.grow_vertical = Control.GROW_DIRECTION_BOTH
		var col := UI.vbox(14)
		col.add_child(UI.vbox(4, [UI.eyebrow("Got a code?"), UI.heading("Join a room", 30, UI.INK)]))
		var field := LineEdit.new()
		field.placeholder_text = "ABCDE"
		field.max_length = 8
		field.alignment = HORIZONTAL_ALIGNMENT_CENTER
		field.add_theme_font_override("font", UI.font(850, 85, 6))
		field.add_theme_font_size_override("font_size", 30)
		field.custom_minimum_size.y = 60
		col.add_child(field)
		var go := UI.button("Join", "primary", "lg")
		col.add_child(go)
		p.add_child(col)
		add_child(p)
		var submit := func(_t = ""):
			if field.text.strip_edges():
				joined.emit(field.text.strip_edges().to_upper())
				queue_free()
		go.pressed.connect(submit)
		field.text_submitted.connect(submit)
		field.grab_focus.call_deferred()

	func _unhandled_input(e: InputEvent) -> void:
		if e.is_action_pressed("ui_cancel"):
			queue_free()
