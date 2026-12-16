extends Control
## Chaos over the table: the event's title under the card held up to the camera, then a chip for it; match point and the pot;
## Hot Potato's fuse; the ⚡ perk button by your plate with its sheet; the Puppet Master picker; the vote panel; and toasts for the feed.
## The rules are the server's (shared/chaos.ts): this draws view.chaos and your own Room.chaos, and sends `perk` and `ballot`.

const PerkSheet := preload("res://screens/game/perk_sheet.gd")
const VotePanel := preload("res://screens/game/vote_panel.gd")

const PERKS := PerkSheet.PERKS
const EVENTS := TableChaos.EVENTS
const BANNER_S := 3.0
const TOAST_GAP_S := 1.7
const STAMP_RED := Color("#d23a22")
const STAMP_GREEN := Color("#3f9b5c")

var _view: Dictionary = {}
var _me := ""
var _watching := false
var _selected: Array = []
var _seen := -1  ## the last feed note handled
var _banner: PanelContainer
var _banner_title: Label
var _banner_text: Label
var _banner_until := 0.0
var _strip: VBoxContainer
var _strip_key := ""
var _fuse: Control
var _fuse_total := 15000.0
var _perk_button: Button
var _perk_glyph: Glyph  ## the key or trigger that opens the sheet, beside the button
var _perk_key := ""
var _pulse: Tween
var _sheet: Modal
var _puppet: Modal
var _puppet_clock: Label
var _vote: VotePanel
var _told := {}  ## what you've been told this round: peeked, strings, peek
var _drafted := false
var _toasts: Array = []
var _toast_at := 0.0
var _t := 0.0
var _match_point := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_strip = UI.vbox(6)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strip)

	_banner = UI.slab(18, 16)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(_banner.get_theme_stylebox("panel") as StyleBoxFlat).border_color = UI.MUSTARD
	var col := UI.vbox(2)
	var eb := UI.eyebrow("The Chaos deck", UI.MUSTARD)
	eb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(eb)
	_banner_title = UI.heading("", 46, UI.CARD, 70)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_banner_title)
	_banner_text = UI.label("", 17, 700, Color(UI.PAPER, 0.85))
	_banner_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_banner_text)
	_banner.add_child(col)
	_banner.visible = false
	add_child(_banner)

	_perk_button = UI.button("0", "mustard", "md", "bolt")
	_perk_button.focus_mode = Control.FOCUS_NONE  # P or the left trigger: the pad's focus stays on the cards
	_perk_button.pressed.connect(toggle_sheet)
	_perk_button.visible = false
	add_child(_perk_button)
	_perk_glyph = Glyph.new("rtr_perk", 22)
	add_child(_perk_glyph)

	_vote = VotePanel.new()
	_vote.visible = false
	_vote.cast.connect(func(i: int):
		Sfx.play("select")
		Room.ballot(i))
	add_child(_vote)


static func name_of(view: Dictionary, me_id: String, id: Variant) -> String:
	if id == null or str(id) == "":
		return "Someone"
	if str(id) == me_id:
		return "You"
	for p in view.get("players", []):
		if p.id == id:
			return str(p.get("name", "Someone"))
	return "Someone"


## What a feed note says in a toast ("" for the ones with their own show: events, wins).
static func note_text(n: Dictionary, view: Dictionary, me_id: String) -> String:
	var who := func(id: Variant) -> String: return name_of(view, me_id, id)
	match str(n.get("kind")):
		"perk":
			var p: Array = PERKS.get(str(n.get("perk")), ["⚡", "a perk", ""])
			if n.get("perk") == "object":
				return "⚖️ %s objected! Vote on it." % who.call(n.get("by"))
			return "%s %s used %s" % [p[0], who.call(n.get("by")), p[1]]
		"blocked":
			var what: String = "Bankrupt" if n.get("perk") == "bankrupt" else str(PERKS.get(str(n.get("perk")), ["", "a perk"])[1])
			var owner: String = who.call(n.get("playerId"))
			return "🛡️ %s Plot Armour blocked %s" % ["Your" if owner == "You" else owner + "'s", what]
		"steal":
			return "🫳 Someone picked a pocket…"
		"bankrupt":
			return "💸 %s put a point in the pot" % who.call(n.get("playerId"))
		"earned":
			var how := str(n.get("how"))
			return "⚡ %s %s a perk%s" % [who.call(n.get("playerId")), "bought" if how == "shop" else "earned",
				" (two wins in a row)" if how == "streak" else (" (catch-up)" if how == "catchUp" else "")]
		"verdict":
			var flipped := bool(n.get("flipped", false))
			match str(n.get("vote")):
				"corrupt":
					return "💰 Corrupt! The point is taken back" if flipped else "💰 The table let the bribe stand"
				"overrule":
					return "📣 Overruled! The point flips" if flipped else "📣 The judge's pick stands"
				"appeal":
					return "⚖️ Objection sustained: the point flips" if flipped else "⚖️ Objection overruled"
	return ""


