extends Control
## The card packs browser (the web's <Packs> and <PackPreview>): public packs and your own, a
## search, a tile per pack, and a preview dialog with every card. New pack and Edit open the editor.

const PackUI := preload("res://ui/pack_ui.gd")
const REASONS := ["Hateful or harassing", "Sexual content in a non-18+ game", "Personal information", "Spam", "Something else"]

var _tab := "browse"
var _q := ""
var _tabs: Seg
var _search: LineEdit
var _body: VBoxContainer  ## the list, the empty state or the spinner
var _fetch := 0  ## bumps on every fetch so a slow old answer doesn't overwrite a newer one
var _debounce: Timer
var _shown_sig := ""


func _ready() -> void:
	_tabs = Seg.new([["browse", "Browse"], ["mine", "My packs"]], "browse", true)
	_tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tabs.changed.connect(_on_tab)
	var col := PackUI.page(self, PackUI.header("Packs", "Card packs", [UI.margin(_tabs, 18, 0, 0, 0)]))

	var row := UI.hbox(10)
	_search = PackUI.dark_search("Search packs")
	_search.text_changed.connect(func(t: String):
		_q = t
		_debounce.start(0.22 if t != "" else 0.001))
	row.add_child(_search)
	row.add_child(UI.spacer())
	var new_pack := PackUI.button("New pack", "primary", "md", "plus")
	new_pack.pressed.connect(_new_pack)
	row.add_child(new_pack)
	col.add_child(UI.margin(row, 28, 0, 28, 16))

	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = UI.vbox(0)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(UI.margin(_body, 28, 3, 28, 32))
	sc.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(sc)

	_debounce = Timer.new()
	_debounce.one_shot = true
	_debounce.timeout.connect(_load)
	add_child(_debounce)
	_load()


func _scope() -> String:
	return "mine" if _tab == "mine" else "public"


func _on_tab(v: String) -> void:
	if v == "mine" and not Auth.signed_in():
		_tabs.select("browse")
		UI.toast_main(self, "Sign in to see your packs.")
		return
	_tab = v
	_load()


## Shows the last result for this tab and search at once, then refreshes it.
func _load() -> void:
	_fetch += 1
	var ticket := _fetch
	var cached = Packs.cached_list(_scope(), _q)
	_show(cached)
	var r := await Packs.list(_scope(), _q)
	if ticket != _fetch or not is_inside_tree():
		return
	if r.ok:
		_show(r.data)
		return
	# offline: the official packs, or nothing for your own
	if _tab == "browse":
		_show(Packs.bundled().filter(func(p): return str(p.name).to_lower().contains(_q.to_lower())))
	else:
		_show([])
	if Auth.signed_in():
		UI.toast_main(self, r.error, true)


func _show(packs: Variant) -> void:
	# the fresh list often matches the remembered one: leave the tiles alone then
	var sig := JSON.stringify([_tab, _q, packs])
	if sig == _shown_sig:
		return
	_shown_sig = sig
	for c in _body.get_children():
		c.queue_free()
	if packs == null:
		_body.add_child(PackUI.loading())
		return
	if packs.is_empty():
		var mine := _tab == "mine"
		var create: Button = null
		if mine:
			create = PackUI.button("Create pack", "primary", "md", "plus")
			create.pressed.connect(_new_pack)
		_body.add_child(PackUI.empty("cards", "No packs yet" if mine else "Nothing matches",
			"Make your own cards, or import a pack you already have." if mine else "No results for “%s”." % _q, create))
		return
	var grid := PackUI.AutoGrid.new(360, 18)
	grid.add_theme_constant_override("v_separation", 15)  # (+3 above each tile for its hover rise)
	for p in packs:
		grid.add_child(_tile(p))
	_body.add_child(grid)
	_stagger(grid)


