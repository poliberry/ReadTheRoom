extends VBoxContainer
## The web's LookTab (src/screens/Overlays.tsx): card and table themes with little swatches,
## the card and interface fonts (with the SystemFontPicker for installed fonts), a two-card
## preview and the card layout. Writes Prefs; the table and cards follow through Look.

const Kit := preload("res://screens/overlays/kit.gd")
const FontPicker := preload("res://screens/overlays/font_picker.gd")
const PICK_SYSTEM := "__system__"

var _picking := ""  ## "cardFont" / "uiFont" while the installed-font list is open
var _rebuild_queued := false


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	_build()
	Prefs.changed.connect(_on_pref)


func _on_pref(key: String) -> void:
	if key in Look.CARD_KEYS or key == "uiFont":
		if not _rebuild_queued:
			_rebuild_queued = true
			_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()


func _build() -> void:
	# card themes
	var cards := UI.vbox(8)
	cards.add_child(UI.eyebrow("Cards"))
	var grid := _grid()
	for id in Look.CARD_THEMES:
		var t: Dictionary = Look.CARD_THEMES[id]
		var sw := _swatch(t.name, id == Look.card_theme_id(), _card_icon.bind(t), 36)
		sw.pressed.connect(func():
			Prefs.set_value("cardTheme", id)
			if t.has("font"):
				Prefs.set_value("cardFont", t.font))
		grid.add_child(sw)
	cards.add_child(grid)
	add_child(cards)

	# table themes
	var tables := UI.vbox(8)
	tables.add_child(UI.eyebrow("Table"))
	grid = _grid()
	for id in Look.TABLE_THEMES:
		var t: Dictionary = Look.TABLE_THEMES[id]
		var sw := _swatch(t.name, id == Look.table_theme_id(), _felt_icon.bind(t), 30)
		sw.pressed.connect(func(): Prefs.set_value("tableTheme", id))
		grid.add_child(sw)
	tables.add_child(grid)
	add_child(tables)

	# fonts + preview
	var bottom := UI.hbox(18)
	var fonts := UI.vbox(10)
	fonts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fonts.alignment = BoxContainer.ALIGNMENT_CENTER
	fonts.add_child(_font_select("Card font", "cardFont"))
	fonts.add_child(_font_select("Interface font", "uiFont"))
	bottom.add_child(fonts)
	bottom.add_child(_preview())
	add_child(bottom)

	if _picking != "":
		var picker := FontPicker.new("cards" if _picking == "cardFont" else "menus and buttons", Look.system_font_name(str(Prefs.get_value(_picking))))
		var key := _picking
		picker.picked.connect(func(name: String):
			_picking = ""
			Prefs.set_value(key, Look.SYSTEM_FONT + name)
			_rebuild())
		picker.closed.connect(func():
			_picking = ""
			_rebuild())
		add_child(picker)

	# card layout
	var layout := UI.vbox(8)
	layout.add_child(UI.eyebrow("Card layout"))
	var opts := []
	for id in Look.CARD_STYLES:
		opts.append([id, Look.CARD_STYLES[id].name])
	var seg := Seg.new(opts, Look.card_style(), false, true)
	seg.changed.connect(func(v: String): Prefs.set_value("cardStyle", v))
	layout.add_child(seg)
	add_child(layout)


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	return g