func mine() -> Dictionary:
	return {} if _watching else Room.chaos


func update_view(v: Dictionary, me_id: String, watching: bool, selected: Array) -> void:
	_view = v
	_me = me_id
	_watching = watching
	_selected = selected
	var c: Dictionary = v.get("chaos") if v.get("chaos") is Dictionary else {}
	visible = not c.is_empty()
	if c.is_empty():
		_seen = -1
		_close(_sheet)
		_close(_puppet)
		return
	var phase := str(v.get("phase"))
	var in_game := phase not in ["lobby", "gameOver"]
	_feed(c)
	_tell(v, phase)
	if c.get("event") == "hotPotato" and phase == "submitting" and v.get("deadline") != null and _fuse == null:
		_fuse_total = clampf(float(v.deadline) - Api.server_now(), 1000.0, 15000.0)
	_render_strip(c, in_game)
	_render_perk_button(in_game)
	_render_puppet(phase)

	var vote = c.get("vote")
	var voting: bool = phase == "vote" and vote is Dictionary
	_vote.visible = voting
	if voting:
		_vote.update_view(v, me_id, mine(), watching)
	if is_instance_valid(_sheet) and (not in_game or mine().is_empty()):
		_close(_sheet)


## The feed: a title card and a sting for each event, a toast for the rest. Notes from before we got here are skipped.
func _feed(c: Dictionary) -> void:
	var feed: Array = c.get("feed", []) if c.get("feed") is Array else []
	var top := 0
	for n in feed:
		top = maxi(top, int(n.get("seq", 0)))
	var mp := not (c.get("matchPoint", []) as Array).is_empty()
	if _seen < 0:
		_seen = top
		_match_point = mp
		return
	if mp and not _match_point:
		Sfx.sting("match_point")
	_match_point = mp
	for n in feed:
		if int(n.get("seq", 0)) <= _seen:
			continue
		match str(n.get("kind")):
			"event":
				_show_banner(str(n.get("event")))
				Sfx.sting("event")
				Pad.rumble(0.4, 0.3, 0.25)
			"steal", "bankrupt":
				Sfx.sting(str(n.kind))
		var text := note_text(n, _view, _me)
		if text != "":
			_toasts.append(text)
	_seen = maxi(_seen, top)


## Things only you are told, once a round.
func _tell(v: Dictionary, phase: String) -> void:
	var m := mine()
	if m.is_empty():
		return
	var rnd := int(v.get("round", 0))
	if m.get("peeked", false) and _told.get("peeked") != rnd:
		_told.peeked = rnd
		_toasts.append("👀 Someone peeked at your card")
	if m.get("puppetedBy") != null and _told.get("strings") != rnd:
		_told.strings = rnd
		_toasts.append("🎭 %s is choosing your card this round" % name_of(v, _me, m.puppetedBy))
	if m.get("peek") is Array and _told.get("peek") != rnd:
		_told.peek = rnd
		open_sheet()
	# the draft opens by itself, once
	if m.get("draft") is Array and not _drafted and phase not in ["lobby", "gameOver"]:
		_drafted = true
		open_sheet()
	elif not (m.get("draft") is Array):
		_drafted = false


func _show_banner(event: String) -> void:
	var e: Array = EVENTS.get(event, ["⚡", event.capitalize(), ""])
	_banner_title.text = "%s  %s" % [e[0], str(e[1]).to_upper()]
	_banner_text.text = e[2]
	_banner_until = _t + BANNER_S
	_banner.visible = true
	_banner.reset_size()
	_strip_key = ""
	if Prefs.get_value("reduceMotion"):
		_banner.modulate.a = 1.0
		return
	_banner.modulate.a = 0.0
	var tw := _banner.create_tween()
	tw.tween_interval(0.35)  # the card comes up first
	tw.tween_property(_banner, "modulate:a", 1.0, 0.25)
	tw.tween_interval(BANNER_S - 0.9)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.3)


