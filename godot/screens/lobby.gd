extends Control
## The room before a game: who's here, the rules, the packs, and the start button. Only the host can change things; everyone else sees them locked.

const MIN_PLAYERS := 3

var _players: GridContainer
var _players_title: Label
var _add_bot: Button
var _start_slot: Control
var _rules: VBoxContainer
var _host_only: Control
var _steppers := {}  # setting key -> Stepper
var _switches := {}  # setting key -> Switch
var _nsfw_row: Control
var _visibility_row: Control
var _visibility: Seg
var _conn: ConnDot  ## the connection, as a dot
var _audience_count: Label
var _picker: Control
var _shown := ""  # what the players grid shows, so it only rebuilds on change
var _room_eyebrow: Label
var _temp_rules: Control  ## Room Temperature's four steps, over its settings
var _classic_rows: Array = []  ## settings Room Temperature doesn't use
var _chaos: Seg


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UI.vbox(6)
	var root := UI.margin(col, 28, 18, 28, 28)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	col.add_child(_top_bar())

	var grid := UI.hbox(22)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(UI.margin(grid, 0, 6, 0, 0))
	grid.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var players := _players_panel()
	players.size_flags_stretch_ratio = 1.15
	grid.add_child(players)
	var side := _side_column()
	grid.add_child(side)

	Room.updated.connect(_refresh)
	Room.failed.connect(func(msg): UI.toast_main(self, msg, true))
	_refresh()
	_deal_in([players, _rules.get_parent(), _picker])


func _top_bar() -> Control:
	var bar := UI.hbox(14)
	var back := UI.icon_button("back", "Leave")
	back.set_meta("sfx", "back")
	back.pressed.connect(Room.leave)
	bar.add_child(back)
	var title := UI.vbox(0)
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	title.add_child(UI.eyebrow("Public room" if Room.is_public else "Private room", UI.BRASS))
	title.add_child(UI.title("Lobby", 30, UI.CARD))
	bar.add_child(title)

	# the room code: a big button that copies it, with a "Copy" tag at its right end
	var code := Button.new()
	code.text = Room.code
	code.tooltip_text = "Copy room code"
	code.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	code.add_theme_font_override("font", UI.font(860, 72, 5))
	code.add_theme_font_size_override("font_size", 30)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		code.add_theme_color_override(st, UI.INK)
	var styles := {"normal": UI.box(UI.CARD, 12, 2, UI.BRASS_LO, 4), "hover": UI.box(UI.CARD.lightened(0.04), 12, 2, UI.BRASS_LO, 6, -2), "pressed": UI.box(UI.CARD.darkened(0.05), 12, 2, UI.BRASS_LO, 1, 3)}
	var shifts := {"normal": 0, "hover": -2, "pressed": 3}
	for st in styles:
		var sb: StyleBoxFlat = styles[st]
		sb.content_margin_left = 16
		sb.content_margin_right = 76
		sb.content_margin_top = 5 + shifts[st]
		sb.content_margin_bottom = 5 - shifts[st]
		code.add_theme_stylebox_override(st, sb)
	code.add_theme_stylebox_override("focus", UI._focus_ring())
	var copy_tag := _icon_tag("copy", "Copy", UI.INK, UI.PAPER)
	copy_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	code.add_child(copy_tag)
	# pinned 10px in from the right edge, vertically centred
	var tw := copy_tag.get_combined_minimum_size()
	copy_tag.anchor_left = 1
	copy_tag.anchor_right = 1
	copy_tag.anchor_top = 0.5
	copy_tag.anchor_bottom = 0.5
	copy_tag.offset_left = -10 - tw.x
	copy_tag.offset_right = -10
	copy_tag.offset_top = -tw.y / 2
	copy_tag.offset_bottom = tw.y / 2
	UI.ride_face(code, copy_tag)
	code.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	code.pressed.connect(func():
		DisplayServer.clipboard_set(Room.code)
		UI.toast_main(self, "Room code %s copied" % Room.code))
	bar.add_child(UI.margin(code, 4, 0, 0, 0))

	_conn = ConnDot.new()
	bar.add_child(_conn)

	var invite := UI.button("Invite link", "card", "sm", "send")
	invite.tooltip_text = "A link that opens the game in a browser and joins this room. Works for friends without the app."
	invite.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	invite.pressed.connect(func():
		DisplayServer.clipboard_set(Api.WEB_URL + "?join=" + Room.code.uri_encode())
		UI.toast_main(self, "Invite link copied. Paste it anywhere: it opens the game and joins this room."))
	bar.add_child(invite)
	var audience := UI.button("Audience link", "card", "sm", "eye")
	audience.tooltip_text = "Anyone with this link can watch from their phone and vote for their favourite answers. They can also type the room code at play.wildmouth.games"
	audience.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	audience.pressed.connect(func():
		DisplayServer.clipboard_set(Api.PHONE_URL + Room.code.uri_encode())
		UI.toast_main(self, "Audience link copied. Anyone with it can watch and vote from their phone."))
	bar.add_child(audience)
	# the chat sits in the bar (its panel opens below), clear of the cards underneath
	var chat := ChatDock.new()
	chat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(chat)
	_audience_count = UI.label("", 11, 850, UI.CARD)
	bar.add_child(UI.spacer())
	bar.add_child(TopRight.new())
	return bar


