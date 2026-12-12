extends Control
## Room Temperature at the table (the web's src/screens/Temperature.tsx). The spotlight builds a
## line, everyone secretly predicts how the room will take it, then everyone taps their real
## reaction. The 3-D table is the classic one: table_view() dresses each phase up as the classic
## phase that lays the cards out the right way. The game screen (screens/game.gd) asks this for the
## table's view, its picks and its banner, and hands it clicks and keys while the room plays it.

signal changed  ## a pick changed: the table needs drawing again

const REACTIONS := ["laugh", "groan", "gasp", "silence"]  # shared/types.ts TEMP_REACTIONS
const LABELS := {"laugh": "Laugh", "groan": "Groan", "gasp": "Gasp", "silence": "Silence"}
const EMOJI := {"laugh": "😂", "groan": "😩", "gasp": "😮", "silence": "😶"}
const VERBS := {"laugh": "laughed", "groan": "groaned", "gasp": "gasped", "silence": "went quiet"}
const SILENCE_GREY := Color("#8a8fa0")
## The controller's face buttons, in the order of REACTIONS (A, B, X, Y).
const PAD_ACTIONS := ["rtr_select", "rtr_back", "rtr_favourite", "rtr_confirm"]

var callout  ## the game screen's banner (screens/game/callout.gd)

# building the line (the spotlight, during the Pitch)
var choice := -1  ## which of the three prompts
var step := "prompt"  ## "prompt", then "cards"
var picked: Array = []  ## the hand cards for the line, in order
var cursor := -1  ## the controller cursor over your hand while you pick the line's answer
var _round_key := ""
var _busy := false

# the HUD
var _stage: VBoxContainer  ## bottom centre: the four reactions, or the Read
var _pad: HBoxContainer
var _buttons := {}
var _count: Label
var _read: Control
var _read_key := ""
var _gain: Label
var _dock: VBoxContainer  ## bottom right while building the line
var _dock_key := ""
var _go: Button
var _stage_key := ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage = UI.vbox(10)
	_stage.alignment = BoxContainer.ALIGNMENT_END
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	_dock = UI.vbox(8)
	_dock.alignment = BoxContainer.ALIGNMENT_END
	_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dock)


# ---------------------------------------------------------------- state


func active() -> bool:
	return Room.is_temperature() and Room.phase() in ["pitch", "predict", "react", "read"]


func _choices() -> Array:
	var c = Room.temp.get("choices")
	return c if c is Array else []


## You're the spotlight and your three prompts are here.
func pitching() -> bool:
	return not Room.watching and Room.phase() == "pitch" and Room.is_judge() and not _choices().is_empty()


func _playing() -> bool:
	var me := Room.me()
	return not Room.watching and not me.is_empty() and not bool(me.get("waiting", false))


func _pick() -> int:
	var c := _choices()
	return int(c[choice].get("pick", 1)) if choice >= 0 and choice < c.size() else 1


## A new round or phase: picks that no longer apply go.
func sync() -> void:
	var v := Room.view
	var rk := "%s-%s" % [v.get("round"), v.get("phase")]
	if rk != _round_key:
		_round_key = rk
		choice = -1
		step = "prompt"
		picked = []
		cursor = -1
	picked = picked.filter(func(id): return Room.hand.any(func(c): return c.id == id))
	_render()


## The view the 3-D table draws.
func table_view() -> Dictionary:
	var v := Room.view.duplicate()
	var t := Room.temp_view()
	var phase := Room.phase()
	v.submissions = []
	if phase == "pitch":
		if pitching() and step == "cards" and choice >= 0:
			# your hand comes up to pick the line's answer, the prompt beside it
			v.phase = "submitting"
			v.prompt = _choices()[choice]
			v.czarId = null
			v.promptChoices = []
			v.players = (v.get("players", []) as Array).map(func(p):
				var q: Dictionary = p.duplicate()
				q.submitted = false
				return q)
		else:
			# the three prompts: face up for the spotlight, face down for everyone else
			v.phase = "choosing"
			v.prompt = null
			if pitching():
				v.promptChoices = _choices()
			else:
				var r := int(v.get("round", 0))
				v.promptChoices = [0, 1, 2].map(func(i): return {"id": "tc-%d-%d" % [r, i], "text": "", "pick": 1})
			v.czarId = t.get("spotlightId")
			# everyone's hand stays down while the spotlight builds the line
			v.players = (v.get("players", []) as Array).map(func(p):
				var q: Dictionary = p.duplicate()
				q.submitted = true
				return q)
	elif t.get("line") is Dictionary and phase in ["predict", "react", "read"]:
		# the line: the prompt pinned on the left, its answer big in the middle, hands put away
		v.phase = "judging"
		v.prompt = t.line.get("prompt")
		v.promptChoices = []
		v.czarId = null
		v.submissions = [{"index": 0, "cards": t.line.get("cards", []), "playerId": t.get("spotlightId"), "reactions": {}, "favouritedBy": []}]
	else:
		v.promptChoices = []
	return v


