extends Control
## The web's <Results> (src/screens/Game.tsx): the game-over sheet. Who won, the final standings,
## the rematch vote (or the host's "Play again"), and the best rounds of the game.

signal leave
signal write  ## the "Write a card" button

const PauseMenu := preload("res://screens/game/pause_menu.gd")

var _panel: PanelContainer
var _scroll: ScrollContainer
var _actions: HBoxContainer
var _cp_count: Label
var _view: Dictionary
var _me := ""
var _actions_key := ""
var _watching := false  ## a spectator (the bot arena): no rematch, no Card Points
var _arena_next: Label  ## the arena: "Next game in 12s"


func _init(v: Dictionary, me_id: String, watching := false) -> void:
	_view = v
	_me = me_id
	_watching = watching
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(PauseMenu.backdrop())

	var players: Array = v.get("players", []).duplicate()
	players.sort_custom(func(a, b): return int(a.score) > int(b.score))
	var winner: Dictionary = players[0] if players.size() else {}
	for p in players:
		if p.id == v.get("gameWinnerId"):
			winner = p
	var ended := bool(v.get("endedEarly", false))  # the host ended it: nobody won
	var i_won: bool = winner.get("id") == me_id and not ended
	var rounds := int(v.get("round", 0))

	_panel = PanelContainer.new()
	var sb := UI.box(UI.CARD, 20, 2, UI.INK, 6)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 30
	sb.shadow_offset = Vector2(0, 18)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var outer := UI.vbox(0)
	_panel.add_child(outer)

	# header: mustard when I won, ink otherwise
	var head := PanelContainer.new()
	var hsb := UI.box(UI.MUSTARD if i_won else UI.INK, 0, 0)
	hsb.corner_radius_top_left = 18
	hsb.corner_radius_top_right = 18
	hsb.border_width_bottom = 2
	hsb.border_color = UI.INK
	UI.pad(hsb, 30, 0)
	hsb.content_margin_top = 26
	hsb.content_margin_bottom = 22
	head.add_theme_stylebox_override("panel", hsb)
	var fg := UI.INK if i_won else UI.CARD
	var hrow := UI.hbox(18)
	if not winner.is_empty() and not ended:
		hrow.add_child(UI.avatar(winner, 76))
	var htext := UI.vbox(6)
	htext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	htext.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var eb := UI.eyebrow("%s · %d %s" % ["Ended early" if ended else "Game over", rounds, "round" if rounds == 1 else "rounds"], Color(fg, 0.7))
	htext.add_child(eb)
	var title := UI.label(("Game ended" if ended else "You win!" if i_won else "%s wins" % winner.get("name", "Nobody")).to_upper(), 60, 860, fg, 72)
	title.add_theme_constant_override("line_spacing", -12)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = 200
	htext.add_child(title)
	hrow.add_child(htext)
	var trophy := TextureRect.new()
	trophy.texture = UI.icon("trophy")
	trophy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trophy.custom_minimum_size = Vector2(58, 58)
	trophy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trophy.modulate = fg
	if not ended:
		hrow.add_child(trophy)
	head.add_child(hrow)
	outer.add_child(head)

	# body
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	var body := UI.vbox(0)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(UI.margin(body, 30, 22, 30, 26))
	(_scroll.get_child(0) as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(UI.margin(UI.eyebrow("Final standings"), 0, 0, 0, 10))
	var standings := UI.vbox(8)
	var target := maxf(1, float(v.get("settings", {}).get("pointsToWin", 7)))
	for i in players.size():
		standings.add_child(_standing(players[i], i, target))
	body.add_child(standings)

	_actions = UI.hbox(10)
	body.add_child(UI.margin(_actions, 0, 22, 0, 0))
	_fill_actions(v)

	var best := _best(v.get("history", []))
	if not best.is_empty():
		body.add_child(UI.margin(UI.eyebrow("Best of the game"), 0, 22, 0, 10))
		var list := UI.vbox(8)
		for h in best:
			list.add_child(_highlight(h))
		body.add_child(list)

	if i_won:
		add_child(Confetti.new())


func _ready() -> void:
	# stats and achievements were just updated on the server
	get_tree().create_timer(1.5).timeout.connect(func():
		if is_inside_tree():
			Auth.refresh_me())
	_layout()
	# deal-in: rises, untilts and fades up
	if not Prefs.get_value("reduceMotion"):
		_panel.modulate.a = 0
		_panel.rotation = deg_to_rad(-1.5)
		_panel.scale = Vector2(0.97, 0.97)
		_rise = 24.0
		var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_panel, "modulate:a", 1.0, 0.2)
		tw.tween_property(_panel, "rotation", 0.0, 0.32)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.32)
		tw.tween_property(self, "_rise", 0.0, 0.32)


var _rise := 0.0


