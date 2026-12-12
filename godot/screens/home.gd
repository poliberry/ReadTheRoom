extends Control
## The main menu (the web's Home): a bento grid with one tile for each way to play, each showing a
## look at that mode. The original game (quick match, create or join a room), play vs bots, the bot
## arena and Room Temperature. Links below go to open rooms, packs and the hall of fame.

const SHOTS := "res://ui/modes/%s.webp"
const GAP := 16
const MAX_W := 1080.0

var _menu: Control  # the grid (dimmed while something is loading)
var _busy := false
var _rejoin: Button
var _left: Control  # the original, two rows tall
var _right: VBoxContainer
var _bots_arena: HBoxContainer


func _ready() -> void:
	# the 3D table keeps moving behind the home screen, softly out of focus
	var blur := ColorRect.new()
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://ui/backdrop_blur.gdshader")
	blur.material = mat
	add_child(blur)

	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, {"left": 28, "right": 28, "top": 18, "bottom": 22}[side])
	add_child(root)

	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(layout)
	var bar := UI.hbox(10, [UI.spacer(), TopRight.new()])
	layout.add_child(bar)

	var body := UI.vbox(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(body)
	var mark := Wordmark.new(76, true)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(mark)

	var room_id := str(Auth.me.get("roomId", "")) if Auth.me.get("roomId") else ""
	if room_id != "":
		_rejoin = UI.button("Rejoin your game", "primary", "lg", "refresh")
		_rejoin.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_rejoin.pressed.connect(func(): _run(func() -> String: return await Room.rejoin(room_id)))
		body.add_child(_rejoin)

	# The grid: the original takes the left half, two rows tall; on the right, bots and the arena
	# side by side, with Room Temperature across both below them.
	var grid := UI.hbox(GAP)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu = grid
	_left = _classic_tile()
	grid.add_child(_left)
	_right = UI.vbox(GAP)
	_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bots_arena = UI.hbox(GAP)
	_bots_arena.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bots_arena.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bots_arena.add_child(_tile("bots", "Play vs bots", "You and three bots in a private room.", ["Bots only", UI.INK, UI.PAPER, ""], _play_bots))
	var arena := _tile("arena", "Bot arena", "Six bots play and roast each other. Pull up a chair.", ["Watch", UI.TEAL, UI.CARD, "eye"], _arena)
	arena.tooltip_text = "Watch a game where only bots play"
	_bots_arena.add_child(arena)
	_right.add_child(_bots_arena)
	var temp := _temperature_tile()
	temp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_child(temp)
	grid.add_child(_right)
	body.add_child(grid)
	_stagger([_left, _bots_arena.get_child(0), _bots_arena.get_child(1), temp])

	var links := UI.hbox(22)
	links.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	links.add_child(_link("Browse open rooms", func(): Nav.go("rooms")))
	links.add_child(_link("Card packs", func(): Nav.go("packs")))
	links.add_child(_link("Sound packs", func(): Nav.go("soundpacks")))
	links.add_child(_link("Hall of fame", func(): Nav.open("hall")))
	body.add_child(UI.margin(links, 4, 0, 0, 0))

	var version := UI.label("v" + str(ProjectSettings.get_setting("application/config/version")), 12, 700, Color(UI.PAPER, 0.4))
	layout.add_child(version)

	# the maker's mark, small in the bottom-right corner like on the box
	var maker := TextureRect.new()
	maker.texture = preload("res://ui/brand/wildmouth-wordmark.svg")
	maker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	maker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	maker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	maker.modulate.a = 0.9
	maker.tooltip_text = "Wildmouth"
	maker.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	maker.offset_left = -28 - 150
	maker.offset_right = -28
	maker.offset_top = -20 - 19
	maker.offset_bottom = -20
	add_child(maker)

	resized.connect(_fit)
	_fit.call_deferred()


## Sizes the grid to the window: up to 1080 wide, rows between 170 and 260 tall (the web's bento).
func _fit() -> void:
	var w := minf(MAX_W, size.x - 56)
	var col := (w - GAP * 3) / 4.0
	var row := clampf((size.y - 330) / 2.0, 170, 260)
	_left.custom_minimum_size = Vector2(col * 2 + GAP, row * 2 + GAP)
	for t in _bots_arena.get_children():
		t.custom_minimum_size = Vector2(col, row)
	_right.get_child(1).custom_minimum_size = Vector2(col * 2 + GAP, row)
	if _rejoin:
		_rejoin.custom_minimum_size.x = w


## The original game's tile: its look, what it is, and the three ways into an online room.
func _classic_tile() -> Control:
	var t := _frame("classic")
	var body := _body(["The original", UI.ACCENT, UI.CARD, ""], "Read The Room", "Play your funniest card. The judge crowns a winner. Online with friends or anyone.", 50, 15)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 10)
	actions.add_theme_constant_override("v_separation", 10)
	var quick := UI.button("Quick match", "primary", "md", "bolt")
	quick.tooltip_text = "Join a public game"
	quick.pressed.connect(_quick)
	var create := UI.button("Create room", "card", "md", "door")
	create.tooltip_text = "Play with friends"
	create.pressed.connect(_create)
	var join := UI.button("Join with code", "card", "md", "hash")
	join.tooltip_text = "Enter a room code"
	join.pressed.connect(_join)
	for b in [quick, create, join]:
		actions.add_child(b)
	body.get_child(0).add_child(UI.margin(actions, 0, 0, 8, 0))
	(body.get_theme_stylebox("panel") as StyleBox).content_margin_left = 24
	(body.get_theme_stylebox("panel") as StyleBox).content_margin_bottom = 22
	t.get_node("Face/Mask").add_child(body)
	return t