func _connection_tag() -> void:
	_conn.state = Room.connection


func _players_panel() -> Control:
	var p := UI.paper(24)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UI.vbox(16)
	p.add_child(col)
	var head := UI.hbox(10)
	var titles := UI.vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_eyebrow = UI.eyebrow("Room")
	titles.add_child(_room_eyebrow)
	_players_title = UI.label("", 22, 850, UI.MUTED, 80)
	titles.add_child(UI.hbox(8, [UI.label("PLAYERS", 22, 850, UI.INK, 80), _players_title]))
	head.add_child(titles)
	_add_bot = UI.button("Add bot", "card", "sm", "bot")
	_add_bot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add_bot.pressed.connect(Room.add_bot)
	head.add_child(_add_bot)
	col.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_players = GridContainer.new()
	_players.add_theme_constant_override("h_separation", 12)
	_players.add_theme_constant_override("v_separation", 12)
	_players.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(UI.margin(_players, 2, 4, 2, 8))
	scroll.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.resized.connect(_fit_columns.bind(scroll))
	col.add_child(scroll)
	_start_slot = UI.vbox(0)
	col.add_child(_start_slot)
	return p


## Auto-fill columns, at least 150px wide.
func _fit_columns(scroll: Control) -> void:
	_players.columns = maxi(1, int((scroll.size.x - 4 + 12) / (150 + 12)))


