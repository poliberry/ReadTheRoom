extends Control
## The game screen: the 3D table with the HUD drawn over it. The bot arena shows here read-only.

const Plates := preload("res://screens/game/plates.gd")
const Callout := preload("res://screens/game/callout.gd")
const TimerDial := preload("res://screens/game/timer_dial.gd")
const PileTags := preload("res://screens/game/pile_tags.gd")
const Reveal := preload("res://screens/game/reveal.gd")
const PauseMenu := preload("res://screens/game/pause_menu.gd")
const Results := preload("res://screens/game/results.gd")
const ReportModal := preload("res://screens/game/report_modal.gd")
const Temperature := preload("res://screens/game/temperature.gd")
const Chaos := preload("res://screens/game/chaos.gd")

const DOUBLE_CLICK_MS := 400

var _table: Table3D
var _viewport: Viewport
var _hud: Control

var _code_tag: Control
var _conn_dot: ConnDot
var _audience_tag: PanelContainer
var _audience_label: Label
var _write_slot: Control

var _plates: Plates
var _effects: EffectsLayer
var _timer: TimerDial
var _callout: Callout
var _pile_tags: PileTags
var _reveal: Reveal
var _deck_info: Label

var _dock: VBoxContainer
var _dock_key := ""
var _dock_button: Button
var _dock_pips: HBoxContainer
var _dock_count: Label

var _side_dock: HBoxContainer
var _chat_slot: Control
var _emote_slot: Control
var _extras_slot: Control
var _soundboard_slot: Control

var _results: Results
var _temp: Temperature
var _chaos: Chaos
var _top_left: HBoxContainer

var _cursor := -1  ## index into _targets() (-1: not on a card yet)
var _cursor_kind := ""
var _hud_mode := false
var _hud_from_chat := false  ## chat was opened from the cards, so closing it goes back
var _cursor_mark: Control
var _controls: VBoxContainer
var _controls_panel: PanelContainer
var _controls_key := ""
var _pause: PauseMenu
var _confirm: Modal

var _selected: Array = []
var _banner_lift := 0.0  ## how far the banner has ridden up over a lifted card
var _judge_pick := -1
var _busy := false
var _round_key := ""
var _last_click := {"key": "", "at": 0, "pos": Vector2.ZERO}

var _prev := {}
var _award_seq := -1
var _confetti_round := -1


func _ready() -> void:
# render straight into the window; a sub-viewport scaled up goes soft
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = get_viewport()
	_viewport.physics_object_picking = true
	var q: String = Prefs.get_value("quality")
	_viewport.msaa_3d = Viewport.MSAA_4X if q == "high" else (Viewport.MSAA_2X if q == "medium" else Viewport.MSAA_DISABLED)
	_table = Table3D.new()
	add_child(_table)
	_table.camera.make_current()
	_table.card_clicked.connect(_on_card)

	_pile_tags = PileTags.new()
	_pile_tags.table = _table
	_pile_tags.react.connect(func(i, e): Room.react(i, e))
	_pile_tags.favourite.connect(func(i):
		Sfx.play("select")
		Room.favourite(i))
	_pile_tags.report.connect(func(text): _show_modal(ReportModal.new(text)))
	add_child(_pile_tags)
	_pile_tags.read_only = Room.watching
	_build_hud()
	Room.updated.connect(_refresh)
	Room.failed.connect(func(msg): _toast(msg, true))
	Pad.input_changed.connect(_on_input_changed)
	Pad.prompts_changed.connect(func(_s): _controls_key = "")
	_refresh()


## Takes the table out of sight at once, while the screen fades out over the menus.
func hide_table() -> void:
	if is_instance_valid(_table):
		_table.visible = false


func _exit_tree() -> void:
	UI.toast_top = -1.0
	UI.toast_max_width = 560.0
	Room.paused = false
	Sfx.set_cue({"scene": "lobby" if Room.in_room() and Room.phase() == "lobby" else "off"})


