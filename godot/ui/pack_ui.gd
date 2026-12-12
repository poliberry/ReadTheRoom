extends RefCounted
## Pieces shared by the packs, pack editor and open rooms pages (and the lobby's pack picker):
## the web's <PageHeader>, .tile, .tag variants, .search-dark, .empty and the little deck drawing.
## Preload it: `const PackUI := preload("res://ui/pack_ui.gd")`.

const NSFW_RED := Color("#ff5a3c")
const SEL_BG := Color("#fff3da")  ## .tile.sel


## The web's <PageHeader>: back button, eyebrow over a title, extras, then the top-right corner.
static func header(eyebrow: String, title: String, extras: Array = [], on_back := Callable()) -> Control:
	var bar := UI.hbox(14)
	var back := UI.icon_button("back", "Back")
	back.set_meta("sfx", "back")
	back.pressed.connect(on_back if on_back.is_valid() else Nav.back)
	bar.add_child(back)
	var titles := UI.vbox(1)
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	var eb := UI.eyebrow(eyebrow, UI.MUTED_2)
	eb.add_theme_font_override("font", UI.font(800, 100, 2))
	titles.add_child(eb)
	titles.add_child(UI.heading(title, 34, UI.CARD, 75))
	bar.add_child(titles)
	for e in extras:
		bar.add_child(e)
	bar.add_child(UI.spacer())
	bar.add_child(TopRight.new())
	bar.custom_minimum_size.y = 58
	return UI.margin(bar, 28, 18, 28, 18)


## A page: floating cards behind, the header, then whatever goes in the returned column.
static func page(host: Control, head: Control) -> VBoxContainer:
	if ResourceLoader.exists("res://ui/backdrop.gd"):
		host.add_child(load("res://ui/backdrop.gd").new())
	var col := UI.vbox(0)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(col)
	col.add_child(head)
	return col


## A button with its icon before the text (the web puts icons first).
static func button(text: String, kind := "card", size := "md", icon_name := "") -> Button:
	var b := UI.button(text, kind, size, icon_name)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	if icon_name:
		b.add_theme_constant_override("h_separation", 8 if size == "sm" else 10)
	return b


## .tag and its variants: "", accent, mustard, outline, ghost, nsfw.
static func tag(text: String, kind := "") -> PanelContainer:
	var colors := {"": [UI.INK, UI.CARD], "accent": [UI.ACCENT, UI.CARD], "mustard": [UI.MUSTARD, UI.INK], "teal": [UI.TEAL, UI.CARD],
		"outline": [Color(0, 0, 0, 0), UI.INK], "ghost": [Color(UI.PAPER, 0.12), UI.PAPER], "nsfw": [Color(0, 0, 0, 0), NSFW_RED]}
	var c: Array = colors.get(kind, colors[""])
	var p := PanelContainer.new()
	var edge := 2 if kind in ["outline", "nsfw"] else 0
	# the border is drawn inside the padding, so bordered tags pad by its width too
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(c[0], 6, edge, c[1]), 7 + edge, 3 + edge))
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", UI.font(850, 100, 1))
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", c[1])
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


## The "live" tag with its green dot (.tag.ghost.live).
static func live_tag(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.PAPER, 0.12), 6), 9, 5))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := UI.hbox(5)
	var halo := Panel.new()
	halo.custom_minimum_size = Vector2(12, 12)
	halo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	halo.add_theme_stylebox_override("panel", UI.box(Color(Color("#5bd17a"), 0.25), 6))
	var dot := Panel.new()
	dot.position = Vector2(3, 3)
	dot.size = Vector2(6, 6)
	dot.add_theme_stylebox_override("panel", UI.box(Color("#5bd17a"), 3))
	halo.add_child(dot)
	row.add_child(halo)
	var l := UI.label(text.to_upper(), 10, 850, UI.PAPER)
	l.add_theme_font_override("font", UI.font(850, 100, 1))
	row.add_child(l)
	p.add_child(row)
	return p


## The dark search box on the felt (.search-dark).
static func dark_search(placeholder: String, width := 260) -> LineEdit:
	var e := UI.text_input(placeholder)
	e.custom_minimum_size = Vector2(width, 42)
	var normal := UI.box(Color(14 / 255.0, 19 / 255.0, 26 / 255.0, 0.7), 10, 2, Color(UI.PAPER, 0.14))
	UI.pad(normal, 14, 9)
	normal.content_margin_left = 38
	var focus: StyleBoxFlat = normal.duplicate()
	focus.border_color = Color(UI.PAPER, 0.5)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focus)
	e.add_theme_color_override("font_color", UI.CARD)
	e.add_theme_color_override("caret_color", UI.CARD)
	e.add_theme_color_override("font_placeholder_color", UI.MUTED_2)
	e.add_theme_font_size_override("font_size", 16)
	_search_icon(e, UI.MUTED_2)
	return e


