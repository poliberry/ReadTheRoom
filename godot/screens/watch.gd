extends Control
## Audience mode (the web's <Watch>, src/screens/Watch.tsx): watch a room without an account or a
## seat, and vote for the answer you like. The audience's favourite earns its player a bonus Card
## Point. Reached from "Join with code" → Watch: Nav.go("watch", {"code": "ABCDE"}).
##
## Updates come on the live connection when the server has one (LiveQuery), polls otherwise.
## The bot arena (a bots-only room, view.arena) has no players to keep its clock going, so its
## watchers ask the server for a tick whenever its next timer is due. It shows at the game table
## (screens/game.gd), read-only: Room.watch_view hands that screen each new view.

const GameScreen := preload("res://screens/game.gd")
const Temperature := preload("res://screens/game/temperature.gd")
const POLL_S := 2.5
const BODY_MAX := 608  ## .watch-body: max-width 640 less its 16px padding each side
const BG_SHADER := """
shader_type canvas_item;
uniform vec2 size = vec2(1280.0, 800.0);
uniform vec4 inner : source_color = vec4(0.133, 0.204, 0.290, 1.0);
uniform vec4 outer : source_color = vec4(0.055, 0.078, 0.110, 1.0);
void fragment() {
	// radial-gradient(circle at 50% 0%, #22344a, #0e141c 70%): a circle out to the farthest corner
	vec2 p = UV * size;
	float r = length(vec2(size.x * 0.5, size.y));
	float t = clamp(length(p - vec2(size.x * 0.5, 0.0)) / (r * 0.7), 0.0, 1.0);
	COLOR = mix(inner, outer, t);
}
"""

static var _creds := {}  ## code -> {roomId, token}: the web keeps these in sessionStorage

var code := ""
var _cred: Dictionary = {}
var _snap: Dictionary = {}
var _vote: Dictionary = {}  ## {round, index} of this watcher's vote
var _tap: Dictionary = {}  ## {round, reaction}: Room Temperature, this watcher's tap at the React
var _err := ""
var _shown := ""  ## what's on screen, so polls that change nothing don't rebuild it

var _bg: ColorRect
var _root: Control  ## everything but the background
var _effects: Control
var _head: Label
var _eyebrow: Label
var _scores: HBoxContainer
var _body: VBoxContainer
var _scroll: ScrollContainer
var _timer: Timer
var _live: LiveQuery
var _live_tag: ConnDot  ## the connection, as a dot (green live, amber syncing)
var _arena_next: Label  ## the arena between games: "Next game in 12s"
var _tick_at := 0  ## when this watcher last asked the arena for a tick (msec)
var _ticking := false
var _game: Control  ## the arena at the game table


func _ready() -> void:
	code = str(Nav.args.get("code", "")).to_upper()
	_bg = ColorRect.new()
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = BG_SHADER
	mat.shader = sh
	_bg.material = mat
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.resized.connect(func(): mat.set_shader_parameter("size", _bg.size))

	_root = Control.new()
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	_show_loading()
	_join()


func _exit() -> void:
	Nav.back()


func _exit_tree() -> void:
	if _game:
		Room.stop_watching()
		Nav.table_shown.emit(false)


## Where the controller's menu focus goes (core/pad.gd): the table's, while the arena is on it.
func pad_focus_root() -> Control:
	if is_instance_valid(_game):
		return _game.pad_focus_root()
	return null


# ---------------------------------------------------------------- server


func _headers() -> PackedStringArray:
	return PackedStringArray(["x-audience: " + str(_cred.get("token", ""))])


