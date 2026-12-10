extends Control
## Making or changing a card pack (the web's <PackEditor>, <Column> and <ImportModal>): name,
## description, visibility and 18+, then prompts and answers. Import reads pasted text or a file.
## Opened with Nav.go("editor", {"packId": id}), or no id for a new pack.

const PackUI := preload("res://ui/pack_ui.gd")
const OK_GREEN := Color("#7fd39a")

var _id := ""
## {name, description, isPublic, nsfw, prompts: [{text, pick}], responses: [String]}
var _draft := {}
var _saving := false

var _name: LineEdit
var _desc: LineEdit
var _vis: Seg
var _adult: Seg
var _cols := {}  ## "prompts" / "answers" -> {count: Label, list: VBoxContainer, input: LineEdit, add: Button}
var _status: Label
var _save: Button
var _body: Control


func _ready() -> void:
	_id = str(Nav.args.get("packId", "")) if Nav.args.get("packId") else ""
	var col := PackUI.page(self, PackUI.header("Packs", "Edit pack" if _id else "New pack", [], _leave))
	_body = UI.vbox(0)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_body)
	if not _id:
		_draft = {"name": "", "description": "", "isPublic": true, "nsfw": false, "prompts": [], "responses": []}
		_build()
		return
	var spin := CenterContainer.new()
	spin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spin.add_child(Spinner.new())
	_body.add_child(spin)
	# the cards, and whether it's public (only the owner's list says)
	var pack := await Packs.get_pack(_id)
	var mine := await Packs.list("mine")
	if not is_inside_tree():
		return
	if not pack.ok or not mine.ok:
		UI.toast_main(self, pack.error if not pack.ok else mine.error, true)
		_leave()
		return
	var meta := {}
	for m in mine.data:
		if m.id == _id:
			meta = m
	var p: Dictionary = pack.data
	_draft = {"name": str(p.get("name", "")), "description": str(p.get("description", "")), "isPublic": bool(meta.get("isPublic", false)),
		"nsfw": bool(p.get("nsfw", false) or meta.get("nsfw", false)), "prompts": p.get("prompts", []).duplicate(true), "responses": p.get("responses", []).duplicate()}
	spin.queue_free()
	_build()


## Back to the packs page (the page before, when that's where we came from).
func _leave() -> void:
	Nav.back()
	if Nav.page != "packs":
		Nav.go("packs")


func _build() -> void:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var page := UI.vbox(20)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(UI.margin(page, 28, 6, 28, 32))
	sc.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(sc)
	page.add_child(_head())
	var cols := UI.hbox(20)
	cols.add_child(_column("prompts", "Prompts", "Use [b]_[/b] for a blank. Two blanks means players pick 2 cards.", "My therapist says _ is a valid coping mechanism.", 200, true))
	cols.add_child(_column("answers", "Answers", "Keep them short. You'll want plenty of these.", "A suspiciously moist sandwich.", 150, false))
	page.add_child(cols)
	_body.add_child(_save_bar())
	_refresh()


## Name, description, visibility and 18+ (.editor-head).
func _head() -> Control:
	var p := UI.paper(22)
	var grid := UI.vbox(18)
	p.add_child(grid)
	var row := UI.hbox(18)
	_name = PackUI.paper_input("Group Chat Disasters", _draft.name, 60)
	_name.text_changed.connect(func(t): _draft.name = t; _refresh_status())
	var f1 := UI.field("Pack name", _name)
	f1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(f1)
	_desc = PackUI.paper_input("What's this pack about?", _draft.description, 240)
	_desc.text_changed.connect(func(t): _draft.description = t)
	var f2 := UI.field("Description", _desc)
	f2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f2.size_flags_stretch_ratio = 1.6
	row.add_child(f2)
	_vis = Seg.new([["private", "Private"], ["public", "Public"]], "public" if _draft.isPublic else "private")
	_vis.changed.connect(func(v): _draft.isPublic = v == "public"; _refresh_status())
	var f3 := UI.field("Visibility", _vis)
	f3.size_flags_vertical = Control.SIZE_SHRINK_END
	_vis.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(f3)
	grid.add_child(row)

	var row2 := UI.hbox(18)
	_adult = Seg.new([["no", "Everyone"], ["yes", "18+ only"]], "yes" if _draft.nsfw else "no")
	_adult.changed.connect(func(v): _draft.nsfw = v == "yes")
	var f4 := UI.field("18+", _adult)
	f4.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(f4)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.size_flags_stretch_ratio = 1.6
	row2.add_child(gap)
	var gap2 := Control.new()
	row2.add_child(gap2)
	f3.resized.connect(func(): gap2.custom_minimum_size.x = f3.size.x)
	grid.add_child(row2)
	return p


