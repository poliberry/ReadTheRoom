extends Node
## Sound effects and music. The web version synthesizes its sounds in code (src/ui/sound.ts,
## src/ui/music.ts); here they are recordings of those same sounds, made by rendering the web's own
## code (tools/audio_export, see its README). They live in res://audio/:
##   sfx/<name>.ogg                one per sound in SFX, plus slide_0..slide_10 and effect_<id>
##   music/<style>/<track>.ogg     seamless loops: style chill|pop|edm, track intermission|round
##   music/<style>/round_tense.ogg the round loop as the web plays it while the judge decides
##   music/pause.ogg               the pause loop, which is the same in every style
## A missing file is simply silent, so screens can call any sound before it exists.
##
## The recordings carry the web's own levels at full volume, so the buses only apply the settings,
## as the web's gain nodes do: Master = volume (0 when muted), SFX = sfxVolume, Music = musicVolume.
##
## Every button also gets the web's interface sounds (hover + click) automatically. Opt a button
## out with btn.set_meta("sfx", "none"), or pick its click sound with set_meta("sfx", "confirm"|"back"|"tab").

## Interface sounds (sound.ts's ui(...)), gated by the "uiSounds" setting.
const UI_SOUNDS := ["hover", "click", "confirm", "back", "toggle_on", "toggle_off", "tab", "slide", "type", "open", "close", "notify", "denied"]
## Table sounds, which always play.
const GAME_SOUNDS := ["select", "card", "deal", "play", "yourTurn", "win", "point", "lose", "tick"]
const SFX := UI_SOUNDS + GAME_SOUNDS
## The table effects that make a sound (EFFECT_SOUNDS in sound.ts); the visual ones are silent.
const EFFECTS := ["airhorn", "drumroll", "rimshot", "trombone", "applause", "crickets"]
const TRACKS := ["pause", "intermission", "round"]
const STYLES := ["chill", "pop", "edm"]

var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _track := ""
var _setting := ""  # the musicStyle setting the current track started under
var _style := ""
var _shuffled := ""  # the style Shuffle picked for this game
var _mood := "full"
var _last_hover := 0
var _last_type := 0


func _ready() -> void:
	for bus in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	_music_a = _music_player()
	_music_b = _music_player()
	_apply_volumes()
	Prefs.changed.connect(func(key: String):
		if key in ["volume", "musicVolume", "sfxVolume", "muted"]:
			_apply_volumes()
		elif key == "musicStyle" and _track != "" and _setting != Prefs.get_value("musicStyle"):
			# a new style takes over straight away (Shuffle picks afresh)
			var t := _track
			_shuffled = ""
			_track = ""
			set_music(t))
	get_tree().node_added.connect(_on_node_added)


func _music_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	p.volume_db = -80
	add_child(p)
	return p