func _refresh_players(v: Dictionary, host: bool) -> void:
	var players: Array = v.get("players", [])
	var s: Dictionary = v.get("settings", {})
	var max_players := int(s.get("maxPlayers", 8))
	_players_title.text = "%d/%d" % [players.size(), max_players]
	_add_bot.visible = host and players.size() < max_players
	var seats := maxi(MIN_PLAYERS, mini(max_players, players.size() + 1))
	var key := JSON.stringify([players, host, seats, v.get("hostId"), _temperature()])
	if key == _shown:
		return
	_shown = key
	for c in _players.get_children():
		c.queue_free()
	for p in players:
		_players.add_child(_seat(p, host, str(v.get("hostId", ""))))
	for i in maxi(0, seats - players.size()):
		_players.add_child(_empty_seat(host))

	for c in _start_slot.get_children():
		c.queue_free()
	if host:
		var need := MIN_PLAYERS - players.size()
		var text := "Start game" if need <= 0 else "Need %d more player%s" % [need, "s" if need > 1 else ""]
		if _temperature() and need > 0:
			# Room Temperature: bots take the empty seats when the game starts
			text = "Start with %d bot%s" % [need, "s" if need > 1 else ""]
		var start := UI.button(text, "primary", "xl", "play" if need <= 0 or _temperature() else "")
		start.set_meta("sfx", "none")
		start.disabled = need > 0 and not _temperature()
		start.pressed.connect(func():
			Sfx.play("deal")
			Room.start())
		_start_slot.add_child(start)
	else:
		var wait := PanelContainer.new()
		wait.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 14, 2, Color(UI.EDGE, 0.2)), 16, 14))
		var row := UI.hbox(12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(_thinking())
		row.add_child(UI.label("Waiting for the host to start", 15, 800, UI.INK))
		wait.add_child(row)
		_start_slot.add_child(wait)


func _seat(p: Dictionary, host: bool, host_id: String) -> Control:
	var me := str(p.get("id")) == Auth.my_id()
	var tile := PanelContainer.new()
	var sel := me
	tile.add_theme_stylebox_override("panel", UI.pad(UI.box(Color("#fff3da") if sel else UI.CARD, 14, 2, UI.BRASS_LO if sel else Color(UI.EDGE, 0.2), 4 if sel else 0), 12, 0))
	tile.custom_minimum_size = Vector2(150, 154)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.modulate.a = 1.0 if p.get("connected", true) else 0.5
	var col := UI.vbox(10)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(UI.margin(UI.avatar(p, 64), 0, 20, 0, 0))
	var name := UI.label(str(p.get("name", "")), 15, 850, UI.INK)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.clip_text = true
	col.add_child(name)
	var tags := UI.hbox(5)
	tags.alignment = BoxContainer.ALIGNMENT_CENTER
	tags.custom_minimum_size.y = 20
	var is_bot: bool = p.get("isBot", false)
	var connected: bool = p.get("connected", true)
	if me:
		tags.add_child(UI.tag("You"))
	if str(p.get("id")) == host_id:
		tags.add_child(_icon_tag("crown", "Host", UI.MUSTARD, UI.INK))
	if is_bot:
		tags.add_child(_outline_tag("Bot"))
	if not connected:
		tags.add_child(_outline_tag("Away"))
	if not is_bot and str(p.get("id")) != host_id and not me and connected:
		tags.add_child(_outline_tag("Ready"))
	col.add_child(UI.margin(tags, 0, 0, 0, 14))
	tile.add_child(col)
	if host and not me:
		var x := UI.icon_button("close", "Remove bot" if is_bot else "Kick", true, 30)
		x.add_theme_stylebox_override("normal", UI.pad(UI.box(Color(0, 0, 0, 0), 8, 2, Color(UI.EDGE, 0.22)), 8, 8))
		x.pressed.connect(Room.kick.bind(str(p.get("id"))))
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(holder)
		holder.add_child(x)
		holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		x.anchor_left = 1
		x.anchor_right = 1
		x.offset_left = -36
		x.offset_right = -6
		x.offset_top = 6
		x.offset_bottom = 36
	return tile


## An empty seat: a dashed outline. The host can click it to add a bot.
func _empty_seat(host: bool) -> Control:
	var b := DashedTile.new()
	b.custom_minimum_size = Vector2(150, 154)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.disabled = not host
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if host else Control.CURSOR_ARROW
	if host:
		b.pressed.connect(Room.add_bot)
	return b


func _thinking() -> Control:
	var dots := Thinking.new()
	dots.color = UI.ACCENT
	return dots


func _side_column() -> Control:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UI.vbox(22)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)

	var rules := UI.paper(24)
	rules.add_theme_stylebox_override("panel", UI.pad(UI.paper_box(20), 24, 20))
	(rules.get_theme_stylebox("panel") as StyleBoxFlat).content_margin_bottom = 14
	_rules = UI.vbox(0)
	rules.add_child(_rules)
	col.add_child(rules)
	var head := UI.hbox(10)
	var titles := UI.vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UI.eyebrow("Rules"))
	titles.add_child(UI.label("SETTINGS", 22, 850, UI.INK, 80))
	head.add_child(titles)
	_host_only = _icon_tag("lock", "Host only", Color(0, 0, 0, 0), UI.INK, true)
	_host_only.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_host_only)
	_rules.add_child(UI.margin(head, 0, 0, 0, 4))
	_temp_rules = _temperature_steps()
	_rules.add_child(_temp_rules)

	var secs := func(v: int) -> String: return "%ds" % v if v else "Off"
	_add_stepper("pointsToWin", "Points to win", "", 1, 20, 1)
	_add_stepper("handSize", "Cards in hand", "", 5, 12, 1)
	_classic_rows = [
		_add_stepper("submitSeconds", "Time to play", "Off means no time limit", 0, 180, 15, secs),
		_add_switch("choosePrompt", "Judge picks the prompt", "The judge chooses one of three prompt cards each round", true),
		_add_switch("smartBots", "Smarter bots", "Bots ask an AI which cards are funniest, and chat. Off: they play at random", true),
		_add_stepper("judgeSeconds", "Time to judge", "", 0, 180, 15, secs),
	]
	_chaos = Seg.new([["off", "Off"], ["some", "Some"], ["lots", "Lots"]], "off")
	# "off" clears it on the server (a missing key wouldn't survive the JSON)
	_chaos.changed.connect(func(v: String): Room.set_settings({"chaos": v}))
	_classic_rows.append(_row("Chaos", "Perks to draft and table events. Some: an event every few rounds. Lots: more events, and more ways to earn perks", _chaos))
	_add_stepper("maxPlayers", "Seats", "", 3, 12, 1)
	_nsfw_row = _add_switch("allowNsfw", "18+ packs", "Public rooms leave 18+ packs out unless this is on", false)
	_visibility = Seg.new([["private", "Private"], ["public", "Public"]], "public" if Room.is_public else "private")
	_visibility.changed.connect(func(v: String):
		Room.is_public = v == "public"
		Room.set_settings({"isPublic": v == "public"}))
	_visibility_row = _row("Visibility", "", _visibility)
	var music_line := ColorRect.new()
	music_line.color = Color(UI.INK, 0.1)
	music_line.custom_minimum_size.y = 2
	_rules.add_child(UI.margin(music_line, 0, 2, 0, 2))
	_rules.add_child(RoomMusicSetting.new())

	# the Packs paper: totals, custom cards + Write a card, the room's/your/public packs
	_picker = PackPicker.new()
	_picker.write_card.connect(_write_card)
	col.add_child(_picker)
	return sc


