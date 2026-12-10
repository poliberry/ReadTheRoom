class_name RoomMusicPlayer
extends Node
## The room's music (the web's <RoomMusicPlayer> and <PackPlayer>, src/ui/RoomMusic.tsx): in a
## private online room the host can pick a music pack (uploaded tracks) or a YouTube playlist.
## A pack plays here, every track in a shuffled order, round and round, on its own bus, while the
## game's built-in music (Sfx, on the "Music" bus) fades out under it and back when it stops.
## YouTube can't play in this app: its bar shows the playlist with a link to open it on YouTube,
## and the built-in music carries on.
##
## It must outlive the lobby and game screens, so it is an autoload ("RoomMusic"); anything that
## needs it before then can call RoomMusicPlayer.ensure(). Its little bar (the web's .yt-player)
## sits above the screens and under dialogs; drag it, double-click to put it back.

const SoundUI := preload("res://ui/sound/sound_ui.gd")
const Kit := preload("res://screens/overlays/kit.gd")
const W := 240.0
const H := 234.0  ## the web's player height (bar + video): its resting place is worked out from it
const POS_FILE := "user://room_music.cfg"
const CANT_PLAY := "These tracks won't play here. The pack's maker can convert them to MP3 on its page."

signal state_changed  ## the title, problem or what's playing changed

var music: Dictionary = {}  ## the room's music (view.settings.music) being played, or {}
var title := ""
var problem := ""
var playing: SoundPacks.Playing  ## the track playing now (packs)

var _order: Array = []
var _at := 0
var _failed := 0
var _gen := 0  ## bumps whenever a track is started or stopped, so late loads are dropped
var _prefetch := {}  ## url -> bytes of the next track, fetched while this one plays
var _last := ["", null]  ## the track playing now: [url, stream] (only this one is kept decoded)
var _duck: AudioEffectAmplify
var _duck_tween: Tween
var _ui: Control  ## full-window layer, in main just under the dialogs
var _bar: PanelContainer
var _title_label: Label
var _next: Button
var _open_yt: Button
var _saved: Variant = null  ## Vector2 once dragged
var _drag_from := Vector2.ZERO
var _dragging := false


## The one player (the autoload, or one made now).
static func ensure() -> RoomMusicPlayer:
	if is_instance_valid(_instance):
		return _instance
	var root := (Engine.get_main_loop() as SceneTree).root
	_instance = root.get_node_or_null("RoomMusic") as RoomMusicPlayer
	if _instance == null:
		_instance = RoomMusicPlayer.new()
		_instance.name = "RoomMusic"
		root.add_child.call_deferred(_instance)
	return _instance


static var _instance: RoomMusicPlayer


## The room's music as the view has it ({} when none, or not a private online room).
static func room_music() -> Dictionary:
	if not Room.in_room() or Room.view.is_empty():
		return {}
	var m = Room.view.get("settings", {}).get("music")
	return m if m is Dictionary else {}


## True while a music pack plays for this player (so the built-in music stays quiet). YouTube music
## doesn't count here: it can't play in this app, so the built-in music keeps going.
static func active() -> bool:
	return room_music().get("kind") == "pack" and bool(Prefs.get_value("roomMusic"))


func _enter_tree() -> void:
	if not is_instance_valid(_instance):
		_instance = self


func _ready() -> void:
	SoundPacks.ensure_room_bus()
	var cfg := ConfigFile.new()
	if cfg.load(POS_FILE) == OK and cfg.get_value("player", "pos") is Vector2:
		_saved = cfg.get_value("player", "pos")
	Room.updated.connect(_sync)
	Room.left.connect(func(_r): _sync())
	Prefs.changed.connect(func(key: String):
		if key == "roomMusic":
			_sync())
	_sync()


func _exit_tree() -> void:
	_stop()
	_set_duck(false, true)


# ---------------------------------------------------------------- what plays