## One side of the editor (the web's <Column>): swatch, title, count, hint, the add box and the list.
func _column(key: String, title: String, hint: String, placeholder: String, max_len: int, accent: bool) -> Control:
	var p := UI.paper(22)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var col := UI.vbox(12)
	p.add_child(col)
	var head := UI.hbox(10)
	var swatch := Panel.new()
	swatch.custom_minimum_size = Vector2(18, 24)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.add_theme_stylebox_override("panel", UI.box(UI.ACCENT if accent else UI.CARD, 4, 2, UI.INK))
	head.add_child(swatch)
	var h := UI.heading(title, 22, UI.INK, 80)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(h)
	var count := UI.label("0", 30, 860, UI.INK, 72)
	head.add_child(count)
	col.add_child(head)
	var hint_l := RichTextLabel.new()
	hint_l.bbcode_enabled = true
	hint_l.fit_content = true
	hint_l.scroll_active = false
	hint_l.text = hint
	hint_l.add_theme_font_override("normal_font", UI.font(600))
	hint_l.add_theme_font_override("bold_font", UI.font(800))
	for f in ["normal_font_size", "bold_font_size"]:
		hint_l.add_theme_font_size_override(f, 13)
	hint_l.add_theme_color_override("default_color", UI.MUTED)
	col.add_child(UI.margin(hint_l, 0, -4, 0, 0))

	var form := UI.hbox(10)
	var input := PackUI.paper_input(placeholder, "", max_len)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(input)
	var add := PackUI.button("Add", "dark", "md", "plus")
	add.disabled = true
	form.add_child(add)
	col.add_child(form)
	input.text_changed.connect(func(t: String): add.disabled = t.strip_edges() == "")
	var do_add := func(_t = null): _add(key)
	input.text_submitted.connect(do_add)
	add.pressed.connect(do_add)

	var list := UI.vbox(6)
	col.add_child(list)
	_cols[key] = {"count": count, "list": list, "input": input, "add": add}
	return p


func _add(key: String) -> void:
	var c: Dictionary = _cols[key]
	var input: LineEdit = c.input
	var text := input.text.strip_edges()
	if key == "prompts":
		text = RegEx.create_from_string("_{2,}").sub(text, "_", true)
	if not text:
		return
	input.text = ""
	c.add.disabled = true
	if PackUI.is_six_seven(text):
		PackUI.nope(self)
		return
	Sfx.play("card")
	if key == "prompts":
		_draft.prompts.push_front({"text": text, "pick": clampi(Packs.count_blanks(text), 1, 3)})
	else:
		_draft.responses.push_front(text)
	_refresh()


## Rebuilds both lists and the counts.
func _refresh() -> void:
	for key in _cols:
		var c: Dictionary = _cols[key]
		var items: Array = _draft.prompts if key == "prompts" else _draft.responses
		c.count.text = str(items.size())
		var list: VBoxContainer = c.list
		for ch in list.get_children():
			ch.queue_free()
		if items.is_empty():
			list.add_child(_no_cards())
			continue
		for i in items.size():
			list.add_child(_card_row(key, i))
	_refresh_status()