func selected() -> Array:
	return picked if pitching() and step == "cards" else []


func judge_pick() -> int:
	return choice if pitching() and step == "prompt" else -1


## The hand card under the controller cursor while you pick the line's answer.
func pointed() -> String:
	if pitching() and step == "cards" and cursor >= 0 and cursor < Room.hand.size():
		return str(Room.hand[cursor].id)
	return ""


## The top of your hand as a share of the window's height.
func hand_line() -> float:
	if pitching() and step == "cards":
		return 0.21
	return 0.0825 if Room.phase() == "pitch" and not Room.hand.is_empty() else 0.0


# ---------------------------------------------------------------- moves


func _choose(i: int) -> void:
	if not pitching() or step != "prompt" or i < 0 or i >= _choices().size():
		return
	Sfx.play("select")
	choice = i
	_changed()


func _toggle(id: String) -> void:
	if not pitching() or step != "cards":
		return
	Sfx.play("select")
	if picked.has(id):
		picked.erase(id)
	elif _pick() == 1:
		picked = [id]
	else:
		picked.append(id)
		while picked.size() > _pick():
			picked.pop_front()
	_changed()


func back() -> void:
	if not pitching() or step != "cards":
		return
	Sfx.play("back")
	step = "prompt"
	picked = []
	cursor = -1
	_changed()


func confirm(ids: Array = []) -> void:
	if not pitching() or choice < 0 or _busy:
		return
	if step == "prompt":
		Sfx.play("play")
		step = "cards"
		cursor = -1
		_changed()
		return
	var line := ids if not ids.is_empty() else picked
	if line.size() != _pick():
		return
	Sfx.play("play")
	_busy = true
	_render()
	await Room.pitch(choice, line.duplicate())
	_busy = false
	_render()


func react(r: String) -> void:
	if not _playing():
		return
	var phase := Room.phase()
	if phase == "predict":
		if Room.temp.get("predicted") == r:
			return
		Sfx.play("select")
		Room.predict(r)
	elif phase == "react":
		if Room.temp.get("reacted") == r:
			return
		Sfx.play("play")
		Room.tap(r)


func _changed() -> void:
	_render()
	changed.emit()


## A card on the table was clicked (double: a quick second click).
func on_card(key: String, spec: Dictionary, double: bool) -> void:
	if key.begins_with("choice-"):
		var i := int(spec.get("index", -1))
		if double and Prefs.get_value("doubleClickPlay") and pitching() and step == "prompt":
			choice = i
			confirm()
		else:
			_choose(i)
	elif Room.hand.any(func(c): return c.id == key):
		if double and Prefs.get_value("doubleClickPlay") and pitching() and step == "cards" and _pick() == 1:
			confirm([key])
		else:
			_toggle(key)


func move_cursor(d: int) -> void:
	if not pitching():
		return
	if step == "prompt":
		var n := _choices().size()
		_choose(clampi((choice if choice >= 0 else (-1 if d > 0 else n)) + d, 0, n - 1))
	elif not Room.hand.is_empty():
		cursor = (0 if d > 0 else Room.hand.size() - 1) if cursor < 0 else clampi(cursor + d, 0, Room.hand.size() - 1)
		Sfx.play("hover")
		changed.emit()


