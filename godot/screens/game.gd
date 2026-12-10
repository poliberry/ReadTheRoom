extends Control
## A game in progress: the 3D table, with the players, prompts and controls drawn over it.

var _table: Table3D
var _viewport: Viewport
var _players_row: HBoxContainer
var _banner: PanelContainer
var _banner_text: Label
var _timer: Label
var _timer_box: PanelContainer
var _play: Button
var _stats: Label
var _answer: PanelContainer
var _answer_who: Label
var _answer_text: RichTextLabel
var _over: Control
var _status: Label

var _selected: Array = []
var _judge_pick := -1
var _shown_version := -1
var _shown_hand := ""


func _ready() -> void:
	# The table renders straight into the window, at the window's full resolution (a sub-viewport
	# would render at the 2D layout's size and be scaled up, which goes soft on big screens).
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = get_viewport()
	_viewport.physics_object_picking = true
	var q: String = Prefs.get_value("quality")
	_viewport.msaa_3d = Viewport.MSAA_4X if q == "high" else (Viewport.MSAA_2X if q == "medium" else Viewport.MSAA_DISABLED)
	_table = Table3D.new()
	add_child(_table)
	_table.camera.make_current()
	_table.card_clicked.connect(_on_card)

	_build_hud()
	Room.updated.connect(_refresh)
	Room.failed.connect(func(msg): UI.toast(self, msg, true))
	_refresh()


func _build_hud() -> void:
	var hud := Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)

	# top left: leave, room code, connection
	var tl := UI.hbox(10)
	tl.position = Vector2(18, 16)
	var leave := UI.icon_button("pause", "Leave the game")
	leave.pressed.connect(_confirm_leave)
	tl.add_child(leave)
	var code := UI.slab(8, 10)
	code.add_child(UI.label(Room.code, 14, 850, UI.PAPER, 100))
	code.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tl.add_child(code)
	_status = UI.label("", 12, 800, UI.MUSTARD)
	tl.add_child(_status)
	hud.add_child(tl)

	# top middle: the players
	_players_row = UI.hbox(10)
	_players_row.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_players_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_players_row.position.y = 14
	_players_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hud.add_child(_players_row)

	# what's happening now
	_banner = PanelContainer.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.position.y = 100
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_text = UI.label("", 26, 850, UI.CARD, 80)
	_banner.add_child(_banner_text)
	hud.add_child(_banner)

	# top right: the clock
	_timer_box = PanelContainer.new()
	_timer_box.custom_minimum_size = Vector2(54, 54)
	_timer_box.add_theme_stylebox_override("panel", UI.box(UI.CARD, 27, 3, UI.INK))
	_timer_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_timer_box.position = Vector2(-74, 18)
	_timer = UI.label("", 20, 850, UI.ACCENT, 85)
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timer_box.add_child(_timer)
	hud.add_child(_timer_box)

	# bottom left: deck counts and the round
	_stats = UI.label("", 12, 700, Color(UI.PAPER, 0.75))
	var stats_box := UI.slab(6, 8)
	stats_box.add_child(_stats)
	stats_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	stats_box.position = Vector2(24, -42)
	hud.add_child(stats_box)

	# bottom right: play / pick
	_play = UI.button("Play card", "primary", "xl", "play")
	_play.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_play.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_play.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_play.position = Vector2(-28, -40)
	_play.pressed.connect(_confirm)
	hud.add_child(_play)

	# bottom middle: the winning sentence after the judge picks
	_answer = UI.paper(18, 18)
	_answer.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_answer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_answer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_answer.position.y = -30
	_answer.custom_minimum_size.x = 720
	var acol := UI.vbox(8)
	_answer_who = UI.eyebrow("", UI.INK)
	_answer_who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	acol.add_child(_answer_who)
	_answer_text = RichTextLabel.new()
	_answer_text.bbcode_enabled = true
	_answer_text.fit_content = true
	_answer_text.scroll_active = false
	_answer_text.custom_minimum_size.x = 680
	_answer_text.add_theme_font_override("normal_font", UI.font(750))
	_answer_text.add_theme_font_override("bold_font", UI.font(850))
	_answer_text.add_theme_font_size_override("normal_font_size", 22)
	_answer_text.add_theme_font_size_override("bold_font_size", 22)
	_answer_text.add_theme_color_override("default_color", UI.INK)
	acol.add_child(_answer_text)
	_answer.add_child(acol)
	hud.add_child(_answer)


func _process(_delta: float) -> void:
	# the clock
	var deadline = Room.view.get("deadline")
	if deadline == null:
		_timer_box.visible = false
	else:
		var left := int(ceil((float(deadline) - Api.server_now()) / 1000.0))
		_timer_box.visible = left >= 0
		_timer.text = str(maxi(left, 0))


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k: int = event.keycode
	if k == KEY_ENTER or k == KEY_KP_ENTER:
		_confirm()
	elif k == KEY_ESCAPE:
		_selected.clear()
		_judge_pick = -1
		_render()
	elif k >= KEY_0 and k <= KEY_9:
		var n := 9 if k == KEY_0 else k - KEY_1
		var phase := Room.phase()
		if phase == "choosing" and Room.is_judge():
			if n < Room.view.get("promptChoices", []).size():
				Room.choose_prompt(n)
		elif phase == "judging" and Room.is_judge():
			if n < Room.view.get("submissions", []).size():
				_judge_pick = n
				_render()
		elif n < Room.hand.size():
			_toggle(Room.hand[n].id)


