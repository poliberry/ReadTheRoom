class_name ChatDock
extends DockPop
## The web's <ChatDock> (src/ui/TableExtras.tsx): a round chat button with an unread count that
## opens the room chat. The newest message from someone else peeks out beside the button for a
## few seconds. Follows Room by itself.
##   ChatDock.new()          # "hud": in the game's top bar; the panel opens below
##   ChatDock.new("lobby")   # fixed to the screen's bottom-right corner; the panel opens above

const PEEK_SECONDS := 5.0

var _seen := 0.0  ## seq of the last message read
var _peeked := 0.0  ## seq of the last message that peeked (or was there when we arrived)
var _prev_unread := 0
var _log: ChatLog
var _field: LineEdit
var _send: Button
var _peek: Control
var read_only := false  ## watching: read the table's chat, no box to type in


func _init(where := "hud") -> void:
	super("chat", "Chat", where)
	close_outside = false  # the web's chat stays open until closed


func _ready() -> void:
	if placement == "lobby":
		# .chat-dock.lobby: position fixed, right 22px, bottom 22px
		set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		offset_left = -22 - custom_minimum_size.x
		offset_top = -22 - custom_minimum_size.y
		offset_right = -22
		offset_bottom = -22
	var last := _last_seq()
	_seen = last
	_peeked = last
	Room.updated.connect(_refresh)
	_refresh()


func _last_seq() -> float:
	var chat = Room.view.get("chat")
	return float(chat.back().get("seq", 0)) if chat is Array and chat.size() else 0.0


func _refresh() -> void:
	var chat = Room.view.get("chat")
	visible = chat is Array  # older servers have no chat
	if not visible:
		return
	var last := _last_seq()
	if is_open:
		_seen = last
		_log.show_chat(chat, Room.view.get("players", []), Auth.my_id())
	# unread: other people's messages since we last looked
	var unread := 0
	if not is_open:
		for m in chat:
			if float(m.get("seq", 0)) > _seen and m.get("by") != null and m.get("by") != Auth.my_id():
				unread += 1
	if unread > _prev_unread:
		Sfx.play("select")
	_prev_unread = unread
	button.set_badge("" if unread == 0 else ("9+" if unread > 9 else str(unread)))
	# the newest message from someone else peeks out
	if last > _peeked:
		_peeked = last
		var m: Dictionary = chat.back()
		if not is_open and m.get("by") != null and m.get("by") != Auth.my_id():
			_show_peek(m)


func _opened(now_open: bool) -> void:
	if now_open:
		_hide_peek()
		_seen = _last_seq()
		_log.show_chat(Room.view.get("chat", []), Room.view.get("players", []), Auth.my_id())
		if not read_only:
			_field.grab_focus.call_deferred()
	_refresh()


# ---------------------------------------------------------------- the panel


func _build_pop() -> Control:
	# .chat-panel.paper: 340px wide, padding 12 12 10
	var panel := DockPop.paper_panel(12, minf(340, get_viewport_rect().size.x - 100))
	(panel.get_theme_stylebox("panel") as StyleBox).content_margin_bottom = 10
	var col := UI.vbox(0)
	panel.add_child(col)
	var head := UI.hbox(8)
	var title := UI.eyebrow("Table chat" if read_only else "Room chat")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var x := UI.icon_button("close", "Close", true, 28)
	x.add_theme_constant_override("icon_max_width", 14)
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = x.get_theme_stylebox(st).duplicate()
		sb.set_corner_radius_all(8)
		UI.pad(sb, 5, 5)
		x.add_theme_stylebox_override(st, sb)
	x.pressed.connect(func(): set_open(false))
	head.add_child(x)
	col.add_child(UI.margin(head, 0, 0, 0, 8))
	_log = ChatLog.new()
	col.add_child(_log)
	# .chat-input: the text box and a small dark send button
	var row := UI.hbox(6)
	_field = DockPop.small_input("Say something…", 200)
	_field.text_submitted.connect(func(_t): _say())
	_field.text_changed.connect(func(_t): _send.disabled = _field.text.strip_edges() == "")
	_field.gui_input.connect(func(e: InputEvent):
		if e.is_action_pressed("ui_cancel"):
			_field.accept_event()
			set_open(false))
	row.add_child(_field)
	_send = UI.button("", "dark", "sm")
	_send.tooltip_text = "Send"
	_send.custom_minimum_size = Vector2(44, 0)
	_send.disabled = true
	_send.draw.connect(func():
		var s := Vector2(16, 16)
		var face := 0.0
		if not _send.disabled:
			match _send.get_draw_mode():
				BaseButton.DRAW_HOVER:
					face = -2.0
				BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
					face = 3.0
		_send.draw_texture_rect(UI.icon("send"), Rect2((_send.size - s) / 2 + Vector2(0, face), s), false, Color(UI.PAPER, 0.6 if _send.disabled else 1.0)))
	_send.pressed.connect(_say)
	row.add_child(_send)
	if read_only:
		row.queue_free()
	else:
		col.add_child(UI.margin(row, 0, 6, 0, 0))
	return panel