func _join() -> void:
	var first: Api.Result = null
	var saved: Dictionary = _creds.get(code, {})
	if not saved.is_empty():
		_cred = saved
		var r := await Api.request("GET", "/watch/" + str(saved.roomId), null, false, _headers())
		if r.ok:
			first = r
		else:
			_creds.erase(code)
	if first == null:
		var w := await Api.request("POST", "/watch", {"code": code}, false)
		if not is_inside_tree():
			return
		if not w.ok:
			_fail(w.error if w.error else "Couldn't find that room.")
			return
		_cred = {"roomId": str(w.data.get("roomId", "")), "token": str(w.data.get("token", ""))}
		_creds[code] = _cred
		first = w
	if not is_inside_tree():
		return
	_apply(first.data)
	_timer = Timer.new()
	_timer.wait_time = POLL_S
	_timer.autostart = true
	_timer.timeout.connect(_poll)
	add_child(_timer)
	# live updates, when the server has them
	_live = LiveQuery.new()
	add_child(_live)
	_live.changed.connect(func(row: Variant):
		if row is Dictionary and row.get("view") is Dictionary:
			_apply({"room": _snap.get("room", {}), "view": row.view}))
	_live.status.connect(func(_s): _show_live())
	var id := str(_cred.roomId)
	_live.start(func() -> Variant:
		var lr := await Api.request("POST", "/watch/%s/live" % id, {}, false, _headers())
		if lr.ok and lr.data is Dictionary:
			return lr.data.get("sealed")
		return {})


func _poll() -> void:
	if _live and _live.is_live():
		return
	var r := await Api.request("GET", "/watch/" + str(_cred.roomId), null, false, _headers())
	if not is_inside_tree():
		return
	if r.ok:
		_apply(r.data)
	elif r.status == 404 or r.status == 401:
		_fail(r.error)


## The arena: tick when its next timer is due (and every few seconds regardless, so it never stalls).
func _process(_delta: float) -> void:
	if _cred.is_empty() or not (_snap.get("view") is Dictionary) or not _snap.view.get("arena", false):
		return
	var v: Dictionary = _snap.view
	var nt: Variant = v.get("nextTimerAt")
	if is_instance_valid(_arena_next) and nt != null and not _game:
		var left := ceili((float(nt) - Api.server_now()) / 1000.0)
		_arena_next.text = ("Next game in %ds" % left) if left > 0 else "Dealing the next game…"
	var now := Time.get_ticks_msec()
	if _ticking:
		return
	var due: bool = nt != null and Api.server_now() >= float(nt) + 250 and now - _tick_at > 1200
	if not due and now - _tick_at < 6000:
		return
	_tick_at = now
	_ticking = true
	var r := await Api.request("POST", "/watch/%s/tick" % _cred.roomId, {}, false, _headers())
	_ticking = false
	if is_inside_tree() and r.ok:
		_apply(r.data)


func _apply(s: Variant) -> void:
	if not (s is Dictionary) or not (s.get("view") is Dictionary):
		return
	var cur: Dictionary = _snap.get("view", {})
	if not cur.is_empty() and int(cur.get("version", 0)) > int(s.view.get("version", 0)):
		return  # stale
	_snap = s
	if s.view.get("arena", false):
		_show_table()
		return
	_render()


## The bot arena: the game table, as the players would see it, with nothing to press.
func _show_table() -> void:
	var room: Dictionary = _snap.get("room", {}) if _snap.get("room") is Dictionary else {}
	Room.watch_view(_snap.view, str(room.get("code", code)), "live" if _live != null and _live.is_live() else "polling")
	if _game:
		return
	_clear()
	_bg.visible = false
	_game = GameScreen.new()
	add_child(_game)
	_game.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Nav.table_shown.emit(true)


func _send_vote(index: int) -> void:
	var v: Dictionary = _snap.view
	if v.get("phase") != "judging" or _cred.is_empty():
		return
	var round := int(v.get("round", 0))
	_vote = {} if _my_vote() == index else {"round": round, "index": index}
	Sfx.play("select")
	_render()
	var r := await Api.request("POST", "/watch/%s/vote" % _cred.roomId, {"index": index}, false, _headers())
	if not is_inside_tree():
		return
	if r.ok:
		_apply(r.data)
	else:
		UI.toast_main(self, r.error if r.error else "Couldn't vote.", true)


