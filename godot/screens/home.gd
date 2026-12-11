extends Control
## The main menu (the web's Home): play against bots, quick match, create or join a room, and
## links to open rooms, card packs, sound packs, the hall of fame and the bot arena.

var _menu: VBoxContainer
var _busy := false


func _ready() -> void:
	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, {"left": 64, "right": 28, "top": 18, "bottom": 22}[side])
	add_child(root)

	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(layout)
	var bar := UI.hbox(10, [UI.spacer(), TopRight.new()])
	layout.add_child(bar)

	var body := UI.vbox(26)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(body)
	body.add_child(Wordmark.new(112))

	_menu = UI.vbox(12)
	_menu.custom_minimum_size.x = 420
	_menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var room_id := str(Auth.me.get("roomId", "")) if Auth.me.get("roomId") else ""
	if room_id != "":
		_menu.add_child(_menu_button("refresh", "Rejoin game", "Get back to your game", true, func(): _run(func() -> String: return await Room.rejoin(room_id))))
	_menu.add_child(_menu_button("bot", "Play vs bots", "Just you and three bots", room_id == "", _play_bots))
	_menu.add_child(_menu_button("bolt", "Quick match", "Join a public game", false, _quick))
	_menu.add_child(_menu_button("door", "Create room", "Play with friends", false, _create))
	_menu.add_child(_menu_button("hash", "Join with code", "Enter a room code", false, _join))
	body.add_child(_menu)
	_stagger(_menu)

	var links := UI.hbox(18)
	links.add_child(_link("Browse open rooms", func(): Nav.go("rooms")))
	links.add_child(_link("Card packs", func(): Nav.go("packs")))
	links.add_child(_link("Sound packs", func(): Nav.go("soundpacks")))
	links.add_child(_link("Hall of fame", func(): Nav.open("hall")))
	var arena := _link("Bot arena", _arena)
	arena.tooltip_text = "Watch a game where only bots play"
	links.add_child(arena)
	body.add_child(UI.margin(links, 4, 0, 0, 0))

	var version := UI.label("v" + str(ProjectSettings.get_setting("application/config/version")), 12, 700, Color(UI.PAPER, 0.4))
	layout.add_child(version)


