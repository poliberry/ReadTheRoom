class_name ExtrasButton
extends DockPop
## The web's <ExtrasButton> (src/ui/TableExtras.tsx): spend Card Points during a round. A new
## hand, a second answer, a blank card you write yourself, and effects the whole table sees or
## hears (the game's EffectsLayer plays those from view.effects). Hidden on older servers.

const PURCHASES := {"swap": 3, "double": 6, "blank": 4}  # shared/types.ts
const EXTRAS := [
	{"item": "swap", "name": "New hand", "desc": "Throw your hand away and draw a fresh one", "icon": "swap"},
	{"item": "double", "name": "Second answer", "desc": "Play two answers this round; the judge picks from both", "icon": "cards"},
	{"item": "blank", "name": "Blank card", "desc": "Write a one-off answer straight into your hand", "icon": "edit"},
]
const EFFECTS := [  # shared/types.ts EFFECTS, in order
	["airhorn", "sound", "Air horn", "📯", 2], ["drumroll", "sound", "Drum roll", "🥁", 2],
	["rimshot", "sound", "Ba-dum-tss", "😏", 1], ["trombone", "sound", "Sad trombone", "🎺", 2],
	["applause", "sound", "Applause", "👏", 1], ["crickets", "sound", "Crickets", "🦗", 1],
	["confetti", "visual", "Confetti", "🎉", 2], ["fireworks", "visual", "Fireworks", "🎆", 3],
	["hearts", "visual", "Heart rain", "💖", 2], ["money", "visual", "Make it rain", "💸", 2],
	["tomatoes", "visual", "Tomato toss", "🍅", 2],
]

var _busy := false
var _cooling := false
var _blank_open := false
var _blank_text := ""
var _shown := ""  ## what the open pop-out shows, so it only rebuilds on change
var _panel: PanelContainer


func _init(where := "hud") -> void:
	super("sparkle", "Extras (Card Points)", where)


func _ready() -> void:
	Room.updated.connect(_refresh)
	_refresh()


func _refresh() -> void:
	visible = Room.view.get("doubles") is Array  # older servers
	if not visible and is_open:
		set_open(false)
	if is_open and _sig() != _shown:
		_rebuild()


func _opened(now_open: bool) -> void:
	if not now_open:
		_blank_open = false
		_blank_text = ""


## Your spendable Card Points in this game.
static func points() -> int:
	return int(Room.me().get("cardPoints", 0))


## Why an extra can't be bought right now ("" if it can). Mirrors the web's blocked().
static func blocked(item: String) -> String:
	var v := Room.view
	var me := Room.me()
	var me_id := Auth.my_id()
	if me.is_empty():
		return "You're not playing"
	if me.get("waiting", false):
		return "You're dealt in next round"
	var phase := Room.phase()
	if phase != "choosing" and phase != "submitting":
		return "During a round"
	var played := Room.submitted.size()
	if item == "swap" and played > 0:
		return "You've already played"
	if item == "double":
		if phase != "submitting":
			return "Once the prompt is down"
		if v.get("czarId") == me_id:
			return "The judge doesn't play"
		if (v.get("doubles", []) as Array).has(me_id):
			return "Already bought"
		var prompt = v.get("prompt")
		var pick: int = int(prompt.get("pick", 1)) if prompt is Dictionary else 1
		if Room.hand.size() - (0 if played else pick) < pick:
			return "Not enough cards"
	return ""


func _sig() -> String:
	var s := "%d|%s|%s|%s|%s" % [points(), _busy, _cooling, _blank_open, Room.phase()]
	for x in EXTRAS:
		s += "|" + blocked(x.item)
	return s


func _build_pop() -> Control:
	# .extras-pop.paper: 330px wide, padding 12, scrolls when taller than the window
	_panel = DockPop.paper_panel(12, minf(330, get_viewport_rect().size.x - 100))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(sc)
	_rebuild()
	return _panel


