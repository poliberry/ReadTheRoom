extends Control
## A chip per player with their avatar, name, what they're doing (judge / played / choosing…) and score. Each sits at the player's seat round the
## table, by the fan of cards they hold; yours sits bottom left, by your hand. Scores that go up pop a "+1", and emotes show in a bubble under the plate.

var table: Table3D
var hand_line := 0.21  ## the top of your hand as a share of the window's height (set by the game screen)
var _me := ""
var _seat_ids := []

const EMOTE_SHOW_MS := 3500
const EMOTE_LABELS := {"👋": "Hi!", "⏰": "Hurry up!", "😂": "Haha", "🔥": "Nice one", "🤔": "Hmm…", "😤": "Rigged!", "🫡": "Respect", "GG": "Good game"}
const DONE := Color("#7fd39a")
const Chaos := preload("res://screens/game/chaos.gd")

var _plates := {}  ## player id -> plate (Control)
const TEMP_LABELS := {"laugh": "Laughed", "groan": "Groaned", "gasp": "Gasped", "silence": "Silent"}
var _temp := false  ## a Room Temperature room: the judge is the spotlight
var _scores := {}  ## player id -> last score seen, for the +1 pops
var _last_emote := 0
var _emote_shown := {}  ## player id -> key of the emote bubble showing


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_view(v: Dictionary, me_id: String) -> void:
	var players: Array = v.get("players", [])
	_temp = v.get("temperature") is Dictionary
	_me = me_id
	_seat_ids = TableLayout.seats(players, me_id)
	var ids := players.map(func(p): return p.id)
	for id in _plates.keys():
		if not ids.has(id):
			_plates[id].queue_free()
			_plates.erase(id)
	# scores that went up: a point sound and a +1 over the plate
	var gained := false
	for p in players:
		var before = _scores.get(p.id)
		if before != null and int(p.score) > int(before):
			gained = true
			_pop.call_deferred(p.id, int(p.score) - int(before))
		_scores[p.id] = int(p.score)
	if gained:
		Sfx.play("point")
	# others' new emotes: a little blip
	var top := 0
	for e in v.get("emotes", []):
		if e.get("by") != me_id:
			top = maxi(top, int(float(e.get("seq", 0))))
	if _last_emote and top > _last_emote:
		Sfx.play("select")
	_last_emote = top

	for i in players.size():
		var p: Dictionary = players[i]
		var plate: Control = _plates.get(p.id)
		if plate == null:
			plate = _make_plate()
			_plates[p.id] = plate
			add_child(plate)
			_rise(plate)
		_fill(plate, p, v, me_id)
	_update_emotes(v)


## Your own plate on screen (the perk button sits beside it).
func my_rect() -> Rect2:
	var wrap: Control = _plates.get(_me)
	return Rect2(wrap.position, wrap.size) if wrap else Rect2()


func _process(_d: float) -> void:
	# emote bubbles expire on the clock, not on a new view
	if not _emote_shown.is_empty():
		_update_emotes(Room.view)
	for id in _plates:
		_seat(id, _plates[id])
		_place_overlays(_plates[id])


## Puts a plate at its seat: just past the far edge of the player's fan, kept clear of the
## top bar and inside the window.
func _seat(id: String, wrap: Control) -> void:
	var vp := get_viewport_rect().size
	var s := wrap.get_combined_minimum_size()
	wrap.size = s
	var at: Vector2
	if id == _me or not table or not table.camera:
		at = Vector2(18, vp.y * (1.0 - hand_line) - 14 - s.y)  # just above your hand
	else:
		# over the foot of their fan, out on the rail
		var i := _seat_ids.find(id)
		var world := TableLayout.seat_point(i, _seat_ids.size())
		var pt := table.camera.unproject_position(world)
		at = Vector2(pt.x - s.x / 2, pt.y - s.y * 0.4)
		at.x = clampf(at.x, 12, vp.x - 12 - s.x)
		at.y = clampf(at.y, 64, vp.y - 12 - s.y)
	wrap.position = at.round()
	# a plate under the cards in play (judging, the prompt) steps back so the cards read
	var panel: Control = wrap.get_node("Panel")
	var goal := 0.12 if id != _me and table and table.covers(Rect2(at, s).grow(-4)) else 1.0
	panel.modulate.a = move_toward(panel.modulate.a, goal, get_process_delta_time() * 5.0)


