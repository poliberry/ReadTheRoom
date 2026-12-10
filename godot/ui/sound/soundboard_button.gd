class_name SoundboardButton
extends DockPop
## The web's <SoundboardButton> (src/ui/Soundboard.tsx): a round dock button that opens the
## soundboard. Search Freesound.org for a short clip (the server searches with its own key), or
## pick one from a soundboard pack people uploaded; listen yourself for free, then play it to the
## whole table for Card Points. Clips other players play reach everyone through the room view and
## are played by the EffectsLayer (SoundPacks.play_clip), so this never plays one to the table itself.
##   _soundboard_slot.add_child(SoundboardButton.new())

const SoundUI := preload("res://ui/sound/sound_ui.gd")
const PackUI := preload("res://ui/pack_ui.gd")
const Kit := preload("res://screens/overlays/kit.gd")
const IDEAS := ["bruh", "fart", "laugh", "scream", "boing", "wow", "fail", "applause"]

var tab := "search"
var _on := {"search": false, "packs": false}
var _packs: Variant = null  ## the soundboard packs, once looked at
var _pack: Variant = null  ## the pack being looked into
var _q := ""
var _sounds: Variant = null  ## search results
var _searching := false
var _err := ""
var _busy := false
var _cooling := false
var _pop_body: VBoxContainer
var _search_in: LineEdit
var _listen := {}  ## preview key -> [button, name]
var _play_buttons: Array = []


func _init() -> void:
	super("volume", "Soundboard (Card Points)")


func _ready() -> void:
	SoundPacks.events.preview_changed.connect(_on_preview)
	SoundPacks.events.preview_failed.connect(func(k):
		if is_open and _listen.has(k):
			_err = "That one wouldn't play. Try another."
			_build())
	Room.updated.connect(_refresh)
	RoomMusicPlayer.ensure()
	visible = false
	var c := await SoundPacks.config()
	if not is_inside_tree():
		return
	_on = {"search": bool(c.search), "packs": bool(c.uploads)}
	if not _on.search:
		tab = "packs"
	_refresh()


func _exit_tree() -> void:
	SoundPacks.stop_preview()


## Shown in an online game when the server has a soundboard and you're a player (not a bot).
func _refresh() -> void:
	var me := Room.me()
	var show: bool = Room.in_room() and not me.is_empty() and not me.get("isBot", false) and (_on.search or _on.packs)
	visible = show
	if not show and is_open:
		set_open(false)
	elif is_open:
		_update_points()


func _points() -> int:
	return int(Room.me().get("cardPoints", 0))


## .extras-pop.sb-pop: paper, 12px padding, 360px wide (less in a narrow window).
func _build_pop() -> Control:
	var p := DockPop.paper_panel(12, minf(360.0, get_viewport_rect().size.x - 100.0))
	_pop_body = UI.vbox(0)
	p.add_child(_pop_body)
	# wrapped labels measure tall until they get their width: refit once they have it
	_pop_body.minimum_size_changed.connect(_shrink_soon)
	_build()
	return p


func _opened(now_open: bool) -> void:
	if not now_open:
		SoundPacks.stop_preview()


# ---------------------------------------------------------------- the panel


var _points_tag: Control


func _build() -> void:
	if not is_instance_valid(_pop_body):
		return
	for c in _pop_body.get_children():
		_pop_body.remove_child(c)  # out now, so the panel doesn't keep the old content's size
		c.queue_free()
	_shrink_soon()
	_listen.clear()
	_play_buttons.clear()
	var head := UI.hbox(8)
	var eb := UI.eyebrow("Soundboard")
	eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	eb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(eb)
	_points_tag = SoundUI.points_tag(_points())
	head.add_child(_points_tag)
	_pop_body.add_child(UI.margin(head, 0, 0, 0, 8))
	if _on.search and _on.packs:
		var seg := Seg.new([["search", "Search"], ["packs", "Packs"]], tab, false, true)
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.changed.connect(func(v: String):
			tab = v
			_err = ""
			SoundPacks.stop_preview()
			_build()
			if v == "packs" and _packs == null:
				_load_packs())
		_pop_body.add_child(UI.margin(seg, 0, 0, 0, 8))
	if tab == "search":
		_build_search()
	elif _pack is Dictionary:
		_build_pack()
	else:
		_build_packs()
		if _packs == null:
			_load_packs()
	var credit := UI.label(("Sounds from Freesound.org." if tab == "search" else "Sounds people uploaded.") + " Everyone hears them, so keep it fun.", 11, 650, UI.MUTED)
	credit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pop_body.add_child(UI.margin(credit, 0, 10, 0, 0))


var _shrink_queued := false


func _shrink_soon() -> void:
	if not _shrink_queued:
		_shrink_queued = true
		await get_tree().process_frame  # after the containers have sorted
		_shrink()


## A PanelContainer only grows by itself: fit the pop to its new content and re-centre it.
func _shrink() -> void:
	_shrink_queued = false
	if is_instance_valid(_pop):
		_pop.reset_size()
		_place()