# ---------------------------------------------------------------- moves


func _pick_count() -> int:
	var p = Room.view.get("prompt")
	return int(p.get("pick", 1)) if p is Dictionary else 1


func _can_play() -> bool:
	return Room.phase() == "submitting" and not Room.is_judge() and not bool(Room.me().get("submitted", false)) and not bool(Room.me().get("waiting", false))


func _toggle(card_id: String) -> void:
	if not _can_play():
		return
	if _selected.has(card_id):
		_selected.erase(card_id)
	else:
		_selected.append(card_id)
		while _selected.size() > _pick_count():
			_selected.pop_front()
	_render()


func _on_card(spec: Dictionary) -> void:
	var phase := Room.phase()
	var key: String = spec.get("key", "")
	if phase == "choosing" and key.begins_with("choice-"):
		Room.choose_prompt(int(spec.get("index", 0)))
	elif phase == "judging" and key.begins_with("pile-"):
		var i := int(spec.get("index", -1))
		if _judge_pick == i:
			_confirm()
		else:
			_judge_pick = i
			_render()
	elif phase == "submitting":
		_toggle(key)


func _confirm() -> void:
	var phase := Room.phase()
	if phase == "submitting" and _can_play() and _selected.size() == _pick_count():
		var ids := _selected.duplicate()
		_selected.clear()
		Room.submit(ids)
	elif phase == "judging" and Room.is_judge() and _judge_pick >= 0:
		var i := _judge_pick
		_judge_pick = -1
		Room.judge(i)
	elif phase == "gameOver":
		Room.rematch()


func _confirm_leave() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = "Leave this game? Bots will take your seat."
	dlg.ok_button_text = "Leave"
	add_child(dlg)
	dlg.confirmed.connect(Room.leave)
	dlg.popup_centered()


# ---------------------------------------------------------------- drawing


func _refresh() -> void:
	var v := Room.view
	if v.is_empty():
		return
	var version := int(v.get("version", 0))
	var hand_key := ",".join(Room.hand.map(func(c): return c.id))
	if version != _shown_version:
		# a new phase or round clears picks that no longer apply
		if Room.phase() != "submitting":
			_selected.clear()
		if Room.phase() != "judging":
			_judge_pick = -1
	_selected = _selected.filter(func(id): return Room.hand.any(func(c): return c.id == id))
	_shown_version = version
	_shown_hand = hand_key
	_render()


func _render() -> void:
	var v := Room.view
	if v.is_empty():
		return
	_table.show_state(v, Room.hand, Auth.my_id(), Room.submitted, _selected, _judge_pick)
	_render_players(v)
	_render_banner(v)
	var settings: Dictionary = v.get("settings", {})
	_stats.text = "%d prompts   %d answers   First to %d   Round %d" % [int(v.get("promptsLeft", 0)), int(v.get("responsesLeft", 0)), int(settings.get("pointsToWin", 7)), int(v.get("round", 0))]
	_status.text = "RECONNECTING…" if Room.connection == "reconnecting" else ""

	var phase := Room.phase()
	var pick := _pick_count()
	if phase == "submitting" and _can_play():
		_play.visible = true
		_play.text = ("Play %d cards" % pick if pick > 1 else "Play card").to_upper()
		_play.disabled = _selected.size() != pick
	elif phase == "judging" and Room.is_judge():
		_play.visible = true
		_play.text = "PICK THE WINNER"
		_play.disabled = _judge_pick < 0
	else:
		_play.visible = false
	_render_answer(v)
	_render_game_over(v)


func _render_players(v: Dictionary) -> void:
	for c in _players_row.get_children():
		c.queue_free()
	for p in v.get("players", []):
		_players_row.add_child(_player_chip(p, v))


func _player_chip(p: Dictionary, v: Dictionary) -> Control:
	var judge: bool = p.id == v.get("czarId")
	var me: bool = p.id == Auth.my_id()
	var won: bool = v.get("phase") in ["reveal", "gameOver"] and p.id == v.get("roundWinnerId")
	var bg := UI.CARD if judge else UI.SLAB
	var edge := UI.MUSTARD if won else (UI.INK if judge else Color(UI.PAPER, 0.35 if me else 0.14))
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", UI.pad(UI.box(bg, 12, 3 if won else 2, edge), 8, 6))
	var row := UI.hbox(8)
	row.add_child(UI.avatar(p, 32))
	var text := UI.vbox(-2)
	var fg := UI.INK if judge else UI.PAPER
	var name := UI.label("You" if me else str(p.name), 14, 800, fg)
	name.custom_minimum_size.x = 64
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(name)
	var line := ""
	var line_color := Color(fg, 0.6)
	if judge:
		line = "Judge"
		line_color = UI.ACCENT
	elif p.get("waiting", false):
		line = "Next round"
	elif v.get("phase") == "submitting":
		line = "✓ Played" if p.get("submitted", false) else "Choosing…"
		if p.get("submitted", false):
			line_color = Color("#7fd19b")
	elif won:
		line = "+1 point"
		line_color = UI.MUSTARD
	text.add_child(UI.label(line, 11, 700, line_color))
	row.add_child(text)
	var score := PanelContainer.new()
	score.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 6, 2, UI.INK), 7, 0))
	score.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	score.add_child(UI.label(str(int(p.get("score", 0))), 16, 850, UI.INK, 90))
	row.add_child(score)
	chip.add_child(row)
	return chip


