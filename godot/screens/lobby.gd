extends Control
## The room before a game: who's here, the rules, and the start button.

var _players: GridContainer
var _count: Label
var _start: Button
var _add_bot: Button
var _rules: VBoxContainer
var _steppers := {}
var _toggles := {}
var _hint: Label


func _ready() -> void:
	var root := UI.margin(VBoxContainer.new(), 28, 18, 28, 28)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var col: VBoxContainer = root.get_child(0)
	col.add_theme_constant_override("separation", 22)
	col.add_child(_top_bar())

	var panels := UI.hbox(24)
	panels.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(panels)
	panels.add_child(_players_panel())
	panels.add_child(_rules_panel())

	Room.updated.connect(_refresh)
	Room.failed.connect(func(msg): UI.toast(self, msg, true))
	_refresh()


func _top_bar() -> Control:
	var bar := UI.hbox(14)
	var back := UI.icon_button("back", "Leave room")
	back.pressed.connect(Room.leave)
	bar.add_child(back)
	var title := UI.vbox(0)
	title.add_child(UI.eyebrow("Public room" if Room.is_public else "Private room", Color(UI.PAPER, 0.6)))
	title.add_child(UI.heading("Lobby", 30))
	bar.add_child(title)
	var code := PanelContainer.new()
	code.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 12, 2, UI.INK, 4), 18, 6))
	var code_row := UI.hbox(12)
	code_row.add_child(UI.label(Room.code, 30, 850, UI.INK, 85))
	var copy := UI.button("Copy", "dark", "sm", "copy")
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(Room.code)
		UI.toast(self, "Room code copied."))
	copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	code_row.add_child(copy)
	code.add_child(code_row)
	bar.add_child(code)
	bar.add_child(UI.spacer())
	return bar


func _players_panel() -> Control:
	var p := UI.paper(24)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.1
	var col := UI.vbox(18)
	p.add_child(col)
	var head := UI.hbox(10)
	var titles := UI.vbox(0)
	titles.add_child(UI.eyebrow("Room"))
	var h := UI.hbox(6)
	h.add_child(UI.heading("Players", 22, UI.INK, 80))
	_count = UI.label("", 22, 850, UI.MUTED, 80)
	h.add_child(_count)
	titles.add_child(h)
	head.add_child(titles)
	head.add_child(UI.spacer())
	_add_bot = UI.button("Add bot", "card", "sm", "bot")
	_add_bot.pressed.connect(Room.add_bot)
	head.add_child(_add_bot)
	col.add_child(head)

	_players = GridContainer.new()
	_players.columns = 3
	_players.add_theme_constant_override("h_separation", 14)
	_players.add_theme_constant_override("v_separation", 14)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_players.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_players)
	col.add_child(scroll)

	_hint = UI.label("", 14, 650, UI.MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_hint)
	_start = UI.button("Start game", "primary", "xl", "play")
	_start.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_start.pressed.connect(Room.start)
	col.add_child(_start)
	return p


func _rules_panel() -> Control:
	var p := UI.paper(24)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UI.vbox(4)
	p.add_child(col)
	col.add_child(UI.eyebrow("Rules"))
	col.add_child(UI.heading("Settings", 22, UI.INK, 80))
	_rules = UI.vbox(0)
	col.add_child(_rules)
	_add_stepper("pointsToWin", "Points to win", "", 3, 20, 1, "")
	_add_stepper("handSize", "Cards in hand", "", 5, 12, 1, "")
	_add_stepper("submitSeconds", "Time to play", "Off means no time limit", 0, 180, 15, "s")
	_add_toggle("choosePrompt", "Judge picks the prompt", "The judge chooses one of three prompt cards each round")
	_add_toggle("smartBots", "Smarter bots", "Bots ask an AI which cards are funniest, and chat. Off: they play at random")
	_add_stepper("judgeSeconds", "Time to judge", "", 0, 120, 15, "s")
	_add_stepper("maxPlayers", "Seats", "", 3, 10, 1, "")
	return p


