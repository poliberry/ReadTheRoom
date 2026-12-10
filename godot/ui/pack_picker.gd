class_name PackPicker
extends PanelContainer
## The lobby's Packs panel (the Packs paper in the web's <Lobby>, with usePackChoices and
## togglePack): which packs the room plays with, the room's custom cards, and a search.
##
## The host ticks packs on and off (Room.set_settings({"packIds": [...]})). Anyone can tap one of
## their own packs to bring it into the room, private ones too ("share"), and take it back
## ("unshare"). Everyone else sees the room's packs ticked.
##
##   var picker := PackPicker.new()
##   picker.write_card.connect(_open_write_card)   # the "Write a card" button
##   column.add_child(picker)
##
## It follows Room.updated by itself; refresh() redraws it on demand.

signal write_card  ## "Write a card" was pressed

const PackUI := preload("res://ui/pack_ui.gd")

var _packs: Array = []  ## official, public and your own (PackSummary dictionaries)
var _totals: Label
var _custom: Label
var _points: Label
var _hint: Label
var _filter: LineEdit
var _list: VBoxContainer
var _sig := ""


func _init() -> void:
	var st := UI.pad(UI.box(UI.CARD, 20, 2, UI.INK, 6), 24, 20)
	st.content_margin_bottom = 26
	add_theme_stylebox_override("panel", st)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UI.vbox(12)
	add_child(col)

	var head := UI.hbox(10)
	var titles := UI.vbox(0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UI.eyebrow("Cards"))
	titles.add_child(UI.heading("Packs", 22, UI.INK, 80))
	head.add_child(titles)
	_totals = UI.label("", 12, 750, UI.MUTED)
	_totals.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_totals.add_theme_constant_override("line_spacing", -1)
	_totals.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(_totals)
	col.add_child(head)

	# custom cards written in this room, and the Write a card button
	var custom := PanelContainer.new()
	var cs := UI.box(UI.CARD, 14, 2, Color(UI.INK, 0.14))
	cs.content_margin_left = 12
	cs.content_margin_right = 10
	cs.content_margin_top = 8
	cs.content_margin_bottom = 8
	custom.add_theme_stylebox_override("panel", cs)
	var crow := UI.hbox(10)
	_custom = UI.label("", 13, 750, UI.INK)
	_custom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crow.add_child(_custom)
	crow.add_child(_points_button())
	custom.add_child(crow)
	col.add_child(custom)

	_hint = UI.label("Tap one of your packs to bring it into this game. Private ones too: everyone plays with it, nobody else can edit it.", 12, 650, UI.MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(UI.margin(_hint, 0, -4, 0, 0))

	_filter = PackUI.paper_search("Search packs")
	_filter.text_changed.connect(func(_t): refresh())
	col.add_child(_filter)

	_list = UI.vbox(8)
	col.add_child(_list)


func _ready() -> void:
	Room.updated.connect(refresh)
	# start from the last-known lists so the picker is complete at once, then fetch fresh ones
	_packs = await Packs.choices()
	refresh()
	_packs = await Packs.choices(true)
	if is_inside_tree():
		_sig = ""
		refresh()


## The "Write a card" button with your Card Points (the web's <CardPointsButton>).
func _points_button() -> Button:
	var b := PackUI.button("Write a card", "card", "sm", "edit")
	b.tooltip_text = "Write a custom card with Card Points"
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.MUSTARD, 7), 6, 2))
	badge.custom_minimum_size = Vector2(22, 22)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_points = UI.label("0", 12, 900, UI.INK)
	_points.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_points.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(_points)
	# the badge sits after the text, inside the button
	var holder := HBoxContainer.new()
	holder.alignment = BoxContainer.ALIGNMENT_END
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.offset_right = -8
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(badge)
	b.add_child(holder)
	UI.ride_face(b, holder)
	var sb: StyleBox = b.get_theme_stylebox("normal")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var s: StyleBox = b.get_theme_stylebox(st).duplicate()
		s.content_margin_right = sb.content_margin_right + 30
		b.add_theme_stylebox_override(st, s)
	b.pressed.connect(func(): write_card.emit())
	return b


func _me() -> String:
	return Auth.my_id()


func _mine(p: Dictionary) -> bool:
	return _me() != "" and p.get("ownerId") == _me()


## Everything that can be in this room: official, public, yours, and packs other players shared.
func _all() -> Array:
	var seen := {}
	var out := []
	for p in _packs:
		seen[p.id] = true
		out.append(p)
	for sp in Room.view.get("sharedPacks", []):
		if not seen.has(sp.id):
			seen[sp.id] = true
			var p: Dictionary = sp.duplicate()
			p.merge({"description": "", "ownerId": sp.get("sharedBy"), "ownerName": sp.get("sharedByName"), "isOfficial": false, "playCount": 0, "updatedAt": ""})
			out.append(p)
	return out


func _shared() -> Dictionary:
	var m := {}
	for sp in Room.view.get("sharedPacks", []):
		m[sp.id] = sp
	return m


func _pack_ids() -> Array:
	return Room.view.get("settings", {}).get("packIds", [])