## Room Temperature: the audience taps along at the React (shown at the Read, never scored).
func _send_tap(reaction: String) -> void:
	var v: Dictionary = _snap.view
	if v.get("phase") != "react" or _cred.is_empty() or _my_tap() == reaction:
		return
	_tap = {"round": int(v.get("round", 0)), "reaction": reaction}
	Sfx.play("play")
	_render()
	var r := await Api.request("POST", "/watch/%s/tap" % _cred.roomId, {"reaction": reaction}, false, _headers())
	if not is_inside_tree():
		return
	if r.ok:
		_apply(r.data)
	else:
		UI.toast_main(self, r.error if r.error else "Couldn't send that.", true)


func _my_tap() -> String:
	var v: Dictionary = _snap.get("view", {})
	if _tap.is_empty() or int(_tap.round) != int(v.get("round", -1)):
		return ""
	return str(_tap.reaction)


func _my_vote() -> int:
	var v: Dictionary = _snap.get("view", {})
	if _vote.is_empty() or int(_vote.round) != int(v.get("round", -1)):
		return -1
	return int(_vote.index)


func _fail(message: String) -> void:
	if _timer:
		_timer.stop()
	_err = message if message else "This room has ended."
	_clear()
	var col := UI.vbox(20)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(_centred(Wordmark.new(64)))
	var p := UI.paper(22)
	p.custom_minimum_size.x = 0
	var l := UI.label(_err, 15, 700, UI.INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# the paper fits the message, up to 420 wide
	if l.get_combined_minimum_size().x > 376:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 376
	p.add_child(l)
	col.add_child(_centred(p))
	var back := UI.button("Back to the game")
	back.pressed.connect(_exit)
	col.add_child(_centred(back))
	_root.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ---------------------------------------------------------------- screen


func _clear() -> void:
	for c in _root.get_children():
		c.queue_free()
	_effects = null
	_body = null


func _centred(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return c


func _show_loading() -> void:
	var col := UI.vbox(30)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(_centred(Wordmark.new(64)))
	col.add_child(_centred(Spinner.new()))
	_root.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## The top bar, the scores strip and the body, built once; _render fills them.
func _build() -> void:
	_clear()
	var col := UI.vbox(0)
	_root.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# .watch-top: leave, "Audience · room CODE", the headline, Syncing
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _style(Color(14 / 255.0, 20 / 255.0, 28 / 255.0, 0.92), 0, 16, 14, 16, 8))
	var row := UI.hbox(12)
	var close := UI.icon_button("close", "Leave")
	close.pressed.connect(_exit)
	row.add_child(close)
	var titles := UI.vbox(0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_eyebrow = UI.eyebrow("", UI.MUTED_2)
	titles.add_child(_eyebrow)
	_head = UI.label("", 20, 900, UI.PAPER)
	_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles.add_child(_head)
	row.add_child(titles)
	_live_tag = ConnDot.new()
	row.add_child(_live_tag)
	_show_live()
	top.add_child(row)
	col.add_child(top)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inner := UI.vbox(0)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(inner)
	col.add_child(_scroll)

	# .watch-scores: everyone, best first
	var strip := ScrollContainer.new()
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scores = UI.hbox(8)
	strip.add_child(UI.margin(_scores, 16, 6, 16, 10))
	inner.add_child(strip)

	# .watch-body: up to 640 wide, in the middle
	_body = UI.vbox(14)
	_body.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	inner.add_child(UI.margin(_body, 0, 6, 0, 40))

	# Card Point effects bought at the table play here too
	_effects = EffectsLayer.new()
	_root.add_child(_effects)
	_fit()


func _fit() -> void:
	if _body:
		# the web's body shrinks to its content: full width once a prompt is in it, narrow when
		# there's only the chat (in the lobby)
		var full := _body.get_child_count() > 1 or (_body.get_child_count() == 1 and not _body.get_child(0).has_meta("chat"))
		_body.custom_minimum_size.x = minf(BODY_MAX, size.x - 32) if full else 0.0


func _render() -> void:
	if _err:
		return
	var v: Dictionary = _snap.view
	var sig := "%s|%s|%s|%s" % [JSON.stringify(v), _my_vote(), _my_tap(), size.x]
	if sig == _shown:
		return
	_shown = sig
	if _body == null:
		_build()
	var players: Array = v.get("players", []) if v.get("players") is Array else []
	_effects.update_effects(v.get("effects", []) if v.get("effects") is Array else [], players)

	var room: Dictionary = _snap.get("room", {}) if _snap.get("room") is Dictionary else {}
	var arena: bool = v.get("arena", false)
	_eyebrow.text = ("Bot arena · bots only" if arena else "Audience · room " + str(room.get("code", code))).to_upper()
	_head.text = _headline(v, players)

	for c in _scores.get_children():
		c.queue_free()
	var ranked := players.duplicate()
	ranked.sort_custom(func(a, b): return int(a.get("score", 0)) > int(b.get("score", 0)))
	for p in ranked:
		_scores.add_child(_score_pill(p, p.get("id") == v.get("czarId") and v.get("phase") != "gameOver"))

	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	var phase: String = str(v.get("phase", ""))
	var prompt: Variant = v.get("prompt")
	var subs: Array = v.get("submissions", []) if v.get("submissions") is Array else []
	var win_i: Variant = v.get("winningIndex")
	var tv: Variant = v.get("temperature")
	if tv is Dictionary:
		_temperature(v, tv, players)
	elif prompt is Dictionary and phase != "gameOver":
		var text := str(prompt.get("text", ""))
		if phase == "reveal" and win_i != null and int(win_i) < subs.size():
			text = _fill(text, _texts(subs[int(win_i)]))
		else:
			text = RegEx.create_from_string("_+").sub(text, "_____", true)
		_body.add_child(_prompt_box(text, "Pick %d" % int(prompt.get("pick", 1)), false))
	if phase == "judging" or phase == "reveal":
		if phase == "judging":
			var hint := UI.label("Tap the answer you like best. The audience's favourite earns its player a bonus Card Point.", 13, 700, Color(UI.PAPER, 0.75))
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_body.add_child(hint)
		_body.add_child(_answers(v, subs, players))
		if phase == "reveal" and win_i != null and prompt is Dictionary:
			var judge := _player(players, v.get("czarId"))
			var winner := _player(players, v.get("roundWinnerId"))
			var share := ShareButton.new({
				"prompt": str(prompt.get("text", "")),
				"answers": _texts(subs[int(win_i)]) if int(win_i) < subs.size() else [],
				"winnerName": str(winner.get("name", "Someone")),
				"judgeName": str(judge.get("name", "")),
			})
			share.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			_body.add_child(share)
	_arena_next = null
	if phase == "gameOver" and arena and v.get("nextTimerAt") != null:
		_arena_next = UI.label("", 13, 700, Color(UI.PAPER, 0.75))
		_body.add_child(_arena_next)
	if phase == "gameOver":
		var best: Array = (v.get("history", []) if v.get("history") is Array else []).duplicate()
		var score := func(h: Dictionary) -> int:
			return int(h.get("favourites", 0)) * 3 + int(h.get("reactions", 0)) + int(h.get("crowd", 0)) * 2
		best.sort_custom(func(a, b): return score.call(a) > score.call(b))
		var list := UI.vbox(8)
		for h in best.slice(0, 3):
			list.add_child(_prompt_box(_fill(str(h.get("prompt", "")), h.get("answers", [])), str(h.get("winnerName", "")), true))
		_body.add_child(list)
	var chat: Array = v.get("chat", []) if v.get("chat") is Array else []
	if not chat.is_empty():
		var box := UI.paper(0)
		box.add_theme_stylebox_override("panel", _style(UI.CARD, 20, 14, 12, 14, 12, 2, UI.INK, 6))
		var c := UI.vbox(6)
		c.add_child(UI.eyebrow("Table chat"))
		var log := ChatLog.new(true)
		c.add_child(log)
		log.show_chat(chat, players, "")
		box.add_child(c)
		box.set_meta("chat", true)
		_body.add_child(box)
	_fit()


## Room Temperature: the spotlight's line, the four reactions to tap along with, and the Read.
func _temperature(v: Dictionary, tv: Dictionary, players: Array) -> void:
	var phase := str(v.get("phase", ""))
	var line: Variant = tv.get("line")
	if line is Dictionary and phase not in ["gameOver", "lobby"]:
		var answers: Array = (line.get("cards", []) as Array).map(func(c): return str(c.get("text", "")))
		var spot := _player(players, tv.get("spotlightId"))
		_body.add_child(_prompt_box(_fill(str(line.get("prompt", {}).get("text", "")), answers), "%s's line" % spot.get("name", "Someone"), false))
	if phase in ["predict", "react"]:
		var hint := UI.label("Tap your honest reaction. The room sees the audience's at the Read." if phase == "react" else "Get ready: when the timer flips, tap how it lands with you.", 13, 700, Color(UI.PAPER, 0.75))
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(hint)
		var grid := GridContainer.new()
		grid.columns = 4 if _body_width() >= 420 else 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		for r in Temperature.REACTIONS:
			var b := Button.new()
			b.set_meta("sfx", "none")
			b.custom_minimum_size = Vector2(0, 84)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var col := UI.vbox(2)
			col.alignment = BoxContainer.ALIGNMENT_CENTER
			col.set_anchors_preset(Control.PRESET_FULL_RECT)
			col.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var em := UI.label(Temperature.EMOJI[r], 28, 500, UI.INK)
			em.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(em)
			var lb := UI.label(str(Temperature.LABELS[r]).to_upper(), 14, 870, UI.INK, 80)
			lb.name = "Lb"
			lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(lb)
			b.add_child(col)
			b.disabled = phase != "react"
			Temperature.style_reaction(b, r, _my_tap() == r)
			b.pressed.connect(_send_tap.bind(r))
			grid.add_child(b)
		_body.add_child(grid)
	var counts: Variant = tv.get("counts")
	if phase == "read" and counts is Dictionary:
		var crowd: Variant = tv.get("crowdCounts")
		var list := UI.vbox(8)
		for r in Temperature.REACTIONS:
			var row := PanelContainer.new()
			var mine: bool = _my_tap() == r
			row.add_theme_stylebox_override("panel", _style(UI.CARD, 14, 14, 8, 14, 8, 3 if mine else 2, Temperature.reaction_color(r) if mine else UI.INK, 4))
			var h := UI.hbox(10)
			h.add_child(UI.label(Temperature.EMOJI[r], 22, 500, UI.INK))
			var lb := UI.label(str(Temperature.LABELS[r]), 15, 800, UI.INK)
			lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(lb)
			h.add_child(UI.label(str(int(counts.get(r, 0))), 18, 900, UI.INK))
			if crowd is Dictionary:
				var eye := TextureRect.new()
				eye.texture = UI.icon("eye")
				eye.custom_minimum_size = Vector2(14, 14)
				eye.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				eye.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				eye.modulate = UI.MUTED
				eye.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				h.add_child(eye)
				h.add_child(UI.label(str(int(crowd.get(r, 0))), 13, 800, UI.MUTED))
			row.add_child(h)
			list.add_child(row)
		_body.add_child(list)


func _body_width() -> float:
	return minf(BODY_MAX, size.x - 32)


func _headline(v: Dictionary, players: Array) -> String:
	var judge := _player(players, v.get("czarId"))
	var tv: Dictionary = v.get("temperature") if v.get("temperature") is Dictionary else {}
	match str(v.get("phase", "")):
		"pitch":
			return "%s is building a line" % _player(players, tv.get("spotlightId")).get("name", "Someone")
		"predict":
			var seats := players.filter(func(p): return not p.get("waiting", false)).size()
			return "Players are predicting · %d/%d" % [(tv.get("predicted", []) as Array).size(), seats]
		"react":
			return "React! How does it land with you?"
		"read":
			return "The Read"
		"lobby":
			return "Waiting for the game to start"
		"choosing":
			return "%s is picking a prompt" % judge.get("name", "The judge")
		"submitting":
			var done := players.filter(func(p): return p.get("submitted", false)).size()
			var seats := players.filter(func(p): return not p.get("waiting", false)).size() - 1
			return "Players are answering · %d/%d" % [done, seats]
		"judging":
			return "Vote for your favourite!"
		"reveal":
			return "%s wins the round" % _player(players, v.get("roundWinnerId")).get("name", "Someone")
	return "%s wins the game!" % _player(players, v.get("gameWinnerId")).get("name", "Someone")


# ---------------------------------------------------------------- pieces


func _score_pill(p: Dictionary, judge: bool) -> Control:
	var pill := PanelContainer.new()
	var border := UI.MUSTARD if judge else Color(UI.PAPER, 0.12)
	var s := _style(Color(UI.PAPER, 0.08), 18, 5, 5, 10, 5, 2, border)
	pill.add_theme_stylebox_override("panel", s)
	var row := UI.hbox(7)
	row.add_child(UI.avatar(p, 26))
	var nm := UI.label(str(p.get("name", "")), 13, 750, UI.PAPER)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.clip_text = true
	nm.custom_minimum_size.x = minf(110, _text_w(nm))
	row.add_child(nm)
	row.add_child(UI.label(str(int(p.get("score", 0))), 13, 900, UI.PAPER))
	pill.add_child(row)
	return pill


func _text_w(l: Label) -> float:
	var f: Font = l.get_theme_font("font")
	return f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x + 1


## .watch-prompt: the black prompt card, with "Pick n" (or the round's winner) small underneath.
func _prompt_box(text: String, small: String, compact: bool) -> Control:
	var p := PanelContainer.new()
	var s := _style(UI.INK, 18, 16 if compact else 20, 14 if compact else 20, 16 if compact else 20, 10, 2, Color(UI.PAPER, 0.2))
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 18
	s.shadow_offset = Vector2(0, 8)
	p.add_theme_stylebox_override("panel", s)
	var col := UI.vbox(8 if compact else 11)
	var l := UI.label(text, 16 if compact else 22, 850, UI.CARD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_constant_override("line_spacing", int((16 if compact else 22) * 0.12))
	col.add_child(l)
	var pk := Label.new()
	pk.text = small.to_upper()
	pk.add_theme_font_override("font", UI.font(850, 100, 1))
	pk.add_theme_font_size_override("font_size", 11)
	pk.add_theme_color_override("font_color", Color(UI.CARD, 0.6))
	col.add_child(pk)
	p.add_child(col)
	return p


## .watch-answers: a grid of answer cards, columns at least 150 wide.
func _answers(v: Dictionary, subs: Array, players: Array) -> Control:
	var grid := GridContainer.new()
	var w := minf(BODY_MAX, size.x - 32)
	grid.columns = maxi(1, floori((w + 10) / 160.0))
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var phase := str(v.get("phase", ""))
	var mine := _my_vote()
	var col_w := (w - 10 * (grid.columns - 1)) / grid.columns
	for sub in subs:
		var i := int(sub.get("index", 0))
		var won: bool = phase == "reveal" and v.get("winningIndex") != null and i == int(v.winningIndex)
		grid.add_child(_answer(sub, i, won, phase == "reveal" and not won, i == mine, phase == "judging", players, col_w))
	return grid


func _answer(sub: Dictionary, i: int, won: bool, dim: bool, voted: bool, open: bool, players: Array, w: float) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(w, 110)
	var shift := -2 if voted else 0
	var s := _style(UI.MUSTARD if won else UI.CARD, 14, 14, 14 + shift, 14, 14 - shift, 2, UI.INK)
	s.border_width_bottom = 2 + 4
	s.expand_margin_bottom = 4 + shift
	s.expand_margin_top = -shift
	card.add_theme_stylebox_override("panel", s)
	if dim:
		card.modulate.a = 0.45
	var col := UI.vbox(10)
	var txt := UI.label(" / ".join(_texts(sub)), 16, 800, UI.INK)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	txt.add_theme_constant_override("line_spacing", 2)
	col.add_child(txt)
	var meta := HFlowContainer.new()
	meta.add_theme_constant_override("h_separation", 8)
	meta.add_theme_constant_override("v_separation", 4)
	var author := _player(players, sub.get("playerId")) if sub.get("playerId") else {}
	if not author.is_empty():
		meta.add_child(UI.label(str(author.get("name", "")), 12, 750, UI.MUTED))
	var crowd := int(sub.get("crowd", 0)) if sub.get("crowd") != null else 0
	if crowd > 0:
		var c := UI.hbox(3)
		var eye := TextureRect.new()
		eye.texture = UI.icon("eye")
		eye.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		eye.custom_minimum_size = Vector2(12, 12)
		eye.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		eye.modulate = UI.MUTED
		c.add_child(eye)
		c.add_child(UI.label(str(crowd), 12, 750, UI.MUTED))
		meta.add_child(c)
	if voted:
		meta.add_child(UI.tag("Your vote", UI.ACCENT, UI.CARD))
	col.add_child(meta)
	card.add_child(col)
	if voted:
		# outline: 3px solid accent, round the card (not its lift)
		card.draw.connect(func():
			var ring := _style(Color(0, 0, 0, 0), 17, 0, 0, 0, 0, 3, UI.ACCENT)
			card.draw_style_box(ring, Rect2(Vector2(-3, -3 + shift), card.size + Vector2(6, 6))))
	if open:
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_send_vote(i))
	return card


## The connection dot: green once the live connection is up.
func _show_live() -> void:
	if _game:
		_show_table()  # (the table's dot follows Room.connection)
	if is_instance_valid(_live_tag):
		_live_tag.state = "live" if _live != null and _live.is_live() else "polling"


func _style(bg: Color, radius: int, l: float, t: float, r: float, b: float, border := 0, border_color := UI.INK, lift := 0) -> StyleBoxFlat:
	var s := UI.box(bg, radius, border, border_color, lift)
	s.content_margin_left = l
	s.content_margin_top = t
	s.content_margin_right = r
	s.content_margin_bottom = b
	return s


# ---------------------------------------------------------------- helpers


static func _player(players: Array, id: Variant) -> Dictionary:
	for p in players:
		if p is Dictionary and id != null and p.get("id") == id:
			return p
	return {}


static func _texts(sub: Variant) -> Array:
	var out := []
	if sub is Dictionary and sub.get("cards") is Array:
		for c in sub.cards:
			out.append(str(c.get("text", "")) if c is Dictionary else str(c))
	return out


## The prompt with its blanks filled in by the answers (the web's fill()).
static func _fill(prompt: String, answers: Array) -> String:
	if not prompt.contains("_"):
		return prompt + " " + " / ".join(answers)
	var out := ""
	var i := 0
	var last := 0
	for m in RegEx.create_from_string("_+").search_all(prompt):
		out += prompt.substr(last, m.get_start() - last)
		out += str(answers[i]).trim_suffix(".") if i < answers.size() else "____"
		i += 1
		last = m.get_end()
	return out + prompt.substr(last)