func _process(_d: float) -> void:
	_layout()
	if is_instance_valid(_arena_next):
		_arena_next.text = arena_next_text(_view)


## The bot arena between games: when the next one is dealt.
static func arena_next_text(v: Dictionary) -> String:
	var at: Variant = v.get("arenaNextAt")
	if at == null:
		return "The next game starts soon"
	var left := ceili((float(at) - Api.server_now()) / 1000.0)
	return ("Next game in %ds" % left) if left > 0 else "Dealing the next game…"


## Centred, as wide as the web's .modal.wide, and no taller than 88% of the window (the body scrolls).
func _layout() -> void:
	var vp := get_viewport_rect().size
	var w := minf(760.0, vp.x * 0.94)
	var max_h := minf(vp.y * 0.88, vp.y - 24)
	var head: Control = _panel.get_child(0).get_child(0)
	var head_h: float = head.get_combined_minimum_size().y
	var content_h: float = _scroll.get_child(0).get_combined_minimum_size().y
	var want := minf(content_h, max_h - head_h - 8)
	if absf(_scroll.custom_minimum_size.y - want) > 0.5 or absf(_panel.size.x - w) > 0.5:
		_scroll.custom_minimum_size.y = want
		_panel.custom_minimum_size.x = w
		_panel.reset_size()
		_panel.size.x = w
	_panel.pivot_offset = _panel.size / 2
	_panel.position = ((vp - _panel.size) / 2).round() + Vector2(0, _rise)


## New votes and Card Points come in while the sheet is up.
func update_view(v: Dictionary) -> void:
	_view = v
	_fill_actions(v)


# ---------------------------------------------------------------- pieces


func _standing(p: Dictionary, i: int, target: float) -> Control:
	var first := i == 0
	var row := PanelContainer.new()
	var sb := UI.box(Color("#fff3da") if first else Color(0, 0, 0, 0), 12, 2, UI.INK if first else Color(UI.INK, 0.1), 4 if first else 0)
	UI.pad(sb, 14, 10)  # padding 8px 12px inside the 2px border
	if first:
		sb.content_margin_bottom = 14
	row.add_theme_stylebox_override("panel", sb)
	var h := UI.hbox(12)
	var rank := UI.label(str(i + 1), 22, 900, UI.INK, 75)
	rank.custom_minimum_size.x = 30
	h.add_child(rank)
	var av := UI.avatar(p, 36)
	h.add_child(UI.margin(av, 2, 0, 2, 0))
	var nm := UI.hbox(8)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name := UI.label("You" if p.id == _me else str(p.name), 15, 800, UI.INK)
	name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nm.add_child(name)
	if p.get("isBot", false):
		var t := UI.tag("Bot", Color(0, 0, 0, 0), UI.INK, UI.INK)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nm.add_child(t)
	h.add_child(nm)
	# score bar
	var bar := Panel.new()
	bar.custom_minimum_size = Vector2(140, 10)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("panel", UI.box(UI.PAPER, 999, 2, UI.INK))
	bar.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var fill := Panel.new()
	fill.add_theme_stylebox_override("panel", UI.box(UI.ACCENT, 0))
	fill.position = Vector2.ZERO
	bar.add_child(fill)
	var frac := minf(1.0, float(p.get("score", 0)) / target)
	bar.resized.connect(func():
		fill.size = Vector2(fill.size.x, bar.size.y)
		var tw := fill.create_tween()
		tw.tween_property(fill, "size:x", bar.size.x * frac, 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC), CONNECT_ONE_SHOT)
	h.add_child(bar)
	var score := UI.label(str(int(p.get("score", 0))), 26, 860, UI.INK, 72)
	score.custom_minimum_size.x = 36
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(score)
	row.add_child(h)
	# rise in, one after another
	if not Prefs.get_value("reduceMotion"):
		row.modulate.a = 0
		var tw := row.create_tween()
		tw.tween_interval(0.07 * i + 0.1)
		tw.tween_property(row, "modulate:a", 1.0, 0.4)
	return row


