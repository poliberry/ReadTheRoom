extends Control
## Every played card gets a tag on its bottom edge, with reactions and a favourite button while judging, and who played it once the judge picks.
## Positions come from the 3D table (Table3D.card_screen_point) and follow the cards as they move.

signal react(index: int, emoji: Variant)
signal favourite(index: int)
signal report(text: String)

const REACTIONS := ["😂", "🔥", "💀", "😬", "🤢", "👏"]
const FAV := Color("#ff7a9a")
const FAV_ON := Color("#e8476a")
const Chaos := preload("res://screens/game/chaos.gd")

var table: Table3D
var _view: Dictionary = {}
var _me := ""
var read_only := false  ## watching: the names and counts, no buttons
var _mine: Array = []  ## my submitted cards (to spot my own pile before names are shown)
var _wraps := {}  ## index -> the tag's column
var _stamps := {}  ## index -> the Chaos stamps, on the foot of the card
var _keys := {}  ## index -> the table keys of its cards
var _picker := -1
var _picker_panel: Control  ## the emoji picker, while it's open
var _reactable := {}  ## index -> true for the plays you can react to
var _round_phase := ""
var _sig := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_view(v: Dictionary, me_id: String, my_submitted: Array) -> void:
	_view = v
	_me = me_id
	_mine = my_submitted
	var phase := str(v.get("phase"))
	var rp := "%s-%s" % [v.get("round"), phase]
	if rp != _round_phase:
		_round_phase = rp
		_picker = -1
	var subs: Array = v.get("submissions", [])
	var show := phase in ["judging", "vote", "reveal"] and subs.any(func(s): return s.get("cards") != null)
	# rebuild only when something on the tags changed (polls bring the same view again and again)
	var chaos: Dictionary = v.get("chaos") if v.get("chaos") is Dictionary else {}
	var sig := JSON.stringify([rp, show, subs, v.get("winningIndex"), _picker, my_submitted.map(func(c): return c.id), chaos.get("vote", {}).get("options") if chaos.get("vote") is Dictionary else null, chaos.get("verdict")])
	if sig == _sig:
		return
	_sig = sig
	for c in get_children():
		c.queue_free()
	_picker_panel = null
	_reactable.clear()
	_wraps.clear()
	_stamps.clear()
	_keys.clear()
	if not show:
		return
	var pick := 1
	if v.get("prompt") is Dictionary:
		pick = int(v.prompt.get("pick", 1))
	var my_fav := -1
	for i in subs.size():
		if (subs[i].get("favouritedBy", []) as Array).has(me_id):
			my_fav = i
	for i in subs.size():
		var sub: Dictionary = subs[i]
		if sub.get("cards") == null:
			continue
		var can_react: bool = sub.get("reactions") is Dictionary and sub.get("favouritedBy") is Array
		var pid = sub.get("playerId")
		var stamps := Chaos.stamps(sub, v, me_id)
		var ballot := _ballot_tag(chaos, i, phase)
		if not can_react and pid == null and stamps == null and ballot == null:
			continue
		var p := {}
		for pl in v.get("players", []):
			if pl.id == pid:
				p = pl
		var cards: Array = sub.cards
		var mine: bool = read_only or (pid == me_id if pid != null else (cards.size() > 0 and cards.all(func(c): return my_submitted.any(func(m): return m.id == c.id))))
		var won: bool = v.get("winningIndex") == i
		var col := UI.vbox(6)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.alignment = BoxContainer.ALIGNMENT_BEGIN
		col.set_meta("tagged", not p.is_empty())
		if not p.is_empty():
			var tag := _name_tag(p, won)
			tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			col.add_child(tag)
		if ballot:
			ballot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			col.add_child(ballot)
		if stamps:
			add_child(stamps)
			_stamps[i] = stamps
		# reactions wait while the table votes: the ballot sits where they'd go
		if can_react and phase != "vote":
			col.add_child(_react_row(i, sub, mine, my_fav == i, phase))
			if _picker == i:
				var pk := _picker_row(i, sub)
				pk.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				_picker_panel = pk
				col.add_child(pk)
		add_child(col)
		_wraps[i] = col
		var keys := []
		for j in maxi(cards.size(), pick):
			keys.append("pile-%d-%d-%d" % [int(v.get("round", 0)), i, j])
		_keys[i] = keys
		# each tag pops up in turn
		if not Prefs.get_value("reduceMotion") and not _seen.has("%s-%d" % [v.get("round"), i]):
			_seen["%s-%d" % [v.get("round"), i]] = true
			col.modulate.a = 0
			var tw := col.create_tween()
			tw.tween_interval(0.15 + i * 0.06)
			tw.tween_property(col, "modulate:a", 1.0, 0.25)
	_place()