## Puts the judge tab, ×2 tag and emote bubble around their plate. The overlay layer covers the
## panel's content area, so positions are relative to the panel's edge rect.
func _place_overlays(wrap: Control) -> void:
	var panel: PanelContainer = wrap.get_node("Panel")
	var over: Control = panel.get_node("Over")
	var sb := panel.get_theme_stylebox("panel")
	var r := Rect2(-sb.content_margin_left, -sb.content_margin_top, panel.size.x, panel.size.y)
	var tab := over.get_node_or_null("JudgeTab") as Control
	if tab:
		tab.position = Vector2(r.position.x + (r.size.x - tab.size.x) / 2, r.position.y - 11)
	var dbl := over.get_node_or_null("Double") as Control
	if dbl:
		dbl.position = r.position + Vector2(-6, -9)
	var perks := over.get_node_or_null("Perks") as Control
	if perks:
		perks.size = perks.get_combined_minimum_size()
		perks.position = Vector2(r.end.x - perks.size.x + 8, r.end.y - 9 - (6 if tab else 0))
	var em := over.get_node_or_null("Emote") as Control
	if em:
		em.position = Vector2(r.position.x + (r.size.x - em.size.x) / 2, r.end.y + 8)
	for c in over.get_children():
		if c.has_meta("ring"):
			c.position = r.position
			c.size = r.size
		if c.has_meta("plus"):
			c.position.x = r.position.x + r.size.x / 2 - c.size.x / 2


## A plate: [margin (judge drops 4px)] > [panel: avatar, name/status, score] with an overlay layer
## for the judge tab, ×2 tag, +1 pop and emote bubble.
func _make_plate() -> Control:
	var wrap := MarginContainer.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	wrap.add_child(panel)
	var row := UI.hbox(7)
	row.name = "Row"
	panel.add_child(row)
	var av_slot := Control.new()
	av_slot.name = "Avatar"
	av_slot.custom_minimum_size = Vector2(28, 28)
	av_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(av_slot)
	var who := UI.vbox(0)
	who.name = "Who"
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var nm := UI.label("", 13, 800)
	nm.name = "Name"
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.add_child(nm)
	var st := UI.hbox(4)
	st.name = "Status"
	st.custom_minimum_size.y = 14
	who.add_child(st)
	row.add_child(who)
	var pts := PanelContainer.new()
	pts.name = "Pts"
	pts.custom_minimum_size = Vector2(24, 24)
	pts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pl := UI.label("0", 13, 900, UI.INK)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pts.add_child(pl)
	row.add_child(pts)
	# overlays: a free-positioned layer over the panel (not laid out by the container)
	var over := Control.new()
	over.name = "Over"
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(over)
	return wrap