func _fill_actions(v: Dictionary) -> void:
	var people := (v.get("players", []) as Array).filter(func(p): return not p.get("isBot", false) and p.get("connected", true))
	var votes: Array = v.get("rematch", []) if v.get("rematch") is Array else []
	var points := 0
	for p in v.get("players", []):
		if p.id == _me:
			points = int(p.get("cardPoints", 0))
	var key := JSON.stringify([people.size(), votes, points, v.get("hostId"), _watching])
	if key == _actions_key:
		return
	_actions_key = key
	for c in _actions.get_children():
		c.queue_free()
	if _watching:
		var stop := UI.button("Stop watching", "card", "md", "back")
		stop.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		stop.set_meta("sfx", "back")
		stop.pressed.connect(func(): leave.emit())
		stop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_actions.add_child(stop)
		_actions.add_child(UI.spacer())
		if v.get("arena", false):
			_arena_next = UI.label(arena_next_text(v), 14, 750, UI.MUTED)
			_arena_next.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_actions.add_child(_arena_next)
		return
	var is_host: bool = v.get("hostId") == _me
	var menu := UI.button("Main menu", "card", "md", "back")
	menu.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	menu.set_meta("sfx", "back")
	menu.pressed.connect(func(): leave.emit())
	_actions.add_child(menu)
	# the web's <CardPointsButton>
	var cp := CardPointsButton.new()
	cp.pressed.connect(func(): write.emit())
	cp.custom_minimum_size.y = menu.get_combined_minimum_size().y  # level with Main menu beside it
	_actions.add_child(cp)
	_actions.add_child(UI.spacer())
	var voting := v.get("rematch") is Array and people.size() > 1
	if voting:
		var count := UI.label("%d/%d want a rematch" % [votes.size(), people.size()], 13, 750, UI.MUTED)
		count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# a flex item on the web: it wraps before the buttons get squeezed
		count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		count.custom_minimum_size.x = 72
		var names := votes.map(func(id):
			for p in v.get("players", []):
				if p.id == id:
					return str(p.name)
			return "")
		count.tooltip_text = ", ".join(names)
		count.mouse_filter = Control.MOUSE_FILTER_PASS
		_actions.add_child(count)
		if is_host:
			var now := UI.button("Start now", "card", "md")
			now.tooltip_text = "Start the next game now"
			now.set_meta("sfx", "none")
			now.pressed.connect(func():
				Sfx.play("deal")
				Room.start())
			_actions.add_child(now)
		var voted := votes.has(_me)
		var rb := UI.button("Ready" if voted else "Rematch", "dark" if voted else "primary", "lg", "check" if voted else "refresh")
		rb.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		rb.set_meta("sfx", "none")
		rb.pressed.connect(func():
			Sfx.play("select")
			Room.rematch())
		_actions.add_child(rb)
	elif is_host:
		var again := UI.button("Play again", "primary", "lg", "refresh")
		again.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		again.set_meta("sfx", "none")
		again.pressed.connect(func():
			Sfx.play("deal")
			Room.start())
		_actions.add_child(again)
	else:
		var wait := UI.label("Waiting for the host…", 15, 700, UI.MUTED)
		wait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_actions.add_child(wait)
	for c in _actions.get_children():
		if c is Button:
			c.size_flags_vertical = Control.SIZE_SHRINK_CENTER


## The funniest rounds of the game: most favourites, then reactions and audience votes.
func _best(history: Array) -> Array:
	var score := func(h): return int(h.get("favourites", 0)) * 3 + int(h.get("reactions", 0)) + int(h.get("crowd", 0)) * 2
	var list := history.duplicate()
	list.sort_custom(func(a, b): return score.call(a) > score.call(b))
	return list.slice(0, 3)


func _highlight(h: Dictionary) -> Control:
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 14, 2, Color(UI.INK, 0.14)), 12, 10))
	var row := UI.hbox(12)
	var text := UI.vbox(3)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line := UI.label(fill_answers(str(h.get("prompt", "")), h.get("answers", [])), 14, 800, UI.INK)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(line)
	var meta := "%s · round %d" % ["You" if h.get("winnerId") == _me else str(h.get("winnerName", "")), int(h.get("round", 0))]
	if int(h.get("favourites", 0)):
		meta += " · %d ♥" % int(h.favourites)
	if int(h.get("reactions", 0)):
		meta += " · %d reactions" % int(h.reactions)
	if int(h.get("crowd", 0)):
		meta += " · %d audience vote%s" % [int(h.crowd), "" if int(h.crowd) == 1 else "s"]
	text.add_child(UI.label(meta, 12, 700, UI.MUTED))
	row.add_child(text)
	# the web's <ShareButton>: this round as an image
	var share_slot := HBoxContainer.new()
	share_slot.name = "ShareSlot"
	share_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	share_slot.set_meta("round", {"prompt": h.get("prompt"), "answers": h.get("answers"), "winnerName": h.get("winnerName"), "judgeName": h.get("judgeName")})
	share_slot.add_child(ShareButton.new(share_slot.get_meta("round")))
	row.add_child(share_slot)
	tile.add_child(row)
	return tile


## A prompt with its answers filled in, as plain text.
static func fill_answers(prompt: String, answers: Array) -> String:
	var clean := answers.map(func(a): return str(a).trim_suffix("."))
	if not prompt.contains("_"):
		return "%s %s" % [prompt, " / ".join(answers)]
	var re := RegEx.create_from_string("_+")
	var out := ""
	var at := 0
	var i := 0
	for m in re.search_all(prompt):
		out += prompt.substr(at, m.get_start() - at) + (clean[i] if i < clean.size() else "____")
		at = m.get_end()
		i += 1
	return out + prompt.substr(at)