## Redraws from Room.view. The list is only rebuilt when something in it changed.
func refresh() -> void:
	if not is_inside_tree():
		return
	var view := Room.view
	var ids := _pack_ids()
	var all := _all()
	var prompts := 0
	var answers := 0
	for p in all:
		if ids.has(p.id):
			prompts += int(p.get("promptCount", 0))
			answers += int(p.get("responseCount", 0))
	_totals.text = "%d prompts\n%d answers" % [prompts, answers]
	var custom: Array = view.get("customCards", [])
	_custom.text = ("%d custom card%s in this room" % [custom.size(), "" if custom.size() == 1 else "s"]) if custom.size() else "No custom cards yet"
	_points.text = str(int(Room.me().get("cardPoints", 0)))
	_hint.visible = _me() != ""

	var q := _filter.text.to_lower()
	var sig := JSON.stringify([ids, view.get("sharedPacks", []), q, Room.is_host(), all.map(func(p): return [p.id, p.get("name"), p.get("isPublic")])])
	if sig == _sig:
		return
	_sig = sig
	# the room's packs first, then yours, then the rest (keeping the order within each)
	var shown := []
	for i in all.size():
		var p: Dictionary = all[i]
		if q == "" or str(p.name).to_lower().contains(q) or ids.has(p.id):
			shown.append([0 if ids.has(p.id) else 1 if _mine(p) else 2, i, p])
	shown.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for c in _list.get_children():
		c.queue_free()
	var shared := _shared()
	for s in shown:
		_list.add_child(_row(s[2], ids.has(s[2].id), shared.get(s[2].id, {})))
	if shown.is_empty():
		var none := UI.label("No packs match “%s”." % _filter.text, 15, 650, UI.MUTED)
		_list.add_child(UI.margin(none, 12, 12, 12, 12))


## One pack: tick, name, counts (and who shared it), 18+ and what kind of pack it is.
func _row(p: Dictionary, on: bool, sp: Dictionary) -> Control:
	var clickable := Room.is_host() or _mine(p)
	var row := UI.hbox(12)
	row.add_child(UI.check(on))
	var text := UI.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_l := UI.label(str(p.name), 16, 850, UI.INK)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.custom_minimum_size.x = 40
	text.add_child(name_l)
	var meta := "%d prompts · %d answers" % [int(p.get("promptCount", 0)), int(p.get("responseCount", 0))]
	if not sp.is_empty():
		meta += " · shared by " + ("you" if sp.get("sharedBy") == _me() else str(sp.get("sharedByName", "")))
	elif p.get("ownerName") and not _mine(p):
		meta += " · " + str(p.ownerName)
	var meta_l := UI.label(meta, 12, 650, UI.MUTED)
	meta_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_l.custom_minimum_size.x = 40
	text.add_child(meta_l)
	row.add_child(text)
	if Packs.is_nsfw(p):
		row.add_child(PackUI.tag("18+", "nsfw"))
	if p.get("isOfficial"):
		row.add_child(PackUI.tag("Official", "accent"))
	elif _mine(p):
		row.add_child(PackUI.tag("Yours" if p.get("isPublic") else "Yours · private", "mustard"))
	elif not sp.is_empty() and not sp.get("isPublic", true):
		row.add_child(PackUI.tag("Private", "outline"))
	else:
		row.add_child(PackUI.tag("Community", "outline"))
	return _tile(row, on, clickable, _toggle.bind(p))


## .tile.flat (or .tile.sel when ticked); clickable ones lift on hover.
func _tile(content: Control, on: bool, clickable: bool, action: Callable) -> Control:
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_top", 2)
	var panel := PanelContainer.new()
	var normal := _box(on, on)
	panel.set_meta("tile", true)
	var hover := _box(on, true)
	panel.add_theme_stylebox_override("panel", normal)
	panel.add_child(content)
	wrap.add_child(panel)
	if clickable:
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.mouse_entered.connect(func():
			panel.add_theme_stylebox_override("panel", hover)
			if not on and not Prefs.get_value("reduceMotion"):
				wrap.add_theme_constant_override("margin_top", 0)
			Sfx.play("hover", 1.0, -6.0))
		panel.mouse_exited.connect(func():
			panel.add_theme_stylebox_override("panel", normal)
			wrap.add_theme_constant_override("margin_top", 2))
	panel.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and panel.get_global_rect().has_point(e.global_position):
			if clickable:
				Sfx.play("toggle_off" if on else "toggle_on")
			action.call())
	PackUI._pass_mouse(content)
	return wrap


func _box(sel: bool, lifted: bool) -> StyleBoxFlat:
	var s := UI.box(PackUI.SEL_BG if sel else UI.CARD, 14, 2, UI.INK if lifted else Color(UI.INK, 0.14))
	UI.pad(s, 14, 12)
	if lifted:
		# the lift as a hard shadow under the box, so hovering doesn't move the rows below
		s.shadow_color = UI.INK
		s.shadow_size = 1
		s.shadow_offset = Vector2(0, 3.5)
	return s


## The web's togglePack: share or take back your own pack; the host switches the rest.
func _toggle(p: Dictionary) -> void:
	var ids := _pack_ids()
	var on := ids.has(p.id)
	var sp: Dictionary = _shared().get(p.id, {})
	if _mine(p) and (not on or sp.get("sharedBy") == _me()):
		await Room.run("unshare" if on else "share", {"packId": p.id})
		return
	if not Room.is_host():
		if not _mine(p):
			UI.toast_main(self, "Only the host can switch packs. Bring your own from the Your packs list.")
		return
	if on and ids.size() == 1:
		UI.toast_main(self, "You need at least one pack.")
		return
	if not sp.is_empty() and on:
		await Room.run("unshare", {"packId": p.id})
		return
	var next := ids.filter(func(x): return x != p.id) if on else ids + [p.id]
	await Room.set_settings({"packIds": next})
