extends PanelContainer
## A vote window: what's being decided, the clock, the choices, and how many have voted. Votes on answers ("Card 2") can also be
## cast by picking the answer on the table; Corrupt / Fair only here. The per-choice counts come with the verdict, at the reveal.

signal cast(option: int)

const TITLES := {"overrule": "📣 Audience Overrule", "corrupt": "💰 Bribed! Corrupt?", "appeal": "⚖️ I Object!", "mutiny": "🏴‍☠️ Mutiny: vote for the best"}

var cursor := -1  ## the choice the keyboard or controller is on
var _title: Label
var _clock: Label
var _bar: ProgressBar
var _sub: Label
var _options: HFlowContainer
var _foot: Label
var _vote: Dictionary = {}
var _mine: Dictionary = {}
var _own := []  ## choices that are your own card (a mutiny)
var _can := false
var _total := 8000.0
var _key := ""
var _vote_key := ""


func _ready() -> void:
	add_theme_stylebox_override("panel", UI.slab(16, 16).get_theme_stylebox("panel"))
	(get_theme_stylebox("panel") as StyleBoxFlat).border_color = UI.MUSTARD
	custom_minimum_size.x = 560
	var col := UI.vbox(8)
	var head := UI.hbox(12)
	_title = UI.heading("", 26, UI.CARD, 75)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_clock = UI.heading("", 26, UI.MUSTARD, 75)
	head.add_child(_clock)
	col.add_child(head)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 6
	_bar.max_value = 1.0
	_bar.add_theme_stylebox_override("background", UI.box(Color(UI.BRASS, 0.22), 3))
	_bar.add_theme_stylebox_override("fill", UI.box(UI.MUSTARD, 3))
	col.add_child(_bar)
	_sub = UI.label("", 14, 650, Color(UI.PAPER, 0.82))
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_sub)
	_options = HFlowContainer.new()
	_options.alignment = FlowContainer.ALIGNMENT_CENTER
	_options.add_theme_constant_override("h_separation", 10)
	_options.add_theme_constant_override("v_separation", 12)
	col.add_child(UI.margin(_options, 0, 4, 0, 6))
	_foot = UI.label("", 13, 700, Color(UI.PAPER, 0.7))
	_foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_foot)
	add_child(col)


func can_vote() -> bool:
	return _can


func update_view(v: Dictionary, me_id: String, mine: Dictionary, watching: bool) -> void:
	_vote = v.get("chaos", {}).get("vote", {})
	_mine = mine
	_can = not watching and bool(mine.get("canVote", false))
	var kind := str(_vote.get("kind"))
	var options: Array = _vote.get("options", [])
	var subs: Array = v.get("submissions", [])
	var vk := "%s|%s|%s" % [v.get("round"), kind, _vote.get("ends")]
	if vk != _vote_key:
		_vote_key = vk
		cursor = -1
		_total = maxf(1000.0, float(_vote.get("ends", 0)) - Api.server_now())
	_own = []
	for i in options.size():
		var pile = options[i].get("pile")
		if kind == "mutiny" and pile != null and int(pile) < subs.size():
			var cards = subs[int(pile)].get("cards")
			if cards is Array and not cards.is_empty() and cards.all(func(c): return Room.submitted.any(func(m): return m.id == c.id)):
				_own.append(i)
	var who := "Someone"
	for p in v.get("players", []):
		if p.id == _vote.get("by"):
			who = "You" if p.id == me_id else str(p.name)
	_title.text = str(TITLES.get(kind, "Vote")).to_upper()
	match kind:
		"appeal":
			_sub.text = "%s the point. The others decide." % ("You want" if who == "You" else who + " wants")
		"overrule":
			_sub.text = "The audience can flip the point with ⅔ of the vote."
		"corrupt":
			_sub.text = "A bribe won. If most say Corrupt, the point is taken back."
		_:
			_sub.text = "No judge this round. You can't vote for your own card."
	var voted: Array = _vote.get("voted", [])
	var voters: Array = _vote.get("voters", [])
	var parts: Array[String] = []
	if _can:
		parts.append("Voted. You can change it until the clock runs out." if mine.get("ballot") != null else "Pick one to vote.")
	else:
		parts.append("The table is voting…")
	if not voters.is_empty():
		parts.append("%d/%d voted" % [voted.size(), voters.size()])
	if int(_vote.get("crowd", 0)) > 0:
		parts.append("%d from the audience" % int(_vote.crowd))
	_foot.text = "  ·  ".join(parts)

	var key := JSON.stringify([vk, options, mine.get("ballot"), _can, cursor, _own, _vote.get("pick"), Pad.last_input == "mouse"])
	if key == _key:
		return
	_key = key
	for c in _options.get_children():
		c.queue_free()
	for i in options.size():
		var o: Dictionary = options[i]
		var on: bool = mine.get("ballot") != null and int(mine.ballot) == i
		var b := UI.button(str(o.get("label", "")), "mustard" if on else "card", "md", "check" if on else "")
		b.focus_mode = Control.FOCUS_NONE
		b.disabled = not _can or _own.has(i)
		if _own.has(i):
			b.tooltip_text = "Your own card"
		b.pressed.connect(func(): cast.emit(i))
		var cell := UI.vbox(3)
		cell.add_child(b)
		var note := ""
		if _vote.get("pick") != null and int(_vote.pick) == i:
			note = "As it stands" if o.get("pile") == null else "The judge's pick"
		elif _own.has(i):
			note = "Yours"
		var nl := UI.label(note, 11, 750, Color(UI.MUSTARD, 0.95) if note != "Yours" else Color(UI.PAPER, 0.6))
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(nl)
		if cursor == i and Pad.last_input != "mouse":
			b.draw.connect(func(): b.draw_style_box(UI._focus_ring(), Rect2(Vector2.ZERO, b.size)))
		_options.add_child(cell)


## The pile a choice stands for (-1: none, as for Corrupt / Fair).
func pile_of(option: int) -> int:
	var options: Array = _vote.get("options", [])
	if option < 0 or option >= options.size() or options[option].get("pile") == null:
		return -1
	return int(options[option].pile)


func option_for_pile(pile: int) -> int:
	var options: Array = _vote.get("options", [])
	for i in options.size():
		if options[i].get("pile") != null and int(options[i].pile) == pile:
			return i
	return -1


## The pile to light on the table: where the cursor is, else your ballot.
func shown_pile() -> int:
	if cursor >= 0:
		return pile_of(cursor)
	return pile_of(int(_mine.ballot)) if _mine.get("ballot") != null else -1


func move(step: int) -> void:
	var n := (_vote.get("options", []) as Array).size()
	if n == 0 or not _can:
		return
	var at := cursor
	for k in n:
		at = (0 if step > 0 else n - 1) if at < 0 else clampi(at + step, 0, n - 1)
		if not _own.has(at):
			break
	if _own.has(at):
		return
	cursor = at
	Sfx.play("hover")
	_key = ""


## Casts the choice under the cursor, or choice i.
func vote(i := -1) -> void:
	var at := cursor if i < 0 else i
	if not _can or at < 0 or at >= (_vote.get("options", []) as Array).size() or _own.has(at):
		return
	cursor = at
	_key = ""
	cast.emit(at)


func _process(_d: float) -> void:
	if not visible or _vote.is_empty():
		return
	var left := maxf(0.0, float(_vote.get("ends", 0)) - Api.server_now())
	_clock.text = "%dS" % ceili(left / 1000.0)
	_bar.value = clampf(left / _total, 0.0, 1.0)
