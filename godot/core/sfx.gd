extends Node
## Sound effects and music, played from recordings in res://audio/:
##   sfx/<name>.ogg                one per sound in SFX, plus slide_0..slide_10 and effect_<id>
##   music/<style>/<track>.ogg     seamless loops: style chill|pop|edm, track intermission|round
##   music/<style>/round_tense.ogg the round loop while the judge decides
##   music/pause.ogg               the pause loop for chill, pop and edm
##   music/score/layer_*.ogg       the "score" style: eleven stems of one length that play in step; set_cue fades them
##   music/score/loop_*.ogg        score loops for pause, results and sudden death
##   music/score/sting_*.ogg       one-shots, played by sting() in every style
## A missing file is silent, so screens can call any sound before it exists.
## The buses only apply settings: Master = volume (0 when muted), SFX = sfxVolume, Music = musicVolume.
## Every button also gets hover and click sounds; opt out with btn.set_meta("sfx", "none"), or pick the click sound with
## set_meta("sfx", "confirm"|"back"|"tab").

## Interface sounds, gated by the "uiSounds" setting.
const UI_SOUNDS := ["hover", "click", "confirm", "back", "toggle_on", "toggle_off", "tab", "slide", "type", "open", "close", "notify", "denied"]
## Table sounds, which always play.
const GAME_SOUNDS := ["select", "card", "deal", "play", "yourTurn", "win", "point", "lose", "tick"]
const SFX := UI_SOUNDS + GAME_SOUNDS
## The table effects that make a sound; the visual ones are silent.
const EFFECTS := ["airhorn", "drumroll", "rimshot", "trombone", "applause", "crickets"]
const TRACKS := ["pause", "intermission", "round"]
const STYLES := ["score", "chill", "pop", "edm"]
const SCORE_DIR := "res://audio/music/score/"
const LAYERS := ["pad", "keys", "bass", "lead", "drums_soft", "drums_full", "percussion", "tension", "tick", "drumroll", "blackout"]
const STINGS := ["event", "triumph_round", "triumph_game", "steal", "bankrupt", "match_point"]
const LAYER_TRIM_DB := -6.0
## The stems each scene plays, in dB. Anything not listed is off.
const _CALM := {"pad": 0.0, "keys": 0.0, "bass": -6.0, "drums_soft": 0.0}
const SCENES := {
	"lobby": _CALM,
	"calm": _CALM,
	"build": {"pad": 0.0, "keys": 0.0, "bass": 0.0, "drums_full": 0.0},
	"judging": {"pad": -6.0, "keys": -9.0, "bass": 0.0, "tension": 0.0},
	"vote": {"pad": -6.0, "bass": -3.0, "tension": -3.0, "drumroll": 0.0},
	"reveal": {"pad": 0.0, "keys": 0.0, "bass": 0.0, "lead": 0.0, "drums_soft": 0.0, "percussion": -6.0},
}
## Seconds to fade a stem in and out; 0.8 for the rest.
const LAYER_FADE := {"drumroll": [1.2, 0.15], "tick": [0.15, 0.15], "blackout": [0.5, 1.0], "lead": [0.4, 0.8],
		"percussion": [0.4, 0.8], "tension": [0.6, 0.8]}

var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _track := ""
var _setting := ""  # the musicStyle setting the current track started under
var _style := ""
var _shuffled := ""  # the style Shuffle picked for this game
var _mood := "full"
var _cue := {"scene": "off"}
var _loop_key := ""  # what the crossfading players hold: "" nothing, "legacy", or a score loop
var _layers: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _amp := {}  # each stem's current level, 0..1
var _goal := {}  # each stem's target in dB
var _keep_layers := false
var _duck := 1.0
var _duck_tween: Tween
var _hold_until := 0  # results loop waits for the game-win sting until this tick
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
			_shuffled = ""
			_track = ""
			_apply_cue())
	get_tree().node_added.connect(_on_node_added)


var _closing := false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_silence()


func _exit_tree() -> void:
	_silence()


## On the way out: every player stopped and let go of its stream, so nothing is still being mixed while the engine shuts
## down (the score's synchronized stems especially), and screens closing behind it can't start anything new.
func _silence() -> void:
	if _closing:
		return
	_closing = true
	set_process(false)
	if _duck_tween:
		_duck_tween.kill()
	for c in get_children():
		if c is AudioStreamPlayer:
			(c as AudioStreamPlayer).stop()
			(c as AudioStreamPlayer).stream = null
	_sync = null
	_streams.clear()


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


## Plays a sound effect by name (see SFX). pitch shifts it (and shortens it), volume_db trims it.
func play(name: String, pitch := 1.0, volume_db := 0.0) -> void:
	if _closing:
		return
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


