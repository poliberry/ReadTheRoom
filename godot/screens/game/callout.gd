extends VBoxContainer
## The big phase banner just above your hand ("Play a card", "You're the judge"…), with a line of help over it when the tableHints setting is on.

var _big: PanelContainer
var _big_label: Label
var _small: Label
var _small_box: PanelContainer
var _shown := ""
var _tw: Tween
## Something else stands in the banner's place for a moment (a Chaos event's title).
var covered := false:
	set(v):
		covered = v
		_big.modulate.a = 0.0 if v else 1.0
		_small_box.modulate.a = 0.0 if v else 1.0


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	_big = PanelContainer.new()
	_big.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_big_label = UI.label("", 26, 870, UI.CARD, 75)
	_big_label.add_theme_font_override("font", UI.font(870, 75, 0))
	_big_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_big.add_child(_big_label)
	add_child(_big)
	_small = UI.label("", 13, 700, Color(UI.PAPER, 0.78))
	_small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_small.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_small.add_theme_constant_override("shadow_offset_x", 0)
	_small.add_theme_constant_override("shadow_offset_y", 1)
	_small.add_theme_constant_override("shadow_outline_size", 2)
	# a dark pill behind the help line, so it reads over the seats at the top of the table
	_small_box = PanelContainer.new()
	_small_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_small_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := UI.box(Color(UI.SLAB, 0.9), 8, 1, Color(UI.BRASS, 0.35))
	pill.content_margin_left = 12
	pill.content_margin_right = 12
	pill.content_margin_top = 4
	pill.content_margin_bottom = 5
	_small_box.add_theme_stylebox_override("panel", pill)
	_small_box.add_child(_small)
	add_child(_small_box)
	move_child(_small_box, 0)  # over the banner, which sits just above your hand


## pick: the prompt's blanks. mine_count: how many cards I've played this round.
func update_view(v: Dictionary, me_id: String, pick: int, hints: bool, mine_count: int, watching := false) -> void:
	var players: Array = v.get("players", [])
	var judge := _find(players, v.get("czarId"))
	var me := _find(players, me_id)
	var chaos: Dictionary = v.get("chaos") if v.get("chaos") is Dictionary else {}
	var mutiny: bool = chaos.get("event") == "mutiny"
	var sd = chaos.get("suddenDeath")
	var sits := func(id: Variant) -> bool: return (id == v.get("czarId") and not mutiny) or (sd is Array and not (sd as Array).has(id))
	var is_judge: bool = v.get("czarId") == me_id and not (mutiny and v.get("phase") != "choosing")
	var phase := str(v.get("phase"))
	var judge_name := str(judge.get("name", "The judge"))
	var big := ""
	var tone := ""
	var small := ""
	if phase == "vote":
		pass  # the vote panel stands here
	elif phase == "submitting" and sd is Array and not (sd as Array).has(me_id) and v.get("czarId") != me_id and not watching:
		big = "Sudden Death"
		small = "Only the players on match point play. Winner takes the game."
	elif phase == "choosing":
		if is_judge:
			big = "Pick this round's prompt"
			tone = "mustard"
			small = "Choose one of three. Everyone else answers it."
		else:
			big = "%s is picking a prompt" % judge_name
	elif me.get("waiting", false) and phase != "reveal":
		big = "You're in from next round"
		small = "Watch this one: you'll be dealt a hand when the next round starts."
	elif phase == "submitting":
		var played := players.filter(func(p): return p.get("submitted", false)).size()
		var total := players.filter(func(p): return not p.get("waiting", false) and not sits.call(p.id)).size()
		var second: bool = (v.get("doubles", []) as Array).has(me_id) and not me.get("submitted", false)
		if watching:
			big = "All in" if played >= total and total > 0 else "Everyone's answering"
			small = "%d/%d played" % [played, total]
		elif is_judge:
			big = "You're the judge"
			tone = "mustard"
			small = "%d/%d played" % [played, total]
		elif me.get("submitted", false):
			big = "Waiting for others"
			small = "%d/%d played" % [played, total]
		elif second and mine_count > 0:
			big = "Pick %d more for your second answer" % pick if pick > 1 else "Play your second answer"
			tone = "accent"
		else:
			big = "Pick %d cards" % pick if pick > 1 else "Play a card"
			tone = "accent"
			small = "Pick them in order. Your first card goes in the first blank." if pick > 1 else ""
			if chaos.get("event") == "blackout":
				small = "Blackout: your hand is face down. Pick by where it sits."
	elif phase == "judging":
		if is_judge:
			big = "Pick a winner"
			tone = "mustard"
		else:
			big = "%s is picking" % judge_name
	elif phase == "reveal":
		var w := _find(players, v.get("roundWinnerId"))
		big = "You won the round!" if w.get("id") == me_id else "%s wins the round" % w.get("name", "Someone")
		tone = "mustard" if w.get("id") == me_id else ""

	show_banner(big, tone, small, hints)


## Shows a banner (tone: "", "accent" or "mustard"); "" hides it. Room Temperature's HUD
## (screens/game/temperature.gd) brings its own words.
func show_banner(big: String, tone: String, small: String, hints: bool) -> void:
	visible = big != ""
	_small.text = small if hints else ""
	_small_box.visible = _small.text != ""
	if big == _shown:
		return
	_shown = big
	_big_label.text = big.to_upper()
	# a plaque: ink with a brass rim, or the accent or mustard on a darker edge of its own colour
	var bg := UI.INK
	var fg := UI.CARD
	var border := 2
	var edge := UI.BRASS
	if tone == "accent":
		bg = UI.ACCENT.lerp(UI.ACCENT_2, 0.45)
		edge = Color("#7c2413")
	elif tone == "mustard":
		bg = UI.MUSTARD
		fg = UI.INK
		edge = Color("#86621f")
	var sb := UI.shadow(UI.box(bg, 10, border, edge), 10, 5, 0.4)
	# padding 9px 18px 8px outside the border; Godot's label line is a little taller than a line-height of 1, so the vertical padding is a touch less
	sb.content_margin_left = 18 + border
	sb.content_margin_right = 18 + border
	sb.content_margin_top = 8 + border
	sb.content_margin_bottom = 7 + border
	_big.add_theme_stylebox_override("panel", sb)
	_big_label.add_theme_color_override("font_color", fg)
	# a new banner rises into place
	if _tw and _tw.is_valid():
		_tw.kill()
	if visible and not Prefs.get_value("reduceMotion"):
		modulate.a = 0
		_rise = 14.0
		position.y = _home_y + _rise
		# and lands with a little bounce, the banner popping up from a touch smaller
		_big.pivot_offset = _big.get_combined_minimum_size() / 2.0
		_big.scale = Vector2(0.88, 0.88)
		_tw = create_tween().set_parallel().set_ease(Tween.EASE_OUT)
		_tw.tween_property(self, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_SINE)
		_tw.tween_property(self, "_rise", 0.0, 0.4).set_trans(Tween.TRANS_BACK)
		_tw.tween_property(_big, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK)
	else:
		modulate.a = 1
		_rise = 0.0
		position.y = _home_y
		_big.scale = Vector2.ONE


var _home_y := 98.0
var _rise := 0.0:  ## a new banner rises this far into place
	set(r):
		_rise = r
		position.y = _home_y + r


## The game screen places the banner every frame: just above your hand, or over the reveal.
func set_home_y(y: float) -> void:
	_home_y = y
	position.y = y + _rise


func _find(players: Array, id: Variant) -> Dictionary:
	for p in players:
		if p.id == id:
			return p
	return {}