## Room Temperature's tile: its look, what it is, and its own quick match and Create room.
func _temperature_tile() -> Control:
	var t := _frame("temperature")
	var body := _body(["New mode", UI.MUSTARD, UI.INK, ""], "Room Temperature", "Predict how the room will react, then react for real. Score for reading your friends.", 30, 13)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 10)
	actions.add_theme_constant_override("v_separation", 10)
	var quick := UI.button("Quick match", "mustard", "sm", "bolt")
	quick.tooltip_text = "Join a public Room Temperature game"
	quick.pressed.connect(_quick.bind("temperature"))
	var create := UI.button("Create room", "card", "sm", "door")
	create.tooltip_text = "Play Room Temperature with friends"
	create.pressed.connect(_create.bind("temperature"))
	actions.add_child(quick)
	actions.add_child(create)
	body.get_child(0).add_child(UI.margin(actions, 0, 2, 8, 0))
	t.get_node("Face/Mask").add_child(body)
	return t


## A tile you press: the mode's look with its name and a line about it, and a chevron.
func _tile(mode: String, title: String, about: String, tag: Array, action: Callable) -> Button:
	var b := Button.new()
	b.set_meta("mode", mode)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.clip_contents = false
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	# pad focus: a mustard ring around the tile
	var ring := UI.box(Color(0, 0, 0, 0), 22, 3, UI.MUSTARD)
	ring.draw_center = false
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		ring.set_expand_margin(side, 5)
	b.add_theme_stylebox_override("focus", ring)
	var face := _frame(mode)
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(face)
	var body := _body(tag, title, about, 30, 13)
	face.get_node("Face/Mask").add_child(body)
	# top right: a chevron chip
	var corner := PanelContainer.new()
	corner.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 17, 2, UI.INK), 7, 7))
	var chev := TextureRect.new()
	chev.texture = UI.icon("chevron")
	chev.custom_minimum_size = Vector2(16, 16)
	chev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chev.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chev.modulate = UI.INK
	corner.add_child(chev)
	corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.position += Vector2(-12, 12)
	face.get_node("Face").add_child(corner)
	_mouse_through(face)
	# hover and press: the face rises onto a deeper lift, and the picture leans in a little
	b.mouse_entered.connect(_tile_state.bind(b, -3.0, 9, 1.04))
	b.mouse_exited.connect(_tile_state.bind(b, 0.0, 6, 1.0))
	b.focus_entered.connect(_tile_state.bind(b, -3.0, 9, 1.0))
	b.focus_exited.connect(_tile_state.bind(b, 0.0, 6, 1.0))
	b.button_down.connect(_tile_state.bind(b, 2.0, 2, 1.04))
	b.pressed.connect(action)
	return b


func _tile_state(b: Button, rise: float, depth: int, zoom: float) -> void:
	if not is_instance_valid(b) or not b.is_inside_tree() or b.is_queued_for_deletion():
		return
	var frame: Control = b.get_child(0)
	var face: Control = frame.get_node("Face")
	var pic: TextureRect = frame.get_node("Face/Mask/Shot")
	var tw := b.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(face, "position:y", rise, 0.18)
	tw.tween_property(frame.get_node("Lift"), "position:y", rise + depth, 0.18)
	pic.pivot_offset = pic.size / 2
	tw.tween_property(pic, "scale", Vector2(zoom, zoom), 0.4)