func banner_showing() -> bool:
	return _banner.visible


## The round's chips, down the right under the clock: Hot Potato's fuse, the event, match point, the pot.
func _render_strip(c: Dictionary, in_game: bool) -> void:
	var event := str(c.get("event")) if c.get("event") != null else ""
	var fuse_on: bool = event == "hotPotato" and _view.get("phase") == "submitting" and _view.get("deadline") != null
	var mp: Array = c.get("matchPoint", []) if c.get("matchPoint") is Array else []
	var key := JSON.stringify([in_game, event, _banner.visible, fuse_on, mp, c.get("suddenDeath"), c.get("pot"), c.get("worth")])
	if key == _strip_key:
		return
	_strip_key = key
	for ch in _strip.get_children():
		ch.queue_free()
	_fuse = null
	if not in_game:
		return
	if fuse_on:
		_fuse = _make_fuse()
		_strip.add_child(_fuse)
	if event != "" and not _banner.visible:
		var e: Array = EVENTS.get(event, ["⚡", event.capitalize(), ""])
		var chip := _chip("%s %s" % [e[0], e[1]], STAMP_RED if event != "blackout" else UI.INK_2, UI.CARD)
		chip.tooltip_text = e[2]
		_strip.add_child(chip)
	if not (c.get("suddenDeath") is Array) and not mp.is_empty():
		var names := ", ".join(mp.map(func(id): return name_of(_view, _me, id)))
		var chip := _chip("🎯 Match point: %s" % names, UI.MUSTARD, UI.INK)
		chip.tooltip_text = "One point from winning"
		_strip.add_child(chip)
	if int(c.get("pot", 0)) > 0:
		var chip := _chip("🏺 Pot %d" % int(c.pot), UI.INK, UI.MUSTARD)
		chip.tooltip_text = "The next round's winner takes it"
		_strip.add_child(chip)