func _row(title: String, hint: String, control: Control) -> Control:
	var wrap := UI.vbox(0)
	var line := ColorRect.new()
	line.color = Color(UI.INK, 0.1)
	line.custom_minimum_size.y = 2
	wrap.add_child(UI.margin(line, 0, 2, 0, 2))
	wrap.add_child(UI.margin(UI.setting_row(title, hint, control), 0, 5, 0, 5))  # tighter rows
	_rules.add_child(wrap)
	return wrap


func _add_stepper(key: String, title: String, hint: String, lo: int, hi: int, step: int, fmt := Callable()) -> Control:
	var s := Stepper.new(lo, lo, hi, step, fmt)
	s.changed.connect(func(v: int): Room.set_settings({key: v}))
	_steppers[key] = s
	var row := _row(title, hint, s)
	if _steppers.size() == 1:
		row.get_child(0).visible = false  # no divider above the first row
	return row


func _add_switch(key: String, title: String, hint: String, default_on: bool) -> Control:
	var sw := Switch.new(default_on)
	sw.set_meta("default", default_on)
	sw.changed.connect(func(v: bool): Room.set_settings({key: v}))
	_switches[key] = sw
	return _row(title, hint, sw)


func _refresh() -> void:
	var v := Room.view
	if v.is_empty():
		return
	var host := Room.is_host()
	var s: Dictionary = v.get("settings", {})
	_refresh_players(v, host)
	_connection_tag()
	_host_only.visible = not host
	for key in _steppers:
		var st: Stepper = _steppers[key]
		if s.has(key) and int(s[key]) != st.value:
			st.set_value(int(s[key]))
		st.set_enabled(host)
	for key in _switches:
		var sw: Switch = _switches[key]
		var want: bool = s.get(key, sw.get_meta("default")) if s.get(key) != null else sw.get_meta("default")
		if sw.on != want:
			sw.set_block_signals(true)
			sw.on = want
			sw.set_block_signals(false)
		sw.disabled = not host
		sw.modulate.a = 1.0 if host else 0.5
	_nsfw_row.visible = Room.is_public
	var temp := _temperature()
	_room_eyebrow.text = "ROOM TEMPERATURE" if temp else "ROOM"
	_temp_rules.visible = temp
	for row in _classic_rows:
		row.visible = not temp
	var level := str(s.get("chaos", "off"))
	_chaos.select(level if level in ["some", "lots"] else "off")
	for b in _chaos.find_children("*", "Button", true, false):
		(b as Button).disabled = not host
	_chaos.modulate.a = 1.0 if host else 0.5
	_visibility_row.visible = host
	_visibility.select("public" if Room.is_public else "private")


func _temperature() -> bool:
	return str(Room.view.get("settings", {}).get("mode", "")) == "temperature"


## How a Room Temperature round goes.
func _temperature_steps() -> Control:
	var col := UI.vbox(8)
	var steps := [
		["Pitch.", "The spotlight puts a prompt with a card from their hand."],
		["Predict.", "Everyone secretly guesses how the room will take it: laugh, groan, gasp or silence."],
		["React.", "Eight seconds to tap your honest reaction."],
		["Read.", "Up to 3 points for matching the room, double for the spotlight. Read everyone right for a Card Point."],
	]
	for i in steps.size():
		var row := UI.hbox(10)
		var n := UI.label(str(i + 1), 13, 850, UI.CARD)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var dot := PanelContainer.new()
		dot.add_theme_stylebox_override("panel", UI.box(UI.ACCENT, 11))
		dot.custom_minimum_size = Vector2(22, 22)
		dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		dot.add_child(n)
		row.add_child(dot)
		var text := UI.vbox(0)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_child(UI.label(steps[i][0], 14, 850, UI.INK))
		var body := UI.label(steps[i][1], 13, 500, UI.MUTED)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(body)
		row.add_child(text)
		col.add_child(row)
	return UI.margin(col, 0, 6, 0, 12)