func _fill(wrap: Control, p: Dictionary, v: Dictionary, me_id: String) -> void:
	var phase := str(v.get("phase"))
	var panel: PanelContainer = wrap.get_node("Panel")
	var row: HBoxContainer = panel.get_node("Row")
	var over: Control = panel.get_node("Over")
	var chaos: Dictionary = v.get("chaos") if v.get("chaos") is Dictionary else {}
	# a Mutiny has no judge once the prompt is down
	var judge: bool = p.id == v.get("czarId") and phase != "gameOver" and not (chaos.get("event") == "mutiny" and phase != "choosing")
	var benched: bool = chaos.get("suddenDeath") is Array and not (chaos.suddenDeath as Array).has(p.id) and phase != "gameOver"
	var won: bool = phase in ["reveal", "gameOver"] and v.get("roundWinnerId") == p.id
	var me: bool = p.id == me_id
	var away := not bool(p.get("connected", true))

	var bg := UI.CARD if judge else Color(UI.SLAB, 0.82)
	# smoked glass with a brass rim (brighter round your own); the judge's is a card on a brass lift
	var edge := UI.BRASS_LO if judge else (UI.MUSTARD if won else (Color(UI.BRASS_HI, 0.85) if me else Color(UI.BRASS, 0.4)))
	var sb := UI.box(bg, 14, 2, edge, 4 if judge else 0)
	if judge and won:
		sb.border_color = UI.MUSTARD
	# padding 7px 10px 7px 7px inside a 2px border (the border is drawn inside the margins here)
	UI.pad(sb, 7, 7)
	sb.content_margin_right = 9
	if judge:
		sb.content_margin_bottom = 13  # the lift under the judge's plate sits below the content
	panel.add_theme_stylebox_override("panel", sb)
	wrap.add_theme_constant_override("margin_top", 4 if judge else 0)
	wrap.add_theme_constant_override("margin_bottom", 0 if judge else 4)
	wrap.modulate.a = 0.45 if away else 1.0
	var fg := UI.INK if judge else UI.PAPER

	# avatar (rebuilt only when the player's look changes)
	var av_slot: Control = row.get_node("Avatar")
	var av_key := "%s|%s|%s" % [p.get("avatar"), p.get("photo"), p.get("name")]
	if av_slot.get_meta("key", "") != av_key:
		av_slot.set_meta("key", av_key)
		for c in av_slot.get_children():
			c.queue_free()
		av_slot.add_child(UI.avatar(p, 28))

	# name + status
	var who: VBoxContainer = row.get_node("Who")
	var nm: Label = who.get_node("Name")
	nm.text = "You" if me else str(p.get("name", ""))
	nm.add_theme_color_override("font_color", fg)
	var st: HBoxContainer = who.get_node("Status")
	var status := ""
	var status_color := UI.ACCENT_2 if judge else UI.MUTED_2
	var kind := ""
	if judge:
		status = "Picking" if phase in ["judging", "choosing"] else "Judge"
	elif phase == "submitting" and benched:
		status = "Sitting out"
	elif phase == "submitting":
		if p.get("submitted", false):
			status = "Played"
			kind = "done"
			status_color = DONE
		else:
			status = "Choosing"
			kind = "thinking"
	elif phase == "vote" and chaos.get("vote") is Dictionary and (chaos.vote.get("voters", []) as Array).has(p.id):
		if (chaos.vote.get("voted", []) as Array).has(p.id):
			status = "Voted"
			kind = "done"
			status_color = DONE
		else:
			status = "Voting"
			kind = "thinking"
	elif won:
		# what the round paid: doubled, staked, or with the pot
		var n := 1
		var wi = v.get("winningIndex")
		var subs: Array = v.get("submissions", []) if v.get("submissions") is Array else []
		if wi != null and int(wi) < subs.size() and subs[int(wi)].get("chaos") is Dictionary and subs[int(wi)].chaos.get("points") != null:
			n = int(subs[int(wi)].chaos.points)
		status = "+%d point%s" % [n, "" if n == 1 else "s"]
	elif away:
		status = "Away"
	var tv = v.get("temperature")
	if tv is Dictionary:
		# Room Temperature: who's predicted, who's tapped, and how each reacted at the Read
		status = ""
		kind = ""
		status_color = UI.ACCENT_2 if judge else UI.MUTED_2
		match phase:
			"pitch":
				if judge:
					status = "Pitching"
					kind = "thinking"
			"predict":
				if (tv.get("predicted", []) as Array).has(p.id):
					status = "Predicted"
					kind = "done"
					status_color = DONE
				else:
					status = "Predicting"
					kind = "thinking"
			"react":
				if (tv.get("reacted", []) as Array).has(p.id):
					status = "Tapped"
					kind = "done"
					status_color = DONE
			"read":
				for r in (tv.get("results", []) if tv.get("results") is Array else []):
					if r.get("id") == p.id:
						status = TEMP_LABELS.get(str(r.get("reacted")), "")
						if int(r.get("points", 0)) > 0:
							status_color = DONE
		if status == "" and away:
			status = "Away"
	if p.get("waiting", false) and not judge:
		status = "Next round"
		kind = ""
		status_color = UI.MUTED_2
	var st_key := "%s|%s|%s" % [status, kind, status_color.to_html()]
	if st.get_meta("key", "") != st_key:
		st.set_meta("key", st_key)
		for c in st.get_children():
			c.queue_free()
		if kind == "done":
			var ic := TextureRect.new()
			ic.texture = UI.icon("check")
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.custom_minimum_size = Vector2(12, 12)
			ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			ic.modulate = status_color
			st.add_child(ic)
		if status != "":
			st.add_child(UI.label(status, 11, 700, status_color))
		if kind == "thinking":
			st.add_child(_thinking(status_color))
	# 128-168px wide, sized to its name
	var font := UI.font(800)
	var name_w := font.get_string_size(nm.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var status_w := UI.font(700).get_string_size(status, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + (16 if kind != "" else 0)
	# a full table packs the seats closer: narrower plates
	who.custom_minimum_size.x = clampf(maxf(name_w, status_w) + 1, 27, 48 if _seat_ids.size() >= 6 else 60)

	# score
	var pts: PanelContainer = row.get_node("Pts")
	pts.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.PAPER if judge else UI.CARD, 8, 2, UI.EDGE), 6, 0))
	(pts.get_child(0) as Label).text = str(int(p.get("score", 0)))

	# judge tab
	_set_overlay(over, "JudgeTab", judge, _judge_tab)
	# ×2: bought a second answer this round
	var double: bool = phase == "submitting" and (v.get("doubles", []) as Array).has(p.id)
	_set_overlay(over, "Double", double, func() -> Control:
		var t := UI.tag("×2", UI.MUSTARD, UI.INK)
		t.tooltip_text = "Playing two answers this round"
		t.mouse_filter = Control.MOUSE_FILTER_PASS
		return t)
	# Chaos: Plot Armour, perks held, sitting out Sudden Death
	var badges := Chaos.plate_badges(v, p.id)
	var badge_key := JSON.stringify(badges)
	var old_badges := over.get_node_or_null("Perks")
	if old_badges and old_badges.get_meta("key", "") != badge_key:
		old_badges.name = "PerksOld"
		old_badges.queue_free()
	_set_overlay(over, "Perks", not badges.is_empty(), func() -> Control:
		var t := PanelContainer.new()
		t.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.INK, 999, 2, UI.MUSTARD), 7, 0))
		t.set_meta("key", badge_key)
		t.mouse_filter = Control.MOUSE_FILTER_PASS
		t.tooltip_text = ". ".join(badges.map(func(b): return b.tip))
		var r := UI.hbox(4)
		for b in badges:
			r.add_child(UI.label(b.text, 12, 850, UI.MUSTARD))
		t.add_child(r)
		return t)
	# winner: a mustard ring pulses out twice
	if won and not wrap.get_meta("pulsed", false):
		wrap.set_meta("pulsed", true)
		_pulse(over)
	elif not won:
		wrap.set_meta("pulsed", false)


