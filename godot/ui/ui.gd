class_name UI
## The game's look, shared by every screen: colours, fonts and ready-styled widgets.
## Values match the web version's src/styles.css so the two look alike.

const INK := Color("#16130f")
const INK_2 := Color("#26211b")
const INK_3 := Color("#3a332b")
const PAPER := Color("#f3ede2")
const CARD := Color("#fbf8f1")
const MUTED := Color("#7c7468")
const MUTED_2 := Color("#a59d90")
const ACCENT := Color("#e8472b")
const ACCENT_2 := Color("#c93a20")
const MUSTARD := Color("#e9b23a")
const TEAL := Color("#2f8f83")
const FELT := Color("#1b2735")
const FELT_2 := Color("#121a24")
const OK := Color("#3f9b5c")
const SLAB := Color(14 / 255.0, 19 / 255.0, 26 / 255.0, 0.78)

const AVATAR_COLORS := ["#e8472b", "#e9b23a", "#2f8f83", "#5b86d6", "#9a6ad0", "#e07aa5", "#7aa846", "#d07a3a", "#4fb3cf", "#b84a55", "#8a96a6", "#f0d264"]

## Icons drawn after a button's label (the web puts these on the right); all others go before it.
const ICONS_AFTER := ["play", "chevron", "next"]

static var _base: FontFile
static var _fonts := {}
static var _icons := {}
static var _theme: Theme


static func base_font() -> FontFile:
	if _base == null:
		_base = load("res://fonts/archivo.woff2")
		_base.fallbacks = [load("res://fonts/archivo-ext.woff2")]
	return _base


## The interface font (the uiFont setting; Archivo by default) at a weight (100-900) and width
## (62-125, % of normal). Display type (width 72 and narrower, the web's .display) stays Archivo.
## The returned font follows the setting: changing it re-points every font handed out.
static func font(weight := 500, width := 100, spacing := 0) -> FontVariation:
	var key := "%d/%d/%d" % [weight, width, spacing]
	if not _fonts.has(key):
		var f := FontVariation.new()
		f.base_font = _ui_base(weight, width)
		var ts := TextServerManager.get_primary_interface()
		f.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): width}
		f.spacing_glyph = spacing
		f.set_meta("ww", [weight, width])
		_fonts[key] = f
		if not _ui_font_watched:
			_ui_font_watched = true
			Look.bus().ui_font_changed.connect(func():
				for k in _fonts:
					var ww: Array = _fonts[k].get_meta("ww")
					_fonts[k].base_font = _ui_base(ww[0], ww[1]))
	return _fonts[key]


static var _ui_font_watched := false


static func _ui_base(weight: int, width: int) -> Font:
	var id := Look.ui_font_id()
	if width <= 72 or id == "archivo":
		return base_font()
	var sys := Look.system_font_name(id)
	if sys != "":
		return Look.system_font(sys, clampi(snappedi(weight, 100), 100, 900))
	return Look.font_file(id)


static func avatar_color(i: Variant) -> Color:
	return Color(AVATAR_COLORS[int(i) % AVATAR_COLORS.size()])


static func icon(name: String) -> Texture2D:
	if not _icons.has(name):
		_icons[name] = load("res://icons/%s.svg" % name)
	return _icons[name]


# ---------------------------------------------------------------- styles


