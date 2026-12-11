class_name RoomMusicSetting
extends VBoxContainer
## The lobby's Room music row (the web's <RoomMusicSetting> and <MusicPackPicker>,
## src/ui/RoomMusic.tsx). In a private room the host picks a music pack; everyone sees what's on.
## Public rooms keep the built-in music. Room music this app can't play (a link a host set on the
## web) shows as the built-in music; the host can still clear it.
## It follows Room by itself:
##   _rules.add_child(RoomMusicSetting.new())

const SoundUI := preload("res://ui/sound/sound_ui.gd")
const PackUI := preload("res://ui/pack_ui.gd")
const Kit := preload("res://screens/overlays/kit.gd")

var picking := false
var _busy := false
var _err := ""
var _packs: Variant = null  ## the picker's list once loaded
var _packs_err := ""
var _sig := ""


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	RoomMusicPlayer.ensure()
	Room.updated.connect(_refresh)
	Prefs.changed.connect(func(key: String):
		if key == "roomMusic":
			_refresh())
	_refresh()


func _music() -> Dictionary:
	return RoomMusicPlayer.room_music()


func _label(music: Dictionary) -> String:
	return "Built-in music" if music.is_empty() else str(music.get("name", "Room music"))


## Rebuilds when anything it shows changed.
func _refresh() -> void:
	if not Room.in_room():
		return
	var music := _music()
	var any_set := not music.is_empty()
	var sig := JSON.stringify([Room.is_public, Room.is_host(), music.get("id"), music.get("name"), any_set, Prefs.get_value("roomMusic"), picking, _busy, _err, _packs, _packs_err])
	if sig == _sig:
		return
	_sig = sig
	_build()


func _build() -> void:
	for c in get_children():
		c.queue_free()
	if Room.is_public:
		var tag := PackUI.tag("Built-in", "outline")
		add_child(UI.margin(UI.setting_row("Room music", "Music packs are for private rooms only", tag), 0, 6, 0, 6))
		return
	var host := Room.is_host()
	var music := _music()
	var any_set := not music.is_empty()
	var label := _label(music)
	var head := UI.hbox(12)
	var text := UI.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UI.label("Room music", 15, 800, UI.INK))
	var hint := UI.label("Pick a music pack for this room" if host else "The host can pick a music pack", 13, 600, UI.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(hint)
	head.add_child(text)
	# what's on, and (for the host) the buttons to change it, down the right-hand side
	var side := UI.vbox(6)
	side.alignment = BoxContainer.ALIGNMENT_BEGIN
	side.size_flags_horizontal = Control.SIZE_SHRINK_END
	var tag := SoundUI.icon_tag("music", label, "mustard" if not music.is_empty() else "outline", 180)
	tag.size_flags_horizontal = Control.SIZE_SHRINK_END
	side.add_child(tag)
	head.add_child(side)
	add_child(head)

	if not music.is_empty() and not Prefs.get_value("roomMusic"):
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel", UI.pad(Kit.tile_box(0), 0, 0))
		var r := UI.hbox(8)
		var l := UI.label("You turned room music off.", 13, 700, UI.INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		var on := SoundUI.sm_button("Turn on")
		on.pressed.connect(func(): Prefs.set_value("roomMusic", true))
		r.add_child(on)
		tile.add_child(UI.margin(r, 12, 6, 8, 6))
		add_child(tile)

	if host:
		var form := UI.hbox(8)
		form.alignment = BoxContainer.ALIGNMENT_END
		var packs_b := SoundUI.sm_button("Packs")
		packs_b.disabled = _busy
		packs_b.pressed.connect(func():
			picking = not picking
			if picking and _packs == null:
				_load_packs()
			_refresh())
		form.add_child(packs_b)
		# also clears music only the web can play, which this row shows as the built-in music
		if any_set:
			var clear := SoundUI.sm_button("Clear")
			clear.disabled = _busy
			clear.pressed.connect(clear_music)
			form.add_child(clear)
		side.add_child(form)
		if picking:
			add_child(_picker("" if music.is_empty() else label))
	if _err != "":
		var e := UI.label(_err, 12, 700, UI.ACCENT_2)
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(e)


## The host's list of music packs: the official ones, their own, other people's public ones.
func _picker(current: String) -> Control:
	var note := func(t: String) -> Label: return UI.label(t, 12, 700, UI.MUTED)
	if _packs_err != "":
		return note.call(_packs_err)
	if _packs == null:
		return note.call("Loading packs…")
	if _packs.is_empty():
		var l: Label = note.call("No music packs yet. Make one under Sound packs on the home screen.")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return l
	var list := SoundUI.scroll_list(220)
	for p in _packs:
		var parts := SoundUI.row()
		var r: HBoxContainer = parts[1]
		var n := int(p.get("fileCount", 0))
		var meta := "%s · %d track%s" % ["Official" if p.get("isOfficial") else (str(p.ownerName) if p.get("ownerName") else "Anonymous"), n, "" if n == 1 else "s"]
		r.add_child(SoundUI.text(str(p.name), meta))
		var on: bool = current != "" and current == str(p.name)
		var b := SoundUI.sm_button("Playing" if on else "Play", "dark")
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = _busy or on
		b.pressed.connect(pick_pack.bind(str(p.id)))
		r.add_child(b)
		list[1].add_child(parts[0])
	return list[0]


func _load_packs() -> void:
	var r := await SoundPacks.choices("music")
	if not is_inside_tree():
		return
	if r.ok:
		_packs = r.data
	else:
		_packs_err = r.error
	_refresh()


## Runs a room music action (a Room call) and shows the server's message if it fails, as the web
## does. True when it worked.
func _act(action: Callable) -> bool:
	if _busy:
		return false
	_busy = true
	_err = ""
	_refresh()
	var msg := [""]
	var grab := func(m: String): msg[0] = m
	Room.failed.connect(grab)
	var ok: bool = await action.call()
	if Room.failed.is_connected(grab):
		Room.failed.disconnect(grab)
	if not is_inside_tree():
		return ok
	_busy = false
	_err = "" if ok else (msg[0] if msg[0] != "" else "Couldn't change the room music.")
	_refresh()
	return ok


## Back to the built-in music.
func clear_music() -> void:
	await _act(Room.clear_room_music)


func pick_pack(id: String) -> void:
	if await _act(Room.room_music_pack.bind(id)) and is_inside_tree():
		picking = false
		_refresh()