## A round-ended tag with a chip's edge.
func _chip(text: String, bg: Color, fg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UI.shadow(UI.pad(UI.box(bg, 999, 2, UI.BRASS), 13, 5), 8, 4, 0.35)
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_SHRINK_END
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.add_child(UI.label(text, 14, 800, fg))
	return p


## Hot Potato's fuse: a cord burning down to the bomb as the clock runs out.
func _make_fuse() -> Control:
	var f := Control.new()
	f.custom_minimum_size = Vector2(150, 30)
	f.size_flags_horizontal = Control.SIZE_SHRINK_END
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bomb := UI.label("💣", 22, 500, Color.WHITE)
	bomb.position = Vector2(0, -1)
	f.add_child(bomb)
	f.draw.connect(func():
		var left := clampf((float(_view.get("deadline", 0)) - Api.server_now()) / _fuse_total, 0.0, 1.0) if _view.get("deadline") != null else 0.0
		var from := Vector2(30, 16)
		var to := Vector2(30 + (f.size.x - 40) * left, 16)
		f.draw_line(from + Vector2(0, 2), Vector2(f.size.x - 10, 18), Color(0, 0, 0, 0.25), 5.0, true)
		if left > 0.0:
			f.draw_line(from, to, Color("#cbb892"), 5.0, true)
			f.draw_line(from, to, Color("#8a7350"), 1.5, true)
			var flick := 1.0 if Prefs.get_value("reduceMotion") else 0.8 + 0.2 * sin(_t * 37.0)
			f.draw_circle(to, 9.0 * flick, Color(1.0, 0.5, 0.1, 0.35))
			f.draw_circle(to, 5.0 * flick, Color(1.0, 0.8, 0.3))
			f.draw_circle(to, 2.5, Color.WHITE))
	return f


func _render_perk_button(in_game: bool) -> void:
	var m := mine()
	var on := in_game and not m.is_empty()
	_perk_button.visible = on
	_perk_glyph.modulate.a = 0.9 if on else 0.0
	if not on:
		return
	var draft: bool = m.get("draft") is Array
	var n := (m.get("perks", []) as Array).size()
	var key := "%s|%d" % [draft, n]
	if key == _perk_key:
		return
	_perk_key = key
	_perk_button.text = "PICK A PERK" if draft else ("%d PERK%s" % [n, "" if n == 1 else "S"])
	_perk_button.tooltip_text = "Your perks"
	_perk_button.reset_size()
	if _pulse and _pulse.is_valid():
		_pulse.kill()
	_perk_button.modulate = Color.WHITE
	if draft and not Prefs.get_value("reduceMotion"):
		_pulse = _perk_button.create_tween().set_loops()
		_pulse.tween_property(_perk_button, "modulate", Color(1.25, 1.25, 1.25), 0.5)
		_pulse.tween_property(_perk_button, "modulate", Color.WHITE, 0.5)


func can_open_sheet() -> bool:
	return visible and _perk_button.visible


func toggle_sheet() -> void:
	if is_instance_valid(_sheet):
		_sheet.close()
	else:
		open_sheet()


func open_sheet() -> void:
	if is_instance_valid(_sheet) or mine().is_empty() or not is_inside_tree():
		return
	_sheet = PerkSheet.new(_selected)
	Nav.show_modal(_sheet)


## Puppet Master: you choose which of three cards your target plays.
func _render_puppet(phase: String) -> void:
	var p = mine().get("puppet")
	var on: bool = p is Dictionary and phase == "submitting"
	if not on:
		_close(_puppet)
		return
	if is_instance_valid(_puppet):
		return
	_puppet = Modal.new("Choose %s's card" % name_of(_view, _me, p.get("target")), "🎭 Puppet Master", true, false)
	_puppet_clock = UI.label("", 14, 800, UI.ACCENT)
	_puppet.body.add_child(_puppet_clock)
	var row := UI.hbox(12)
	for card in p.get("cards", []):
		var b := UI.button("", "card", "md")
		b.text = str(card.get("text", ""))  # as written, not shouted
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(200, 150)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(card.get("id"))
		b.pressed.connect(func():
			Sfx.play("play")
			Room.perk({"puppet": id}))
		row.add_child(b)
	_puppet.body.add_child(row)
	var hint := UI.label("They'll know it was you. If it wins, the point is theirs.", 13, 600, UI.MUTED)
	_puppet.body.add_child(hint)
	_close(_sheet)
	Nav.show_modal(_puppet)


func _close(m: Variant) -> void:
	if is_instance_valid(m) and not m.is_queued_for_deletion():
		m.queue_free()


## In a vote you have a say in.
func voting() -> bool:
	return _vote.visible and _vote.can_vote()


func vote_panel() -> VotePanel:
	return _vote


## Placed by the game screen each frame: `base` is the line the banner stands on, `plate` your own plate.
func layout(base: float, plate: Rect2, top_right: float) -> void:
	var vp := get_viewport_rect().size
	_strip.size = _strip.get_combined_minimum_size()
	_strip.position = Vector2(vp.x - 18 - _strip.size.x, top_right).round()
	if _banner.visible:
		_banner.size = _banner.get_combined_minimum_size()
		_banner.position = Vector2((vp.x - _banner.size.x) / 2, base - _banner.size.y).round()
	if _perk_button.visible:
		_perk_button.size = _perk_button.get_combined_minimum_size()
		_perk_button.position = Vector2(plate.end.x + 12, plate.position.y + (plate.size.y - _perk_button.size.y) / 2 - 2).round()
		_perk_glyph.size = _perk_glyph.get_combined_minimum_size()
		_perk_glyph.position = Vector2(_perk_button.position.x + _perk_button.size.x + 8, _perk_button.position.y + (_perk_button.size.y - _perk_glyph.size.y) / 2).round()
	if _vote.visible:
		_vote.size = _vote.get_combined_minimum_size()
		_vote.position = Vector2((vp.x - _vote.size.x) / 2, base - _vote.size.y).round()


func _process(delta: float) -> void:
	_t += delta
	if _banner.visible and _t >= _banner_until:
		_banner.visible = false
		_strip_key = ""
		if not _view.is_empty():
			_render_strip(_view.get("chaos", {}), str(_view.get("phase")) not in ["lobby", "gameOver"])
	if _fuse:
		_fuse.queue_redraw()
	if is_instance_valid(_puppet) and mine().get("puppet") is Dictionary:
		_puppet_clock.text = "%ds to choose, or it's picked for you" % ceili(maxf(0.0, float(mine().puppet.get("until", 0)) - Api.server_now()) / 1000.0)
	# toasts one after another: UI.toast shows one at a time
	if not _toasts.is_empty() and _t >= _toast_at and is_inside_tree():
		_toast_at = _t + TOAST_GAP_S
		UI.toast_main(self, _toasts.pop_front())


## The stamps and chips on a played pile (laid on the foot of its card), or null when there's nothing on it.
static func stamps(sub: Dictionary, view: Dictionary, me_id: String) -> Control:
	var x = sub.get("chaos")
	if not (x is Dictionary) or (x as Dictionary).is_empty():
		return null
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var revealed: bool = view.get("phase") in ["reveal", "gameOver"]
	var add := func(c: Control): row.add_child(c)
	if x.get("chip", false):
		add.call(_token("🎲 ×2", UI.MUSTARD, UI.INK, "Double or Nothing"))
	if int(x.get("bribe", 0)) > 0:
		if revealed:
			add.call(_stamp("BRIBED", STAMP_GREEN, -4.0))
		else:
			add.call(_token("💰 %d" % int(x.bribe), STAMP_GREEN, UI.CARD, "A bribe: the judge keeps it if this wins"))
	if x.get("grudge") != null:
		var who := name_of(view, me_id, x.grudge)
		add.call(_token("✋ %s veto" % ("Your" if who == "You" else who + "'s"), UI.INK, UI.CARD, "They vetoed the prompt"))
	if x.get("stolenFrom") != null:
		var who := name_of(view, me_id, x.stolenFrom)
		add.call(_stamp("STOLEN from %s" % ("you" if who == "You" else who), STAMP_RED, -5.0))
	if x.get("puppetBy") != null:
		add.call(_token("🎭 %s" % name_of(view, me_id, x.puppetBy), UI.INK, UI.CARD, "Their card was chosen for them"))
	if x.get("burnt", false):
		add.call(_stamp("💣 BURNT", UI.INK, 3.0))
	if x.get("points") != null and int(x.points) != 0:
		var n := int(x.points)
		add.call(_token("+%d" % n if n > 0 else str(n), UI.MUSTARD if n > 0 else STAMP_RED, UI.INK if n > 0 else UI.CARD, "Points from this round"))
	if row.get_child_count() == 0:
		row.free()
		return null
	var w := 0.0
	for c in row.get_children():
		w += c.get_combined_minimum_size().x + 6
	row.set_meta("natural", minf(280.0, maxf(0.0, w - 6)))
	row.custom_minimum_size.x = row.get_meta("natural")
	return row


## A rubber stamp: inked capitals in a ruled box, knocked a little askew.
static func _stamp(text: String, ink: Color, tilt_deg: float) -> Control:
	var p := PanelContainer.new()
	var sb := UI.pad(UI.box(Color(UI.CARD, 0.94), 5, 3, ink), 8, 2)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text.to_upper(), 15, 900, ink, 80)
	l.add_theme_font_override("font", UI.font(900, 80, 2))
	p.add_child(l)
	p.rotation_degrees = tilt_deg
	p.resized.connect(func(): p.pivot_offset = p.size / 2)
	return p