static func box(bg: Color, radius := 14, border := 0, border_color := INK, lift := 0, shift := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_color
	# The web's hard "lift" (box-shadow: 0 4px 0 ink) sits OUTSIDE the box: drawn as a thick bottom
	# border in the expand margin, so it takes no layout space and content centres on the face.
	# shift moves the face down (hover -2, pressed +3, like the web's translateY).
	if lift or shift:
		s.border_width_bottom = border + lift
		s.expand_margin_bottom = lift + shift
		s.expand_margin_top = -shift
	s.anti_aliasing = true
	s.corner_detail = 10
	return s


static func pad(s: StyleBox, h: float, v: float) -> StyleBox:
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v
	return s


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 15
	t.set_color("font_color", "Label", PAPER)
	t.set_constant("line_spacing", "Label", 0)

	# the web's inputs: paper fill, faint ink border; focus = ink border + a 3px ink lift
	var field := pad(box(PAPER, 10, 2, Color(INK, 0.2)), 14, 11)
	var field_focus := pad(box(PAPER, 10, 2, INK, 3), 14, 11)
	for type in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", type, field)
		t.set_stylebox("focus", type, field_focus)
		t.set_stylebox("read_only", type, field)
		t.set_color("font_color", type, INK)
		t.set_color("font_placeholder_color", type, MUTED_2)
		t.set_color("caret_color", type, INK)
		t.set_color("selection_color", type, Color(MUSTARD, 0.5))
		t.set_font("font", type, font(600))
		t.set_font_size("font_size", type, 16)

	var empty := StyleBoxEmpty.new()
	t.set_stylebox("panel", "PanelContainer", empty)
	t.set_stylebox("focus", "Button", _focus_ring())
	t.set_stylebox("panel", "TooltipPanel", pad(box(INK, 8), 10, 6))
	t.set_color("font_color", "TooltipLabel", PAPER)

	var bar := box(Color(INK, 0.25), 6)
	var grab := box(Color(INK, 0.35), 6)
	for type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, pad(StyleBoxEmpty.new(), 3, 3))
		t.set_stylebox("grabber", type, grab)
		t.set_stylebox("grabber_highlight", type, bar)
		t.set_stylebox("grabber_pressed", type, bar)
	_theme = t
	return t


static func _focus_ring() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_border_width_all(3)
	s.border_color = MUSTARD
	s.set_corner_radius_all(14)
	s.set_expand_margin_all(3)
	return s


# ---------------------------------------------------------------- widgets


static func label(text: String, size := 15, weight := 500, color := PAPER, width := 100) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(weight, width))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Big condensed uppercase headline (.display / .h1 / .h2 on the web).
static func heading(text: String, size := 34, color := PAPER, width := 75) -> Label:
	var l := label(text.to_upper(), size, 850, color, width)
	return l


## Small spaced-out caps label above a heading (.eyebrow).
static func eyebrow(text: String, color := MUTED) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", font(800, 100, 2))
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", color)
	return l