func _sync() -> void:
	var want := room_music() if Prefs.get_value("roomMusic") else {}
	var same: bool = want.get("kind") == music.get("kind") and want.get("id") == music.get("id") \
		and (want.get("kind") != "pack" or want.get("tracks") == music.get("tracks"))
	if same:
		_place()
		return
	_stop()
	_last = ["", null]
	_prefetch.clear()
	music = want
	title = ""
	problem = ""
	_set_duck(active())
	if music.is_empty():
		_show_bar(false)
		state_changed.emit()
		return
	if music.kind == "pack":
		_order = (music.get("tracks", []) as Array).duplicate()
		_order.shuffle()
		_at = 0
		_failed = 0
		_play_track()
	else:
		problem = "YouTube can't play in this app."
	_show_bar(true)
	_update_bar()
	state_changed.emit()


## The next track (the bar's Next button).
func skip() -> void:
	if music.get("kind") != "pack":
		return
	_at += 1
	_play_track()


func _stop() -> void:
	_gen += 1
	if playing:
		playing.stop()
		playing = null


func _play_track() -> void:
	_stop()
	var gen := _gen
	if _order.is_empty():
		_set_problem(CANT_PLAY)
		return
	var track: Dictionary = _order[_at % _order.size()]
	title = str(track.get("name", ""))
	_set_problem("Loading %s…" % title)
	var url := str(track.get("url", ""))
	var s: AudioStream = _last[1] if _last[0] == url else null  # a one-track pack goes round without a gap
	if s == null:
		var bytes: PackedByteArray = _prefetch.get(url, PackedByteArray())
		_prefetch.clear()
		if bytes.is_empty():
			bytes = await Api.fetch_bytes(url)
		if gen != _gen:
			return
		s = SoundPacks.decode(bytes)
		_last = [url, s]
	if s == null:
		# skip a track that won't load, but don't spin through a whole broken pack
		_failed += 1
		if _failed >= _order.size():
			_set_problem(CANT_PLAY)
		else:
			_at += 1
			_play_track()
		return
	_failed = 0
	_set_problem("")
	playing = SoundPacks.play(s, SoundPacks.ROOM_BUS)
	playing.ended.connect(func():
		if gen == _gen:
			_at += 1
			_play_track())
	# fetch the next one while this plays (the download, not the decode)
	if _order.size() > 1:
		var next_url := str(_order[(_at + 1) % _order.size()].get("url", ""))
		var got := await Api.fetch_bytes(next_url)
		if gen == _gen and not got.is_empty():
			_prefetch = {next_url: got}


func _set_problem(p: String) -> void:
	problem = p
	_update_bar()
	state_changed.emit()


## Fades the built-in music (the "Music" bus) out while a pack plays, and back in after, the way
## the web's setMusic(null) lets its loop die away. An amplify effect on that bus, so Sfx's own
## fades and volume settings are left alone.
func _set_duck(on: bool, now := false) -> void:
	var bus := AudioServer.get_bus_index("Music")
	if bus == -1:
		return
	if _duck == null:
		_duck = AudioEffectAmplify.new()
		_duck.volume_db = 0.0
		AudioServer.add_bus_effect(bus, _duck)
	var to := -80.0 if on else 0.0
	if _duck_tween:
		_duck_tween.kill()
	if now or not is_inside_tree():
		_duck.volume_db = to
		return
	var from := db_to_linear(_duck.volume_db)
	var target := db_to_linear(to)
	_duck_tween = create_tween()
	_duck_tween.tween_method(func(k: float):
		_duck.volume_db = linear_to_db(maxf(lerpf(from, target, k), 0.0001)), 0.0, 1.0, 0.3 if on else 0.6)


## How far the built-in music is faded (0 = full, 1 = silent). For tests.
func duck_level() -> float:
	return 0.0 if _duck == null else 1.0 - db_to_linear(_duck.volume_db)


# ---------------------------------------------------------------- the bar (.yt-player)


func _show_bar(on: bool) -> void:
	if on and _ui == null:
		_build_bar()
	if _ui:
		_ui.visible = on
	_place()