func _say() -> void:
	var t := _field.text.strip_edges()
	if t == "":
		return
	if NopeOverlay.nope(self, t):
		return
	_field.text = ""
	_send.disabled = true
	await Room.chat(t)


# ---------------------------------------------------------------- the peek


## .chat-peek: the newest message beside the button, for 5 seconds. Click it to open the chat.
func _show_peek(m: Dictionary) -> void:
	_hide_peek()
	var b := Button.new()
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = "Open chat"
	b.focus_mode = Control.FOCUS_NONE
	var sb := UI.pad(UI.box(UI.CARD, 14, 2, UI.INK), 12, 7)
	sb.content_margin_bottom = 8
	if placement == "lobby":
		sb.corner_radius_bottom_right = 4
	else:
		sb.corner_radius_bottom_left = 4
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 9
	sb.shadow_offset = Vector2(0, 6)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		b.add_theme_stylebox_override(st, sb)
	var col := UI.vbox(1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var who := UI.hbox(6)
	var avatar := 0
	for p in Room.view.get("players", []):
		if p.get("id") == m.by:
			avatar = int(p.get("avatar", 0))
	var name := UI.label(str(m.get("name", "")), 11, 850, UI.avatar_color(avatar))
	who.add_child(name)
	if m.get("bot", false):
		var tag := PanelContainer.new()
		tag.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.INK, 0.1), 5), 5, 0))
		var tl := UI.label("BOT", 9, 800, UI.MUTED)
		tl.add_theme_font_override("font", UI.font(800, 100, 0))
		tag.add_child(tl)
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		who.add_child(tag)
	col.add_child(who)
	var what := UI.label(str(m.get("text", "")), 13, 650, UI.INK)
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what.max_lines_visible = 3
	what.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# max-width: min(280px, 100vw - 100px), else as wide as the text
	var font: Font = what.get_theme_font("font")
	var natural := font.get_string_size(what.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var natural_name := UI.font(850).get_string_size(name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + (40 if m.get("bot", false) else 0)
	what.custom_minimum_size.x = minf(maxf(natural + 2, natural_name), minf(280, get_viewport_rect().size.x - 100) - 28)
	col.add_child(what)
	b.add_child(col)
	b.resized.connect(func():
		col.position = Vector2(12, 7)
		col.size = b.size - Vector2(24, 15))
	b.custom_minimum_size = col.get_combined_minimum_size() + Vector2(24, 15)
	b.pressed.connect(func(): set_open(true))
	add_child(b)
	b.reset_size()
	var s := b.size
	var bs := custom_minimum_size
	# hud: under the button; lobby: right 68px, bottom 8px
	b.position = Vector2(0, bs.y + 10).round() if placement == "hud" else Vector2(-12 - s.x, bs.y - 8 - s.y)
	_peek = b
	# peek-in (0.32s spring from 85%), then peek-out (fade from 4.6s)
	b.pivot_offset = Vector2.ZERO if placement == "hud" else s
	if not Prefs.get_value("reduceMotion"):
		b.modulate.a = 0
		b.scale = Vector2(0.85, 0.85)
		var tw := b.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "modulate:a", 1.0, 0.32)
		tw.tween_property(b, "scale", Vector2.ONE, 0.32)
		var out := b.create_tween()
		out.tween_interval(4.6)
		out.tween_property(b, "modulate:a", 0.0, 0.4)
	get_tree().create_timer(PEEK_SECONDS).timeout.connect(func():
		if _peek == b:
			_hide_peek())


func _hide_peek() -> void:
	if is_instance_valid(_peek):
		_peek.queue_free()
	_peek = null