func _rebuild() -> void:
	# (closed: the panel is gone; it's rebuilt when it opens)
	if not is_instance_valid(_panel) or _panel.is_queued_for_deletion():
		return
	_shown = _sig()
	var sc: ScrollContainer = _panel.get_child(0)
	for c in sc.get_children():
		c.queue_free()
	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	var pts := points()

	var head := UI.hbox(8)
	var title := UI.eyebrow("Extras")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	head.add_child(_tag("%d pts" % pts, UI.MUSTARD, UI.INK))
	col.add_child(UI.margin(head, 0, 0, 0, 8))

	var list := UI.vbox(8)
	col.add_child(list)
	for x in EXTRAS:
		var why := blocked(x.item)
		var cost: int = PURCHASES[x.item]
		var poor := pts < cost
		var item := UI.vbox(0)
		item.add_child(_extra_tile(x, why if why != "" else ("Needs %d Card Points" % cost if poor else x.desc), cost, why != "" or poor or _busy))
		if x.item == "blank" and _blank_open:
			item.add_child(_blank_form())
		list.add_child(item)

	if Room.view.get("effects") is Array:
		var fx_head := UI.eyebrow("Effects for the whole table")
		col.add_child(UI.margin(fx_head, 0, 12, 0, 6))
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		col.add_child(grid)
		var me := Room.me()
		var can: bool = not me.is_empty() and not me.get("isBot", false)
		for fx in EFFECTS:
			grid.add_child(_fx_button(fx, pts, can))
	# fit the window: max-height calc(100vh - 40px)
	var fit := func():
		if not is_instance_valid(col) or not is_instance_valid(sc):
			return
		sc.custom_minimum_size.y = minf(col.get_combined_minimum_size().y, get_viewport_rect().size.y - 40 - 24)
		_panel.reset_size()
	fit.call()
	# (text settles its size once it's in the tree)
	col.minimum_size_changed.connect(fit)


## .tile.flat.click.extra-btn: icon, name and why/what, cost.
func _extra_tile(x: Dictionary, small: String, cost: int, off: bool) -> Button:
	var b := Button.new()
	b.disabled = off
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not off else Control.CURSOR_ARROW
	var flat := UI.pad(UI.box(UI.CARD, 14, 2, Color(UI.INK, 0.14)), 10, 9)
	var lifted := UI.pad(UI.box(UI.CARD, 14, 2, UI.INK, 4, -2), 10, 9)
	b.add_theme_stylebox_override("normal", flat)
	b.add_theme_stylebox_override("disabled", flat)
	b.add_theme_stylebox_override("hover", lifted)
	b.add_theme_stylebox_override("pressed", lifted)
	b.add_theme_stylebox_override("hover_pressed", lifted)
	b.add_theme_stylebox_override("focus", UI._focus_ring())
	var row := UI.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := TextureRect.new()
	ic.texture = UI.icon(x.icon)
	ic.modulate = UI.INK
	ic.custom_minimum_size = Vector2(20, 20)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var text := UI.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UI.label(x.name, 14, 800, UI.INK))
	var s := UI.label(small, 12, 650, UI.MUTED)  # 11.5px on the web
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s.add_theme_constant_override("line_spacing", 0)
	# wrap at the width beside the icon and the cost tag, so the tile knows its height up front
	s.custom_minimum_size.x = minf(330, get_viewport_rect().size.x - 100) - 24 - 20 - 20 - 20 - 26
	text.add_child(s)
	row.add_child(text)
	row.add_child(_tag(str(cost), UI.INK, UI.CARD))
	b.add_child(row)
	b.modulate.a = 0.5 if off else 1.0
	var place := func():
		var face := 0.0
		if not b.disabled and b.get_draw_mode() in [BaseButton.DRAW_HOVER, BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]:
			face = -2.0
		row.position = Vector2(10, 9 + face)
		row.size = Vector2(b.size.x - 20, b.size.y - 18)
	b.resized.connect(place)
	b.draw.connect(place)
	b.custom_minimum_size.y = row.get_combined_minimum_size().y + 18
	b.pressed.connect(func():
		if x.item == "blank":
			_blank_open = not _blank_open
			_rebuild()
		else:
			_buy(x.item))
	return b