func _apply_volumes() -> void:
	var muted: bool = Prefs.get_value("muted")
	var master: float = 0.0 if muted else float(Prefs.get_value("volume"))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), linear_to_db(maxf(master, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(float(Prefs.get_value("musicVolume")), 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(float(Prefs.get_value("sfxVolume")), 0.0001)))


func _stream(path: String) -> AudioStream:
	if not _streams.has(path):
		_streams[path] = load(path) if ResourceLoader.exists(path) else null
	return _streams[path]


# ---------------------------------------------------------------- sound effects


## Plays a sound effect by name (see SFX). pitch shifts it (and shortens it), volume_db trims it.
func play(name: String, pitch := 1.0, volume_db := 0.0) -> void:
	if (name in UI_SOUNDS or name.begins_with("slide_")) and not Prefs.get_value("uiSounds"):
		return
	var s := _stream("res://audio/sfx/%s.ogg" % name)
	if s == null:
		return
	var p: AudioStreamPlayer = _pool[0]
	for q in _pool:
		if not q.playing:
			p = q
			break
	p.stream = s
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play()


## The web's sfx.slide(v): a blip from 420 Hz (v = 0) to 1180 Hz (v = 1), for sliders. Plays the
## nearest of the eleven recordings, pitched the rest of the way.
func slide(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	var i := roundi(v * 10.0)
	play("slide_%d" % i, (420.0 + v * 760.0) / (420.0 + i * 76.0))


## The web's sfx.toggle(on): the sound of a switch turning on or off.
func toggle(on: bool) -> void:
	play("toggle_on" if on else "toggle_off")


## The web's sfx.type(): a key tick at a random pitch (its noise band is 2600..4200 Hz; the
## recording is at 3400 Hz).
func type_key() -> void:
	play("type", randf_range(2600.0 / 3400.0, 4200.0 / 3400.0))


## The web's sfx.effect(id): a table effect's sound, or nothing for the visual ones.
func effect(id: String) -> void:
	play("effect_" + id)


## Plays a sound from a file the player picked or downloaded (soundboard clips). Returns the player.
func play_stream(stream: AudioStream, volume_db := 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "SFX"
	p.stream = stream
	p.volume_db = volume_db
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	return p


# ---------------------------------------------------------------- music


func _music_stream(style: String, track: String, mood := "full") -> AudioStream:
	var path := "res://audio/music/pause.ogg" if track == "pause" else "res://audio/music/%s/%s%s.ogg" % [style, track, "_tense" if mood == "tense" else ""]
	var s := _stream(path)
	if s is AudioStreamOggVorbis:
		s.loop = true
	return s


## music.ts pickStyle(): the setting, or with Shuffle a new style for each game (picked when the
## game's first round starts after the lobby; the pause menu keeps the game's style).
func _pick_style(track: String) -> String:
	var want: String = Prefs.get_value("musicStyle")
	if want != "shuffle":
		return want if want in STYLES else "chill"
	if _shuffled == "" or (track == "round" and _track == "intermission"):
		_shuffled = STYLES.filter(func(s): return s != _shuffled).pick_random()
	return _shuffled


## Background music: "pause", "intermission", "round", or "" for silence. Crossfades like the web:
## the new loop swells in (time constant 0.35 s) while the old one dies away (0.3 s).
## Safe to call every frame: it does nothing while the track and the style setting stay the same.
func set_music(track: String) -> void:
	var setting: String = Prefs.get_value("musicStyle")
	if track == _track and (track == "" or setting == _setting):
		return
	var style := _pick_style(track) if track != "" else _style
	var from := _music_a if _music_a.has_meta("current") else _music_b
	var to := _music_b if from == _music_a else _music_a
	from.remove_meta("current")
	if from.playing:
		_fade(from, 0.0, 0.3, true)
	_track = track
	_setting = setting
	_style = style
	if track == "":
		return
	var s := _music_stream(style, track)
	if s == null:
		return
	if track == "round":
		# the round loop and its tense version play in step; the mood picks which one is heard
		var tense := _music_stream(style, track, "tense")
		if tense != null:
			var sync := AudioStreamSynchronized.new()
			sync.stream_count = 2
			sync.set_sync_stream(0, s)
			sync.set_sync_stream(1, tense)
			sync.set_sync_stream_volume(0, 0.0 if _mood != "tense" else -80.0)
			sync.set_sync_stream_volume(1, 0.0 if _mood == "tense" else -80.0)
			s = sync
	to.set_meta("current", true)
	to.stream = s
	to.volume_db = -80
	to.play()
	_fade(to, 1.0, 0.35)


## Eases a music player's level towards `to` (linear) the way Web Audio's setTargetAtTime does.
func _fade(p: AudioStreamPlayer, to: float, time_constant: float, stop_after := false) -> void:
	if p.has_meta("tween"):
		(p.get_meta("tween") as Tween).kill()
	var from := db_to_linear(p.volume_db)
	var tw := create_tween()
	tw.tween_method(func(t: float):
		p.volume_db = linear_to_db(maxf(to + (from - to) * exp(-t / time_constant), 0.0001)),
		0.0, time_constant * 7.0, time_constant * 7.0)
	if stop_after:
		tw.tween_callback(p.stop)
	p.set_meta("tween", tw)


## "full" normally, "tense" while the judge decides. As in music.ts, only the round loop changes:
## it thins out (no kick or snare, a ticking rim, longer bass). The web switches at its next
## sixteenth; here the two recordings, playing in step, cross over in a quarter of a second.
func set_mood(mood: String) -> void:
	if mood == _mood:
		return
	_mood = mood
	var p := _music_a if _music_a.has_meta("current") else _music_b
	var sync := p.stream as AudioStreamSynchronized
	if sync == null or not p.has_meta("current"):
		return
	var tense := mood == "tense"
	if sync.has_meta("tween"):
		(sync.get_meta("tween") as Tween).kill()
	var start := db_to_linear(sync.get_sync_stream_volume(1))
	var tw := create_tween()
	tw.tween_method(func(k: float):
		sync.set_sync_stream_volume(0, linear_to_db(maxf(1.0 - k, 0.0001)))
		sync.set_sync_stream_volume(1, linear_to_db(maxf(k, 0.0001))),
		start, 1.0 if tense else 0.0, 0.25)
	sync.set_meta("tween", tw)


# ---------------------------------------------------------------- interface sounds on every button


func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		n.mouse_entered.connect(_hover.bind(n))
		n.pressed.connect(_click.bind(n))
	elif n is LineEdit or n is TextEdit:
		n.text_changed.connect(func(_t = null):
			var now := Time.get_ticks_msec()
			if now - _last_type >= 28:
				_last_type = now
				type_key())


func _hover(b: BaseButton) -> void:
	if b.disabled or str(b.get_meta("sfx", "")) == "none":
		return
	var now := Time.get_ticks_msec()
	if now - _last_hover < 45:
		return
	_last_hover = now
	play("hover")


func _click(b: BaseButton) -> void:
	var kind := str(b.get_meta("sfx", "click"))
	if kind != "none":
		play(kind)