## One pack (.tile.pack): the deck drawing, tags, name, description and counts.
func _tile(p: Dictionary) -> Control:
	var row := UI.hbox(18)
	var deck := PackUI.Deck.new(str(p.name))
	deck.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(deck)
	var info := UI.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tags := UI.hbox(6)
	if Packs.is_nsfw(p):
		tags.add_child(PackUI.tag("18+", "nsfw"))
	if p.get("isOfficial"):
		tags.add_child(PackUI.tag("Official", "accent"))
	elif p.get("isPublic"):
		tags.add_child(PackUI.tag("Community"))
	else:
		tags.add_child(PackUI.tag("Private", "outline"))
	info.add_child(tags)
	var title := UI.heading(str(p.name), 21, UI.INK, 80)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_constant_override("line_spacing", -3)
	info.add_child(title)
	var desc := UI.label(str(p.get("description", "")) if p.get("description") else "No description.", 13, 600, UI.MUTED)
	desc.add_theme_font_override("font", UI.font(620))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.max_lines_visible = 2
	desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	desc.add_theme_constant_override("line_spacing", 2)
	info.add_child(desc)
	info.add_child(UI.spacer())
	var stats := UI.hbox(14)
	stats.add_child(_stat(int(p.get("promptCount", 0)), "prompts"))
	stats.add_child(_stat(int(p.get("responseCount", 0)), "answers"))
	var by := UI.label(str(p.ownerName) if p.get("ownerName") else "Anonymous", 12, 750, UI.MUTED)
	by.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	by.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	by.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	by.custom_minimum_size.x = 50
	stats.add_child(by)
	info.add_child(stats)
	row.add_child(info)
	row.custom_minimum_size.y = 152 - 36 - 4
	var t := PackUI.tile(row, _preview.bind(p), [18, 18, 18])
	var panel: Control = t.get_child(0)
	panel.mouse_entered.connect(deck.hover.bind(true))
	panel.mouse_exited.connect(deck.hover.bind(false))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return t


func _stat(n: int, word: String) -> Control:
	var b := UI.hbox(4)
	b.add_child(UI.label(str(n), 12, 900, UI.INK))
	b.add_child(UI.label(word, 12, 750, UI.MUTED))
	return b


func _stagger(box: Control) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var i := 0
	for c in box.get_children():
		c.modulate.a = 0
		var tw := c.create_tween()
		tw.tween_interval(0.04 * mini(i, 8))
		tw.tween_property(c, "modulate:a", 1.0, 0.25)
		i += 1


func _new_pack() -> void:
	if Auth.signed_in():
		Nav.go("editor", {})
	else:
		UI.toast_main(self, "Sign in to make your own packs.")


# ---------------------------------------------------------------- preview