## Keys 1–4 react (and the controller's A B X Y); while building a line 1–9 pick, Enter confirms,
## Backspace goes back to the prompts. True when the event was used.
func handle_input(event: InputEvent) -> bool:
	var phase := Room.phase()
	if phase in ["predict", "react"]:
		if event is InputEventKey and event.keycode >= KEY_1 and event.keycode <= KEY_4:
			react(REACTIONS[event.keycode - KEY_1])
			return true
		if event is InputEventJoypadButton:
			for i in PAD_ACTIONS.size():
				if event.is_action_pressed(PAD_ACTIONS[i]):
					react(REACTIONS[i])
					return true
		return false
	if not pitching():
		return false
	if event is InputEventKey and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		var n: int = event.keycode - KEY_1
		if step == "prompt":
			_choose(n)
		elif n < Room.hand.size():
			_toggle(Room.hand[n].id)
		return true
	if event.is_action_pressed("rtr_select"):
		if step == "prompt":
			_choose(maxi(choice, 0))
		elif cursor >= 0 and cursor < Room.hand.size():
			_toggle(Room.hand[cursor].id)
		else:
			move_cursor(1)
		return true
	if event.is_action_pressed("rtr_confirm"):
		if step == "cards" and picked.is_empty() and _pick() == 1 and pointed() != "":
			confirm([pointed()])
		else:
			confirm()
		return true
	if event.is_action_pressed("rtr_back"):
		back()
		return true
	return false


## The button hints for the keyboard / controller (the game screen shows them).
func hints() -> Array:
	if pitching():
		if step == "prompt":
			return [["move", "Pick"], ["rtr_confirm", "Use prompt"]]
		return [["move", "Move"], ["rtr_select", "Pick"], ["rtr_confirm", "Pitch"], ["rtr_back", "Other prompt"]]
	return []


# ---------------------------------------------------------------- drawing


func _render() -> void:
	visible = active()
	if not visible:
		if callout:
			callout.show_banner("", "", "", false)
		return
	var b := banner()
	if callout:
		callout.show_banner(b[0], b[1], b[2], Prefs.get_value("tableHints"))
	_render_stage()
	_render_dock()


## The phase banner: [big, tone, small].
func banner() -> Array:
	var v := Room.view
	var t := Room.temp_view()
	var me_id := Auth.my_id()
	var spot := Room.player(t.get("spotlightId"))
	var is_spot: bool = not Room.watching and t.get("spotlightId") == me_id
	var who := "Someone"
	if not spot.is_empty():
		who = "You" if is_spot else str(spot.get("name", "Someone"))
	var phase := Room.phase()
	if phase == "pitch":
		if pitching():
			if step == "prompt":
				return ["Build your line: pick a prompt", "mustard", "Then the card that goes with it. Everyone predicts how the room takes it."]
			var pick := _pick()
			return ["Pick %d cards for your line" % pick if pick > 1 else "Pick a card for your line", "mustard", ""]
		return ["%s %s building a line" % [who, "are" if is_spot else "is"], "", ""]
	if phase == "predict":
		var small := "Your own read counts double." if is_spot else "Secret until the Read. Points for each player who reacts the way you said."
		if not _playing():
			return ["Everyone's predicting", "", small]
		if Room.temp.get("predicted") != null:
			return ["Locked in. Change it any time before the React.", "", small]
		return ["How will the room react?", "accent", small]
	if phase == "react":
		if not _playing():
			return ["The room is reacting", "", ""]
		if Room.temp.get("reacted") != null:
			return ["Got it. You can still change it.", "", "No tap counts as Silence."]
		return ["React! Tap your honest reaction", "accent", "No tap counts as Silence."]
	if phase == "read":
		var counts = t.get("counts")
		if counts is Dictionary:
			var top := 0
			for r in REACTIONS:
				top = maxi(top, int(counts.get(r, 0)))
			var tops := REACTIONS.filter(func(r): return int(counts.get(r, 0)) == top)
			var at := ""
			if not spot.is_empty():
				at = " at your line" if is_spot else " at %s's line" % spot.get("name", "")
			var big: String = ("The room %s" % VERBS[tops[0]] if tops.size() == 1 else "The room was split") + at
			return [big, "", ""]
	return ["", "", ""]


