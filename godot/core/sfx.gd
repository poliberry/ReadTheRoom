extends Node
## Sound effects and music. The web version synthesizes its sounds in code (src/ui/sound.ts,
## src/ui/music.ts); here they are recordings of those same sounds, in res://audio/:
##   res://audio/sfx/<name>.ogg        one file per sound (see SFX)
##   res://audio/music/<style>/<track>.ogg   looping music, style chill|pop|edm, track pause|intermission|round
## A missing file is simply silent, so screens can call any sound before it exists.
##
## Every button also gets the web's interface sounds (hover + click) automatically. Opt a button
## out with btn.set_meta("sfx", "none"), or pick its click sound with set_meta("sfx", "confirm"|"back"|"tab").

## Interface sounds, gated by the "uiSounds" setting. Game sounds always play.
const UI_SOUNDS := ["hover", "click", "confirm", "back", "toggle_on", "toggle_off", "tab", "slide", "type", "open", "close", "tick"]
const SFX := UI_SOUNDS + ["notify", "denied", "select", "card", "deal", "play", "yourTurn", "win", "point", "lose"]
const TRACKS := ["pause", "intermission", "round"]
const STYLES := ["chill", "pop", "edm"]

var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _track := ""
var _style := ""
var _mood := "full"
var _last_hover := 0


func _ready() -> void:
	for bus in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	# "tense" mood while judging: the music ducks behind a low-pass
	var music_bus := AudioServer.get_bus_index("Music")
	if AudioServer.get_bus_effect_count(music_bus) == 0:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 20000
		AudioServer.add_bus_effect(music_bus, lp)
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
		elif key == "musicStyle" and _track != "":
			var t := _track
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


## Plays a sound effect by name (see SFX). pitch shifts it, e.g. for the slider's rising tick.
func play(name: String, pitch := 1.0, volume_db := 0.0) -> void:
	if name in UI_SOUNDS and not Prefs.get_value("uiSounds"):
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


## Background music: "pause", "intermission", "round", or "" for silence. Crossfades.
func set_music(track: String) -> void:
	var style: String = Prefs.get_value("musicStyle")
	if style == "shuffle":
		style = _style if _style != "" and track == _track else STYLES.pick_random()
	if track == _track and style == _style:
		return
	_track = track
	_style = style
	var from := _music_a if _music_a.playing else _music_b
	var to := _music_b if from == _music_a else _music_a
	var tw := create_tween().set_parallel()
	if from.playing:
		tw.tween_property(from, "volume_db", -80.0, 1.2)
		tw.chain().tween_callback(from.stop)
	if track == "":
		return
	var s := _stream("res://audio/music/%s/%s.ogg" % [style, track])
	if s == null:
		return
	to.stream = s
	to.volume_db = -40
	to.play()
	create_tween().tween_property(to, "volume_db", 0.0, 1.2)


## "full" normally, "tense" while the judge decides (the music drops behind a low-pass).
func set_mood(mood: String) -> void:
	if mood == _mood:
		return
	_mood = mood
	var lp: AudioEffectLowPassFilter = AudioServer.get_bus_effect(AudioServer.get_bus_index("Music"), 0)
	create_tween().tween_property(lp, "cutoff_hz", 900.0 if mood == "tense" else 20000.0, 0.8)


# ---------------------------------------------------------------- interface sounds on every button


func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		n.mouse_entered.connect(_hover.bind(n))
		n.pressed.connect(_click.bind(n))
	elif n is LineEdit or n is TextEdit:
		n.text_changed.connect(func(_t = null): play("type", randf_range(0.95, 1.05)))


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