var _seen := {}


func _process(_d: float) -> void:
	if not _wraps.is_empty():
		_place()


## In a vote on the answers, which choice this pile is ("Card 2"); at the reveal, the votes it got.
func _ballot_tag(chaos: Dictionary, i: int, phase: String) -> Control:
	var vote = chaos.get("vote")
	var verdict = chaos.get("verdict")
	var text := ""
	if phase == "vote" and vote is Dictionary:
		for o in vote.get("options", []):
			if o.get("pile") != null and int(o.pile) == i:
				text = str(o.get("label", "")).to_upper()
	elif phase == "reveal" and verdict is Dictionary:
		var options: Array = verdict.get("options", [])
		var counts: Array = verdict.get("counts", [])
		for k in options.size():
			if options[k].get("pile") != null and int(options[k].pile) == i and k < counts.size():
				text = "%d VOTE%s" % [int(counts[k]), "" if int(counts[k]) == 1 else "S"]
	if text == "":
		return null
	var t := UI.tag(text, UI.MUSTARD, UI.INK, UI.INK)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## Middle of the pile's bottom edge, in screen pixels.
func _anchor(i: int) -> Variant:
	if table == null:
		return null
	var pts := []
	for k in _keys.get(i, []):
		var pt = table.card_screen_point(k)
		if pt != null:
			pts.append(pt)
	if pts.is_empty():
		return null
	var lo: Vector2 = pts[0]
	var hi: Vector2 = pts[0]
	for pt in pts:
		lo = lo.min(pt)
		hi = hi.max(pt)
	return Vector2((lo.x + hi.x) / 2, hi.y)


func _place() -> void:
	for i in _wraps:
		var col: Control = _wraps[i]
		var at = _anchor(i)
		col.visible = at != null
		if at == null:
			if _stamps.has(i):
				_stamps[i].visible = false
			continue
		_fit_name(col, i)
		var sz := col.get_combined_minimum_size()
		col.size = sz
		# the name tag sits on the cards' bottom edge; just reactions sit clear below them
		var dy := -16.0 if col.get_meta("tagged") else 10.0
		col.position = (Vector2(at.x - sz.x / 2, at.y + dy)).round()
		var st: Control = _stamps.get(i)
		if st:
			st.visible = true
			var w := minf(float(st.get_meta("natural")), _pile_width(i) - 12.0)
			st.custom_minimum_size.x = w
			st.size = Vector2(w, st.get_combined_minimum_size().y)
			st.position = Vector2(at.x - w / 2, at.y - (26.0 if col.get_meta("tagged") else 30.0) - st.size.y).round()


func _pile_width(i: int) -> float:
	var lo := INF
	var hi := -INF
	for k in _keys.get(i, []):
		var r = table.card_screen_rect(k) if table.has_method("card_screen_rect") else null
		if r != null:
			lo = minf(lo, r.position.x)
			hi = maxf(hi, r.end.x)
	return hi - lo if hi > lo else 170.0


## A name tag is capped at the pile's width (at least 120px); long names are cut short.
func _fit_name(col: Control, i: int) -> void:
	if not col.get_meta("tagged") or not table.has_method("card_screen_rect"):
		return
	var w := 0.0
	var lo := INF
	var hi := -INF
	for k in _keys.get(i, []):
		var r = table.card_screen_rect(k)
		if r != null:
			lo = minf(lo, r.position.x)
			hi = maxf(hi, r.end.x)
	if hi <= lo:
		return
	w = hi - lo
	var tag: Control = col.get_child(0)
	var nm: Label = tag.get_meta("name_label")
	var natural: float = tag.get_meta("name_width")
	var others: float = tag.get_meta("others_width")
	var fit := clampf(maxf(120.0, w + 24) - others, 20.0, natural)
	if absf(nm.custom_minimum_size.x - fit) > 0.5:
		nm.custom_minimum_size.x = fit


## The emoji picker, while it's open (the controller's focus goes there).
func picker() -> Control:
	return _picker_panel if _picker >= 0 and is_instance_valid(_picker_panel) and _picker_panel.is_inside_tree() else null