## Bottom centre: the four reactions while predicting and reacting, the Read after.
func _render_stage() -> void:
	var phase := Room.phase()
	var key := "%s|%s|%s" % [phase, Room.view.get("round"), Pad.last_input]
	if key != _stage_key:
		_stage_key = key
		for c in _stage.get_children():
			c.queue_free()
		_buttons = {}
		_pad = null
		_count = null
		_read = null
		_read_key = ""
		if phase in ["predict", "react"]:
			_pad = UI.hbox(10)
			_pad.alignment = BoxContainer.ALIGNMENT_CENTER
			for i in REACTIONS.size():
				var r: String = REACTIONS[i]
				var b := _reaction_button(r, i)
				_buttons[r] = b
				_pad.add_child(b)
			_stage.add_child(_pad)
			_count = UI.label("", 12, 750, Color(UI.PAPER, 0.85))
			_count.add_theme_stylebox_override("normal", UI.pad(UI.box(Color(10 / 255.0, 14 / 255.0, 20 / 255.0, 0.82), 8), 10, 4))
			_count.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_stage.add_child(_count)
			if phase == "react" and not Prefs.get_value("reduceMotion"):
				for i in _pad.get_child_count():
					var b: Control = _pad.get_child(i)
					b.modulate.a = 0
					var tw := b.create_tween()
					tw.tween_interval(0.04 * i)
					tw.tween_property(b, "modulate:a", 1.0, 0.25)
	if _pad:
		var mine = Room.temp.get("predicted" if phase == "predict" else "reacted")
		for r in _buttons:
			_buttons[r].disabled = not _playing()
			style_reaction(_buttons[r], r, mine == r)
		var t := Room.temp_view()
		var ids: Array = t.get("predicted" if phase == "predict" else "reacted", [])
		var active_n := (Room.view.get("players", []) as Array).filter(func(p): return not p.get("waiting", false)).size()
		var text := "%s %d/%d" % ["Predicted" if phase == "predict" else "Tapped", ids.size(), active_n]
		if phase == "react" and int(t.get("crowdTaps", 0)) > 0:
			text += "  ·  Audience %d" % int(t.crowdTaps)
		_count.text = text
	if phase == "read":
		var t := Room.temp_view()
		var rk := JSON.stringify([t.get("counts"), t.get("crowdCounts"), t.get("results")])
		if rk != _read_key and t.get("counts") is Dictionary:
			_read_key = rk
			if _read:
				_read.queue_free()
			_read = _read_panel(t)
			_stage.add_child(_read)
			var mine := _my_result(t)
			if not mine.is_empty() and int(mine.get("points", 0)) > 0:
				_gain_pop(int(mine.points))


func _my_result(t: Dictionary) -> Dictionary:
	for r in (t.get("results", []) if t.get("results") is Array else []):
		if r.get("id") == Auth.my_id():
			return r
	return {}


func _reaction_button(r: String, i: int) -> Button:
	var b := Button.new()
	b.set_meta("sfx", "none")
	b.custom_minimum_size = Vector2(128, 92)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_NONE
	var col := UI.vbox(2)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var em := UI.label(EMOJI[r], 32, 500, UI.INK)
	em.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	em.name = "Em"
	col.add_child(em)
	var lb := UI.label(LABELS[r].to_upper(), 15, 870, UI.INK, 80)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.name = "Lb"
	col.add_child(lb)
	b.add_child(col)
	# the key or button that taps it, in the corner
	if Prefs.get_value("tableHints") and _playing():
		var hint: Control
		if Pad.last_input == "pad":
			hint = Glyph.new(PAD_ACTIONS[i], 20)
		elif Pad.last_input == "keyboard":
			hint = UI.label(str(i + 1), 11, 800, Color(UI.INK, 0.55))
		if hint:
			hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hint.position = Vector2(104, 6)
			b.add_child(hint)
	b.pressed.connect(react.bind(r))
	b.mouse_entered.connect(func():
		if not b.disabled:
			var e := b.find_child("Em", true, false) as Control
			if e:
				e.pivot_offset = e.size / 2
				e.create_tween().tween_property(e, "scale", Vector2(1.15, 1.15), 0.15))
	b.mouse_exited.connect(func():
		var e := b.find_child("Em", true, false) as Control
		if e:
			e.create_tween().tween_property(e, "scale", Vector2.ONE, 0.15))
	return b


static func reaction_color(r: String) -> Color:
	match r:
		"laugh":
			return UI.MUSTARD
		"groan":
			return UI.TEAL
		"gasp":
			return UI.ACCENT
	return SILENCE_GREY