## The blank card's text box and "Add" button (.chat-input).
func _blank_form() -> Control:
	var row := UI.hbox(6)
	var input := DockPop.small_input("Your answer card…", 140, _blank_text)
	row.add_child(input)
	var add := UI.button("Add", "dark", "sm")
	add.disabled = _blank_text.strip_edges().length() < 2 or _busy
	row.add_child(add)
	input.text_changed.connect(func(t: String):
		# no blanks on an answer card
		if t.contains("_"):
			var col := input.caret_column
			input.text = t.replace("_", "")
			input.caret_column = col - (t.length() - input.text.length())
		_blank_text = input.text
		add.disabled = _blank_text.strip_edges().length() < 2 or _busy)
	var submit := func():
		var t := _blank_text.strip_edges()
		if t.length() < 2 or NopeOverlay.nope(self, t):
			return
		_buy("blank", t)
	input.text_submitted.connect(func(_t): submit.call())
	add.pressed.connect(submit)
	input.grab_focus.call_deferred()
	return UI.margin(row, 0, 6, 0, 0)


## .fx-btn: emoji, name, cost in the corner.
func _fx_button(fx: Array, pts: int, can: bool) -> Button:
	var cost: int = fx[4]
	var poor := pts < cost
	var b := Button.new()
	b.set_meta("sfx", "none")
	b.disabled = poor or _busy or not can or _cooling
	b.tooltip_text = ("Needs %d Card Point%s" % [cost, "" if cost == 1 else "s"]) if poor else "%s: everyone %s it" % [fx[2], "hears" if fx[1] == "sound" else "sees"]
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not b.disabled else Control.CURSOR_ARROW
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var base := UI.box(Color(UI.INK, 0.04), 12, 2, Color(UI.INK, 0.12))
	var hover := UI.box(Color(UI.INK, 0.04), 12, 2, Color(UI.INK, 0.35))
	b.add_theme_stylebox_override("normal", base)
	b.add_theme_stylebox_override("disabled", base)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("hover_pressed", hover)
	b.add_theme_stylebox_override("focus", UI._focus_ring())
	b.modulate.a = 0.45 if b.disabled else 1.0
	var col := UI.vbox(2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var em := UI.label(fx[3], 24, 500, Color.WHITE)
	em.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(em)
	var lb := UI.label(fx[2], 11, 750, UI.INK)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(lb)
	b.add_child(col)
	var tag := _tag(str(cost), UI.INK, UI.CARD, 10)
	b.add_child(tag)
	b.custom_minimum_size.y = col.get_combined_minimum_size().y + 14
	var place := func():
		var lift := -2.0 if not b.disabled and b.get_draw_mode() == BaseButton.DRAW_HOVER else 0.0
		col.position = Vector2(4, 8 + lift)
		col.size = Vector2(b.size.x - 8, b.size.y - 14)
		tag.reset_size()
		tag.position = Vector2(b.size.x - 4 - tag.size.x, 4 + lift)
	b.resized.connect(place)
	b.draw.connect(place)
	b.pressed.connect(func(): _play(fx[0]))
	return b


## .tag (.mustard / plain) with numbers.
func _tag(text: String, bg: Color, fg: Color, size := 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(bg, 6), 7 if size >= 10 else 5, 2 if size >= 10 else 1))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := UI.label(text.to_upper(), size, 850, fg)
	l.add_theme_font_override("font", UI.font(850, 100, 1))
	p.add_child(l)
	return p


func _buy(item: String, text := "") -> void:
	_busy = true
	_rebuild()
	var ok: bool = await Room.run("buy", {"item": item, "text": text})
	_busy = false
	if not is_inside_tree():
		return
	if ok:
		Sfx.play("point")
		set_open(false)
		UI.toast_main(self, "Fresh hand dealt." if item == "swap" else ("Play a second answer this round." if item == "double" else "Your card is in your hand."))
	elif is_open:
		_rebuild()


func _play(id: String) -> void:
	_busy = true
	_rebuild()
	var ok: bool = await Room.run("effect", {"effect": id})
	_busy = false
	if not is_inside_tree():
		return
	if ok:
		set_open(false)
		# one at a time: the server allows another a few seconds later
		_cooling = true
		get_tree().create_timer(4.0).timeout.connect(func(): _cooling = false)
	elif is_open:
		_rebuild()