## A small chip-shaped tag.
static func _token(text: String, bg: Color, fg: Color, tip: String) -> Control:
	var p := PanelContainer.new()
	var sb := UI.pad(UI.box(bg, 999, 2, UI.EDGE), 9, 2)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	p.add_theme_stylebox_override("panel", sb)
	p.tooltip_text = tip
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.add_child(UI.label(text, 13, 850, fg))
	return p


## What a plate shows for Chaos: [{text, tip}] for Plot Armour, perks held, and sitting out Sudden Death.
static func plate_badges(view: Dictionary, id: Variant) -> Array:
	var c = view.get("chaos")
	if not (c is Dictionary) or view.get("phase") in ["lobby", "gameOver"]:
		return []
	var out := []
	var n := int((c.get("held", {}) as Dictionary).get(id, 0))
	var armour: bool = (c.get("armour", []) as Array).has(id)
	if armour:
		out.append({"text": "🛡️", "tip": "Plot Armour: blocks the next attack"})
	if n > (1 if armour else 0):
		out.append({"text": "⚡%d" % (n - (1 if armour else 0)), "tip": "Perks held"})
	if c.get("suddenDeath") is Array and not (c.suddenDeath as Array).has(id):
		out.append({"text": "☠️", "tip": "Sitting out Sudden Death"})
	return out