## .look-swatch: an outlined button with a little picture and the theme's name.
func _swatch(name: String, on: bool, draw_icon: Callable, icon_w: int) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 50
	b.tooltip_text = name
	b.set_meta("sfx", "tab")
	var normal := UI.box(Color(0, 0, 0, 0), 12, 2, UI.INK if on else Color(UI.INK, 0.15))
	var hover := normal.duplicate() as StyleBoxFlat
	if not on:
		hover.border_color = Color(UI.INK, 0.4)
	for st in ["normal", "pressed", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(st, normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("focus", UI._focus_ring())
	var row := UI.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10
	row.offset_right = -6
	var pic := Kit.Painted.new(Vector2(icon_w, 34), draw_icon)
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pic)
	var l := UI.label(name, 13, 800, UI.INK)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	b.add_child(row)
	if on:
		# box-shadow: 0 0 0 2px mustard, just outside the border
		var ring := Kit.Painted.new(Vector2.ZERO, func(c: Control):
			var r := Rect2(Vector2(-2, -2), c.size + Vector2(4, 4))
			var sb := UI.box(Color(0, 0, 0, 0), 14, 2, UI.MUSTARD)
			sb.draw_center = false
			c.draw_style_box(sb, r))
		ring.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(ring)
	return b


## .look-cards: two little overlapping cards in the theme's colours, "Aa" on each.
func _card_icon(c: Control, t: Dictionary) -> void:
	var y0 := (c.size.y - 30) / 2
	var font := UI.font(900)
	for i in 2:
		var colors: Dictionary = t.prompt if i == 0 else t.response
		var origin := Vector2(0 if i == 0 else 14, y0 + (2 if i == 1 else 0))
		var xf := Transform2D(deg_to_rad(6) if i == 1 else 0.0, origin + Vector2(11, 15)) * Transform2D(0, Vector2(-11, -15))
		c.draw_set_transform_matrix(xf)
		var sb := UI.box(colors.bg, 4, 2, UI.INK)
		sb.set_border_width_all(1)
		sb.anti_aliasing = true
		var box := Rect2(Vector2.ZERO, Vector2(22, 30))
		c.draw_style_box(sb, box)
		var edge := UI.box(Color(0, 0, 0, 0), 4, 2, UI.INK)
		edge.draw_center = false
		edge.border_width_left = 1
		edge.border_width_right = 1
		edge.border_width_top = 1
		edge.border_width_bottom = 1
		c.draw_style_box(edge, box.grow(0.5))
		c.draw_string(font, Vector2(3, 2 + 9), "Aa", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, colors.fg)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## .look-felt: the baize as a little radial gradient with the rail around it.
func _felt_icon(c: Control, t: Dictionary) -> void:
	var centre := Vector2(15, c.size.y / 2)
	var felt: Array = t.felt
	var steps := 16
	for i in steps:
		var k := 1.0 - float(i) / steps  # outer to inner
		var r := 15.0 * k
		# radial-gradient(circle at 50% 45%, felt0, felt2 72%): felt2 is reached ~16px out
		var col: Color = felt[0].lerp(felt[2], clampf(r / 16.0, 0, 1))
		c.draw_circle(centre + Vector2(0, -1.5 * (1.0 - k)), r, col, true, -1, true)
	c.draw_arc(centre, 12.5, 0, TAU, 48, t.rim, 5.0, true)


## A font setting: one of the game's fonts, or a font installed on this computer.
func _font_select(title: String, key: String) -> Control:
	var value := str(Prefs.get_value(key))
	var ids := Look.CARD_FONTS.keys()
	var names := []
	for id in ids:
		names.append(Look.CARD_FONTS[id].name)
	var sys := Look.system_font_name(value)
	if sys != "":
		ids.append(value)
		names.append(sys)
	ids.append(PICK_SYSTEM)
	names.append("Another font on this computer…" if sys != "" else "A font on this computer…")
	var sel := maxi(ids.find(value), 0)
	var o := Kit.select(names, sel)
	# the select shows its value in that font, like the web's <select style={fontFamily}>
	var f := FontVariation.new()
	f.base_font = Look.font_file(value)
	f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 600}
	o.add_theme_font_override("font", f)
	o.item_selected.connect(func(i: int):
		if ids[i] == PICK_SYSTEM:
			o.select(sel)
			_picking = key
			_rebuild()
		else:
			Prefs.set_value(key, ids[i]))
	return Kit.field(title, o)


## .look-preview: a prompt and a response card in the chosen theme, font and layout.
func _preview() -> Control:
	var row := UI.hbox(8)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t := Look.card_theme()
	for card in [_mini_card(t.prompt, "The group chat went silent after I sent _____.", -2.0), _mini_card(t.response, "A voice memo, eleven minutes long.", 3.0)]:
		# (containers reset their children's rotation, so each card sits in a plain holder)
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(92, 129)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(card)
		row.add_child(holder)
	return UI.margin(row, 0, 4, 6, 0)


func _mini_card(colors: Dictionary, text: String, tilt: float) -> Control:
	var style := Look.card_style()
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(92, 129)
	p.size = Vector2(92, 129)
	p.pivot_offset = Vector2(46, 64.5)
	var sb := UI.pad(UI.box(colors.bg, 8, 2, UI.INK), 11, 11) as StyleBoxFlat
	sb.shadow_color = Color(0, 0, 0, 0.18)
	sb.shadow_size = 9
	sb.shadow_offset = Vector2(0, 8)
	p.add_theme_stylebox_override("panel", sb)
	p.rotation_degrees = tilt
	var col := UI.vbox(0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f := FontVariation.new()
	f.base_font = Look.font_file(Look.card_font_id())
	f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 800}
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", 13 if style == "centered" else 12)
	l.add_theme_color_override("font_color", colors.fg)
	l.add_theme_constant_override("line_spacing", -1)
	l.custom_minimum_size.x = 66
	col.add_child(l)
	if style == "centered":
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		col.add_child(UI.spacer())
	if style != "minimal":
		var foot := UI.label("READ THE ROOM", 8, 850, Color(colors.fg, 0.6), 75)
		foot.add_theme_font_override("font", UI.font(850, 75, 1))
		col.add_child(foot)
	p.add_child(col)
	if style == "framed":
		# box-shadow: inset 0 0 0 5px currentColor (inside the ink border, under the text)
		p.draw.connect(func():
			var fsb := UI.box(Color(0, 0, 0, 0), 6, 5, colors.fg)
			fsb.draw_center = false
			p.draw_style_box(fsb, Rect2(Vector2(2, 2), p.size - Vector2(4, 4))))
	return p