func _build_hud() -> void:
	_hud = Control.new()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)

	var tl := UI.hbox(8)
	_top_left = tl
	tl.position = Vector2(18, 16)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var menu := UI.icon_button("pause", "Menu (Esc)")
	menu.pressed.connect(_set_paused.bind(true))
	tl.add_child(menu)
	if Room.watching:
		_code_tag = _tag("Bot arena", Color(UI.SLAB, 0.72), UI.PAPER, 10, 2, "eye")
		_code_tag.tooltip_text = "You're watching: the bots play on their own"
		_code_tag.mouse_filter = Control.MOUSE_FILTER_PASS
	else:
		_code_tag = _tag(Room.code, Color(UI.SLAB, 0.72), UI.PAPER, 12, 2)
	tl.add_child(_code_tag)
	_conn_dot = ConnDot.new()
	tl.add_child(_conn_dot)
	_audience_tag = _tag("0", Color(UI.SLAB, 0.72), UI.PAPER, 10, 1, "eye")
	_audience_tag.tooltip_text = "People watching by link"
	_audience_tag.mouse_filter = Control.MOUSE_FILTER_PASS
	_audience_label = _audience_tag.get_child(0).get_child(-1)
	tl.add_child(_audience_tag)
	_hud.add_child(tl)

	_plates = Plates.new()
	_plates.table = _table
	_hud.add_child(_plates)

	_timer = TimerDial.new()
	_timer.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_timer.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_timer.position = Vector2(-18 - 58, 16)
	_hud.add_child(_timer)

	_callout = Callout.new()
	_callout.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_callout.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hud.add_child(_callout)

	_dock = UI.vbox(8)
	_dock.alignment = BoxContainer.ALIGNMENT_END
	_hud.add_child(_dock)

	_reveal = Reveal.new()
	_reveal.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_reveal.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_reveal.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_reveal.visible = false
	_hud.add_child(_reveal)
	_hud.move_child(_reveal, _callout.get_index())  # the winner's banner hangs over the sheet's top edge

	_side_dock = UI.hbox(8)
	_side_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gap := Control.new()
	gap.custom_minimum_size.x = 6
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_child(gap)
	tl.add_child(_side_dock)
	_chat_slot = _dock_slot("ChatSlot")
	_emote_slot = _dock_slot("EmoteSlot")
	_extras_slot = _dock_slot("ExtrasSlot")
	_write_slot = _dock_slot("WriteSlot")
	_soundboard_slot = _dock_slot("SoundboardSlot")
	var chat := ChatDock.new()
	chat.read_only = Room.watching
	_chat_slot.add_child(chat)
	if not Room.watching:
		_emote_slot.add_child(EmoteButton.new())
		_extras_slot.add_child(ExtrasButton.new())
		_soundboard_slot.add_child(SoundboardButton.new())
		var write := WriteCardButton.new()
		write.pressed.connect(_open_write_card)
		_write_slot.add_child(write)

	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.SLAB, 0.82), 8, 1, Color(UI.BRASS, 0.3)), 10, 5))
	_deck_info = UI.label("", 11, 750, Color(UI.PAPER, 0.7))
	info.add_child(_deck_info)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(info)

	_cursor_mark = Control.new()
	_cursor_mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cursor_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor_mark.draw.connect(_draw_cursor)
	_hud.add_child(_cursor_mark)

	_controls_panel = PanelContainer.new()
	_controls_panel.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.SLAB, 0.86), 10, 1, Color(UI.BRASS, 0.3)), 10, 6))
	_controls_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_panel.visible = false
	_controls = UI.vbox(4)
	_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_panel.add_child(_controls)
	_hud.add_child(_controls_panel)

	_temp = Temperature.new()
	_temp.callout = _callout
	_temp.changed.connect(_render)
	_hud.add_child(_temp)

	_chaos = Chaos.new()
	_hud.add_child(_chaos)

	_effects = EffectsLayer.new()
	_hud.add_child(_effects)


func _dock_slot(name: String) -> Control:
	var slot := VBoxContainer.new()
	slot.name = name
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_dock.add_child(slot)
	return slot


func _tag(text: String, bg: Color, fg: Color, size := 10, spacing := 1, icon := "") -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(bg, 6, 1, Color(UI.BRASS, 0.4)), 9, 6))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := UI.hbox(5)
	if icon != "":
		var ic := TextureRect.new()
		ic.texture = UI.icon(icon)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.custom_minimum_size = Vector2(13, 13)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.modulate = fg
		row.add_child(ic)
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", UI.font(850, 100, spacing))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", fg)
	row.add_child(l)
	p.add_child(row)
	return p


func _process(delta: float) -> void:
	if _pause:
		_pause.visible = Nav.modals().is_empty()
	_update_music()
	var vp := get_viewport_rect().size
	var line := _hand_line()
	_plates.hand_line = line
	var base := vp.y * (1.0 - line) - 14
	_dock.size = _dock.get_combined_minimum_size()
	_dock.position = Vector2(vp.x - 26 - _dock.size.x, base - _dock.size.y).round()
	var info := _deck_info.get_parent() as Control
	info.size = info.get_combined_minimum_size()
	var info_right := vp.x - 18 - (58 + 10 if _timer.visible else 0)
	info.position = Vector2(info_right - info.size.x, 16 + 29 - info.size.y / 2).round()
	if _reveal.visible:
		_reveal.set_width(minf(720.0, get_viewport_rect().size.x * 0.64))
		_reveal.size.y = 0  # shrink back to the text after a longer answer
		_reveal.position = Vector2((get_viewport_rect().size.x - _reveal.size.x) / 2, base - _reveal.size.y)
		base = _reveal.position.y - 12
	if _temp.active():
		base = _temp.banner_bottom(base)
	_chaos.layout(base, _plates.my_rect(), 16.0 + 58.0 + 10.0)
	_perk_key()
	_callout.covered = _chaos.banner_showing()
	var callout_h := _callout.get_combined_minimum_size().y
	var home := _reveal.position.y + Reveal.TAB - callout_h if _reveal.visible and not _temp.active() else base - callout_h
	# a lifted card of yours may reach up to the banner: it rides up to stay clear
	var clear := home
	if _table and _callout.visible and not _reveal.visible and not _temp.active():
		var span := Rect2(_callout.global_position, _callout.size)
		for id in _selected:
			var r = _table.card_screen_rect(str(id))
			if r != null and r.end.x > span.position.x - 10 and r.position.x < span.end.x + 10:
				clear = minf(clear, r.position.y - 10 - callout_h)
	_banner_lift = move_toward(_banner_lift, home - clear, 600.0 * delta)
	_callout.set_home_y(roundf(home - _banner_lift))
	UI.toast_top = 14.0
	UI.toast_max_width = 400.0
	_pad_process(delta)


## P or the left trigger opens your perks (and closes them again). Polled: a trigger is an axis, and sends a stream of events.
func _perk_key() -> void:
	if not Input.is_action_just_pressed("rtr_perk") or Room.paused or not _chaos.can_open_sheet():
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return
	var modals := Nav.modals()
	if modals.is_empty() or modals[-1] == _chaos._sheet:
		_chaos.toggle_sheet()