## The web's <PackPreview>: every prompt or answer in the pack, Report, and Edit for your own.
func _preview(p: Dictionary) -> void:
	var mine := _tab == "mine"
	var m := Modal.new(str(p.name), "Official pack" if p.get("isOfficial") else "By " + (str(p.ownerName) if p.get("ownerName") else "Anonymous"), true)
	if p.get("description"):
		var d := UI.label(str(p.description), 16, 600, UI.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		m.body.add_child(UI.margin(d, 0, -6, 0, 2))
	var seg := Seg.new([["prompts", "Prompts · %d" % int(p.get("promptCount", 0))], ["answers", "Answers · %d" % int(p.get("responseCount", 0))]], "prompts")
	m.body.add_child(seg)
	var holder := UI.vbox(0)
	holder.add_child(PackUI.loading())
	m.body.add_child(holder)

	var foot := UI.hbox(10)
	if not mine and not p.get("isOfficial") and Auth.signed_in():
		var rep := PackUI.button("Report", "card", "sm", "flag")
		rep.tooltip_text = "Report this pack"
		rep.pressed.connect(_report.bind(p))
		foot.add_child(rep)
	foot.add_child(UI.spacer())
	if mine:
		var edit := PackUI.button("Edit pack", "card", "md", "edit")
		edit.pressed.connect(func():
			m.close()
			Nav.go("editor", {"packId": p.id}))
		foot.add_child(edit)
	var close := UI.button("Close", "dark")
	close.set_meta("sfx", "none")
	close.pressed.connect(m.close)
	foot.add_child(close)
	m.body.add_child(UI.margin(foot, 0, 4, 0, 0))
	Nav.show_modal(m)

	var r := await Packs.get_pack(str(p.id))
	if not is_instance_valid(holder):
		return
	if not r.ok:
		UI.toast_main(self, r.error, true)
		return
	var cards := _card_grid(r.data, "prompts")
	_swap(holder, cards)
	seg.changed.connect(func(v: String): _swap(holder, _card_grid(r.data, v)))


func _swap(holder: Control, child: Control) -> void:
	for c in holder.get_children():
		c.queue_free()
	holder.add_child(child)


## Three columns of little cards, in a box that scrolls past 46% of the window's height.
func _card_grid(data: Dictionary, side: String) -> Control:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var items: Array = data.get("prompts", []) if side == "prompts" else data.get("responses", [])
	for it in items:
		if side == "prompts":
			grid.add_child(_mini_card(Packs.show_blanks(str(it.text)), true, int(it.get("pick", 1))))
		else:
			grid.add_child(_mini_card(str(it), false, 1))
	sc.add_child(UI.margin(grid, 2, 4, 8, 8))
	sc.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# cards are 5:7 like real ones; their width comes from the dialog's (wide modal, 28px padding)
	var vp := get_viewport_rect().size
	var w := (minf(760.0, vp.x * 0.94) - 56 - 10 - 20 - 12) / 3.0
	for c in grid.get_children():
		c.custom_minimum_size.y = roundf(w * 1.4)
	var rows := ceili(items.size() / 3.0)
	sc.custom_minimum_size.y = minf(rows * (roundf(w * 1.4) + 10) + 12, vp.y * 0.46)
	return sc


## A little prompt or answer card, tipped slightly (.mini-card).
func _mini_card(text: String, prompt: bool, pick: int) -> Control:
	var holder := Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, 200)
	var card := PanelContainer.new()
	var st := UI.box(UI.ACCENT if prompt else UI.CARD, 10, 2, UI.INK)
	st.shadow_color = Color(0, 0, 0, 0.18)
	st.shadow_size = 9
	st.shadow_offset = Vector2(0, 8)
	card.add_theme_stylebox_override("panel", UI.pad(st, 12, 12))
	var col := UI.vbox(8)
	var l := UI.label(text, 14, 750, UI.CARD if prompt else UI.INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(l)
	if prompt and pick > 1:
		var t := PackUI.tag("Pick %d" % pick)
		t.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(t)
	card.add_child(col)
	card.rotation_degrees = -2
	holder.add_child(card)
	holder.resized.connect(func():
		card.size = holder.size
		card.pivot_offset = holder.size / 2)
	return holder


## The web's <ReportModal>: pick a reason, send it.
func _report(p: Dictionary) -> void:
	var m := Modal.new("Report", str(p.name))
	var about := UI.label("Reports go to the people who run Read The Room. Cards written by players are taken out of the room when the host reports them, or when two players do.", 14, 600, UI.MUTED)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	m.body.add_child(about)
	var chosen := [REASONS[0]]
	var list := UI.vbox(8)
	var draw_list := func(redraw: Callable):
		for c in list.get_children():
			c.queue_free()
		for reason in REASONS:
			var on: bool = reason == chosen[0]
			var row := UI.hbox(10)
			row.add_child(_radio(on))
			row.add_child(UI.label(reason, 15, 750, UI.INK))
			var t := _flat_tile(row, on, func():
				chosen[0] = reason
				redraw.call(redraw))
			list.add_child(t)
	draw_list.call(draw_list)
	m.body.add_child(UI.margin(list, 0, 0, 0, 4))
	var cancel := UI.button("Cancel")
	cancel.set_meta("sfx", "back")
	cancel.pressed.connect(m.close)
	var send := PackUI.button("Report", "primary", "md", "flag")
	send.pressed.connect(func():
		send.disabled = true
		var r := await Packs.report(str(p.id), chosen[0])
		if r.ok:
			UI.toast_main(self, "Thanks. Reported.")
			if is_instance_valid(m):
				m.close()
		else:
			UI.toast_main(self, r.error, true)
			if is_instance_valid(send):
				send.disabled = false)
	m.body.add_child(UI.hbox(10, [UI.spacer(), cancel, send]))
	Nav.show_modal(m)


## A selectable row (.tile.flat / .tile.sel, clickable).
func _flat_tile(content: Control, on: bool, action: Callable) -> Control:
	var b := Button.new()
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var normal := UI.pad(UI.box(PackUI.SEL_BG if on else UI.CARD, 14, 2, UI.INK if on else Color(UI.INK, 0.14), 4 if on else 0), 12, 9)
	var hover := UI.pad(UI.box(PackUI.SEL_BG if on else UI.CARD, 14, 2, UI.INK, 4), 12, 9)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in content.get_children():
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := UI.margin(content, 12, 9, 12, 9 + (4 if on else 0))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(m)
	b.custom_minimum_size.y = m.get_combined_minimum_size().y
	b.pressed.connect(action)
	return b


func _radio(on: bool) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(16, 16)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", UI.box(Color.WHITE, 8, 2 if not on else 5, UI.MUTED if not on else Color("#2f6fde")))
	return p