## Opens the emoji picker on play i (the keyboard's R, the controller's LB). False when you can't
## react to it (your own play, or reactions aren't on).
func open_picker(i: int) -> bool:
	if not _reactable.has(i):
		return false
	_picker = i
	update_view(_view, _me, _mine)
	return true


func _input(event: InputEvent) -> void:
	# Esc / B closes the emoji picker
	if _picker >= 0 and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_picker = -1
		Sfx.play("close")
		update_view.call_deferred(_view, _me, _mine)
		return
	# a click anywhere else closes the emoji picker
	if _picker >= 0 and event is InputEventMouseButton and event.pressed:
		var col: Control = _wraps.get(_picker)
		if col == null or not col.get_global_rect().has_point(event.position):
			_picker = -1
			update_view.call_deferred(_view, _me, _mine)


func _name_tag(p: Dictionary, won: bool) -> Control:
	var t := PanelContainer.new()
	var sb := UI.box(UI.MUSTARD if won else UI.INK, 999, 2, Color("#86621f") if won else Color(UI.BRASS, 0.5))
	sb.content_margin_left = 4
	sb.content_margin_right = 11
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 6)
	t.add_theme_stylebox_override("panel", sb)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := UI.hbox(7)
	var fg := UI.INK if won else UI.CARD
	if won:
		row.add_child(_icon("crown", 14, fg))
	row.add_child(UI.avatar(p, 22))
	var nm := UI.label("You" if p.id == _me else str(p.name), 14 if won else 13, 850, fg)
	nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var natural := nm.get_combined_minimum_size().x
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.custom_minimum_size.x = natural
	row.add_child(nm)
	t.add_child(row)
	t.set_meta("name_label", nm)
	t.set_meta("name_width", natural)
	t.set_meta("others_width", t.get_combined_minimum_size().x - natural)
	return t


func _react_row(i: int, sub: Dictionary, mine: bool, faved: bool, phase: String) -> Control:
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r: Dictionary = sub.reactions
	var my_reaction: Variant = null
	for e in r:
		if (r[e] as Array).has(_me):
			my_reaction = e
	for e in REACTIONS:
		var who: Array = r.get(e, [])
		if who.is_empty():
			continue
		var b := _chip(my_reaction == e)
		var h := UI.hbox(4)
		h.add_child(UI.label(e, 14, 500, Color.WHITE))
		var n := UI.label(str(who.size()), 12, 850, UI.INK if my_reaction == e else UI.CARD)
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(n)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fill_chip(b, h)
		b.tooltip_text = ", ".join(who.map(_name_of))
		b.disabled = mine
		b.pressed.connect(func(): react.emit(i, e))
		row.add_child(b)
	if int(sub.get("crowd", 0)) > 0:
		var c := _count_chip("eye", int(sub.crowd), "Audience votes")
		row.add_child(c)
	var favs: Array = sub.get("favouritedBy", [])
	if not favs.is_empty():
		row.add_child(_count_chip("heart", favs.size(), "Favourited by " + ", ".join(favs.map(_name_of))))
	if not mine:
		_reactable[i] = true
		var rb := _round_button("smile", _picker == i, false)
		rb.tooltip_text = "React"
		rb.pressed.connect(func():
			_picker = -1 if _picker == i else i
			update_view.call_deferred(_view, _me, _mine))
		row.add_child(rb)
		var fb := _round_button("heart", faved, true)
		fb.set_meta("sfx", "none")
		if faved:
			fb.tooltip_text = "Your favourite this round: +1 Card Point for whoever played it, and +1 for you if it wins"
		elif phase == "judging":
			fb.tooltip_text = "Favourite: +1 Card Point for whoever played it, and +1 for you if it wins"
		else:
			fb.tooltip_text = "Favourite: +1 Card Point for whoever played it"
		fb.pressed.connect(func(): favourite.emit(i))
		row.add_child(fb)
		if sub.get("custom", false):
			var flag := _round_button("flag", false, false)
			flag.tooltip_text = "Report this player-written card"
			var text := ""
			for c in sub.cards:
				if c.get("packId") in ["custom", "blank"]:
					text = str(c.text)
					break
			flag.pressed.connect(func(): report.emit(text))
			row.add_child(flag)
	# the row is capped at 260px and wraps
	row.custom_minimum_size.x = minf(260, _row_width(row))
	return row