## A slider blip from 420 Hz (v = 0) to 1180 Hz (v = 1): plays the nearest of the eleven recordings, pitched the rest of the way.
func slide(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	var i := roundi(v * 10.0)
	play("slide_%d" % i, (420.0 + v * 760.0) / (420.0 + i * 76.0))


## The sound of a switch turning on or off.
func toggle(on: bool) -> void:
	play("toggle_on" if on else "toggle_off")


## A key tick at a random pitch (the recording is at 3400 Hz).
func type_key() -> void:
	play("type", randf_range(2600.0 / 3400.0, 4200.0 / 3400.0))


## A table effect's sound, or nothing for the visual ones.
func effect(id: String) -> void:
	play("effect_" + id)


func _music_stream(style: String, track: String, mood := "full") -> AudioStream:
	var path := "res://audio/music/pause.ogg" if track == "pause" else "res://audio/music/%s/%s%s.ogg" % [style, track, "_tense" if mood == "tense" else ""]
	return _looped(path)


func _looped(path: String) -> AudioStream:
	var s := _stream(path)
	if s is AudioStreamOggVorbis:
		s.loop = true
	return s


## The setting, or with Shuffle a new style for each game (picked when the first round starts after the lobby).
func _pick_style(track: String) -> String:
	var want: String = Prefs.get_value("musicStyle")
	if want != "shuffle":
		return want if want in STYLES else "score"
	if _shuffled == "" or (track == "round" and _track == "intermission"):
		_shuffled = STYLES.filter(func(s): return s != _shuffled).pick_random()
	return _shuffled


## Background music: "pause", "intermission", "round", or "" for silence. Kept for old callers; see set_cue.
func set_music(track: String) -> void:
	var scene := {"pause": "pause", "intermission": "lobby", "round": "build", "": "off"}.get(track, "off") as String
	if scene == "build" and _mood == "tense":
		scene = "judging"
	set_cue({"scene": scene})


## "full" normally, "tense" while the judge decides. Kept for old callers; see set_cue.
func set_mood(mood: String) -> void:
	_mood = mood
	var scene := str(_cue.get("scene"))
	if scene == "build" and mood == "tense":
		set_cue({"scene": "judging"})
	elif scene == "judging" and mood == "full":
		set_cue({"scene": "build"})


## What the music should be doing now. Safe to call every frame; only changes are acted on.
##   scene: off | lobby | calm | build | judging | vote | reveal | results | pause
##   piles: 0..1, how many cards have landed (build)      urgent: the round timer is under 10 s (build)
##   hot_potato, blackout, match_point, sudden_death: Chaos states
## chill, pop and edm have no layers: they play intermission, round (tense while judging or voting) or pause.
func set_cue(cue: Dictionary) -> void:
	if cue == _cue or _closing:
		return
	_cue = cue.duplicate()
	_apply_cue()


func _legacy_track(scene: String) -> String:
	match scene:
		"off":
			return ""
		"pause":
			return "pause"
		"lobby", "results":
			return "intermission"
	return "round"


func _apply_cue() -> void:
	var scene := str(_cue.get("scene", "off"))
	var track := _legacy_track(scene)
	var setting: String = Prefs.get_value("musicStyle")
	_mood = "tense" if scene in ["judging", "vote"] else "full"
	var fresh := track != _track or setting != _setting
	if fresh:
		if track != "":
			_style = _pick_style(track)
		_track = track
		_setting = setting
	if _style == "score" and track != "":
		_score(scene)
		return
	_keep_layers = false
	_goal = {}
	if fresh:
		_legacy_start(track)
	else:
		_legacy_mood()


func _legacy_start(track: String) -> void:
	if track == "":
		_swap_loop(null, "")
		return
	var s := _music_stream(_style, track)
	if s == null:
		_swap_loop(null, "")
		return
	if track == "round":
		# the round loop and its tense version play in step; the mood picks which one is heard
		var tense := _music_stream(_style, track, "tense")
		if tense != null:
			var sync := AudioStreamSynchronized.new()
			sync.stream_count = 2
			sync.set_sync_stream(0, s)
			sync.set_sync_stream(1, tense)
			sync.set_sync_stream_volume(0, 0.0 if _mood != "tense" else -80.0)
			sync.set_sync_stream_volume(1, 0.0 if _mood == "tense" else -80.0)
			s = sync
	_swap_loop(s, "legacy")


## Crossfades the music players to `s` (nothing fades to silence).
func _swap_loop(s: AudioStream, key: String) -> void:
	var from := _music_a if _music_a.has_meta("current") else _music_b
	var to := _music_b if from == _music_a else _music_a
	from.remove_meta("current")
	if from.playing:
		_fade(from, 0.0, 0.3, true)
	_loop_key = key
	if s == null:
		return
	to.set_meta("current", true)
	to.stream = s
	to.volume_db = -80
	to.play()
	_fade(to, 1.0, 0.35)


## Eases a music player's level towards `to` (linear).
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


## The old styles' round loop thins out while the judge decides: the two recordings cross over in a quarter of a second.
func _legacy_mood() -> void:
	var p := _music_a if _music_a.has_meta("current") else _music_b
	var sync := p.stream as AudioStreamSynchronized
	if sync == null or not p.has_meta("current") or sync.stream_count != 2:
		return
	var tense := _mood == "tense"
	if sync.has_meta("tween"):
		(sync.get_meta("tween") as Tween).kill()
	var start := db_to_linear(sync.get_sync_stream_volume(1))
	var tw := create_tween()
	tw.tween_method(func(k: float):
		sync.set_sync_stream_volume(0, linear_to_db(maxf(1.0 - k, 0.0001)))
		sync.set_sync_stream_volume(1, linear_to_db(maxf(k, 0.0001))),
		start, 1.0 if tense else 0.0, 0.25)
	sync.set_meta("tween", tw)


## The score style: stems for the game scenes, own loops for pause, results and sudden death.
func _score(scene: String) -> void:
	var want := ""
	if scene == "pause" or scene == "results":
		want = scene
	elif _cue.get("sudden_death", false) and SCENES.has(scene):
		want = "sudden_death"
	if want == "results" and Time.get_ticks_msec() < _hold_until:
		want = ""  # the game-win sting plays first
	if want != _loop_key:
		_swap_loop(_looped(SCORE_DIR + "loop_%s.ogg" % want) if want != "" else null, want)
	_goal = _layer_goals(scene) if want == "" else {}
	_keep_layers = SCENES.has(scene) or scene == "pause"
	if SCENES.has(scene) and (_layers == null or not _layers.playing):
		_start_layers()


func _layer_goals(scene: String) -> Dictionary:
	if _cue.get("blackout", false):
		var b := {"blackout": 0.0}
		if _cue.get("hot_potato", false):
			b["tick"] = 0.0
		return b
	var g: Dictionary = (SCENES.get(scene, {}) as Dictionary).duplicate()
	var piles := float(_cue.get("piles", 0.0))
	var urgent: bool = _cue.get("urgent", false)
	if scene == "build":
		if piles >= 0.5 or urgent:
			g["percussion"] = -3.0
		if piles >= 0.8 or urgent:
			g["lead"] = -3.0
	if _cue.get("match_point", false) and not g.has("drums_full"):
		g["drums_full"] = -6.0
	if _cue.get("hot_potato", false):
		g["tick"] = 0.0
	return g


func _start_layers() -> void:
	if _layers == null:
		_layers = AudioStreamPlayer.new()
		_layers.bus = "Music"
		add_child(_layers)
		_sync = AudioStreamSynchronized.new()
		_sync.stream_count = LAYERS.size()
		for i in LAYERS.size():
			_amp[LAYERS[i]] = 0.0
			var s := _looped(SCORE_DIR + "layer_%s.ogg" % LAYERS[i])
			if s != null:
				_sync.set_sync_stream(i, s)
			_sync.set_sync_stream_volume(i, -80.0)
		_layers.stream = _sync
	for i in LAYERS.size():
		_amp[LAYERS[i]] = 0.0
		_sync.set_sync_stream_volume(i, -80.0)
	_layers.volume_db = LAYER_TRIM_DB
	_layers.play()


## A stem's level, 0..1 (what the fades have reached, not the target).
func layer_level(layer: String) -> float:
	return float(_amp.get(layer, 0.0))


func _process(delta: float) -> void:
	if _hold_until > 0 and Time.get_ticks_msec() >= _hold_until:
		_hold_until = 0
		_apply_cue()
	if _layers == null or not _layers.playing:
		return
	var silent := true
	for i in LAYERS.size():
		var name: String = LAYERS[i]
		var goal := db_to_linear(float(_goal[name])) if _goal.has(name) else 0.0
		var a: float = _amp[name]
		if a != goal:
			a = move_toward(a, goal, delta / _fade_time(name, goal > a))
			_amp[name] = a
			_sync.set_sync_stream_volume(i, linear_to_db(a) if a > 0.0005 else -80.0)
		silent = silent and a == 0.0
	_layers.volume_db = LAYER_TRIM_DB + linear_to_db(_duck)
	if silent and not _keep_layers:
		_layers.stop()


func _fade_time(layer: String, rising: bool) -> float:
	if rising and _cue.get("urgent", false) and layer in ["lead", "percussion"]:
		return 0.25
	var t: Array = LAYER_FADE.get(layer, [0.8, 0.8])
	return float(t[0] if rising else t[1])


## A one-shot from the score (see STINGS), in every style. The win stings duck the layers while they play.
func sting(name: String) -> void:
	if _closing:
		return
	var s := _stream(SCORE_DIR + "sting_%s.ogg" % name)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	p.stream = s
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	if name.begins_with("triumph"):
		if _duck_tween:
			_duck_tween.kill()
		_duck_tween = create_tween()
		_duck_tween.tween_property(self, "_duck", 0.5, 0.15)
		_duck_tween.tween_interval(maxf(s.get_length() * 0.6, 1.0))
		_duck_tween.tween_property(self, "_duck", 1.0, 0.8)
	if name == "triumph_game":
		_hold_until = Time.get_ticks_msec() + 5500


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
