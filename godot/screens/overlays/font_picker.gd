extends PanelContainer
## The web's SystemFontPicker: a searchable list of the fonts installed on this computer, each
## name shown with a sample in its own font. Where the list isn't available, type a name instead.

signal picked(name: String)
signal closed

const Kit := preload("res://screens/overlays/kit.gd")
const SAMPLE := "The group chat went silent."
const MAX_SHOWN := 150

static var _fonts: Variant = null  # sorted installed font families (cached), or [] if unknown

var _current := ""
var _search: LineEdit
var _list: VBoxContainer
var _scroll: ScrollContainer
var _typed_row: Control
var _typed_sample: Label


func _init(what: String, current: String) -> void:
	_current = current
	add_theme_stylebox_override("panel", Kit.tile_box(12))
	var col := UI.vbox(8)
	add_child(col)
	var head := UI.hbox(8)
	var title := UI.label("A font on this computer, for " + what, 15, 800, UI.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var x := Kit.small_icon_button("close", "Close")
	x.pressed.connect(func(): closed.emit())
	head.add_child(x)
	col.add_child(head)

	var fonts := _installed()
	_search = UI.text_input("Search your fonts…" if fonts.size() else "Type a font name, e.g. Comic Sans MS", current, 100)
	_search.text_changed.connect(func(_t: String): _refresh())
	_search.text_submitted.connect(func(t: String):
		if fonts.is_empty() and t.strip_edges() != "":
			picked.emit(t.strip_edges()))
	col.add_child(_search)

	if fonts.size():
		_scroll = ScrollContainer.new()
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_scroll.custom_minimum_size.y = 240
		var bg := PanelContainer.new()
		bg.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, 0.04), 10))
		bg.add_child(_scroll)
		_list = UI.vbox(0)
		_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.add_child(_list)
		col.add_child(bg)
	else:
		_typed_row = UI.hbox(10)
		_typed_sample = UI.label(SAMPLE, 17, 500, UI.INK)
		_typed_sample.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_typed_sample.clip_text = true
		_typed_row.add_child(_typed_sample)
		var use := UI.button("Use it", "dark", "sm")
		use.pressed.connect(func(): picked.emit(_search.text.strip_edges()))
		_typed_row.add_child(use)
		col.add_child(_typed_row)
		var note := UI.label("If the sample shows in a fallback font, that name isn't installed. Other players see their own fonts.", 12, 650, UI.MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(note)
	_refresh()


func _ready() -> void:
	_search.grab_focus.call_deferred()
	_search.caret_column = _search.text.length()


func _unhandled_input(event: InputEvent) -> void:
	# Esc closes the list, not the whole settings window
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		closed.emit()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _search and _search.has_focus():
		get_viewport().set_input_as_handled()
		closed.emit()


static func _installed() -> Array:
	if _fonts == null:
		var names := {}
		for f in OS.get_system_fonts():
			var n := str(f).strip_edges()
			if n != "" and not n.begins_with("."):
				names[n] = true
		var list := names.keys()
		list.sort_custom(func(a: String, b: String): return a.naturalnocasecmp_to(b) < 0)
		_fonts = list
	return _fonts


func _refresh() -> void:
	var q := _search.text.strip_edges().to_lower()
	if _typed_row:
		_typed_row.visible = q != ""
		_typed_sample.add_theme_font_override("font", Look.system_font(_search.text.strip_edges(), 400))
		return
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var shown := []
	for f in _installed():
		if q == "" or f.to_lower().contains(q):
			shown.append(f)
			if shown.size() >= MAX_SHOWN:
				break
	for f in shown:
		_list.add_child(_option(f))
	if shown.is_empty():
		_list.add_child(UI.margin(UI.label("No font called that here.", 12, 650, UI.MUTED), 8, 8, 8, 8))
	elif shown.size() == MAX_SHOWN and _installed().size() > MAX_SHOWN:
		_list.add_child(UI.margin(UI.label("Keep typing to narrow it down.", 12, 650, UI.MUTED), 8, 8, 8, 8))


## .font-opt: the font's name, small, over a sample in that font.
func _option(name: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 48
	b.tooltip_text = name
	var on := name == _current
	var hot := UI.box(Color(UI.INK, 0.08), 0)
	b.add_theme_stylebox_override("normal", hot if on else StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", hot)
	b.add_theme_stylebox_override("pressed", hot)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var col := UI.vbox(1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 10
	col.offset_right = -10
	col.offset_top = 7
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(UI.label(name, 11, 750, UI.MUTED))
	var sample := UI.label(SAMPLE, 17, 500, UI.INK)
	sample.add_theme_font_override("font", Look.system_font(name, 400))
	sample.clip_text = true
	sample.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(sample)
	b.add_child(col)
	b.pressed.connect(func(): picked.emit(name))
	return b