func _row_width(row: Control) -> float:
	var w := 0.0
	for c in row.get_children():
		w += c.get_combined_minimum_size().x + 4
	return maxf(0, w - 4)


func _picker_row(i: int, sub: Dictionary) -> Control:
	var p := PanelContainer.new()
	var sb := UI.pad(UI.box(UI.INK, 999, 2, Color(UI.BRASS, 0.45)), 4, 4)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 8)
	p.add_theme_stylebox_override("panel", sb)
	var row := UI.hbox(3)
	var mine: Variant = null
	for e in sub.reactions:
		if (sub.reactions[e] as Array).has(_me):
			mine = e
	for e in REACTIONS:
		var b := Button.new()
		b.text = e
		b.custom_minimum_size = Vector2(34, 34)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", UI.font(500))
		b.add_theme_font_size_override("font_size", 19)
		var on := UI.box(Color(UI.PAPER, 0.2), 999)
		var off := StyleBoxEmpty.new()
		b.add_theme_stylebox_override("normal", on if mine == e else off)
		b.add_theme_stylebox_override("hover", UI.box(Color(UI.PAPER, 0.12), 999))
		b.add_theme_stylebox_override("pressed", on)
		var ring := UI._focus_ring()
		ring.set_corner_radius_all(999)
		ring.set_expand_margin_all(1)
		b.add_theme_stylebox_override("focus", ring)
		b.pressed.connect(func():
			_picker = -1
			react.emit(i, e))
		row.add_child(b)
	p.add_child(row)
	return p


## A reaction chip: dark pill, or card-coloured when it's mine.
func _chip(on: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size.y = 28
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := UI.CARD if on else Color(UI.SLAB, 0.88)
	var edge := UI.BRASS_LO if on else Color(UI.BRASS, 0.45)
	var sb := UI.pad(UI.box(bg, 999, 2, edge), 9, 0)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	for s in ["normal", "disabled", "pressed"]:
		b.add_theme_stylebox_override(s, sb)
	var hover := sb.duplicate()
	hover.bg_color = bg.lightened(0.08)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _count_chip(icon: String, n: int, tip: String) -> Control:
	var c := _chip(false)
	c.mouse_default_cursor_shape = Control.CURSOR_ARROW
	c.set_meta("sfx", "none")
	c.tooltip_text = tip
	var h := UI.hbox(4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_icon(icon, 13, FAV))
	var l := UI.label(str(n), 12, 850, FAV)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	_fill_chip(c, h)
	return c


## Puts content in a chip and sizes the chip to it (a Button doesn't size itself to its children).
func _fill_chip(b: Button, content: Control) -> void:
	b.add_child(content)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.custom_minimum_size.x = content.get_combined_minimum_size().x + 22


## The round 30px buttons: react, favourite and report.
func _round_button(icon: String, on: bool, fav: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(30, 30)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := Color(UI.SLAB, 0.88)
	var edge := Color(UI.BRASS, 0.45)
	var fg := UI.CARD
	if on and fav:
		bg = FAV_ON
		edge = Color.WHITE
		fg = Color.WHITE
	elif on:
		bg = UI.CARD
		fg = UI.INK
	var sb := UI.box(bg, 999, 2, edge)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	b.add_theme_stylebox_override("normal", sb)
	var hover := sb.duplicate()
	hover.bg_color = bg.lightened(0.1)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var ic := _icon(icon, 16, fg)
	ic.position = Vector2(7, 7)
	b.add_child(ic)
	if on and fav:
		# the heart fills in when it's your favourite
		var fill := Label.new()
		fill.text = "♥"
		fill.add_theme_font_size_override("font_size", 15)
		fill.add_theme_color_override("font_color", Color.WHITE)
		fill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fill.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fill.set_anchors_preset(Control.PRESET_FULL_RECT)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(fill)
		ic.visible = false
	return b


func _icon(name: String, s: int, color: Color) -> TextureRect:
	var ic := TextureRect.new()
	ic.texture = UI.icon(name)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.custom_minimum_size = Vector2(s, s)
	ic.size = Vector2(s, s)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.modulate = color
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ic


func _name_of(id: Variant) -> String:
	if id == _me:
		return "You"
	for p in _view.get("players", []):
		if p.id == id:
			return str(p.name)
	return "Someone"