## Top of your hand as a share of the window height.
func _hand_line() -> float:
	if _temp and _temp.active():
		return _temp.hand_line()
	var phase := Room.phase()
	var me := Room.me()
	if (phase != "choosing" and phase != "submitting") or me.is_empty() or me.get("waiting", false) or Room.hand.is_empty():
		return 0.0
	if Room.judge_sits() or Room.benched() or me.get("submitted", false):
		return 0.0825
	return 0.21


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if not Nav.modals().is_empty():
		return
	var handled := true
	if _hud_mode and event.is_action_pressed("ui_cancel"):
		_set_hud_mode(false)
	elif event.is_action_pressed("rtr_pause"):
		_set_hud_mode(false)
		_set_paused(not Room.paused)
	elif Room.paused:
		handled = event.is_action_pressed("ui_cancel")
		if handled:
			_set_paused(false)
	elif event.is_action_pressed("rtr_hud"):
		_set_hud_mode(not _hud_mode)
	elif _hud_mode:
		handled = false
	elif _temp.active() and _temp.handle_input(event):
		pass  # Room Temperature's reactions, or building a line
	elif event.is_action_pressed("rtr_chat"):
		var chat := _chat_slot.get_child(0) as DockPop
		if chat:
			_set_hud_mode(true)
			_hud_from_chat = true
			chat.set_open(true)
	elif _chaos.voting() and (event.is_action_pressed("rtr_select") or event.is_action_pressed("rtr_confirm")):
		_chaos.vote_panel().vote()
		_render()
	elif event is InputEventKey and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		var n: int = event.keycode - KEY_1
		if _chaos.voting():
			_chaos.vote_panel().vote(n)
			_render()
		elif _can_play() and n < Room.hand.size():
			_toggle(Room.hand[n].id)
		elif _can_judge() and n < Room.view.get("submissions", []).size():
			_choose(n)
		elif _can_choose() and n < Room.view.get("promptChoices", []).size():
			_choose(n)
	elif event.is_action_pressed("rtr_select"):
		_select_at_cursor()
	elif event.is_action_pressed("rtr_confirm"):
		if _can_play():
			# nothing picked yet: play the card under the cursor (a one-card prompt)
			if _selected.is_empty() and _pick_count() == 1 and _cursor_target():
				_play_cards([_cursor_target().id])
			else:
				_play_cards(_selected)
		elif _can_judge() or _can_choose():
			_crown(_judge_pick)
	elif event.is_action_pressed("rtr_back"):
		if _can_play() and not _selected.is_empty():
			Sfx.play("back")
			_selected.clear()
			_render()
		else:
			handled = Room.watching
	elif event.is_action_pressed("rtr_favourite"):
		var t: Variant = _cursor_target()
		if t and t.kind == "pile":
			_pile_tags.favourite.emit(int(t.index))
	elif event.is_action_pressed("rtr_react"):
		var t: Variant = _cursor_target()
		if t and t.kind == "pile" and _pile_tags.open_picker(int(t.index)):
			Sfx.play("open")
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


## Where the controller's menu focus goes (core/pad.gd).
func pad_focus_root() -> Control:
	if Room.paused and is_instance_valid(_pause):
		return _pause
	var picker := _pile_tags.picker()
	if picker:
		return picker
	if _hud_mode:
		return _top_left
	if is_instance_valid(_results) and Room.phase() == "gameOver":
		return _results
	return null


func _set_hud_mode(on: bool) -> void:
	if on == _hud_mode:
		return
	_hud_mode = on
	_hud_from_chat = false
	if on:
		Sfx.play("open")
		Pad.focus_first(_top_left)
	else:
		for pop in [_chat_slot, _emote_slot, _extras_slot, _soundboard_slot]:
			if pop.get_child_count() and pop.get_child(0) is DockPop:
				(pop.get_child(0) as DockPop).set_open(false)
		var f := get_viewport().gui_get_focus_owner()
		if f and _top_left.is_ancestor_of(f):
			f.release_focus()
	_controls_key = ""


func _on_input_changed(kind: String) -> void:
	if kind == "mouse":
		_hud_mode = false
		_table.point_at("")
	_controls_key = ""
	_render_dock()


## What the cursor moves over now. Each: {kind, key, index, id}.
func _targets() -> Array:
	var v := Room.view
	var out := []
	if Room.watching:
		return out
	var phase := Room.phase()
	if _can_play():
		for i in Room.hand.size():
			out.append({"kind": "hand", "key": str(Room.hand[i].id), "index": i, "id": Room.hand[i].id})
	elif _can_choose():
		var choices: Array = v.get("promptChoices", []) if v.get("promptChoices") is Array else []
		for i in choices.size():
			out.append({"kind": "choice", "key": "choice-%s" % choices[i].get("id"), "index": i})
	elif phase in ["judging", "vote", "reveal"] and not _chaos.voting():
		var subs: Array = v.get("submissions", []) if v.get("submissions") is Array else []
		for i in subs.size():
			if subs[i].get("cards") != null:
				out.append({"kind": "pile", "key": "pile-%d-%d-0" % [int(v.get("round", 0)), i], "index": i})
	return out


func _cursor_target() -> Variant:
	var t := _targets()
	return t[_cursor] if _cursor >= 0 and _cursor < t.size() else null


## Keeps the cursor on something that's there after an update (a new phase starts it afresh).
func _fit_cursor() -> void:
	var t := _targets()
	var kind: String = t[0].kind if not t.is_empty() else ""
	if kind != _cursor_kind:
		_cursor_kind = kind
		_cursor = -1
		if kind in ["choice", "pile"] and (_can_judge() or _can_choose()) and _judge_pick >= 0:
			_cursor = t.find_custom(func(x): return x.index == _judge_pick)
	_cursor = mini(_cursor, t.size() - 1)