## .temp-btn: card white with an ink lift; picked, it fills with its reaction's colour.
static func style_reaction(b: Button, r: String, on: bool) -> void:
	var key := "%s|%s" % [on, b.disabled]
	if b.get_meta("look", "") == key:
		return
	b.set_meta("look", key)
	var bg := reaction_color(r) if on else UI.CARD
	var lift := 9 if on else 6
	var normal := UI.box(bg, 16, 3, UI.INK, lift)
	if on:
		normal.shadow_color = Color(UI.CARD, 0.9)
		normal.shadow_size = 4
	var hover := UI.box(bg if on else UI.CARD.darkened(0.03), 16, 3, UI.INK, 9)
	var pressed := UI.box(bg, 16, 3, UI.INK, 2)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("hover_pressed", pressed)
	b.add_theme_stylebox_override("disabled", UI.box(Color(UI.CARD, 0.6), 16, 3, UI.INK, 6))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var fg := UI.CARD if on and r in ["groan", "gasp"] else UI.INK
	var lb := b.find_child("Lb", true, false) as Label
	if lb:
		lb.add_theme_color_override("font_color", fg)


## The Read: how the room really took the line, and how everyone's prediction did.
func _read_panel(t: Dictionary) -> Control:
	var counts: Dictionary = t.counts
	var crowd = t.get("crowdCounts")
	var mine := _my_result(t)
	var panel := PanelContainer.new()
	var sb := UI.box(UI.CARD, 20, 3, UI.INK, 6)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size.x = minf(560.0, get_viewport_rect().size.x - 32)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UI.vbox(8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)
	var eyebrow := UI.label("THE READ", 11, 850, UI.ACCENT)
	eyebrow.add_theme_font_override("font", UI.font(850, 100, 2))
	col.add_child(eyebrow)
	var top := 1
	for r in REACTIONS:
		top = maxi(top, int(counts.get(r, 0)))
	var crowd_total := 0
	if crowd is Dictionary:
		for r in REACTIONS:
			crowd_total += int(crowd.get(r, 0))
	for r in REACTIONS:
		var row := UI.hbox(8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var em := UI.label(EMOJI[r], 20, 500, UI.INK)
		em.custom_minimum_size.x = 28
		row.add_child(em)
		var track := Panel.new()
		track.custom_minimum_size = Vector2(0, 16)
		track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, 0.08), 8, 2 if mine.get("predicted") == r else 0, UI.INK))
		var share := float(counts.get(r, 0)) / float(top)
		var crowd_share := float(crowd.get(r, 0)) / float(crowd_total) if crowd_total > 0 else 0.0
		var fill := Panel.new()
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fill.add_theme_stylebox_override("panel", UI.box(reaction_color(r), 8))
		track.add_child(fill)
		var crowd_bar := Panel.new()
		crowd_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		crowd_bar.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, 0.45), 2))
		crowd_bar.visible = crowd_total > 0
		track.add_child(crowd_bar)
		# the bars grow in once the track has its width
		track.resized.connect(func():
			fill.size = Vector2(track.size.x * share, track.size.y)
			crowd_bar.position = Vector2(0, track.size.y - 4)
			crowd_bar.size = Vector2(track.size.x * crowd_share, 4))
		if not Prefs.get_value("reduceMotion"):
			fill.scale.x = 0
			fill.create_tween().tween_property(fill, "scale:x", 1.0, 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		row.add_child(track)
		var n := UI.label(str(int(counts.get(r, 0))), 15, 870, UI.INK)
		n.custom_minimum_size.x = 22
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(n)
		col.add_child(row)
	if crowd_total > 0:
		var parts := []
		for r in REACTIONS:
			if int(crowd.get(r, 0)) > 0:
				parts.append("%d %s" % [int(crowd[r]), "silent" if r == "silence" else r + ("" if int(crowd[r]) == 1 else "s")])
		col.add_child(UI.label("Audience: " + ", ".join(parts), 12, 700, UI.MUTED))
	# everyone's prediction and points
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 6)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var results: Array = (t.get("results", []) if t.get("results") is Array else []).duplicate()
	results.sort_custom(func(a, b): return int(a.points) > int(b.points))
	for r in results:
		chips.add_child(_chip(r, t))
	col.add_child(chips)
	if not Prefs.get_value("reduceMotion"):
		panel.modulate.a = 0
		panel.create_tween().tween_property(panel, "modulate:a", 1.0, 0.3)
	return panel