## A chunky ink-bordered button (.btn). kind: card, primary, dark, mustard, ok. size: sm, md, lg, xl.
static func button(text: String, kind := "card", size := "md", icon_name := "") -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var colors := {"card": [CARD, INK], "primary": [ACCENT, CARD], "dark": [INK, PAPER], "mustard": [MUSTARD, INK], "ok": [OK, CARD]}
	var c: Array = colors.get(kind, colors.card)
	var sizes := {"sm": [12, 12, 7, 10], "md": [15, 20, 11, 12], "lg": [19, 26, 15, 14], "xl": [22, 30, 18, 16]}
	var z: Array = sizes.get(size, sizes.md)
	var radius: int = z[3]
	# the web's .btn: a 4px lift; hover rises 2px onto a 6px lift, pressed sinks 3px onto 1px.
	# Content margins move with the face so the label stays centred on it.
	var face := func(bg: Color, lift: int, shift: int, edge := INK) -> StyleBox:
		var sb := pad(box(bg, radius, 2, edge, lift, shift), z[1], z[2])
		sb.content_margin_top = z[2] + shift
		sb.content_margin_bottom = z[2] - shift
		return sb
	var normal: StyleBox = face.call(c[0], 4, 0)
	var hover: StyleBox = face.call(c[0], 6, -2)
	var pressed: StyleBox = face.call(c[0], 1, 3)
	# disabled: the web's opacity 0.55 with the colour washed out (saturate 0.2)
	var washed: Color = c[0].lerp(Color(c[0].get_luminance(), c[0].get_luminance(), c[0].get_luminance()), 0.8)
	var disabled: StyleBox = face.call(Color(washed, 0.55), 4, 0, Color(INK, 0.55))
	(disabled as StyleBoxFlat).bg_color = washed.lerp(PAPER, 0.45)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("hover_pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_font_override("font", font(800, 85, 1))
	b.add_theme_font_size_override("font_size", z[0])
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, c[1])
	b.add_theme_color_override("font_disabled_color", Color(c[1], 0.55))
	if icon_name:
		# The icon sits beside the label and the pair stays centred, like the web's inline icons.
		# Godot would pin a Button icon to the edge, so it is drawn here instead.
		var tex := icon(icon_name)
		var iw: int = z[0] + 4
		var gap := 10
		var right := icon_name in ICONS_AFTER
		var alone := text == ""  # an icon with no words: a square button, the icon in the middle
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var sb: StyleBox = b.get_theme_stylebox(st)
			if alone:
				sb.content_margin_left = z[2]
				sb.content_margin_right = z[2]
			elif right:
				sb.content_margin_right += iw + gap
			else:
				sb.content_margin_left += iw + gap
		if alone:
			# a Button with no text is only as tall as its padding: size it round the icon
			b.custom_minimum_size = Vector2(iw + 2 * z[2], iw + 2 * z[2])
		b.set_meta("icon_name", icon_name)
		b.draw.connect(func():
			var f: Font = b.get_theme_font("font")
			var fs := b.get_theme_font_size("font_size")
			var mode := {Button.DRAW_NORMAL: "normal", Button.DRAW_HOVER: "hover", Button.DRAW_PRESSED: "pressed", Button.DRAW_HOVER_PRESSED: "hover_pressed", Button.DRAW_DISABLED: "disabled"}
			var sb: StyleBox = b.get_theme_stylebox(mode.get(b.get_draw_mode(), "normal"))
			var tw := f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var area_l := sb.content_margin_left
			var area_r := b.size.x - sb.content_margin_right
			# where the Button draws its text: centred, or against a side (b.alignment)
			var tx := area_l + (area_r - area_l - tw) / 2.0
			if b.alignment == HORIZONTAL_ALIGNMENT_LEFT:
				tx = area_l
			elif b.alignment == HORIZONTAL_ALIGNMENT_RIGHT:
				tx = area_r - tw
			var ix := tx + tw + gap if right else tx - gap - iw
			if alone:
				ix = (b.size.x - iw) / 2.0
			var cy := sb.content_margin_top + (b.size.y - sb.content_margin_top - sb.content_margin_bottom) / 2.0
			var col: Color = c[1] if not b.disabled else Color(c[1], 0.6)
			b.draw_texture_rect(tex, Rect2(ix, cy - iw / 2.0, iw, iw), false, col))
	squish(b)
	return b


## A press you can feel: the button gives a little under the pointer and springs back when let
## go (scaled about its middle, so its place in the layout never changes). Off with Reduce motion.
static func squish(b: BaseButton) -> void:
	var to := func(s: float, secs: float, springy: bool):
		if Prefs.get_value("reduceMotion") or not b.is_inside_tree():
			b.scale = Vector2.ONE
			return
		b.pivot_offset = b.size / 2.0
		var old: Variant = b.get_meta("squish_tween", null)
		if old and (old as Tween).is_valid():
			(old as Tween).kill()
		var t := b.create_tween()
		var step := t.tween_property(b, "scale", Vector2(s, s), secs)
		if springy:
			step.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			step.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		b.set_meta("squish_tween", t)
	b.button_down.connect(func(): to.call(0.96, 0.07, false))
	b.button_up.connect(func(): to.call(1.0, 0.28, true))


## Chrome rounds a font's ascent and descent to whole pixels; Godot rounds both up, which leaves
## small caps text sitting up to a pixel high in its pill or button. This wraps every Label's and
## Button's font in a variation that trims the extra pixel, so text centres like the web's.
## (Hooked to node_added by main; the wrapper follows UI-font changes through its base font.)
static var _metric_fixes := {}
static var _metric_sources := {}  ## copy -> the variation it copies (to follow UI-font changes)
static var _metric_watch := false