func _move_cursor(step: int) -> void:
	var t := _targets()
	if t.is_empty():
		return
	if _cursor < 0:
		_cursor = 0 if step > 0 else t.size() - 1
	else:
		_cursor = clampi(_cursor + step, 0, t.size() - 1)
	if (_can_judge() or _can_choose()) and t[_cursor].kind != "hand":
		_choose(int(t[_cursor].index))
	else:
		Sfx.play("hover")


func _select_at_cursor() -> void:
	if _cursor < 0:
		_move_cursor(1)
		if not (_can_judge() or _can_choose()):
			return
	var c: Variant = _cursor_target()
	if c == null:
		return
	if c.kind == "hand":
		_toggle(c.id)
	elif _can_judge() or _can_choose():
		_choose(int(c.index))


func _pad_process(delta: float) -> void:
	if _hud_from_chat and not (_chat_slot.get_child(0) as DockPop).is_open:
		_set_hud_mode(false)
	var left := Pad.repeating("rtr_left", delta)
	var right := Pad.repeating("rtr_right", delta)
	var free := Nav.modals().is_empty() and not Room.paused and not _hud_mode and _pile_tags.picker() == null
	if free and get_viewport().gui_get_focus_owner() == null:
		if _temp.active():
			if left or right:
				_temp.move_cursor(-1 if left else 1)
		elif _chaos.voting():
			if left or right:
				_chaos.vote_panel().move(-1 if left else 1)
				_render()
		elif left:
			_move_cursor(-1)
		elif right:
			_move_cursor(1)
# a mouse-clicked button drops focus, but not mid-click: losing it between press and release eats the click
	var f := get_viewport().gui_get_focus_owner()
	if f is BaseButton and is_ancestor_of(f) and Nav.modals().is_empty() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		var root := pad_focus_root()
		if root == null or not root.is_ancestor_of(f):
			f.release_focus()
	var showing := Pad.last_input != "mouse" and free and _cursor_target() != null
	if _temp.active():
		_table.point_at(_temp.pointed() if Pad.last_input != "mouse" and free else "")
	elif _chaos.voting():
		var pile := _chaos.vote_panel().pile_of(_chaos.vote_panel().cursor)
		_table.point_at("pile-%d-%d-0" % [int(Room.view.get("round", 0)), pile] if Pad.last_input != "mouse" and free and pile >= 0 else "")
	else:
		_table.point_at(_cursor_target().key if showing else "")
	_cursor_mark.visible = showing
	if showing:
		_cursor_mark.queue_redraw()
	_render_controls(free)


func _draw_cursor() -> void:
	var t: Variant = _cursor_target()
	if t == null:
		return
	var keys := [t.key]
	if t.kind == "pile":
		keys = []
		for j in maxi(1, _pick_count()):
			keys.append("pile-%d-%d-%d" % [int(Room.view.get("round", 0)), int(t.index), j])
	var r := Rect2()
	var first := true
	for k in keys:
		var cr: Variant = _table.card_screen_rect(k)
		if cr is Rect2:
			r = cr if first else r.merge(cr)
			first = false
	if first:
		return
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.set_border_width_all(4)
	ring.border_color = UI.MUSTARD
	ring.set_corner_radius_all(14)
	ring.anti_aliasing = true
	ring.shadow_color = Color(0, 0, 0, 0.35)
	ring.shadow_size = 8
	_cursor_mark.draw_style_box(ring, r.grow(8))


## The buttons that do something now, as glyphs over the big button.
func _render_controls(free: bool) -> void:
	var t: Variant = _cursor_target()
	var mode := ""
	if Pad.last_input != "mouse" and Prefs.get_value("tableHints") and Room.phase() != "gameOver":
		if _hud_mode:
			mode = "hud"
		elif free and _temp.active():
			mode = "temp"
		elif free and _chaos.voting():
			mode = "vote"
		elif free:
			mode = "play" if _can_play() else ("judge" if (_can_judge() or _can_choose()) else ("pile" if t != null or not _targets().is_empty() else "idle"))
	var vp := get_viewport_rect().size
	var bottom := (_dock.position.y if _dock.get_child_count() > 0 else vp.y * (1.0 - _hand_line()) - 14) - 10
	if _temp.active():
		bottom = _temp.hints_bottom(bottom + 10) - 10
	var room := _controls_room(bottom)
	var key := "%s|%s|%d|%s|%d" % [mode, Pad.style(), _pick_count(), JSON.stringify(_temp.hints()) if mode == "temp" else "", int(room)]
	if key != _controls_key:
		_controls_key = key
		for c in _controls.get_children():
			_controls.remove_child(c)
			c.queue_free()
		var hints := []
		match mode:
			"play":
				hints = [["move", "Move"], ["rtr_select", "Pick"], ["rtr_confirm", "Play"], ["rtr_back", "Clear"]]
			"judge":
				hints = [["move", "Pick"], ["rtr_confirm", "Crown" if _can_judge() else "Use prompt"]]
			"pile":
				hints = [["move", "Move"], ["rtr_favourite", "Favourite"], ["rtr_react", "React"]]
			"vote":
				hints = [["move", "Choose"], ["rtr_select", "Vote"]]
			"hud":
				hints = [["accept", "Press"], ["cancel", "Back to the cards"]]
			"temp":
				hints = _temp.hints()
		if Room.watching and mode != "hud" and mode != "":
			hints = [["rtr_chat", "Chat"], ["rtr_pause", "Menu"]]
		elif mode in ["play", "judge", "pile", "idle", "temp", "vote"]:
			# the vote panel takes the middle: keep the bar short beside it
			hints += [["rtr_hud", "Action bar"]] if mode == "vote" else [["rtr_chat", "Chat"], ["rtr_hud", "Action bar"]]
		# the bar wraps onto more rows rather than run under the banner or the answer sheet
		var row: HBoxContainer
		for h in hints:
			var hint := Glyph.hint(h[0], h[1], 22, Color(UI.PAPER, 0.85))
			if row:
				row.add_child(hint)
				if row.get_combined_minimum_size().x <= room - 22:
					continue
				row.remove_child(hint)
			row = UI.hbox(14)
			row.alignment = BoxContainer.ALIGNMENT_END
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(hint)
			_controls.add_child(row)
		_controls_panel.visible = not hints.is_empty()
	if _controls_panel.visible:
		_controls_panel.size = _controls_panel.get_combined_minimum_size()
		_controls_panel.position = Vector2(vp.x - 26 - _controls_panel.size.x, bottom - _controls_panel.size.y).round()