func _update_points() -> void:
	if is_instance_valid(_points_tag):
		(_points_tag.get_child(0) as Label).text = ("%d pts" % _points()).to_upper()
	var poor := _points() < SoundPacks.SOUNDBOARD_COST
	for b in _play_buttons:
		if is_instance_valid(b):
			b.disabled = poor or _busy or _cooling
			b.tooltip_text = "Needs %d Card Points" % SoundPacks.SOUNDBOARD_COST if poor else "Play it to everyone"


func _build_search() -> void:
	var row := UI.hbox(6)
	_search_in = PackUI.paper_input("Search sounds…", _q, 60)
	_search_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_in.tooltip_text = "Search sounds"
	var go := UI.button("", "dark", "sm")
	go.text = ""
	go.icon = UI.icon("search")
	go.expand_icon = false
	go.add_theme_constant_override("icon_max_width", 14)
	go.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go.custom_minimum_size = Vector2(42, 0)
	go.tooltip_text = "Search"
	go.disabled = _searching or _q.strip_edges() == ""
	_search_in.text_changed.connect(func(t: String):
		_q = t
		go.disabled = _searching or t.strip_edges() == "")
	_search_in.text_submitted.connect(func(t: String): search(t))
	go.pressed.connect(func(): search(_search_in.text))
	row.add_child(_search_in)
	row.add_child(go)
	_pop_body.add_child(row)
	_search_in.grab_focus.call_deferred()
	if _sounds == null and not _searching:
		var ideas := HFlowContainer.new()
		ideas.add_theme_constant_override("h_separation", 6)
		ideas.add_theme_constant_override("v_separation", 6)
		for idea in IDEAS:
			ideas.add_child(_idea(idea))
		_pop_body.add_child(UI.margin(ideas, 0, 10, 0, 0))
	if _err != "":
		_pop_body.add_child(UI.margin(SoundUI.note(_err, true), 0, 10, 0, 0))
	if _searching:
		_pop_body.add_child(UI.margin(SoundUI.note("Searching…"), 0, 10, 0, 0))
	elif _sounds is Array and _sounds.is_empty():
		_pop_body.add_child(UI.margin(SoundUI.note("Nothing short enough came up. Try another word."), 0, 10, 0, 0))
	elif _sounds is Array:
		_pop_body.add_child(_list(_sounds))


## A word to search for (.tag.outline.click).
func _idea(word: String) -> Button:
	var b := Button.new()
	b.text = word.to_upper()
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UI.font(850, 100, 1))
	b.add_theme_font_size_override("font_size", 11)
	var sb := UI.pad(UI.box(Color(0, 0, 0, 0), 6, 2, UI.INK), 7, 2)
	var hover := UI.pad(UI.box(Color(UI.INK, 0.06), 6, 2, UI.INK), 7, 2)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", UI._focus_ring())
	for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(s, UI.INK)
	b.pressed.connect(func(): search(word))
	return b


func search(text: String) -> void:
	var query := text.strip_edges()
	if query == "" or _searching:
		return
	_q = query
	_searching = true
	_err = ""
	_build()
	var r := await SoundPacks.search(query)
	_searching = false
	if not is_inside_tree():
		return
	if r.ok:
		_sounds = r.data
	else:
		_err = r.error
	if is_open and tab == "search":
		_build()


func _load_packs() -> void:
	var r := await SoundPacks.choices("board")
	if not is_inside_tree():
		return
	if r.ok:
		_packs = r.data
	else:
		_err = r.error
	if is_open and tab == "packs":
		_build()


func _build_packs() -> void:
	if _err != "":
		_pop_body.add_child(SoundUI.note(_err, true))
	if _packs == null and _err == "":
		_pop_body.add_child(SoundUI.note("Loading packs…"))
	elif _packs is Array and _packs.is_empty():
		_pop_body.add_child(SoundUI.note("No soundboard packs yet. Make one under Sound packs on the home screen."))
	elif _packs is Array:
		var list := SoundUI.scroll_list(minf(360.0, get_viewport_rect().size.y * 0.5))
		for p in _packs:
			list[1].add_child(_pack_row(p))
		_pop_body.add_child(list[0])


## .sb-row.sb-pack: a pack to open.
func _pack_row(p: Dictionary) -> Control:
	var b := Button.new()
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var normal := UI.pad(UI.box(Color(UI.INK, 0.04), 10), 10, 8)
	var hover := UI.pad(UI.box(Color(UI.INK, 0.09), 10), 10, 8)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", UI._focus_ring())
	var row := UI.hbox(8)
	var n := int(p.get("fileCount", 0))
	row.add_child(SoundUI.text(str(p.name), "%s · %d clip%s" % ["Official" if p.get("isOfficial") else (str(p.ownerName) if p.get("ownerName") else "Anonymous"), n, "" if n == 1 else "s"]))
	row.add_child(Kit.icon("chevron", 13, UI.INK))
	var m := UI.margin(row, 10, 8, 10, 8)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ignore_mouse(m)
	b.add_child(m)
	b.custom_minimum_size.y = m.get_combined_minimum_size().y
	b.pressed.connect(open_pack.bind(str(p.id)))
	return b