static func fix_text_metrics(n: Variant) -> void:
	if not is_instance_valid(n) or not (n is Label or n is Button) or not n.is_inside_tree():
		return
	var c := n as Control
	var f := c.get_theme_font("font")
	var size := c.get_theme_font_size("font_size")
	if f == null or size <= 0 or f.has_meta("metric_fix"):
		return
	var key := "%d/%d" % [f.get_instance_id(), size]
	if not _metric_fixes.has(key):
		var up := roundi(f.get_ascent(1000) * size / 1000.0) - int(f.get_ascent(size))
		var down := roundi(f.get_descent(1000) * size / 1000.0) - int(f.get_descent(size))
		if up == 0 and down == 0:
			_metric_fixes[key] = null
		else:
			# a copy, not a wrapper: a variation of a variation loses its weight, width and spacing
			var v: FontVariation
			if f is FontVariation:
				v = f.duplicate()
				_metric_sources[v] = f
				if not _metric_watch:
					_metric_watch = true
					Look.bus().ui_font_changed.connect(func():
						for copy in _metric_sources:
							copy.base_font = _metric_sources[copy].base_font
							copy.variation_opentype = _metric_sources[copy].variation_opentype)
			else:
				v = FontVariation.new()
				v.base_font = f
			v.spacing_top += up
			v.spacing_bottom += down
			v.set_meta("metric_fix", true)
			_metric_fixes[key] = v
	if _metric_fixes[key]:
		c.add_theme_font_override("font", _metric_fixes[key])


## Moves a button's child (laid out by hand, not by content margins) with the face as it rises on
## hover and sinks when pressed, like the web's translateY on .btn.
static func ride_face(b: BaseButton, child: Control) -> void:
	var base := [child.offset_top, child.offset_bottom]
	b.draw.connect(func():
		var d := 0.0
		if not b.disabled:
			match b.get_draw_mode():
				BaseButton.DRAW_HOVER:
					d = -2.0
				BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED:
					d = 3.0
		if child.offset_top != base[0] + d:
			child.offset_top = base[0] + d
			child.offset_bottom = base[1] + d)


## A square icon button on the felt (.icon-btn). On paper, pass on_paper = true.
static func icon_button(icon_name: String, tip := "", on_paper := false, size := 44) -> Button:
	var b := Button.new()
	b.icon = icon(icon_name)
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(size, size)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = true
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := Color(0, 0, 0, 0) if on_paper else Color(14 / 255.0, 19 / 255.0, 26 / 255.0, 0.7)
	var edge := Color(INK, 0.18) if on_paper else Color(PAPER, 0.16)
	var fg := INK if on_paper else PAPER
	var inset := size * 0.27
	b.add_theme_stylebox_override("normal", pad(box(bg, 12, 2, edge), inset, inset))
	b.add_theme_stylebox_override("hover", pad(box(Color(bg, 0.92) if not on_paper else Color(INK, 0.06), 12, 2, Color(edge, 0.4 if not on_paper else 0.3)), inset, inset))
	b.add_theme_stylebox_override("pressed", pad(box(Color(bg, 1.0) if not on_paper else Color(INK, 0.1), 12, 2, edge), inset + 1, inset + 1))
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(state, fg)
	squish(b)
	return b


## A sheet of paper with an ink border (.paper): the panels on every screen.
static func paper(padding := 24, radius := 20) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", pad(box(CARD, radius, 2, INK, 6), padding, padding))
	return p


## A dark see-through panel on the felt (.slab).
static func slab(padding := 12, radius := 14) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", pad(box(SLAB, radius, 2, Color(PAPER, 0.12)), padding, padding))
	return p


## A small rounded tag (.tag).
static func tag(text: String, bg := INK, fg := PAPER, border := Color(0, 0, 0, 0)) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", pad(box(bg, 6, 2 if border.a > 0 else 0, border), 7, 1))
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", font(800, 100, 1))
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", fg)
	p.add_child(l)
	return p