## A card in the list (.card-row): text, Pick n for prompts, and a remove button.
func _card_row(key: String, i: int) -> Control:
	var prompt := key == "prompts"
	var fg := UI.CARD if prompt else UI.INK
	var p := PanelContainer.new()
	var st := UI.box(UI.ACCENT if prompt else UI.CARD, 10, 2, UI.INK)
	st.content_margin_left = 14
	st.content_margin_right = 8
	st.content_margin_top = 8
	st.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", st)
	var row := UI.hbox(10)
	p.add_child(row)
	var text: String = _draft.prompts[i].text if prompt else _draft.responses[i]
	var l := UI.label(Packs.show_blanks(text) if prompt else text, 14, 750, fg)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.y = 32
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	if prompt:
		row.add_child(_pick_select(i))
	var x := Button.new()
	x.icon = UI.icon("close")
	x.tooltip_text = "Remove"
	x.custom_minimum_size = Vector2(28, 28)
	x.expand_icon = true
	x.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	x.add_theme_stylebox_override("normal", UI.pad(StyleBoxEmpty.new(), 6, 6))
	x.add_theme_stylebox_override("hover", UI.pad(UI.box(Color(0, 0, 0, 0.12), 7), 6, 6))
	x.add_theme_stylebox_override("pressed", UI.pad(UI.box(Color(0, 0, 0, 0.18), 7), 6, 6))
	x.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	x.add_theme_color_override("icon_normal_color", Color(fg, 0.55))
	x.add_theme_color_override("icon_hover_color", fg)
	x.add_theme_color_override("icon_pressed_color", fg)
	x.add_theme_color_override("icon_focus_color", Color(fg, 0.55))
	x.pressed.connect(func():
		(_draft.prompts if prompt else _draft.responses).remove_at(i)
		_refresh())
	row.add_child(x)
	if not Prefs.get_value("reduceMotion") and i == 0:
		p.modulate.a = 0.0
		p.create_tween().tween_property(p, "modulate:a", 1.0, 0.25)
	return p


## The little "Pick n" select on a prompt row.
func _pick_select(i: int) -> OptionButton:
	var o := OptionButton.new()
	for n in [1, 2, 3]:
		o.add_item("Pick %d" % n, n)
	o.select(clampi(int(_draft.prompts[i].pick), 1, 3) - 1)
	o.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	o.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	o.focus_mode = Control.FOCUS_NONE
	o.add_theme_font_override("font", UI.font(800))
	o.add_theme_font_size_override("font_size", 12)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		o.add_theme_color_override(c, UI.INK)
	var st := UI.box(UI.PAPER, 7, 2, Color(0, 0, 0, 0.25))
	st.content_margin_left = 7
	st.content_margin_right = 6
	st.content_margin_top = 3
	st.content_margin_bottom = 3
	var hv: StyleBoxFlat = st.duplicate()
	hv.border_color = UI.INK
	for s in ["normal", "focus", "disabled"]:
		o.add_theme_stylebox_override(s, st)
	for s in ["hover", "pressed", "hover_pressed"]:
		o.add_theme_stylebox_override(s, hv)
	o.add_theme_icon_override("arrow", _chevron_down())
	o.add_theme_constant_override("arrow_margin", 4)
	var pop := o.get_popup()
	pop.add_theme_stylebox_override("panel", UI.pad(UI.box(UI.CARD, 8, 2, UI.INK), 4, 4))
	pop.add_theme_stylebox_override("hover", UI.box(UI.INK, 6))
	pop.add_theme_color_override("font_color", UI.INK)
	pop.add_theme_color_override("font_hover_color", UI.CARD)
	pop.add_theme_font_override("font", UI.font(800))
	pop.add_theme_font_size_override("font_size", 13)
	o.item_selected.connect(func(idx: int):
		_draft.prompts[i].pick = idx + 1
		Sfx.play("tick"))
	return o


static var _chev: Texture2D


## A small down chevron for the select (the icon set's chevron, turned).
func _chevron_down() -> Texture2D:
	if _chev:
		return _chev
	var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	for y in 12:
		for x in 12:
			# a 2px "v": distance to the two strokes (2,4)-(6,8) and (6,8)-(10,4)
			var pt := Vector2(x + 0.5, y + 0.5)
			var d := minf(_seg_dist(pt, Vector2(2.5, 4.5), Vector2(6, 8)), _seg_dist(pt, Vector2(6, 8), Vector2(9.5, 4.5)))
			img.set_pixel(x, y, Color(UI.INK, clampf(1.6 - d, 0, 1)))
	_chev = ImageTexture.create_from_image(img)
	return _chev


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0, 1)
	return p.distance_to(a + (b - a) * t)


## "No cards yet" in a dashed box.
func _no_cards() -> Control:
	var c := DashedBox.new()
	c.custom_minimum_size.y = 66
	var l := UI.label("No cards yet", 16, 650, UI.MUTED)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(l)
	return c