## How wide the hints bar may be, ending at `bottom`: it keeps to the right of the banner and
## the answer sheet when it would share their rows.
func _controls_room(bottom: float) -> float:
	var right := get_viewport_rect().size.x - 26
	var left := 26.0
	var band := Rect2(0, bottom - 96, right, 96)  # room for three rows
	for c: Control in [_callout, _reveal]:
		if not c.visible or (c == _callout and _callout.covered):
			continue
		var r := Rect2(c.position, c.size)
		if r.position.y < band.end.y and r.end.y > band.position.y:
			left = maxf(left, r.end.x + 12)
	return maxf(right - left, 200.0)


func _pick_count() -> int:
	var p = Room.view.get("prompt")
	return int(p.get("pick", 1)) if p is Dictionary else 1


func _can_play() -> bool:
	if Room.watching:
		return false
	var me := Room.me()
	return Room.phase() == "submitting" and not Room.judge_sits() and not Room.benched() and not bool(me.get("submitted", false)) and not bool(me.get("waiting", false))


func _can_judge() -> bool:
	return not Room.watching and Room.phase() == "judging" and Room.is_judge()


func _can_choose() -> bool:
	return not Room.watching and Room.phase() == "choosing" and Room.is_judge()


func _toggle(card_id: String) -> void:
	if not _can_play():
		return
	Sfx.play("select")
	var pick := _pick_count()
	if _selected.has(card_id):
		_selected.erase(card_id)
	elif pick == 1:
		_selected = [card_id]
	else:
		_selected.append(card_id)
		while _selected.size() > pick:
			_selected.pop_front()
	_render()


func _play_cards(ids: Array) -> void:
	if not _can_play() or ids.size() != _pick_count() or _busy:
		return
	Sfx.play("play")
	var chosen := ids.duplicate()
	_selected.clear()
	_run(func(): await Room.submit(chosen))


## The judge's two picks share one selection: the prompt (choosing) and the winner (judging).
func _choose(i: int) -> void:
	if not _can_judge() and not _can_choose():
		return
	Sfx.play("select")
	_judge_pick = i
	_render()


func _crown(i: int) -> void:
	if i < 0 or _busy:
		return
	if _can_choose():
		Sfx.play("play")
		_run(func(): await Room.choose_prompt(i))
	elif _can_judge():
		_run(func(): await Room.judge(i))


func _run(fn: Callable) -> void:
	if _busy:
		return
	_busy = true
	_render_dock()
	await fn.call()
	_busy = false
	_render_dock()


func _on_card(spec: Dictionary) -> void:
	if Room.paused:
		return
	var key: String = spec.get("key", "")
	var now := Time.get_ticks_msec()
	var mouse := get_viewport().get_mouse_position()
# the first click lifts the card, so a second click on its old spot still counts for it
	var recent: bool = _last_click.key != "" and now - int(_last_click.at) < DOUBLE_CLICK_MS
	var double: bool = recent and (_last_click.key == key or mouse.distance_to(_last_click.pos) < 12)
	if double:
		key = _last_click.key
		spec = _table.spec_for(key)
	_last_click = {"key": "" if double else key, "at": now, "pos": mouse}
	var dbl_play: bool = Prefs.get_value("doubleClickPlay")
	if _temp.active():
		_temp.on_card(key, spec, double)
		return
	if key.begins_with("pile-") and _chaos.voting():
		_chaos.vote_panel().vote(_chaos.vote_panel().option_for_pile(int(spec.get("index", -1))))
		_render()
	elif key.begins_with("choice-") or key.begins_with("pile-"):
		var i := int(spec.get("index", -1))
		if double and dbl_play and (_can_judge() or _can_choose()):
			_crown(i)
		else:
			_choose(i)
	elif Room.hand.any(func(c): return c.id == key):
		if double and dbl_play and _pick_count() == 1 and _can_play():
			_play_cards([key])
		else:
			_toggle(key)


func _set_paused(on: bool) -> void:
	if on == Room.paused:
		return
	Room.paused = on
	if on:
		var can_end := Room.is_host() and not Room.watching and Room.phase() not in ["", "lobby", "gameOver"]
		_pause = PauseMenu.new(true, Room.code != "", Room.watching, can_end)
		_pause.end_game.connect(_request_end)
		_pause.resume.connect(_set_paused.bind(false))
		_pause.settings.connect(func(): Nav.open("settings"))
		_pause.help.connect(func(): Nav.open("help"))
		_pause.audience.connect(func():
			DisplayServer.clipboard_set(Api.PHONE_URL + Room.code.uri_encode())
			_toast("Link copied. Anyone with it can watch the bots." if Room.watching else "Audience link copied. Anyone with it can watch and vote from their phone."))
		_pause.quit.connect(_request_leave)
		add_child(_pause)
	elif _pause:
		_pause.close()
		_pause = null
	_update_music()


