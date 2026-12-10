extends "res://screens/overlays/overlay_modal.gd"
## The web's ReportModal (src/ui/TableExtras.tsx): ask why, then send a report.
##   Nav.show_modal(ReportModal.new("Hall of fame card", func(reason) -> String: ...))
## The callable sends it and returns "" or an error message.

const Kit := preload("res://screens/overlays/kit.gd")
const REASONS := ["Hateful or harassing", "Sexual content in a non-18+ game", "Personal information", "Spam", "Something else"]

var _send: Callable
var _reason: String = REASONS[0]
var _options := {}
var _go: Button


func _init(what: String, send: Callable) -> void:
	super("Report", what)
	_send = send
	var p := UI.label("Reports go to the people who run Read The Room. Cards written by players are taken out of the room when the host reports them, or when two players do.", 14, 600, UI.MUTED)
	p.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p.add_theme_constant_override("line_spacing", 4)
	body.add_child(p)
	var col := UI.vbox(8)
	for r in REASONS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size.y = 42
		b.set_meta("sfx", "tick")
		var row := UI.hbox(10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 12
		var dot := Kit.Painted.new(Vector2(16, 16), func(c: Control):
			var on: bool = _reason == r
			var ctr := c.size / 2
			c.draw_circle(ctr, 7.5, UI.INK if on else Color(UI.INK, 0.45), true, -1, true)
			c.draw_circle(ctr, 6, UI.CARD, true, -1, true)
			if on:
				c.draw_circle(ctr, 3.5, UI.INK, true, -1, true))
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var l := UI.label(r, 15, 750, UI.INK)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
		b.add_child(row)
		b.pressed.connect(func():
			_reason = r
			_style())
		_options[r] = b
		col.add_child(b)
	body.add_child(UI.margin(col, 0, 0, 0, 4))
	var foot := UI.hbox(10)
	foot.add_child(UI.spacer())
	var cancel := UI.button("Cancel")
	cancel.pressed.connect(close)
	foot.add_child(cancel)
	_go = Kit.icon_first(UI.button("Report", "primary", "md", "flag"))
	_go.pressed.connect(_report)
	foot.add_child(_go)
	body.add_child(foot)
	_style()


## .tile.sel for the chosen reason, .tile.flat for the rest.
func _style() -> void:
	for r in _options:
		var b: Button = _options[r]
		var sb := UI.box(Color("#fff3da"), 14, 2, UI.INK, 4) if r == _reason else UI.box(UI.CARD, 14, 2, Color(UI.INK, 0.14))
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(st, sb)
		b.add_theme_stylebox_override("focus", UI._focus_ring())
		for d in b.find_children("*", "Control", true, false):
			d.queue_redraw()


func _report() -> void:
	_go.disabled = true
	var err: String = await _send.call(_reason)
	if not is_instance_valid(_go):
		return
	if err != "":
		_go.disabled = false
		UI.toast_main(self, err, true)
		return
	UI.toast_main(self, "Thanks. Reported.")
	close()