class DashedBox extends Control:
	func _draw() -> void:
		var r := Rect2(Vector2.ONE, size - Vector2(2, 2))
		var col := Color(UI.INK, 0.2)
		var rad := 10.0
		var pts := [r.position + Vector2(rad, 0), r.position + Vector2(r.size.x - rad, 0), r.end - Vector2(0, r.size.y - rad), r.end - Vector2(0, rad),
			r.end - Vector2(rad, 0), r.position + Vector2(rad, r.size.y), r.position + Vector2(0, r.size.y - rad), r.position + Vector2(0, rad)]
		for i in 4:
			draw_dashed_line(pts[i * 2], pts[i * 2 + 1], col, 2.0, 6.0)
		var centers := [r.position + Vector2(rad, rad), Vector2(r.end.x - rad, r.position.y + rad), r.end - Vector2(rad, rad), Vector2(r.position.x + rad, r.end.y - rad)]
		for i in 4:
			draw_arc(centers[i], rad, PI + i * PI / 2, PI + (i + 1) * PI / 2, 8, col, 2.0, true)


# ---------------------------------------------------------------- save bar


func _problems() -> Array:
	var out := []
	if _draft.name.strip_edges().length() < 3:
		out.append("Add a name")
	if _draft.prompts.size() < 1:
		out.append("Add a prompt")
	if _draft.responses.size() < 2:
		out.append("Add at least 2 answers")
	return out


func _save_bar() -> Control:
	var bar := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(10 / 255.0, 14 / 255.0, 20 / 255.0, 0.88)
	st.border_width_top = 2
	st.border_color = Color(UI.PAPER, 0.1)
	UI.pad(st, 28, 14)
	bar.add_theme_stylebox_override("panel", st)
	var row := UI.hbox(10)
	bar.add_child(row)
	var imp := PackUI.button("Import", "card", "sm", "upload")
	imp.pressed.connect(_import)
	imp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(imp)
	if _id:
		var del := PackUI.button("Delete", "card", "sm", "trash")
		del.pressed.connect(_confirm_delete)
		del.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(del)
	row.add_child(UI.spacer())
	_status = UI.label("", 13, 700, UI.MUTED_2)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_status)
	_save = UI.button("Save pack", "primary")
	_save.set_meta("sfx", "confirm")
	_save.pressed.connect(_do_save)
	row.add_child(_save)
	return bar


func _refresh_status() -> void:
	if not _status:
		return
	var problems := _problems()
	_status.text = " · ".join(problems) if problems else "%s · %s" % [PackUI.plural(_draft.prompts.size(), "prompt"), PackUI.plural(_draft.responses.size(), "answer")]
	_status.add_theme_color_override("font_color", UI.MUTED_2 if problems else OK_GREEN)
	_save.disabled = _saving or not problems.is_empty()
	_save.text = "SAVING…" if _saving else ("PUBLISH PACK" if _draft.isPublic else "SAVE PACK")


func _do_save() -> void:
	if _saving or not _problems().is_empty():
		return
	_saving = true
	_refresh_status()
	var r: Api.Result
	if _id:
		r = await Packs.update(_id, _draft)
	else:
		r = await Packs.create(_draft)
	if not is_inside_tree():
		return
	_saving = false
	_refresh_status()
	if r.ok:
		UI.toast_main(self, "Pack published." if _draft.isPublic else "Pack saved.")
		_leave()
	else:
		UI.toast_main(self, r.error, true)


func _confirm_delete() -> void:
	var m := Modal.new("Delete “%s”?" % _draft.name, "This can't be undone")
	m.body.add_child(UI.label("This deletes the pack for everyone.", 16, 600, UI.MUTED))
	var keep := UI.button("Keep it")
	keep.set_meta("sfx", "back")
	keep.pressed.connect(m.close)
	var del := PackUI.button("Delete pack", "primary", "md", "trash")
	del.pressed.connect(func():
		del.disabled = true
		var r := await Packs.delete(_id)
		if r.ok:
			if is_instance_valid(m):
				m.close()
			_leave()
		else:
			UI.toast_main(self, r.error, true)
			if is_instance_valid(del):
				del.disabled = false)
	m.body.add_child(UI.margin(UI.hbox(10, [UI.spacer(), keep, del]), 0, 6, 0, 0))
	Nav.show_modal(m)