func _request_leave() -> void:
	if not Prefs.get_value("confirmLeave") or Room.watching:
		_leave()
		return
	if _confirm and is_instance_valid(_confirm):
		return
	_confirm = Modal.new("Leave game?", "Online game")
	var text := UI.label("A bot will play for you. You can rejoin from the main menu.", 15, 600, UI.MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 440
	_confirm.body.add_child(text)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var stay := UI.button("Stay")
	stay.pressed.connect(_confirm.close)
	row.add_child(stay)
	var go := UI.button("Leave", "primary", "md", "door")
	go.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	go.pressed.connect(_leave)
	row.add_child(go)
	_confirm.body.add_child(UI.margin(row, 0, 6, 0, 0))
	_show_modal(_confirm)


## The pause menu's End game: the host ends it for everyone, after a confirm.
func _request_end() -> void:
	if _confirm and is_instance_valid(_confirm):
		return
	_confirm = Modal.new("End the game?", "Online game")
	var text := UI.label("Everyone goes to the results. Nobody wins: the scores stand as they are, and you can play again from there.", 15, 600, UI.MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 440
	_confirm.body.add_child(text)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var stay := UI.button("Keep playing")
	stay.pressed.connect(_confirm.close)
	row.add_child(stay)
	var go := UI.button("End game", "primary", "md", "flag")
	go.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	go.pressed.connect(func():
		go.disabled = true
		if await Room.end_game():
			if _confirm and is_instance_valid(_confirm):
				_confirm.close()
			_set_paused(false)
		elif is_instance_valid(go):
			go.disabled = false)
	row.add_child(go)
	_confirm.body.add_child(UI.margin(row, 0, 6, 0, 0))
	_show_modal(_confirm)


func _show_modal(m: Modal) -> void:
	Nav.show_modal(m)


func _leave() -> void:
	if _confirm and is_instance_valid(_confirm):
		_confirm.queue_free()
	if Room.watching:
		Nav.back()
		return
	Room.leave()


func _open_write_card() -> void:
	_show_modal(WriteCardModal.new())


func _toast(text: String, error := false) -> void:
	UI.toast_main(self, text, error)


func _refresh() -> void:
	var v := Room.view
	if v.is_empty():
		return
	var rk := "%s-%s" % [v.get("round"), v.get("phase")]
	if rk != _round_key:
		_round_key = rk
		_selected.clear()
		_judge_pick = -1
	_selected = _selected.filter(func(id): return Room.hand.any(func(c): return c.id == id))
	_fit_cursor()
	_sounds(v)
	_awards(v)
	_render()


func _render() -> void:
	var v := Room.view
	if v.is_empty():
		return
	var me_id := Auth.my_id()
	var phase := Room.phase()
	_chaos.update_view(v, me_id, Room.watching, _selected)
	if _temp.active():
		_table.show_state(_temp.table_view(), Room.hand, me_id, Room.submitted, _temp.selected(), _temp.judge_pick())
	else:
		# in a vote the answer you're on (or voted for) lights like a judge's pick
		_table.show_state(v, Room.hand, me_id, Room.submitted, _selected, _chaos.vote_panel().shown_pile() if phase == "vote" else _judge_pick)
	_plates.update_view(v, me_id)
	_timer.update_view(v)
	if _temp.active():
		_temp.sync()
	else:
		_temp.visible = false
		_callout.update_view(v, me_id, _pick_count(), Prefs.get_value("tableHints"), Room.submitted.size(), Room.watching)
	_pile_tags.update_view(v, me_id, Room.submitted)
	_reveal.update_view(v, me_id)
	_effects.update_effects(v.get("effects", []) if v.get("effects") is Array else [], v.get("players", []))
	var settings: Dictionary = v.get("settings", {})
	_deck_info.text = "Round %d    First to %d" % [int(v.get("round", 0)), int(settings.get("pointsToWin", 7))]
	_render_top_left(v)
	_render_dock()
	_extras_slot.visible = phase != "gameOver"
	_render_results(v)
	if phase == "reveal" and v.get("roundWinnerId") == me_id and _confetti_round != int(v.get("round", 0)):
		_confetti_round = int(v.get("round", 0))
		add_child(Confetti.new())
	_update_music()


func _render_top_left(v: Dictionary) -> void:
	_conn_dot.state = Room.connection
	var audience := int(v.get("audience", 0))
	_audience_tag.visible = audience > 0
	_audience_label.text = str(audience)
	var show_cp: bool = v.get("phase") != "gameOver"
	_write_slot.visible = show_cp


func _render_dock() -> void:
	var can_play := _can_play()
	var can_judge := _can_judge()
	var can_choose := _can_choose()
	var pick := _pick_count()
	var mode := "play" if can_play else ("judge" if can_judge else ("choose" if can_choose else ""))
	var key := "%s|%d|%s|%s" % [mode, pick, Prefs.get_value("tableHints"), Pad.last_input == "mouse"]
	if key != _dock_key:
		_dock_key = key
		for c in _dock.get_children():
			c.queue_free()
		_dock_button = null
		_dock_pips = null
		if mode == "":
			return
		if can_play and pick > 1:
			var row := UI.hbox(8)
			row.alignment = BoxContainer.ALIGNMENT_END
			_dock_count = _hint_label("")
			row.add_child(_dock_count)
			_dock_pips = UI.hbox(5)
			_dock_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			for i in pick:
				var pip := Panel.new()
				pip.custom_minimum_size = Vector2(12, 16)
				_dock_pips.add_child(pip)
			row.add_child(_dock_pips)
			row.size_flags_horizontal = Control.SIZE_SHRINK_END
			_dock.add_child(row)
		if can_play:
			_dock_button = UI.button("Play %d cards" % pick if pick > 1 else "Play card", "primary", "lg", "play")
			_dock_button.pressed.connect(func(): _play_cards(_selected))
		elif can_choose:
			_dock_button = UI.button("Use this prompt", "mustard", "lg", "play")
			_dock_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_dock_button.pressed.connect(func(): _crown(_judge_pick))
		else:
			_dock_button = UI.button("Crown winner", "mustard", "lg", "crown")
			_dock_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_dock_button.add_theme_constant_override("icon_max_width", 26)
			_dock_button.pressed.connect(func(): _crown(_judge_pick))
		_dock_button.set_meta("sfx", "none")
		_dock_button.size_flags_horizontal = Control.SIZE_SHRINK_END
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			var sb: StyleBox = _dock_button.get_theme_stylebox(st).duplicate()
			sb.content_margin_top += 3
			sb.content_margin_bottom += 3
			sb.content_margin_left += 2
			sb.content_margin_right += 2
			_dock_button.add_theme_stylebox_override(st, sb)
		var normal: StyleBoxFlat = _dock_button.get_theme_stylebox("normal").duplicate()
		normal.bg_color = normal.bg_color.lerp(Color(normal.bg_color.get_luminance(), normal.bg_color.get_luminance(), normal.bg_color.get_luminance()), 0.8)
		_dock_button.add_theme_stylebox_override("disabled", normal)
		_dock_button.add_theme_color_override("font_disabled_color", _dock_button.get_theme_color("font_color"))
		_dock_button.add_theme_color_override("icon_disabled_color", _dock_button.get_theme_color("font_color"))
		if Prefs.get_value("tableHints") and Pad.last_input == "mouse":
			var hint := PanelContainer.new()
			hint.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.SLAB, 0.82), 8, 1, Color(UI.BRASS, 0.3)), 9, 4))
			var hr := UI.hbox(5)
			hr.add_child(Glyph.new("rtr_confirm", 20))
			var to := UI.label("to confirm", 12, 700, Color(UI.PAPER, 0.85))
			to.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hr.add_child(to)
			hint.add_child(hr)
			hint.size_flags_horizontal = Control.SIZE_SHRINK_END
			_dock.add_child(hint)
		_dock.add_child(_dock_button)
		if not Prefs.get_value("reduceMotion"):
			_dock.modulate.a = 0
			create_tween().tween_property(_dock, "modulate:a", 1.0, 0.3)
	if _dock_button == null:
		return
	var ready := false
	if can_play:
		ready = _selected.size() == pick
	else:
		ready = _judge_pick >= 0
	_dock_button.disabled = not ready or _busy
	_dock_button.modulate.a = 1.0 if not _dock_button.disabled else 0.55
	_dock_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not _dock_button.disabled else Control.CURSOR_FORBIDDEN
	if _dock_pips:
		_dock_count.text = "%d/%d chosen" % [_selected.size(), pick]
		for i in _dock_pips.get_child_count():
			var on := i < _selected.size()
			var pip: Panel = _dock_pips.get_child(i)
			pip.add_theme_stylebox_override("panel", UI.box(UI.ACCENT if on else Color(0, 0, 0, 0), 3, 2, UI.ACCENT if on else UI.PAPER))
			pip.modulate.a = 1.0 if on else 0.6


