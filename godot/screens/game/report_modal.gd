extends Modal
## The web's <ReportModal> (src/ui/TableExtras.tsx), for the flag on a player-written card: ask
## why, then send the report.

const REASONS := ["Hateful or harassing", "Sexual content in a non-18+ game", "Personal information", "Spam", "Something else"]

var _text := ""
var _reason: String = REASONS[0]
var _list: VBoxContainer


func _init(card_text: String) -> void:
	super("Report", "“%s”" % card_text)
	_text = card_text
	var p := UI.label("Reports go to the people who run Read The Room. Cards written by players are taken out of the room when the host reports them, or when two players do.", 14, 600, UI.MUTED)
	p.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p.custom_minimum_size.x = 440  # wrap at the dialog's width from the first frame
	body.add_child(p)
	_list = UI.vbox(8)
	body.add_child(_list)
	_fill()
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := UI.button("Cancel")
	cancel.pressed.connect(close)
	row.add_child(cancel)
	var send := UI.button("Report", "primary", "md", "flag")
	send.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	send.pressed.connect(func():
		send.disabled = true
		var ok: bool = await Room.run("report", {"text": _text, "reason": _reason})
		if ok:
			UI.toast_main(self, "Thanks. Reported.")
			close()
		else:
			send.disabled = false)
	row.add_child(send)
	body.add_child(UI.margin(row, 0, 4, 0, 0))


func _fill() -> void:
	for c in _list.get_children():
		c.queue_free()
	for r in REASONS:
		var on: bool = r == _reason
		var b := Button.new()
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.set_meta("sfx", "tab")
		var sb := UI.pad(UI.box(Color("#fff3da") if on else UI.CARD, 14, 2, UI.INK if on else Color(UI.INK, 0.14), 4 if on else 0), 12, 9)
		for s in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(s, sb)
		var row := UI.hbox(10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(16, 16)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_theme_stylebox_override("panel", UI.box(UI.INK if on else UI.CARD, 8, 2 if not on else 5, UI.INK if not on else UI.CARD) if on else UI.box(UI.CARD, 8, 2, UI.INK))
		row.add_child(dot)
		row.add_child(UI.label(r, 15, 750, UI.INK))
		b.add_child(row)
		b.custom_minimum_size.y = 42
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 12
		b.pressed.connect(func():
			_reason = r
			_fill())
		_list.add_child(b)