## A tile's frame: an ink lift under a rounded face that crops the screenshot and draws an ink edge.
## Nodes: Lift, Face/Mask/Shot, Face/Edge. Text goes in Face/Mask, corner chips in Face.
func _frame(mode: String) -> Control:
	var t := Control.new()
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lift := Panel.new()
	lift.name = "Lift"
	lift.add_theme_stylebox_override("panel", UI.box(UI.INK, 18))
	lift.set_anchors_preset(Control.PRESET_FULL_RECT)
	lift.position.y = 6
	t.add_child(lift)
	var face := Control.new()
	face.name = "Face"
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	t.add_child(face)
	var mask := Panel.new()
	mask.name = "Mask"
	mask.add_theme_stylebox_override("panel", UI.box(UI.FELT, 18))
	mask.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	mask.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.add_child(mask)
	var pic := TextureRect.new()
	pic.name = "Shot"
	pic.texture = load(SHOTS % mode)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	mask.add_child(pic)
	var edge := Panel.new()
	edge.name = "Edge"
	var line := UI.box(Color(0, 0, 0, 0), 18, 2, UI.INK)
	line.draw_center = false
	edge.add_theme_stylebox_override("panel", line)
	edge.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.add_child(edge)
	_mouse_through(t)
	return t


## A tile's words over a dark fade at its foot: a tag, the mode's name, a line or two about it.
func _body(tag: Array, title: String, about: String, title_size: int, about_size: int) -> PanelContainer:
	var p := PanelContainer.new()
	var fade := Gradient.new()
	fade.set_color(0, Color(0.047, 0.059, 0.078, 0.0))
	fade.set_color(1, Color(0.047, 0.059, 0.078, 0.94))
	fade.add_point(0.38, Color(0.047, 0.059, 0.078, 0.82))
	var tex := GradientTexture2D.new()
	tex.gradient = fade
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 4
	tex.height = 64
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 44
	sb.content_margin_bottom = 16
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var col := UI.vbox(6)
	var tags := UI.hbox(6)
	var chip := UI.tag(tag[0], tag[1], tag[2])
	if tag[3] != "":
		var ic := TextureRect.new()
		ic.texture = UI.icon(tag[3])
		ic.custom_minimum_size = Vector2(12, 12)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.modulate = tag[2]
		var l: Label = chip.get_child(0)
		chip.remove_child(l)
		chip.add_child(UI.hbox(5, [ic, l]))
	tags.add_child(chip)
	col.add_child(tags)
	var h := UI.heading(title, title_size, UI.CARD, 72)
	col.add_child(h)
	var line := UI.label(about, about_size, 500, Color(UI.PAPER, 0.78))
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.max_lines_visible = 2
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.custom_minimum_size.x = 120
	col.add_child(line)
	p.add_child(col)
	return p


## Lets clicks through everything inside a tile, so the tile's button gets them.
func _mouse_through(n: Node) -> void:
	for c in n.get_children():
		if c is Control and not (c is BaseButton):
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mouse_through(c)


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


## The tiles deal in one after another (.stagger).
func _stagger(tiles: Array) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var i := 0
	for c in tiles:
		c.modulate.a = 0
		var tw: Tween = c.create_tween()
		tw.tween_interval(0.05 * i)
		tw.tween_property(c, "modulate:a", 1.0, 0.25)
		i += 1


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


func _quick(mode := "classic") -> void:
	_run(func() -> String: return await Room.quick_match(mode))


## "Create room": the mode, private or public (the web's CreateRoomModal).
func _create(initial_mode := "classic") -> void:
	var m := Modal.new("Create room", "Online")
	var mode := Seg.new([["classic", "Classic"], ["temperature", "Room Temperature"]], initial_mode, false, true)
	m.body.add_child(mode)
	var mode_about := UI.label("", 15, 600, UI.MUTED)
	mode_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var explain_mode := func(v: String):
		mode_about.text = "Play your funniest card; the judge crowns a winner." if v == "classic" else "One player builds a line, everyone predicts how the room takes it, then reacts for real. Three or more players; bots fill the seats."
	explain_mode.call(initial_mode)
	mode.changed.connect(explain_mode)
	m.body.add_child(mode_about)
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
		var e: String = await Room.create(vis.value == "public", {"packIds": ["base"], "mode": mode.value})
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