func _hint_label(text: String) -> Label:
	var l := UI.label(text, 12, 700, Color(UI.PAPER, 0.85))
	var sb := UI.pad(UI.box(Color(UI.SLAB, 0.82), 8, 1, Color(UI.BRASS, 0.3)), 9, 4)
	l.add_theme_stylebox_override("normal", sb)
	return l


func _render_results(v: Dictionary) -> void:
	if v.get("phase") != "gameOver":
		if _results:
			_results.queue_free()
			_results = null
		return
	if _results:
		_results.update_view(v)
		return
	_results = Results.new(v, Auth.my_id(), Room.watching)
	_results.leave.connect(_leave)
	_results.write.connect(_open_write_card)
	add_child(_results)
	if _pause:
		move_child(_pause, -1)


func _sounds(v: Dictionary) -> void:
	var me_id := Auth.my_id()
	var phase := str(v.get("phase"))
	var rnd := int(v.get("round", 0))
	var subs := (v.get("submissions", []) as Array).size()
	var p := _prev
	if p.get("round") != rnd and phase in ["choosing", "submitting", "pitch"]:
		Sfx.play("deal")
		if v.get("czarId") == me_id:
			_later(0.4, "yourTurn")
			Pad.rumble(0.35, 0.0, 0.15)
	if p.get("phase") != phase:
		if p.get("phase") == "choosing" and phase == "submitting":
			_later(0.12, "card")
		if phase == "judging" and v.get("czarId") == me_id:
			Sfx.play("yourTurn")
			Pad.rumble(0.35, 0.0, 0.15)
		if phase == "judging":
			_later(0.15, "card")
		if phase == "vote":
			_later(0.15, "card")
			if Room.chaos.get("canVote", false):
				Sfx.play("yourTurn")
				Pad.rumble(0.4, 0.2, 0.16)
		if phase == "predict":
			_later(0.12, "card")
		if phase == "react":
			Sfx.play("yourTurn")
			Pad.rumble(0.4, 0.2, 0.16)
		if phase == "read":
			var won := false
			var t = v.get("temperature")
			for r in (t.get("results", []) if t is Dictionary and t.get("results") is Array else []):
				if r.get("id") == me_id and int(r.get("points", 0)) > 0:
					won = true
			Sfx.play("win" if won else "card")
		if phase == "reveal":
			Sfx.sting("triumph_round")
			Sfx.play("win" if v.get("roundWinnerId") == me_id else "card")
			if v.get("roundWinnerId") == me_id:
				Pad.rumble(0.5, 0.35, 0.3)
		if phase == "gameOver":
			if not v.get("endedEarly", false):
				Sfx.sting("triumph_game")
			Sfx.play("card" if v.get("endedEarly", false) else "win" if v.get("gameWinnerId") == me_id else "lose")
			if v.get("gameWinnerId") == me_id:
				Pad.rumble(0.8, 0.7, 0.7)
	elif phase == "submitting" and int(p.get("subs", 0)) < subs:
		Sfx.play("card")
	_prev = {"phase": phase, "round": rnd, "subs": subs}