func _chip(r: Dictionary, t: Dictionary) -> Control:
	var me: bool = r.get("id") == Auth.my_id()
	var scored := int(r.get("points", 0)) > 0
	var p := PanelContainer.new()
	var sb := UI.box(Color(UI.MUSTARD, 0.22) if scored else Color(0, 0, 0, 0), 999, 2 if me else 1, UI.ACCENT if me else (UI.INK if scored else Color(UI.INK, 0.25)))
	p.add_theme_stylebox_override("panel", UI.pad(sb, 9, 3))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := UI.hbox(5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pl := Room.player(r.get("id"))
	row.add_child(UI.label("You" if me else str(pl.get("name", "?")), 12, 800, UI.INK))
	var pred = r.get("predicted")
	row.add_child(UI.label(EMOJI.get(str(pred), "–") if pred != null else "–", 13, 500, UI.INK))
	if r.get("id") == t.get("spotlightId"):
		row.add_child(UI.label("×2", 11, 850, UI.ACCENT))
	row.add_child(UI.label("+%d" % int(r.get("points", 0)), 12, 870, UI.INK))
	if r.get("clean", false):
		var tag := PanelContainer.new()
		tag.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.MUSTARD, 6), 6, 1))
		var tl := UI.label("CLEAN READ", 9, 850, UI.INK)
		tl.add_theme_font_override("font", UI.font(850, 100, 1))
		tag.add_child(tl)
		row.add_child(tag)
	p.add_child(row)
	return p


## "+3" popping up over the Read.
func _gain_pop(n: int) -> void:
	if _gain:
		_gain.queue_free()
	_gain = UI.label("+%d" % n, 34, 900, UI.MUSTARD)
	_gain.add_theme_color_override("font_outline_color", UI.INK)
	_gain.add_theme_constant_override("outline_size", 6)
	_gain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_gain)
	_gain.set_meta("at", Time.get_ticks_msec())
	if not Prefs.get_value("reduceMotion"):
		_gain.pivot_offset = _gain.get_combined_minimum_size() / 2
		_gain.scale = Vector2(0.4, 0.4)
		_gain.create_tween().tween_property(_gain, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Bottom right while building the line: "Other prompt" and the big button.
func _render_dock() -> void:
	var key := "%s|%s" % [pitching(), step]
	if key != _dock_key:
		_dock_key = key
		for c in _dock.get_children():
			c.queue_free()
		_go = null
		if pitching():
			if step == "cards":
				var other := UI.button("Other prompt", "card", "md", "back")
				other.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
				other.size_flags_horizontal = Control.SIZE_SHRINK_END
				other.pressed.connect(back)
				_dock.add_child(other)
			_go = UI.button("Use this prompt" if step == "prompt" else "Pitch it", "mustard", "lg", "play")
			_go.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_go.set_meta("sfx", "none")
			_go.size_flags_horizontal = Control.SIZE_SHRINK_END
			_go.pressed.connect(func(): confirm())
			_dock.add_child(_go)
	if _go:
		var ready := choice >= 0 if step == "prompt" else picked.size() == _pick()
		_go.disabled = not ready or _busy
		_go.modulate.a = 1.0 if not _go.disabled else 0.55


func _process(_d: float) -> void:
	if not visible:
		return
	var vp := get_viewport_rect().size
	_stage.size = _stage.get_combined_minimum_size()
	_stage.position = Vector2((vp.x - _stage.size.x) / 2, vp.y - 20 - _stage.size.y).round()
	_dock.size = _dock.get_combined_minimum_size()
	_dock.position = Vector2(vp.x - 26 - _dock.size.x, vp.y * (1.0 - hand_line()) - 14 - _dock.size.y).round()
	if _gain and is_instance_valid(_gain):
		if _read and is_instance_valid(_read):
			var r := _read.get_global_rect()
			_gain.position = Vector2(r.end.x - _gain.size.x + 10, r.position.y - _gain.size.y + 12)
		if Time.get_ticks_msec() - int(_gain.get_meta("at", 0)) > 5000:
			_gain.queue_free()
			_gain = null


## Where the button hints sit: over the reactions while they're up, or over the Pitch buttons.
func hints_bottom(default_y: float) -> float:
	if _pad and is_instance_valid(_pad):
		return _stage.position.y - 6
	if _dock.get_child_count() > 0:
		return _dock.position.y
	return default_y


## Where the banner sits: above the reactions or the Read, or just above your hand.
func banner_bottom(default_y: float) -> float:
	if _stage.get_child_count() > 0 and Room.phase() in ["predict", "react", "read"]:
		return _stage.position.y - 12
	return default_y
