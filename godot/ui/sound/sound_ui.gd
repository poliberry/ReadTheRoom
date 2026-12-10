extends RefCounted
## Pieces the sound pack page, the soundboard and the room music share: the web's .sb-row (a sound
## in a list), .sb-note, .sp-progress, the little play/stop button and .btn.sm variants.
##   const SoundUI := preload("res://ui/sound/sound_ui.gd")

const Kit := preload("res://screens/overlays/kit.gd")
const PackUI := preload("res://ui/pack_ui.gd")


## .sb-row: a faint rounded strip (padding 5px 6px, gap 8px). Returns [panel, row]; fill the row.
static func row(pad_h := 6, pad_v := 5) -> Array:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.INK, 0.04), 10), pad_h, pad_v))
	var r := UI.hbox(8)
	p.add_child(r)
	return [p, r]


## .sb-text: the name (13px, 800) over a muted line (11px, 650), both cut off with an ellipsis.
static func text(name_text: String, meta: String, meta_color := UI.MUTED) -> VBoxContainer:
	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var n := UI.label(name_text, 13, 800, UI.INK)
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	n.clip_text = true
	n.tooltip_text = name_text
	n.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(n)
	if meta != "":
		var m := UI.label(meta, 11, 650, meta_color)
		m.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		m.clip_text = true
		col.add_child(m)
	return col


## .icon-btn.sm on paper (28px, a 13px icon).
static func small_button(icon_name: String, tip: String) -> Button:
	var b := Kit.small_icon_button(icon_name, tip)
	return b


## .icon-btn.sm on the ink bar of the room music player.
static func small_dark_button(icon_name: String, tip: String) -> Button:
	var b := UI.icon_button(icon_name, tip, false, 28)
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(st).duplicate()
		sb.set_corner_radius_all(8)
		UI.pad(sb, 7, 7)
		b.add_theme_stylebox_override(st, sb)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## The listen button: play, or pause while this sound plays. Plays no click sound of its own
## (data-sfx="none"), so the sound itself is what you hear.
static func listen_button(name_text: String) -> Button:
	var b := small_button("play", "Listen to " + name_text)
	b.set_meta("sfx", "none")
	return b


static func set_listening(b: Button, on: bool, name_text: String) -> void:
	b.icon = UI.icon("pause" if on else "play")
	b.tooltip_text = ("Stop " if on else "Listen to ") + name_text


## .sb-note: a 12.5px bold line; alert = red (.sb-note[role=alert]), else muted.
static func note(text_value: String, alert := false) -> Label:
	var l := UI.label(text_value, 13, 700, UI.ACCENT_2 if alert else UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## .sp-progress: a 6px teal bar on a faint track. set_progress(bar, 0..1).
static func progress_bar() -> Control:
	var track := Panel.new()
	track.custom_minimum_size.y = 6
	track.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, 0.1), 99))
	var fill := Panel.new()
	fill.name = "Fill"
	fill.add_theme_stylebox_override("panel", UI.box(UI.TEAL, 99))
	fill.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	fill.anchor_right = 0.0
	track.add_child(fill)
	return track


static func set_progress(bar: Control, p: float) -> void:
	var fill: Control = bar.get_node("Fill")
	var tw := fill.create_tween()
	tw.tween_property(fill, "anchor_right", clampf(p, 0.0, 1.0), 0.2)


## .btn.sm in a kind (card, dark, primary, danger), icon first like the web.
static func sm_button(text_value: String, kind := "card", icon_name := "") -> Button:
	var b := PackUI.button(text_value, "primary" if kind == "danger" else kind, "sm", icon_name)
	if kind == "danger":
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			var sb: StyleBoxFlat = b.get_theme_stylebox(st).duplicate()
			sb.bg_color = UI.ACCENT_2
			b.add_theme_stylebox_override(st, sb)
	return b


## A .tag with a small icon before the text (the lobby's room music tag).
static func icon_tag(icon_name: String, text_value: String, kind := "outline", max_width := 0.0) -> PanelContainer:
	var t := PackUI.tag(text_value, kind)
	var l: Label = t.get_child(0)
	t.remove_child(l)
	var fg: Color = l.get_theme_color("font_color")
	var r := UI.hbox(5)
	r.add_child(Kit.icon(icon_name, 11, fg))
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.clip_text = max_width > 0
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(l)
	t.add_child(r)
	if max_width > 0:
		var full := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + l.text.length() * 1.0
		t.custom_minimum_size.x = minf(full + 16 + 5 + 14 + 2, max_width)
	t.tooltip_text = text_value
	return t


## A list that scrolls past max_h (the web's max-height + overflow-y: auto).
static func scroll_list(max_h: float, gap := 4) -> Array:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := UI.vbox(gap)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	col.minimum_size_changed.connect(func():
		sc.custom_minimum_size.y = minf(col.get_combined_minimum_size().y, max_h))
	return [sc, col]


## Card points tag (.tag.mustard.num): "12 pts".
static func points_tag(points: int) -> PanelContainer:
	return PackUI.tag("%d pts" % points, "mustard")