func _later(s: float, sound: String) -> void:
	get_tree().create_timer(s).timeout.connect(func(): Sfx.play(sound))


## The music cue for the table: pause loop while paused, results after the game, stems by phase otherwise.
func _update_music() -> void:
	var v := Room.view
	var phase := Room.phase()
	var scene := "build"
	if Room.paused and phase != "lobby":
		scene = "pause"
	else:
		match phase:
			"lobby":
				scene = "lobby"
			"gameOver":
				scene = "results"
			"choosing", "pitch":
				scene = "calm"
			"judging":
				scene = "judging"
			"reveal", "read":
				scene = "reveal"
	var cue := {"scene": scene}
	if scene == "build":
		var players := (v.get("players", []) as Array).size() - 1
		var subs := (v.get("submissions", []) as Array).size()
		cue["piles"] = snappedf(clampf(float(subs) / maxf(players, 1.0), 0.0, 1.0), 0.25)
		var dl = v.get("deadline")
		if dl != null:
			var left := float(dl) - Api.server_now()
			cue["urgent"] = left > 0.0 and left < 10000.0
	var chaos := _chaos_cue(v)
	if scene == "pause":
		chaos.erase("scene")
	cue.merge(chaos, true)
	Sfx.set_cue(cue)


## The one place the Chaos view fields become music cue keys: hot_potato, blackout, match_point and sudden_death (bools),
## and "scene": "vote" for the vote suspense. The same reading of the view as shared/chaos.ts musicCue, so the TV and the web agree.
static func _chaos_cue(v: Dictionary) -> Dictionary:
	var c = v.get("chaos")
	var phase := str(v.get("phase", ""))
	if not (c is Dictionary) or phase in ["", "lobby", "gameOver"]:
		return {}
	var cue := {}
	if phase == "vote":
		cue["scene"] = "vote"
	if c.get("suddenDeath") is Array:
		cue["sudden_death"] = true
	elif phase == "submitting" and c.get("event") == "hotPotato":
		cue["hot_potato"] = true
	elif phase in ["choosing", "submitting"] and c.get("event") == "blackout":
		cue["blackout"] = true
	if c.get("matchPoint") is Array and not (c.matchPoint as Array).is_empty():
		cue["match_point"] = true
	return cue


func _awards(v: Dictionary) -> void:
	var last = v.get("lastAward")
	if _award_seq < 0:
		_award_seq = int(last.get("seq", 0)) if last is Dictionary else 0
	var list: Array = v.get("awards", []) if v.get("awards") is Array else ([last] if last is Dictionary else [])
	var fresh := list.filter(func(a): return int(a.get("seq", 0)) > _award_seq)
	if fresh.is_empty():
		return
	for a in fresh:
		_award_seq = maxi(_award_seq, int(a.seq))
	var msg := award_message(fresh.filter(func(a): return a.get("playerId") == Auth.my_id()))
	if msg != "":
		get_tree().create_timer(0.9).timeout.connect(func():
			if is_inside_tree():
				_toast(msg))


static func award_message(mine: Array) -> String:
	if mine.is_empty():
		return ""
	var pts := func(n: int) -> String: return "%d Card Point%s" % [n, "" if n == 1 else "s"]
	var sum := func(r: String) -> int:
		var n := 0
		for a in mine:
			if a.get("reason") == r:
				n += int(a.get("amount", 0))
		return n
	var parts: Array[String] = []
	if sum.call("game"):
		parts.append("you won the game: +%s" % pts.call(sum.call("game")))
	if sum.call("round"):
		parts.append("your card won: +%s" % pts.call(sum.call("round")))
	var favs := mine.filter(func(a): return a.get("reason") == "favourite").size()
	if favs:
		parts.append("%s favourited your card: +%s" % ["someone" if favs == 1 else "%d players" % favs, pts.call(sum.call("favourite"))])
	if sum.call("backed"):
		parts.append("you favourited the winner: +%s" % pts.call(sum.call("backed")))
	if sum.call("time"):
		parts.append("an hour of play: +%s" % pts.call(sum.call("time")))
	if sum.call("crowd"):
		parts.append("the audience loved your card: +%s" % pts.call(sum.call("crowd")))
	if sum.call("read"):
		parts.append("you read the whole room: +%s" % pts.call(sum.call("read")))
	var text := ", ".join(parts)
	if text == "":
		return ""
	return text.left(1).to_upper() + text.substr(1) + ("! Spend them on custom cards." if sum.call("game") else "")