func _render_banner(v: Dictionary) -> void:
	var phase := str(v.get("phase"))
	var judge := Room.is_judge()
	var text := ""
	var color := UI.ACCENT
	var czar: Dictionary = Room.player(v.get("czarId"))
	var czar_name := str(czar.get("name", "The judge"))
	match phase:
		"choosing":
			text = "Pick this round's prompt" if judge else "%s is picking the prompt" % czar_name
		"submitting":
			if judge:
				text = "You're the judge"
				color = UI.MUSTARD
			elif Room.me().get("submitted", false):
				text = "Waiting for the others"
				color = UI.INK_3
			else:
				text = "Play %d cards" % _pick_count() if _pick_count() > 1 else "Play a card"
		"judging":
			text = "Pick the funniest" if judge else "%s is judging" % czar_name
			color = UI.MUSTARD if judge else UI.INK_3
		"reveal":
			var w: Dictionary = Room.player(v.get("roundWinnerId"))
			text = "You won the round!" if w.get("id") == Auth.my_id() else "%s wins the round" % w.get("name", "Nobody")
			color = UI.MUSTARD
	_banner.visible = text != ""
	_banner_text.text = text.to_upper()
	_banner_text.add_theme_color_override("font_color", UI.INK if color == UI.MUSTARD else UI.CARD)
	_banner.add_theme_stylebox_override("panel", UI.pad(UI.box(color, 8, 0), 18, 6))


func _render_answer(v: Dictionary) -> void:
	var phase := str(v.get("phase"))
	var idx = v.get("winningIndex")
	var subs: Array = v.get("submissions", [])
	var prompt = v.get("prompt")
	if phase != "reveal" or idx == null or int(idx) >= subs.size() or not prompt is Dictionary:
		_answer.visible = false
		return
	var cards: Array = subs[int(idx)].get("cards", [])
	var w: Dictionary = Room.player(v.get("roundWinnerId"))
	_answer_who.text = ("Your answer" if w.get("id") == Auth.my_id() else "%s's answer" % w.get("name", "")).to_upper()
	_answer_text.text = "[center]" + _sentence(str(prompt.text), cards.map(func(c): return str(c.text))) + "[/center]"
	_answer.visible = true


## The prompt with the answers dropped into its blanks (or after it), answers in red.
func _sentence(prompt: String, answers: Array) -> String:
	var esc := func(s: String) -> String: return s.replace("[", "[lb]")
	var fill := func(a: String) -> String: return "[color=#e8472b][u]%s[/u][/color]" % esc.call(a.trim_suffix("."))
	var parts := prompt.split("_")
	if parts.size() <= 1:
		return esc.call(prompt) + " " + " / ".join(answers.map(func(a): return fill.call(a)))
	var out := ""
	for i in parts.size():
		out += esc.call(parts[i])
		if i < parts.size() - 1:
			out += fill.call(answers[i] if i < answers.size() else "…")
	return out


func _render_game_over(v: Dictionary) -> void:
	if v.get("phase") != "gameOver":
		if _over:
			_over.queue_free()
			_over = null
		return
	if _over:
		return
	_over = Control.new()
	_over.set_anchors_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_over.add_child(shade)
	var p := UI.paper(30)
	p.custom_minimum_size.x = 460
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	var col := UI.vbox(14)
	var winner: Dictionary = Room.player(v.get("gameWinnerId"))
	col.add_child(UI.eyebrow("Game over"))
	col.add_child(UI.heading("You win!" if winner.get("id") == Auth.my_id() else "%s wins" % winner.get("name", "Nobody"), 40, UI.INK))
	var players: Array = v.get("players", []).duplicate()
	players.sort_custom(func(a, b): return int(a.score) > int(b.score))
	for pl in players:
		var row := UI.hbox(10, [UI.avatar(pl, 30), UI.label(str(pl.name), 16, 750, UI.INK), UI.spacer(), UI.label(str(int(pl.score)), 18, 850, UI.INK)])
		col.add_child(row)
	var buttons := UI.hbox(10)
	var again := UI.button("Play again", "primary", "lg")
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	again.pressed.connect(Room.rematch)
	var leave := UI.button("Leave", "card", "lg")
	leave.pressed.connect(Room.leave)
	buttons.add_child(again)
	buttons.add_child(leave)
	col.add_child(buttons)
	p.add_child(col)
	_over.add_child(p)
	add_child(_over)
