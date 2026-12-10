extends Control
## The sound packs page (the web's <SoundPacks>, src/screens/SoundPacks.tsx): browse music and
## soundboard packs or your own, search, filter by kind, and make a new one. A tile opens the
## pack (SoundPackModal), where you listen and, for your own, upload and edit.

const PackUI := preload("res://ui/pack_ui.gd")
const SoundUI := preload("res://ui/sound/sound_ui.gd")
const Kit := preload("res://screens/overlays/kit.gd")

var _tab := "browse"
var _kind := "all"
var _q := ""
var _tabs: Seg
var _kinds: Seg
var _body: VBoxContainer
var _fetch := 0
var _debounce: Timer


func _ready() -> void:
	_tabs = Seg.new([["browse", "Browse"], ["mine", "My packs"]], "browse", true)
	_tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tabs.changed.connect(_on_tab)
	var col := PackUI.page(self, PackUI.header("Packs", "Sound packs", [UI.margin(_tabs, 18, 0, 0, 0)], func(): Nav.back()))

	var row := UI.hbox(12)
	var search := PackUI.dark_search("Search sound packs")
	search.text_changed.connect(func(t: String):
		_q = t
		_debounce.start(0.22 if t != "" else 0.001))
	row.add_child(search)
	_kinds = Seg.new([["all", "All"], ["music", "Music"], ["board", "Soundboard"]], "all", true)
	_kinds.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_kinds.changed.connect(func(v: String):
		_kind = v
		_load())
	row.add_child(_kinds)
	row.add_child(UI.spacer())
	var new_pack := PackUI.button("New sound pack", "primary", "md", "plus")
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


func _exit_tree() -> void:
	SoundPacks.stop_preview()


func _on_tab(v: String) -> void:
	if v == "mine" and not Auth.signed_in():
		_tabs.select("browse")
		UI.toast_main(self, "Sign in to see your sound packs.")
		return
	_tab = v
	_load()


## Shows the list for this tab, kind and search (the spinner while it loads).
func _load() -> void:
	_fetch += 1
	var ticket := _fetch
	_show(null)
	var r := await SoundPacks.list("mine" if _tab == "mine" else "public", "" if _kind == "all" else _kind, _q)
	if ticket != _fetch or not is_inside_tree():
		return
	if r.ok:
		_show(r.data)
	else:
		_show([])
		UI.toast_main(self, r.error, true)


func _show(packs: Variant) -> void:
	for c in _body.get_children():
		c.queue_free()
	if packs == null:
		_body.add_child(PackUI.loading())
		return
	if packs.is_empty():
		var mine := _tab == "mine"
		var create: Button = null
		if mine:
			create = PackUI.button("Create a sound pack", "primary", "md", "plus")
			create.pressed.connect(_new_pack)
		var text := "Make a music pack for your private rooms, or a soundboard pack of clips." if mine \
			else "No results for “%s”." % _q if _q != "" else "Be the first to share a pack."
		_body.add_child(PackUI.empty("music", "No sound packs yet" if mine else "Nothing here yet", text, create))
		return
	var grid := PackUI.AutoGrid.new(340, 18)
	grid.add_theme_constant_override("v_separation", 15)  # (+3 above each tile for its hover rise)
	for p in packs:
		grid.add_child(_tile(p))
	_body.add_child(grid)
	_stagger(grid)


