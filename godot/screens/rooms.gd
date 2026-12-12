extends Control
## The open rooms browser (the web's <Rooms>): public games to join, refreshed every 5 seconds,
## plus Quick match.

const PackUI := preload("res://ui/pack_ui.gd")

static var _last: Variant = null  ## the last list fetched, shown at once next time (the web's cachedRooms)

var _count_holder: Control
var _body: VBoxContainer
var _busy := false
var _shown_sig := ""


func _ready() -> void:
	_count_holder = UI.margin(Control.new(), 0, 0, 0, 0)
	_count_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col := PackUI.page(self, PackUI.header("Online", "Open rooms", [_count_holder]))

	var row := UI.hbox(10)
	row.add_child(UI.label("Public games you can join.", 14, 650, UI.MUTED_2))
	row.add_child(UI.spacer())
	var refresh := UI.icon_button("refresh", "Refresh")
	refresh.pressed.connect(_load)
	row.add_child(refresh)
	var quick := PackUI.button("Quick match", "primary", "md", "bolt")
	quick.pressed.connect(func(): _enter(Room.quick_match))
	row.add_child(quick)
	col.add_child(UI.margin(row, 28, 0, 28, 16))

	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = UI.vbox(0)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(UI.margin(_body, 28, 3, 28, 32))
	sc.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(sc)

	_show(_last)
	_load()
	var t := Timer.new()
	t.wait_time = 5.0
	t.autostart = true
	t.timeout.connect(_load)
	add_child(t)


func _load() -> void:
	var r := await Api.get_json("/rooms")
	if not is_inside_tree():
		return
	if r.ok and r.data is Array:
		_last = r.data
		_show(r.data)
	else:
		_show([])
		UI.toast_main(self, r.error if r.error else "Couldn't load the rooms.", true)


func _show(rooms: Variant) -> void:
	# a refresh with nothing new leaves the tiles alone (no flicker every 5 seconds)
	var sig := JSON.stringify(rooms)
	if sig == _shown_sig:
		return
	_shown_sig = sig
	for c in _count_holder.get_children():
		c.queue_free()
	if rooms != null:
		_count_holder.add_child(UI.margin(PackUI.live_tag("%d open" % rooms.size()), 0, 0, 0, 0))
	for c in _body.get_children():
		c.queue_free()
	if rooms == null:
		_body.add_child(PackUI.loading())
		return
	if rooms.is_empty():
		_body.add_child(PackUI.empty("users", "No open rooms", "Try Quick match to start one."))
		return
	var grid := PackUI.AutoGrid.new(320, 18)
	grid.add_theme_constant_override("v_separation", 15)
	for r in rooms:
		grid.add_child(_tile(r))
	_body.add_child(grid)


## One room (.tile.room-tile): host, code, status, packs, seats and Join.
func _tile(r: Dictionary) -> Control:
	var players := int(r.get("playerCount", 0))
	var seats := int(r.get("maxPlayers", 0))
	var full := players >= seats
	var col := UI.vbox(12)
	var top := UI.hbox(10)
	var names := UI.vbox(3)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UI.heading("%s's room" % str(r.get("hostName", "Someone")), 21, UI.INK, 80)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size.x = 60
	names.add_child(title)
	var code := UI.eyebrow(str(r.get("code", "")))
	code.add_theme_font_override("font", UI.font(800, 100, 3))
	names.add_child(code)
	top.add_child(names)
	if r.get("mode") == "temperature":
		top.add_child(_top(PackUI.tag("Room Temperature", "teal")))
	if r.get("nsfw"):
		top.add_child(_top(PackUI.tag("18+", "nsfw")))
	top.add_child(_top(PackUI.tag("In lobby", "mustard") if r.get("status") == "lobby" else PackUI.tag("Playing", "accent")))
	col.add_child(top)
	var packs := UI.label(" · ".join(PackedStringArray(r.get("packNames", []))), 13, 650, UI.MUTED)
	packs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	packs.custom_minimum_size.y = 18
	col.add_child(packs)
	var bottom := UI.hbox(10)
	var pips := UI.hbox(4)
	for i in seats:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(14, 18)
		pip.add_theme_stylebox_override("panel", UI.box(UI.INK if i < players else Color(0, 0, 0, 0), 3, 2, UI.INK))
		pips.add_child(pip)
	pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(pips)
	bottom.add_child(UI.label("%d/%d" % [players, seats], 14, 850, UI.INK))
	bottom.add_child(UI.spacer())
	var join := UI.hbox(4)
	var jl := UI.label("FULL" if full else "JOIN", 13, 850, UI.INK)
	jl.add_theme_font_override("font", UI.font(850, 100, 1))
	join.add_child(jl)
	if not full:
		var ch := TextureRect.new()
		ch.texture = UI.icon("chevron")
		ch.modulate = UI.INK
		ch.custom_minimum_size = Vector2(16, 16)
		ch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ch.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		join.add_child(ch)
	bottom.add_child(join)
	col.add_child(bottom)
	var room_code := str(r.get("code", ""))
	var t := PackUI.tile(col, Callable() if full else func(): _enter(func() -> String: return await Room.join(room_code)))
	if full:
		t.modulate.a = 0.6
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return t


func _top(c: Control) -> Control:
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


## Joins (or quick-matches); the lobby takes over once we're in.
func _enter(job: Callable) -> void:
	if _busy:
		return
	_busy = true
	var err: String = await job.call()
	if err:
		UI.toast_main(self, err, true)
		if is_inside_tree():
			_busy = false