## Adds (once) or removes an overlay child; make() builds it.
func _set_overlay(over: Control, name: String, on: bool, make: Callable) -> void:
	var cur := over.get_node_or_null(name)
	if on and cur == null:
		cur = make.call()
		cur.name = name
		over.add_child(cur)
		_pop_in(cur)
	elif not on and cur:
		cur.name = name + "Old"
		cur.queue_free()


func _judge_tab() -> Control:
	var t := PanelContainer.new()
	t.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.ACCENT, 6), 7, 2))
	var r := UI.hbox(5)
	var ic := TextureRect.new()
	ic.texture = UI.icon("sparkle" if _temp else "crown")
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.custom_minimum_size = Vector2(11, 11)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(ic)
	var l := UI.label("SPOTLIGHT" if _temp else "JUDGE", 10, 850, UI.CARD)
	l.add_theme_font_override("font", UI.font(850, 100, 1))
	r.add_child(l)
	t.add_child(r)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## The three "thinking" dots after "Choosing".
func _thinking(color: Color) -> Control:
	var box := UI.hbox(3)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in 3:
		var d := Panel.new()
		d.custom_minimum_size = Vector2(4, 4)
		d.add_theme_stylebox_override("panel", UI.box(color, 2))
		d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(d)
		# dots: fade up and lift in turn, every 1.2 s
		var tw := d.create_tween().set_loops()
		tw.tween_interval(i * 0.15)
		tw.tween_property(d, "modulate:a", 1.0, 0.24)
		tw.tween_property(d, "modulate:a", 0.25, 0.48)
		tw.tween_interval(0.48 - i * 0.15)
		d.modulate.a = 0.25
	return box