## One pack (.tile.sound-pack): the tilted icon, tags, name, description, count and maker.
func _tile(p: Dictionary) -> Control:
	var music: bool = p.get("kind") == "music"
	var row := UI.hbox(16)
	var icon_box := Control.new()
	icon_box.custom_minimum_size = Vector2(72, 72)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	icon_box.mouse_filter = Control.MOUSE_FILTER_PASS
	var face := Panel.new()
	face.size = Vector2(72, 72)
	face.pivot_offset = Vector2(36, 36)
	face.rotation_degrees = -4
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_theme_stylebox_override("panel", UI.box(UI.TEAL if music else UI.MUSTARD, 16, 2, UI.INK, 4))
	var ic := Kit.icon("music" if music else "volume", 30, UI.CARD if music else UI.INK)
	ic.position = Vector2(21, 21)
	ic.size = Vector2(30, 30)
	face.add_child(ic)
	icon_box.add_child(face)
	row.add_child(icon_box)

	var info := UI.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tags := UI.hbox(6)
	tags.add_child(PackUI.tag(SoundPacks.KIND_NAME.get(p.get("kind"), ""), "outline"))
	if p.get("isOfficial"):
		tags.add_child(PackUI.tag("Official", "accent"))
	elif p.get("isPublic"):
		tags.add_child(PackUI.tag("Community"))
	else:
		tags.add_child(PackUI.tag("Private", "outline"))
	info.add_child(tags)
	var title := UI.heading(str(p.name), 20, UI.INK, 80)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_constant_override("line_spacing", -3)
	info.add_child(title)
	var desc := UI.label(str(p.description) if p.get("description") else "No description.", 13, 600, UI.MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.max_lines_visible = 2
	desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(desc)
	var stats := UI.hbox(14)
	stats.add_child(UI.label(SoundPacks.count_text(p), 12, 750, UI.MUTED))
	var by := UI.label(SoundPacks.owner_text(p), 12, 750, UI.MUTED)
	by.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	by.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	by.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	by.custom_minimum_size.x = 50
	stats.add_child(by)
	info.add_child(stats)
	row.add_child(info)
	row.custom_minimum_size.y = 136 - 36 - 4
	var t := PackUI.tile(row, _open.bind(str(p.id)), [18, 18, 18])
	# .sound-pack:hover .sp-icon: the icon tips the other way and grows a little
	var panel: Control = t.get_child(0)
	panel.mouse_entered.connect(func(): _tip(face, true))
	panel.mouse_exited.connect(func(): _tip(face, false))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return t


func _tip(face: Control, on: bool) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var tw := face.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(face, "rotation_degrees", 4.0 if on else -4.0, 0.25)
	tw.tween_property(face, "scale", Vector2.ONE * (1.05 if on else 1.0), 0.25)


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


## Opens a pack. Returns the dialog (tests use it).
func _open(id: String) -> SoundPackModal:
	var m := SoundPackModal.new(id)
	m.changed.connect(_load)
	Nav.show_modal(m)
	return m


func _new_pack() -> void:
	if not Auth.signed_in():
		UI.toast_main(self, "Sign in to make your own sound packs.")
		return
	var m := NewSoundPack.new()
	m.created.connect(func(p: Dictionary):
		m.close()
		_tabs.select("mine")
		_tab = "mine"
		_load()
		_open(str(p.id)))
	Nav.show_modal(m)


## The web's <NewSoundPack>: kind, where the tracks come from, name, description, public.
class NewSoundPack extends "res://screens/overlays/overlay_modal.gd":
	signal created(pack: Dictionary)

	var kind := "music"
	var source := "files"
	var can_upload: Variant = null
	var _kind_hint: Label
	var _source_row: Control
	var _no_uploads: Control
	var _name: LineEdit
	var _desc: LineEdit
	var _yt_field: Control
	var _yt: LineEdit
	var _public: Switch
	var _err: Label
	var _go: Button
	var _busy := false

	func _init() -> void:
		super("New sound pack", "Sound packs")
		body.add_theme_constant_override("separation", 12)
		var kinds := Seg.new([["music", "Music"], ["board", "Soundboard"]], "music")
		kinds.changed.connect(func(v: String):
			kind = v
			_update())
		var kind_row := UI.setting_row("Kind", "Plays as the music in private rooms you host", kinds)
		_kind_hint = kind_row.get_child(0).get_child(1)
		body.add_child(kind_row)
		var sources := Seg.new([["files", "My files"], ["youtube", "YouTube"]], "files")
		sources.changed.connect(func(v: String):
			source = v
			_update())
		_source_row = UI.setting_row("Tracks from", "", sources)
		body.add_child(_source_row)
		_no_uploads = SoundUI.note("Uploads aren't set up on this server yet, so soundboard packs can't take clips.")
		body.add_child(_no_uploads)
		_name = PackUI.paper_input("Road trip bangers", "", 60)
		_name.text_changed.connect(func(_t): _update())
		body.add_child(UI.field("Name", _name))
		_desc = PackUI.paper_input("What's in it?", "", 240)
		body.add_child(UI.field("Description", _desc))
		_yt = PackUI.paper_input("youtube.com/playlist?list=…", "", 300)
		_yt.text_changed.connect(func(_t): _update())
		_yt_field = UI.field("YouTube playlist or video link", _yt)
		body.add_child(_yt_field)
		_public = Switch.new(false)
		body.add_child(UI.setting_row("Public", "Anyone can find and use it. Only share sounds you have the right to share", _public))
		_err = SoundUI.note("", true)
		body.add_child(_err)
		var foot := UI.hbox(10)
		foot.add_child(UI.spacer())
		var cancel := UI.button("Cancel")
		cancel.set_meta("sfx", "back")
		cancel.pressed.connect(close)
		foot.add_child(cancel)
		_go = UI.button("Create and add sounds", "primary")
		_go.pressed.connect(_create)
		foot.add_child(_go)
		body.add_child(foot)
		_name.text_submitted.connect(func(_t): _create())
		_update()

	func _ready() -> void:
		super()
		_name.grab_focus.call_deferred()
		can_upload = (await SoundPacks.config()).uploads
		if is_inside_tree():
			_update()

	func _youtube() -> bool:
		return kind == "music" and (source == "youtube" or can_upload == false)

	func _update() -> void:
		_kind_hint.text = "Plays as the music in private rooms you host" if kind == "music" else "Clips anyone at the table can play for Card Points"
		_source_row.visible = kind == "music" and can_upload != false
		_no_uploads.visible = kind == "board" and can_upload == false
		_name.placeholder_text = "Road trip bangers" if kind == "music" else "Office classics"
		_yt_field.visible = _youtube()
		_err.visible = _err.text != ""
		_go.text = ("Creating…" if _busy else "Create" if _youtube() else "Create and add sounds").to_upper()
		_go.disabled = _busy or _name.text.strip_edges() == "" or (_youtube() and _yt.text.strip_edges() == "")

	func _create() -> void:
		if _go.disabled:
			return
		_busy = true
		_err.text = ""
		_update()
		var body_data := {"kind": kind, "name": _name.text, "description": _desc.text, "isPublic": _public.on}
		if _youtube():
			body_data.youtube = _yt.text
		var r := await SoundPacks.create(body_data)
		if not is_inside_tree():
			return
		_busy = false
		if r.ok:
			created.emit(r.data)
		else:
			_err.text = r.error
		_update()