func _outline_tag(text: String) -> Control:
	return UI.tag(text, Color(0, 0, 0, 0), UI.INK, UI.INK)


func _icon_tag(icon_name: String, text: String, bg: Color, fg: Color, outline := false) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(bg, 6, 2 if outline else 0, fg), 7, 2))
	var row := UI.hbox(4)
	var ic := TextureRect.new()
	ic.texture = UI.icon(icon_name)
	ic.custom_minimum_size = Vector2(11, 11)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.modulate = fg
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", UI.font(850, 100, 1))
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", fg)
	row.add_child(l)
	p.add_child(row)
	return p


func _ignore_mouse(n: Node) -> void:
	if n is Control:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore_mouse(c)


func _deal_in(panels: Array) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var i := 0
	for p in panels:
		p.modulate.a = 0
		var tw := create_tween()
		tw.tween_interval(0.05 * i)
		tw.tween_property(p, "modulate:a", 1.0, 0.3)
		i += 1


## An empty seat tile: dashed rounded outline, dashed circle with a person icon, "Empty seat".
class DashedTile:
	extends Button

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_ALL
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		add_theme_stylebox_override("focus", UI._focus_ring())

	func _draw() -> void:
		var edge := Color(UI.INK, 0.35 if is_hovered() and not disabled else 0.14)
		_dashed_round_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), 14, edge, 2)
		var c := Vector2(size.x / 2, size.y / 2 - 14)
		_dashed_circle(c, 31, Color(UI.INK, 0.25), 2)
		var ic := UI.icon("user")
		draw_texture_rect(ic, Rect2(c - Vector2(12, 12), Vector2(24, 24)), false, UI.MUTED)
		var f := UI.font(750)
		var t := "Empty seat"
		var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(f, Vector2((size.x - w) / 2, c.y + 31 + 8 + 15), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.MUTED)

	func _notification(what: int) -> void:
		if what in [NOTIFICATION_MOUSE_ENTER, NOTIFICATION_MOUSE_EXIT]:
			queue_redraw()

	func _dashed_circle(c: Vector2, r: float, color: Color, w: float) -> void:
		var n := 28
		for i in n:
			var a0 := TAU * i / n
			draw_arc(c, r, a0, a0 + TAU / n * 0.55, 6, color, w, true)

	func _dashed_round_rect(r: Rect2, rad: float, color: Color, w: float) -> void:
		# clockwise on screen from the top-left corner: each corner sweeps a quarter turn
		var pts := PackedVector2Array()
		var corners := [r.position + Vector2(rad, rad), r.position + Vector2(r.size.x - rad, rad), r.position + r.size - Vector2(rad, rad), r.position + Vector2(rad, r.size.y - rad)]
		var starts := [PI, PI * 1.5, 0.0, PI / 2]
		for i in 4:
			for s in 9:
				var a: float = starts[i] + s * (PI / 2) / 8
				pts.append(corners[i] + Vector2(cos(a), sin(a)) * rad)
		pts.append(pts[0])
		var dash := 6.0
		var gap := 4.0
		var carry := 0.0
		var on := true
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var seg := a.distance_to(b)
			var t := 0.0
			while t < seg:
				var step := minf((dash if on else gap) - carry, seg - t)
				if on:
					draw_line(a.lerp(b, t / seg), a.lerp(b, (t + step) / seg), color, w, true)
				t += step
				carry += step
				if carry >= (dash if on else gap) - 0.001:
					carry = 0.0
					on = not on


## Three bouncing dots.
class Thinking:
	extends Control
	var color := UI.ACCENT
	var _t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(18, 10)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _process(d: float) -> void:
		_t += d
		queue_redraw()

	func _draw() -> void:
		for i in 3:
			var p := fmod(_t / 1.2 - i * 0.125, 1.0)
			var lift := -3.0 * maxf(0.0, sin(p * TAU)) if p < 0.5 else 0.0
			draw_circle(Vector2(2 + i * 7, size.y / 2 + lift), 2, color, true, -1, true)


## "Write a card": spend Card Points on a custom card.
func _write_card() -> void:
	Nav.show_modal(WriteCardModal.new())