func _build_bar() -> void:
	_ui = Control.new()
	_ui.name = "RoomMusicBar"
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar = PanelContainer.new()
	var st := UI.box(UI.INK, 14, 2, UI.INK)
	st.shadow_color = Color(0, 0, 0, 0.35)
	st.shadow_size = 15
	st.shadow_offset = Vector2(0, 10)
	_bar.add_theme_stylebox_override("panel", UI.pad(st, 0, 0))
	_bar.custom_minimum_size.x = W
	_bar.mouse_default_cursor_shape = Control.CURSOR_MOVE
	_bar.tooltip_text = "Drag to move. Double-click to put it back"
	_bar.gui_input.connect(_bar_input)
	var row := UI.hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(Kit.icon("music", 14, UI.CARD))
	_title_label = UI.label("", 12, 750, UI.CARD)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.add_theme_constant_override("line_spacing", 0)
	_title_label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(_title_label)
	_open_yt = SoundUI.small_dark_button("share", "Open on YouTube")
	_open_yt.pressed.connect(func():
		var id := str(music.get("id", ""))
		OS.shell_open("https://www.youtube.com/%s%s" % ["playlist?list=" if music.get("kind") == "playlist" else "watch?v=", id]))
	row.add_child(_open_yt)
	_next = SoundUI.small_dark_button("next", "Next song")
	_next.pressed.connect(skip)
	row.add_child(_next)
	var off := SoundUI.small_dark_button("close", "Turn off room music for me (back on in Settings)")
	off.pressed.connect(func(): Prefs.set_value("roomMusic", false))
	row.add_child(off)
	_bar.add_child(UI.margin(row, 10, 6, 4, 6))
	_ui.add_child(_bar)
	_attach()


## Puts the layer in the main window just under the dialogs (the web's z-index 45, under modals).
func _attach() -> void:
	if _ui == null:
		return
	var host: Control = Nav._modal_host
	if host == null or not host.is_inside_tree():
		if not _ui.is_inside_tree():
			add_child(_ui)
		return
	var main := host.get_parent()
	if _ui.get_parent() != main:
		if _ui.get_parent():
			_ui.get_parent().remove_child(_ui)
		main.add_child(_ui)
	main.move_child(_ui, host.get_index())


func _update_bar() -> void:
	if _title_label == null:
		return
	var yt: bool = music.get("kind") != "pack"
	var name_text := str(music.get("name", "")) if music.get("name") else ("YouTube playlist" if music.get("kind") == "playlist" else "YouTube video" if yt else "Room music")
	_title_label.text = problem if problem != "" and not yt else (title if title != "" else name_text)
	if yt and not music.is_empty():
		_title_label.text = "%s · %s" % [name_text, problem]
	_title_label.tooltip_text = _title_label.text
	_next.visible = not yt
	_open_yt.visible = yt
	_place()


## Where it sits until dragged: the empty corner of the lobby, or up by the scores in a game.
func _auto_pos() -> Vector2:
	var vp := _ui.get_viewport_rect().size
	if Room.phase() == "lobby":
		return Vector2(54, vp.y - H - 130)
	return Vector2(vp.x - W - 18, 92)


func _place() -> void:
	if _ui == null or not _ui.visible or not _ui.is_inside_tree():
		return
	_attach()
	var vp := _ui.get_viewport_rect().size
	var p: Vector2 = _saved if _saved is Vector2 else _auto_pos()
	_bar.reset_size()
	_bar.position = Vector2(clampf(p.x, 0, vp.x - W), clampf(p.y, 0, vp.y - 40))


func _bar_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.double_click:
			_saved = null
			DirAccess.remove_absolute(ProjectSettings.globalize_path(POS_FILE))
			_place()
		elif e.pressed:
			_dragging = true
			_drag_from = e.global_position - _bar.position
		else:
			if _dragging and _saved is Vector2:
				var cfg := ConfigFile.new()
				cfg.set_value("player", "pos", _saved)
				cfg.save(POS_FILE)
			_dragging = false
	elif e is InputEventMouseMotion and _dragging:
		_saved = e.global_position - _drag_from
		_place()


func _process(_d: float) -> void:
	# keep it in place as screens come and go (main rebuilds them) and the window resizes
	if _ui and _ui.visible:
		var host: Control = Nav._modal_host
		if host and (_ui.get_parent() != host.get_parent() or _ui.get_index() != host.get_index() - 1):
			_attach()
		_place()