## A text link (.link): underlined, mustard on hover.
func _link(text: String, action: Callable) -> LinkButton:
	var b := LinkButton.new()
	b.text = text
	b.underline = LinkButton.UNDERLINE_MODE_ALWAYS
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", UI.font(700))
	b.add_theme_font_size_override("font_size", 15)
	for st in ["font_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, UI.PAPER)
	b.add_theme_color_override("font_hover_color", UI.MUSTARD)
	b.add_theme_constant_override("underline_spacing", 3)
	b.pressed.connect(action)
	return b


## Menu rows deal in one after another (.stagger).
func _stagger(box: Control) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var i := 0
	for c in box.get_children():
		c.modulate.a = 0
		var tw := c.create_tween()
		tw.tween_interval(0.05 * i)
		tw.tween_property(c, "modulate:a", 1.0, 0.25)
		i += 1


## A big menu row: icon tile, title and subtitle, chevron (.menu-btn).
func _menu_button(icon_name: String, title: String, sub: String, primary: bool, action: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(420, 78)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := UI.ACCENT if primary else UI.CARD
	var fg := UI.CARD if primary else UI.INK
	b.add_theme_stylebox_override("normal", UI.box(bg, 14, 2, UI.INK, 4))
	b.add_theme_stylebox_override("hover", UI.box(bg.lightened(0.05), 14, 2, UI.INK, 6, -2))
	b.add_theme_stylebox_override("pressed", UI.box(bg.darkened(0.06), 14, 2, UI.INK, 1, 3))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var row := UI.hbox(16)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -18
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
		UI.toast_main(self, err, true)


## Bots-only games run on the server as a private room with three bots.
func _play_bots() -> void:
	_run(func() -> String:
		var err: String = await Room.create(false, {"packIds": ["base"]})
		if err:
			return err
		Discord.bots_room_id = Room.room_id  # Discord shows it as "Vs bots", with no join button
		for i in 3:
			await Room.add_bot()
		return "")


## "Bot arena": watch a bots-only game (the server opens one if none is running).
func _arena() -> void:
	_run(func() -> String:
		var r := await Api.request("POST", "/arena", {}, false)
		if not r.ok:
			return r.error if r.error else "Couldn't open the bot arena."
		Nav.go("watch", {"code": str(r.data.get("code", ""))})
		return "")


func _quick() -> void:
	_run(func() -> String: return await Room.quick_match())


## "Create room": private or public (the web's CreateRoomModal).
func _create() -> void:
	var m := Modal.new("Create room", "Online")
	var vis := Seg.new([["private", "Private"], ["public", "Public"]], "private", false, true)
	m.body.add_child(vis)
	var about := UI.label("", 15, 600, UI.MUTED)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var explain := func(v: String):
		about.text = ("Only people with the code can join." if v == "private" else "Anyone can find and join this room.") + " You can change packs and rules in the lobby."
	explain.call("private")
	vis.changed.connect(explain)
	m.body.add_child(about)
	var err := UI.label("", 14, 700, UI.ACCENT_2)
	err.visible = false
	m.body.add_child(err)
	var cancel := UI.button("Cancel")
	cancel.set_meta("sfx", "back")
	cancel.pressed.connect(m.close)
	var go := UI.button("Create room", "primary")
	go.set_meta("sfx", "confirm")
	go.pressed.connect(func():
		go.disabled = true
		go.text = "CREATING…"
		var e: String = await Room.create(vis.value == "public", {"packIds": ["base"]})
		if e and is_instance_valid(m):
			err.text = e
			err.visible = true
			go.disabled = false
			go.text = "CREATE ROOM"
		elif is_instance_valid(m):
			m.close())
	m.body.add_child(UI.hbox(10, [UI.spacer(), cancel, go]))
	Nav.show_modal(m)


## "Join with code", with a Watch button for watching without a seat (the web's JoinModal).
func _join() -> void:
	var m := Modal.new("Join with code", "Online")
	var code := LineEdit.new()
	code.placeholder_text = "ABCDE"
	code.max_length = 5
	code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code.add_theme_font_override("font", UI.font(900, 75, 14))
	code.add_theme_font_size_override("font_size", 44)
	code.custom_minimum_size.y = 80
	m.body.add_child(code)
	var err := UI.label("", 14, 700, UI.ACCENT_2)
	err.visible = false
	m.body.add_child(err)
	var cancel := UI.button("Cancel")
	cancel.set_meta("sfx", "back")
	cancel.pressed.connect(m.close)
	var watch := UI.button("Watch", "card", "md", "eye")
	watch.tooltip_text = "Watch without a seat, and vote for your favourite answers"
	var go := UI.button("Join", "primary")
	go.set_meta("sfx", "confirm")
	var sync := func(_t := ""):
		var clean := ""
		for ch in code.text.to_upper():
			if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
				clean += ch
		if clean != code.text:
			var caret := code.caret_column
			code.text = clean
			code.caret_column = mini(caret, clean.length())
		go.disabled = clean.length() < 5
		watch.disabled = clean.length() < 5
	sync.call()
	code.text_changed.connect(sync)
	var submit := func(_t := ""):
		if code.text.length() < 5 or go.disabled:
			return
		go.disabled = true
		go.text = "JOINING…"
		err.visible = false
		var e: String = await Room.join(code.text)
		if not is_instance_valid(m):
			return
		if e:
			err.text = e
			err.visible = true
			go.disabled = false
			go.text = "JOIN"
		else:
			m.close()
	go.pressed.connect(submit)
	code.text_submitted.connect(submit)
	watch.pressed.connect(func():
		var c := code.text
		m.close()
		Nav.go("watch", {"code": c}))
	m.body.add_child(UI.hbox(10, [cancel, UI.spacer(), watch, go]))
	Nav.show_modal(m)
	code.grab_focus.call_deferred()