func open_pack(id: String) -> void:
	_err = ""
	var r := await SoundPacks.get_pack(id)
	if not is_inside_tree():
		return
	if r.ok:
		_pack = r.data
	else:
		_err = r.error
	if is_open:
		_build()


func _build_pack() -> void:
	var p: Dictionary = _pack
	var head := UI.hbox(6)
	var back := SoundUI.small_button("back", "Back to packs")
	back.set_meta("sfx", "back")
	back.pressed.connect(func():
		SoundPacks.stop_preview()
		_pack = null
		_build())
	head.add_child(back)
	head.add_child(SoundUI.text(str(p.name), "Official" if p.get("isOfficial") else "by " + (str(p.ownerName) if p.get("ownerName") else "Anonymous")))
	_pop_body.add_child(head)
	if _err != "":
		_pop_body.add_child(UI.margin(SoundUI.note(_err, true), 0, 10, 0, 0))
	var sounds := []
	for f in p.get("files", []):
		sounds.append({"id": int(f.id), "name": str(f.name), "user": str(p.ownerName) if p.get("ownerName") else "", "license": "",
			"preview": str(f.url), "duration": snappedf(float(f.get("duration", 0)), 0.1), "pack": str(p.name)})
	if sounds.is_empty():
		_pop_body.add_child(UI.margin(SoundUI.note("This pack is empty."), 0, 10, 0, 0))
	else:
		_pop_body.add_child(_list(sounds))


## .sb-list: listen (free) and Play (Card Points) for each sound.
func _list(items: Array) -> Control:
	var list := SoundUI.scroll_list(minf(360.0, get_viewport_rect().size.y * 0.5))
	var poor := _points() < SoundPacks.SOUNDBOARD_COST
	for s in items:
		var parts := SoundUI.row()
		var r: HBoxContainer = parts[1]
		var key := "%s:%d" % ["clip" if s.get("pack") else "fs", int(s.id)]
		var b := SoundUI.listen_button(str(s.name))
		b.tooltip_text = "Listen (just you, free)"
		SoundUI.set_listening(b, SoundPacks.previewing() == key, str(s.name))
		b.pressed.connect(func(): SoundPacks.toggle_preview(key, str(s.preview), "SFX", SoundPacks.CLIP_SECONDS))
		_listen[key] = [b, str(s.name)]
		r.add_child(b)
		var meta := ""
		if s.get("user"):
			meta += "by %s · " % s.user
		if s.get("license"):
			meta += "%s · " % s.license
		meta += "%ss" % _num(float(s.get("duration", 0)))
		r.add_child(SoundUI.text(str(s.name), meta))
		var play := _play_button()
		play.disabled = poor or _busy or _cooling
		play.tooltip_text = "Needs %d Card Points" % SoundPacks.SOUNDBOARD_COST if poor else "Play it to everyone"
		play.pressed.connect(play_sound.bind(s))
		_play_buttons.append(play)
		r.add_child(play)
		list[1].add_child(parts[0])
	return UI.margin(list[0], 0, 10, 0, 0)


## "Play [2]": a small button with the cost in a tag.
func _play_button() -> Button:
	var b := UI.button("Play", "card", "sm")
	b.set_meta("sfx", "none")
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t := PackUI.tag(str(SoundPacks.SOUNDBOARD_COST))
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(t.get_child(0) as Label).add_theme_font_size_override("font_size", 11)
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb: StyleBox = b.get_theme_stylebox(st)
		sb.content_margin_right += 30
	b.add_child(t)
	t.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	t.offset_left = -38
	t.offset_right = -12
	t.offset_top = -10
	t.offset_bottom = 10
	UI.ride_face(b, t)
	b.draw.connect(func(): t.modulate.a = 0.55 if b.disabled else 1.0)
	return b


static func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


## Plays a sound to the table (Room "sound" action). The clip reaches everyone through the view.
func play_sound(s: Dictionary) -> void:
	_busy = true
	_update_points()
	SoundPacks.stop_preview()
	var ok := await Room.run("sound", {"clip": int(s.id)} if s.get("pack") else {"id": int(s.id)})
	_busy = false
	if not is_inside_tree():
		return
	if ok:
		set_open(false)
		_cooling = true
		get_tree().create_timer(4.0).timeout.connect(func():
			_cooling = false
			_update_points())
	_update_points()


func _on_preview(key: Variant) -> void:
	for k in _listen:
		var e: Array = _listen[k]
		if is_instance_valid(e[0]):
			SoundUI.set_listening(e[0], key == k, e[1])
			if key != k:
				e[0].tooltip_text = "Listen (just you, free)"


func _ignore_mouse(n: Node) -> void:
	if n is Control:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore_mouse(c)
