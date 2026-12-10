class_name Modal
extends Control
## A dialog on paper over a dimmed screen (the web's <Modal>): optional eyebrow + title, a close
## button, Esc / click-outside to close. Fill `body`, then Nav.show_modal(modal).
##
##   var m := Modal.new("Settings", "", true)
##   m.body.add_child(...)
##   Nav.show_modal(m)

signal closed

var body: VBoxContainer  ## put the dialog's contents here
var closable := true
var _panel: PanelContainer
var _scroll: ScrollContainer
var _wide := false


func _init(title := "", eyebrow := "", wide := false, can_close := true) -> void:
	_wide = wide
	closable = can_close
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(8 / 255.0, 11 / 255.0, 16 / 255.0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	add_child(dim)

	_panel = UI.paper(28)
	add_child(_panel)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_scroll)
	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(col)

	if title != "" or can_close:
		var head := UI.hbox(12)
		var titles := UI.vbox(4)
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if eyebrow != "":
			titles.add_child(UI.eyebrow(eyebrow))
		if title != "":
			var h := UI.heading(title, 34, UI.INK)
			h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			titles.add_child(h)
		head.add_child(titles)
		if can_close:
			var x := UI.icon_button("close", "Close", true)
			x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			x.set_meta("sfx", "none")
			x.pressed.connect(close)
			head.add_child(x)
		col.add_child(head)
		col.add_child(_gap(18))
	body = UI.vbox(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(body)


func _ready() -> void:
	Sfx.play("open")
	_layout()
	get_viewport().size_changed.connect(_layout)
	# deal in: rise, untilt and fade up
	_panel.pivot_offset = _panel.size / 2
	if not Prefs.get_value("reduceMotion"):
		_panel.modulate.a = 0
		_panel.rotation = deg_to_rad(-1.5)
		_panel.scale = Vector2(0.97, 0.97)
		_deal_dy = 24.0
		var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_panel, "modulate:a", 1.0, 0.2)
		tw.tween_property(_panel, "rotation", 0.0, 0.32)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.32)
		tw.tween_property(self, "_deal_dy", 0.0, 0.32)  # an offset: the centre itself may still move


func _layout() -> void:
	var vp := get_viewport_rect().size
	var w := minf(760.0 if _wide else 520.0, vp.x * (0.94 if _wide else 0.92))
	var max_h := minf(vp.y * 0.88, vp.y - 24)
	_panel.custom_minimum_size.x = w
	_panel.size.x = w
	# the scroll area takes the content's height, capped so the dialog fits on screen
	var content_h: float = _scroll.get_child(0).get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = minf(content_h, max_h - 56)
	_panel.reset_size()
	_panel.size.x = w
	_centre()


var _deal_dy := 0.0  ## the deal-in's drop below the centre (animates to 0)


## Centred on the panel's real size (which settles a frame after contents change), plus the deal-in.
func _centre() -> void:
	var vp := get_viewport_rect().size
	var h := maxf(_panel.size.y, _panel.get_combined_minimum_size().y)
	var want := Vector2(roundf((vp.x - _panel.size.x) / 2), roundf((vp.y - h) / 2 + _deal_dy))
	if _panel.position != want:
		_panel.position = want


func _process(_d: float) -> void:
	# keep fitting as the contents change (tabs, async loads)
	var content_h: float = _scroll.get_child(0).get_combined_minimum_size().y
	var vp := get_viewport_rect().size
	var want := minf(content_h, minf(vp.y * 0.88, vp.y - 24) - 56)
	if absf(_scroll.custom_minimum_size.y - want) > 0.5:
		_layout()
	_centre()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and closable and _is_top():
		get_viewport().set_input_as_handled()
		close()


func _is_top() -> bool:
	var host := get_parent()
	return host and host.get_child(host.get_child_count() - 1) == self


func close() -> void:
	if not closable or is_queued_for_deletion():
		return
	Sfx.play("close")
	closed.emit()
	queue_free()


static func _gap(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c