## A round player avatar: initials (or a bot face) on the player's colour.
static func avatar(p: Dictionary, size := 40) -> Control:
	var c := Panel.new()
	c.custom_minimum_size = Vector2(size, size)
	c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.add_theme_stylebox_override("panel", box(avatar_color(p.get("avatar", 0)), size / 2, 2, INK))
	if p.get("isBot", false):
		var ic := TextureRect.new()
		ic.texture = icon("bot")
		ic.modulate = INK
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		var m := size * 0.19  # the web's svg is 62% of the circle
		ic.offset_left = m
		ic.offset_top = m
		ic.offset_right = -m
		ic.offset_bottom = -m
		c.add_child(ic)
		return c
	# the web's .avatar: ink initials, 900 weight, 80% width, 0.42 of the size
	var l := label(initials(str(p.get("name", "?"))).to_upper(), int(size * 0.42), 900, INK, 80)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(l)
	var photo: String = Api.photo_url(p.get("photo"))
	if photo != "":
		var pic := TextureRect.new()
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.offset_left = 2
		pic.offset_top = 2
		pic.offset_right = -2
		pic.offset_bottom = -2
		pic.material = _round_material()
		c.add_child(pic)
		# (may call back at once when the photo is cached, so the initials exist by now)
		Api.image(photo, func(tex: Texture2D):
			if is_instance_valid(pic) and tex:
				pic.texture = tex
				l.visible = false)
	return c


static func initials(name: String) -> String:
	var words := name.strip_edges().split(" ", false)
	if words.is_empty():
		return "?"
	if words.size() == 1:
		return words[0].left(2).to_upper()
	return (words[0].left(1) + words[words.size() - 1].left(1)).to_upper()


## Horizontal / vertical boxes with a gap, to keep layout code short.
static func hbox(gap := 10, children: Array = []) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", gap)
	for ch in children:
		b.add_child(ch)
	return b


static func vbox(gap := 10, children: Array = []) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", gap)
	for ch in children:
		b.add_child(ch)
	return b


static func spacer(expand := true) -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_FILL
	return c