# ---------------------------------------------------------------- import


## The web's <ImportModal>: paste JSON or text (or pick a file), see what it found, import.
func _import() -> void:
	var m := Modal.new("Import cards", "JSON or plain text", true)
	var about := RichTextLabel.new()
	about.bbcode_enabled = true
	about.fit_content = true
	about.scroll_active = false
	about.text = "Paste pack JSON ([code]{ \"black\": [...], \"white\": [...] }[/code] works) or plain text, one card per line. Lines with [b]_[/b] or a [b]?[/b] at the end become prompts. Only import cards you're allowed to share."
	about.add_theme_font_override("normal_font", UI.font(600))
	about.add_theme_font_override("bold_font", UI.font(800))
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["monospace", "DejaVu Sans Mono", "Consolas", "Menlo"])
	mono.font_weight = 700
	about.add_theme_font_override("mono_font", mono)
	for f in ["normal_font_size", "bold_font_size", "mono_font_size"]:
		about.add_theme_font_size_override(f, 14)
	about.add_theme_color_override("default_color", UI.MUTED)
	m.body.add_child(UI.margin(about, 0, -4, 0, 0))
	var text := TextEdit.new()
	text.placeholder_text = "What's that smell?\nI got fired for _.\nA lukewarm pizza pocket."
	text.custom_minimum_size.y = 160
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text.add_theme_font_size_override("font_size", 14)
	PackUI.paper_style(text)
	m.body.add_child(text)

	var row := UI.hbox(10)
	var pick := PackUI.button("Choose file", "card", "sm", "upload")
	pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pick)
	var found := UI.label("", 13, 700, UI.MUTED)
	found.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(found)
	row.add_child(UI.spacer())
	var err := UI.label("", 14, 700, UI.ACCENT_2)
	err.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(err)
	var cancel := UI.button("Cancel")
	cancel.set_meta("sfx", "back")
	cancel.pressed.connect(m.close)
	row.add_child(cancel)
	var go := UI.button("Import", "dark")
	go.disabled = true
	row.add_child(go)
	m.body.add_child(row)

	var preview := func():
		err.text = ""
		go.disabled = text.text.strip_edges() == ""
		var r := Packs.parse_import(text.text) if text.text.strip_edges() else {}
		found.text = "Found %s and %s" % [PackUI.plural(r.prompts.size(), "prompt"), PackUI.plural(r.responses.size(), "answer")] if r.has("prompts") else ""
	text.text_changed.connect(preview)
	pick.pressed.connect(func():
		_open_file(func(content: String):
			if is_instance_valid(text):
				text.text = content
				preview.call()))
	go.pressed.connect(func():
		var r := Packs.parse_import(text.text)
		if r.has("error"):
			err.text = r.error
			return
		if r.prompts.is_empty() and r.responses.is_empty():
			err.text = "No cards found."
			return
		if not _draft.name:
			_draft.name = str(r.get("name", ""))
			_name.text = _draft.name
		if not _draft.description:
			_draft.description = str(r.get("description", ""))
			_desc.text = _draft.description
		_draft.prompts.append_array(r.prompts)
		_draft.responses.append_array(r.responses)
		_refresh()
		Sfx.play("deal")
		UI.toast_main(self, "Imported %d prompts and %d answers." % [r.prompts.size(), r.responses.size()])
		m.close())
	Nav.show_modal(m)
	text.grab_focus.call_deferred()


## Asks for a .json or .txt file (the system's own file picker where there is one) and hands
## its text to done.
func _open_file(done: Callable) -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.json, *.txt ; Card packs"])
	fd.title = "Choose a pack file"
	fd.use_native_dialog = true
	for dir in [OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), OS.get_environment("HOME"), OS.get_environment("USERPROFILE")]:
		if dir and DirAccess.dir_exists_absolute(dir):
			fd.current_dir = dir
			break
	add_child(fd)
	fd.file_selected.connect(func(path: String):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			done.call(f.get_as_text())
		else:
			UI.toast_main(self, "Couldn't read that file.", true)
		fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered_ratio(0.6)