## A text box on paper as the web draws inputs: paper fill, faint ink edge, ink edge and a
## little lift when focused.
static func paper_input(placeholder := "", value := "", max_length := 0) -> LineEdit:
	var e := UI.text_input(placeholder, value, max_length)
	e.custom_minimum_size.y = 42
	paper_style(e)
	return e


static func paper_style(e: Control) -> void:
	var normal := UI.pad(UI.box(UI.PAPER, 10, 2, Color(UI.INK, 0.2)), 14, 9)
	var focus := UI.pad(UI.box(UI.PAPER, 10, 2, UI.INK, 3), 14, 9)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focus)
	e.add_theme_stylebox_override("read_only", normal)
	e.add_theme_font_override("font", UI.font(600))


## The paper search box (the lobby's pack filter).
static func paper_search(placeholder: String) -> LineEdit:
	var e := paper_input(placeholder)
	for st in ["normal", "focus"]:
		var s: StyleBoxFlat = e.get_theme_stylebox(st).duplicate()
		s.content_margin_left = 38
		e.add_theme_stylebox_override(st, s)
	_search_icon(e, UI.MUTED)
	return e


static func _search_icon(e: LineEdit, color: Color) -> void:
	var ic := TextureRect.new()
	ic.texture = UI.icon("search")
	ic.modulate = color
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	ic.offset_left = 12
	ic.offset_right = 30
	ic.offset_top = -9
	ic.offset_bottom = 9
	e.add_child(ic)


## The dark empty-state card (.empty): icon, title, text and optional extra (a button).
static func empty(icon_name: String, title: String, text: String, extra: Control = null) -> Control:
	var p := PanelContainer.new()
	var st := UI.box(UI.INK, 18, 2, UI.INK_3)
	st.shadow_color = Color(0, 0, 0, 0.45)
	st.shadow_size = 20
	st.shadow_offset = Vector2(0, 18)
	st.content_margin_left = 32
	st.content_margin_right = 32
	st.content_margin_top = 40
	st.content_margin_bottom = 36
	p.add_theme_stylebox_override("panel", st)
	p.custom_minimum_size.x = 440
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var col := UI.vbox(12)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	if icon_name:
		var ic := TextureRect.new()
		ic.texture = UI.icon(icon_name)
		ic.modulate = UI.MUTED_2
		ic.custom_minimum_size = Vector2(48, 48)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(ic)
	if title:
		var h := UI.heading(title, 22, UI.CARD, 80)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(h)
	if text:
		var l := UI.label(text, 16, 700, UI.MUTED_2)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(l)
	if extra:
		extra.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(extra)
	p.add_child(col)
	return UI.margin(p, 0, 60, 0, 0)


## The loading state: a spinner where the list will be.
static func loading() -> Control:
	var c := CenterContainer.new()
	c.custom_minimum_size.y = 180
	c.add_child(Spinner.new())
	return c


## .tile: card-coloured, ink border, a 4px "lift" under it. With on_click it rises on hover and
## clicks; `padding` is [left/right, top, bottom].
static func tile(content: Control, on_click: Callable = Callable(), padding := [16, 16, 16], bg := UI.CARD) -> Control:
	var wrap := MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		wrap.add_theme_constant_override("margin_" + side, 0)
	wrap.add_theme_constant_override("margin_top", 3)
	var panel := PanelContainer.new()
	var normal := _tile_box(bg, 4, padding)
	panel.set_meta("tile", true)
	panel.add_theme_stylebox_override("panel", normal)
	panel.add_child(content)
	wrap.add_child(panel)
	if on_click.is_valid():
		var hover := _tile_box(bg, 7, padding)
		hover.content_margin_bottom += 3
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.mouse_entered.connect(func():
			if Prefs.get_value("reduceMotion"):
				return
			wrap.add_theme_constant_override("margin_top", 0)
			panel.add_theme_stylebox_override("panel", hover)
			Sfx.play("hover", 1.0, -6.0))
		panel.mouse_exited.connect(func():
			wrap.add_theme_constant_override("margin_top", 3)
			panel.add_theme_stylebox_override("panel", normal))
		panel.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and panel.get_global_rect().has_point(e.global_position):
				Sfx.play("click")
				on_click.call())
		_pass_mouse(content)
	return wrap