static func margin(child: Control, l: int, t: int, r: int, b: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	m.add_child(child)
	return m


## A short message that slides in at the bottom of the screen and fades out.
## Where toasts drop in: along the bottom (30 up), or, during a game, where the bottom holds your
## hand, the banner and the reveal and the played cards fill the middle, at the top centre
## between the buttons (toast_top set to how far down).
static var toast_top := -1.0
static var toast_max_width := 560.0  ## narrower at the top of a game, between the buttons


static func toast(host: Control, text: String, _error := false) -> void:
	# the web's .toast: ink, 12px corners, an accent bar on the left, a dark drop, slides up and fades
	for old in host.get_children():
		if old.has_meta("toast"):
			old.queue_free()  # one at a time, like the web
	var p := PanelContainer.new()
	p.set_meta("toast", true)
	var sb := box(INK, 12, 2, INK)
	sb.content_margin_left = 14
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 10)
	p.add_theme_stylebox_override("panel", sb)
	var row := hbox(10)
	var bar := Panel.new()
	bar.custom_minimum_size.x = 4
	bar.add_theme_stylebox_override("panel", box(ACCENT, 4))
	row.add_child(bar)
	var l := label(text, 15, 700, CARD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = minf(l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 2, toast_max_width - 40)
	row.add_child(l)
	p.add_child(row)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			p.queue_free())
	host.add_child(p)
	var at_top := toast_top >= 0
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP if at_top else Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, int(toast_top if at_top else 30.0))
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_END if at_top else Control.GROW_DIRECTION_BEGIN
	Sfx.play("notify")
	p.modulate.a = 0.0
	var rise := -20.0 if at_top else 20.0  # slides in from the edge it sits by
	p.offset_top += rise
	p.offset_bottom += rise
	var tw := p.create_tween()
	tw.set_parallel()
	tw.tween_property(p, "modulate:a", 1.0, 0.2)
	tw.tween_property(p, "offset_top", p.offset_top - rise, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "offset_bottom", p.offset_bottom - rise, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(3.85)
	tw.chain().tween_property(p, "modulate:a", 0.0, 0.3)
	tw.chain().tween_callback(p.queue_free)


# ---------------------------------------------------------------- forms


## A settings line (the web's <SettingRow>): bold label, optional muted hint, control on the right.
static func setting_row(title: String, hint: String, control: Control) -> HBoxContainer:
	# (10px above and below, as the web's padding: 10px 0)
	var row := hbox(16)
	var text := vbox(2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_child(label(title, 15, 800, INK))
	if hint != "":
		var h := label(hint, 13, 600, MUTED)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(h)
	row.add_child(text)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	return row


## A labelled form field (.field): small caps label over the control.
static func field(title: String, control: Control) -> VBoxContainer:
	var f := vbox(6)
	var l := eyebrow(title)
	l.add_theme_font_override("font", font(800, 100, 1))
	f.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.add_child(control)
	return f


## A text box. multiline gives a TextEdit.
static func text_input(placeholder := "", value := "", max_length := 0) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	e.max_length = max_length
	e.caret_blink = true
	return e


## A volume-style slider (the web's range input): red fill up to the knob, round paper knob.
static func slider(value: float, lo := 0.0, hi := 1.0, step := 0.01) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(160, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var track := box(PAPER, 999, 2, INK)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := box(ACCENT, 999, 2, INK)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob := _knob_texture()
	s.add_theme_icon_override("grabber", knob)
	s.add_theme_icon_override("grabber_highlight", knob)
	s.add_theme_icon_override("grabber_disabled", knob)
	var last := [0]
	s.value_changed.connect(func(v: float):
		var now := Time.get_ticks_msec()
		if now - last[0] >= 45:
			last[0] = now
			Sfx.slide((v - lo) / maxf(hi - lo, 0.0001)))
	return s


static var _knob: Texture2D


static func _knob_texture() -> Texture2D:
	if _knob:
		return _knob
	# 22px paper circle, 2px ink ring, ink "lift" under it
	var img := Image.create(24, 26, false, Image.FORMAT_RGBA8)
	for y in 26:
		for x in 24:
			var c := Color(0, 0, 0, 0)
			var p := Vector2(x + 0.5, y + 0.5)
			var d_lift := p.distance_to(Vector2(12, 14))
			var d := p.distance_to(Vector2(12, 12))
			if d_lift <= 11:
				c = INK
			if d <= 11:
				c = INK
			if d <= 9:
				c = CARD
			img.set_pixel(x, y, c)
	_knob = ImageTexture.create_from_image(img)
	return _knob


## A checkbox square (.check): ink fill with a tick when on.
static func check(on: bool) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(22, 22)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", box(INK if on else CARD, 6, 2, INK))
	if on:
		var ic := TextureRect.new()
		ic.texture = icon("check")
		ic.modulate = CARD
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		ic.offset_left = 3
		ic.offset_top = 3
		ic.offset_right = -3
		ic.offset_bottom = -3
		p.add_child(ic)
	return p


## A vertical scroll area that fills its parent; add content to the returned box.
static func scroll_column(gap := 10) -> Array:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := vbox(gap)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	return [sc, col]


## The main window (for toasts from anywhere).
static func toast_main(node: Node, text: String, error := false) -> void:
	var main := node.get_tree().current_scene
	if main and main.has_method("toast"):
		main.toast(text, error)


static var _round_mat: ShaderMaterial


## Crops a TextureRect to a circle (photo avatars).
static func _round_material() -> ShaderMaterial:
	if _round_mat:
		return _round_mat
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	float d = distance(UV, vec2(0.5));
	float aa = fwidth(d);
	COLOR = texture(TEXTURE, UV);
	COLOR.a *= 1.0 - smoothstep(0.5 - aa, 0.5, d);
}
"""
	_round_mat = ShaderMaterial.new()
	_round_mat.shader = sh
	return _round_mat