func _row(title: String, hint: String, control: Control) -> void:
	var row := UI.hbox(12)
	row.custom_minimum_size.y = 54
	var text := UI.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_child(UI.label(title, 16, 750, UI.INK))
	if hint:
		var l := UI.label(hint, 12, 600, UI.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(l)
	row.add_child(text)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	if _rules.get_child_count():
		var line := ColorRect.new()
		line.color = Color(UI.INK, 0.1)
		line.custom_minimum_size.y = 2
		_rules.add_child(line)
	_rules.add_child(row)


func _add_stepper(key: String, title: String, hint: String, lo: int, hi: int, step: int, unit: String) -> void:
	var box := UI.hbox(0)
	var minus := UI.icon_button("minus", "Less", true, 38)
	var value := UI.label("", 17, 850, UI.INK, 90)
	value.custom_minimum_size.x = 56
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plus := UI.icon_button("plus", "More", true, 38)
	for c in [minus, value, plus]:
		box.add_child(c)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UI.box(UI.CARD, 10, 2, UI.INK))
	frame.add_child(box)
	_steppers[key] = {"label": value, "minus": minus, "plus": plus, "unit": unit, "lo": lo, "hi": hi}
	var change := func(d: int):
		var cur := int(Room.view.get("settings", {}).get(key, lo))
		var next := clampi(cur + d * step, lo, hi)
		if next != cur:
			Room.set_settings({key: next})
	minus.pressed.connect(change.bind(-1))
	plus.pressed.connect(change.bind(1))
	_row(title, hint, frame)


func _add_toggle(key: String, title: String, hint: String) -> void:
	var t := CheckButton.new()
	t.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	t.toggled.connect(func(on: bool):
		if bool(Room.view.get("settings", {}).get(key, true)) != on:
			Room.set_settings({key: on}))
	_toggles[key] = t
	_row(title, hint, t)


func _refresh() -> void:
	if Room.view.is_empty():
		return
	var v := Room.view
	var settings: Dictionary = v.get("settings", {})
	var players: Array = v.get("players", [])
	var seats := int(settings.get("maxPlayers", 8))
	_count.text = "%d/%d" % [players.size(), seats]
	var host := Room.is_host()
	_add_bot.visible = host
	_add_bot.disabled = players.size() >= seats

	for c in _players.get_children():
		c.queue_free()
	for p in players:
		_players.add_child(_seat(p, host))
	for i in mini(seats - players.size(), 9 - players.size()):
		_players.add_child(_empty_seat())

	var enough := players.size() >= 3
	_start.visible = host
	_start.disabled = not enough
	_hint.text = "" if enough else "You need at least 3 players. Add a bot or invite friends."
	if not host:
		_hint.text = "Waiting for the host to start the game…"

	for key in _steppers:
		var s: Dictionary = _steppers[key]
		var val := int(settings.get(key, s.lo))
		s.label.text = ("Off" if val == 0 and s.unit == "s" else "%d%s" % [val, s.unit])
		s.minus.disabled = not host or val <= s.lo
		s.plus.disabled = not host or val >= s.hi
	for key in _toggles:
		var t: CheckButton = _toggles[key]
		t.set_pressed_no_signal(bool(settings.get(key, true)))
		t.disabled = not host


func _seat(p: Dictionary, host: bool) -> Control:
	var me: bool = p.id == Auth.my_id()
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(170, 150)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := UI.box(Color("#fff3d6") if me else UI.CARD, 14, 2, UI.INK if me else Color(UI.INK, 0.15), 4 if me else 0)
	card.add_theme_stylebox_override("panel", UI.pad(style, 10, 14))
	var col := UI.vbox(8)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var av := UI.avatar(p, 64)
	av.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(av)
	var name := UI.label(str(p.name), 16, 800, UI.INK)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.custom_minimum_size.x = 140
	col.add_child(name)
	var tags := UI.hbox(6)
	tags.alignment = BoxContainer.ALIGNMENT_CENTER
	if me:
		tags.add_child(UI.tag("You"))
	if p.id == Room.view.get("hostId"):
		tags.add_child(UI.tag("Host", UI.MUSTARD, UI.INK))
	if p.get("isBot", false):
		tags.add_child(UI.tag("Bot", UI.CARD, UI.INK, UI.INK))
	col.add_child(tags)
	if host and not me:
		var wrap := Control.new()
		var kick := UI.icon_button("close", "Remove", true, 30)
		kick.position = Vector2(0, 0)
		kick.pressed.connect(Room.kick.bind(str(p.id)))
		var holder := UI.hbox(0, [UI.spacer(), kick])
		var outer := UI.vbox(0, [holder, col])
		outer.add_theme_constant_override("separation", -24)
		card.add_child(outer)
		wrap.queue_free()
	else:
		card.add_child(col)
	return card


func _empty_seat() -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(170, 150)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var s := UI.box(Color(0, 0, 0, 0), 14, 2, Color(UI.INK, 0.15))
	card.add_theme_stylebox_override("panel", s)
	var l := UI.label("Empty seat", 15, 750, UI.MUTED_2)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	card.add_child(l)
	return card