func _rise(c: Control) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	c.modulate.a = 0
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", 1.0, 0.4)


func _pop_in(c: Control) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	c.scale = Vector2(0.6, 0.6)
	c.modulate.a = 0
	c.resized.connect(func(): c.pivot_offset = c.size / 2, CONNECT_ONE_SHOT)
	var tw := c.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE, 0.35)
	tw.tween_property(c, "modulate:a", 1.0, 0.2)


## "+1" (or however many) floating up out of the bottom of the plate.
func _pop(id: String, n := 1) -> void:
	var wrap: Control = _plates.get(id)
	if wrap == null:
		return
	var over: Control = wrap.get_node("Panel/Over")
	var l := UI.label("+%d" % n, 20, 900, UI.MUSTARD)
	l.add_theme_color_override("font_shadow_color", UI.INK)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.set_meta("plus", true)
	over.add_child(l)
	var base := Vector2(0, over.size.y)
	l.position = base + Vector2(0, 6)
	l.modulate.a = 0
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", base.y - 6, 0.32).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.32)
	tw.tween_property(l, "position:y", base.y - 38, 1.28).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 1.28)
	tw.tween_callback(l.queue_free)


func _pulse(over: Control) -> void:
	for n in 2:
		var ring := Panel.new()
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.set_meta("ring", true)
		var sb := StyleBoxFlat.new()
		sb.draw_center = false
		sb.set_corner_radius_all(14)
		sb.set_border_width_all(14)
		sb.border_color = Color(UI.MUSTARD, 0.7)
		sb.anti_aliasing = true
		ring.add_theme_stylebox_override("panel", sb)
		ring.modulate.a = 0
		over.add_child(ring)
		var tw := ring.create_tween()
		tw.tween_interval(n * 0.9)
		tw.tween_callback(func(): ring.modulate.a = 1)
		tw.tween_method(func(k: float):
			sb.set_expand_margin_all(k * 14)
			sb.set_border_width_all(maxi(1, int(k * 14)))
			sb.border_color = Color(UI.MUSTARD, 0.7 * (1.0 - k)), 0.0, 1.0, 0.9).set_ease(Tween.EASE_OUT)
		tw.tween_callback(ring.queue_free)


func _update_emotes(v: Dictionary) -> void:
	var latest := {}
	for e in v.get("emotes", []):
		latest[e.get("by")] = e
	var now := Api.server_now()
	for id in _plates:
		var e = latest.get(id)
		var live: bool = e != null and now - float(e.get("at", 0)) < EMOTE_SHOW_MS
		var over: Control = _plates[id].get_node("Panel/Over")
		var key := "%s|%s" % [e.get("key", e.get("seq")), e.get("emote")] if live else ""
		if _emote_shown.get(id, "") == key:
			continue
		var old := over.get_node_or_null("Emote")
		if old:
			old.name = "EmoteOld"
			old.queue_free()
		if key == "":
			_emote_shown.erase(id)
			continue
		_emote_shown[id] = key
		var b := _bubble(str(e.emote))
		b.name = "Emote"
		over.add_child(b)
		_pop_in(b)


func _bubble(emote: String) -> Control:
	var wrap := Control.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b := PanelContainer.new()
	var sb := UI.pad(UI.box(UI.CARD, 999, 2, UI.EDGE), 11, 5)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	b.add_theme_stylebox_override("panel", sb)
	var row := UI.hbox(6)
	row.add_child(UI.label(emote, 13 if emote == "GG" else 18, 900 if emote == "GG" else 500, UI.INK if emote == "GG" else Color.WHITE))
	if EMOTE_LABELS.has(emote) and emote != "GG":
		var l := UI.label(EMOTE_LABELS[emote], 13, 850, UI.INK)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	b.add_child(row)
	wrap.add_child(b)
	# the little pointer up to the plate
	var tip := Polygon2D.new()
	tip.color = UI.INK
	wrap.add_child(tip)
	b.resized.connect(func():
		wrap.custom_minimum_size = b.size
		wrap.size = b.size
		var cx := b.size.x / 2
		tip.polygon = PackedVector2Array([Vector2(cx - 6, 1), Vector2(cx + 6, 1), Vector2(cx, -6)]))
	return wrap