static func _tile_box(bg: Color, lift: int, padding: Array) -> StyleBoxFlat:
	var s := UI.box(bg, 14, 2, UI.INK, lift)
	s.content_margin_left = padding[0] + 2
	s.content_margin_right = padding[0] + 2
	s.content_margin_top = padding[1] + 2
	s.content_margin_bottom = padding[2] + 6
	return s


## Lets clicks on labels and boxes inside a tile reach the tile (buttons keep theirs).
static func _pass_mouse(n: Node) -> void:
	if n is Control and not n is BaseButton and not n is LineEdit:
		n.mouse_filter = Control.MOUSE_FILTER_PASS
	for c in n.get_children():
		_pass_mouse(c)


## The little stacked deck on a pack tile (.pack .deck): two blank cards and a red one with the
## pack's name. hover(true/false) fans it out.
class Deck extends Control:
	var _cards: Array[Panel] = []
	const REST := [[9.0, Vector2(10, 2)], [3.0, Vector2(4, 0)], [-4.0, Vector2.ZERO]]
	const FANNED := [[14.0, Vector2(16, 0)], [3.0, Vector2(4, 0)], [-8.0, Vector2(-4, -4)]]

	func _init(name_text: String) -> void:
		custom_minimum_size = Vector2(92, 114)
		mouse_filter = Control.MOUSE_FILTER_PASS
		for i in 3:
			var c := Panel.new()
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c.size = Vector2(84, 112)
			c.pivot_offset = c.size / 2
			c.add_theme_stylebox_override("panel", UI.box(UI.ACCENT if i == 2 else UI.CARD, 8, 2, UI.INK))
			if i == 2:
				var l := UI.label(name_text.to_upper(), 12, 900, UI.CARD, 75)
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				l.clip_text = true
				l.add_theme_constant_override("line_spacing", -3)
				l.position = Vector2(9, 8)
				l.size = Vector2(84 - 17, 112 - 16)
				c.add_child(l)
			add_child(c)
			_cards.append(c)
		_place(REST, false)

	func hover(on: bool) -> void:
		_place(FANNED if on else REST, not Prefs.get_value("reduceMotion"))

	func _place(poses: Array, animate: bool) -> void:
		var tw: Tween = create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT) if animate else null
		for i in 3:
			var deg: float = poses[i][0]
			var t: Vector2 = poses[i][1]
			# CSS "rotate(a) translate(t)": the shift happens along the turned axes
			var pos := Vector2(0, 2) + t.rotated(deg_to_rad(deg))
			if tw:
				tw.tween_property(_cards[i], "rotation_degrees", deg, 0.25)
				tw.tween_property(_cards[i], "position", pos, 0.25)
			else:
				_cards[i].rotation_degrees = deg
				_cards[i].position = pos


## A grid that fits as many columns of at least min_w as there's room for (CSS auto-fill).
class AutoGrid extends GridContainer:
	var min_w := 360.0
	var gap := 18

	func _init(min_width: float, gap_px := 18) -> void:
		min_w = min_width
		gap = gap_px
		add_theme_constant_override("h_separation", gap)
		add_theme_constant_override("v_separation", gap)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		resized.connect(_fit)

	func _fit() -> void:
		var n := maxi(1, int((size.x + gap) / (min_w + gap)))
		if n != columns:
			columns = n


## The "NO." that a card saying 67 gets (the web's NopeOverlay easter egg).
static func nope(host: Node) -> void:
	Sfx.play("denied")
	var o := ColorRect.new()
	o.color = Color(5 / 255.0, 4 / 255.0, 3 / 255.0, 0.78)
	o.set_anchors_preset(Control.PRESET_FULL_RECT)
	o.mouse_filter = Control.MOUSE_FILTER_STOP
	var l := UI.label("NO.", 360, 950, Color("#ff1f1f"), 70)
	l.add_theme_color_override("font_shadow_color", Color("#6b0000"))
	l.add_theme_constant_override("shadow_offset_y", 12)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	o.add_child(l)
	var main := host.get_tree().current_scene
	(main if main else host).add_child(o)
	var shake := o.create_tween().set_loops(26)
	shake.tween_callback(func(): l.position = Vector2(randf_range(-6, 6), randf_range(-6, 6))).set_delay(0.09)
	o.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			o.queue_free())
	o.get_tree().create_timer(2.4).timeout.connect(func():
		if is_instance_valid(o):
			o.queue_free())


## True for "67", "6 7", "six seven", "67!!" and friends.
static func is_six_seven(text: String) -> bool:
	var t := RegEx.create_from_string("[^a-z0-9]").sub(text.to_lower(), "", true)
	return t in ["67", "sixseven", "sixtyseven"]


static func plural(n: int, word: String) -> String:
	return "%d %s%s" % [n, word, "" if n == 1 else "s"]
