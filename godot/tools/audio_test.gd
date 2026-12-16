extends Node
## Checks the recordings in res://audio (made by tools/audio_export): every sound and loop loads, the loops loop, the round loops line up, and Sfx plays each one.
## With no sound card it records the mixer's output instead (AudioEffectRecord on Master) across a loop's wrap and a mood change, saving WAVs to $RTR_SHOTS.
## Run: RTR_SHOTS_DIR=/tmp/rtr-audio godot/tools/run_local.sh res://tools/audio_test.gd
## Exit code 0 when everything passed.

const LOOP_STYLES := ["chill", "pop", "edm"]

var out_dir := OS.get_environment("RTR_SHOTS")
var fails := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	await get_tree().process_frame
	# test settings in memory only: Prefs.set_value would save them for every later run
	_pref("volume", 1.0)
	_pref("musicVolume", 1.0)
	_pref("sfxVolume", 1.0)
	_pref("muted", false)
	_pref("uiSounds", true)
	_check_files()
	await _play_sfx()
	await _play_music()
	await _score()
	await _shuffle()
	await _capture()
	print("AUDIOTEST done, failures=", fails)
	get_tree().quit(1 if fails else 0)


func _pref(key: String, value: Variant) -> void:
	Prefs._cfg.set_value("prefs", key, value)
	Prefs.changed.emit(key)


func _fail(msg: String) -> void:
	fails += 1
	print("AUDIOTEST FAIL ", msg)


func _sfx_names() -> Array:
	var names: Array = Sfx.SFX.duplicate()
	for i in 11:
		names.append("slide_%d" % i)
	for id in Sfx.EFFECTS:
		names.append("effect_" + id)
	return names


func _music_paths() -> Array:
	var paths := ["res://audio/music/pause.ogg"]
	for style in LOOP_STYLES:
		for track in ["intermission", "round", "round_tense"]:
			paths.append("res://audio/music/%s/%s.ogg" % [style, track])
	return paths


## Every file exists, loads as an Ogg stream and has a length; loops are marked as loops.
func _check_files() -> void:
	var total := 0.0
	for name in _sfx_names():
		var path := "res://audio/sfx/%s.ogg" % name
		var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
		if not s is AudioStreamOggVorbis or s.get_length() <= 0.0:
			_fail("sfx " + name)
			continue
		total += s.get_length()
		print("AUDIOTEST sfx %-18s %.3f s" % [name, s.get_length()])
	for path in _music_paths():
		var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
		if not s is AudioStreamOggVorbis or s.get_length() < 20.0:
			_fail("music " + path)
			continue
		if not s.loop:
			_fail("music not marked as a loop in its .import: " + path)
		print("AUDIOTEST music %-40s %.3f s loop=%s" % [path, s.get_length(), s.loop])
	for style in LOOP_STYLES:
		var full: AudioStream = load("res://audio/music/%s/round.ogg" % style)
		var tense: AudioStream = load("res://audio/music/%s/round_tense.ogg" % style)
		if full and tense and absf(full.get_length() - tense.get_length()) > 0.001:
			_fail("%s round and round_tense differ in length" % style)
	print("AUDIOTEST sfx total %.1f s" % total)
	var len0 := -1.0
	for name in Sfx.LAYERS:
		var s: AudioStream = load(Sfx.SCORE_DIR + "layer_%s.ogg" % name)
		if not s is AudioStreamOggVorbis:
			_fail("score layer " + name)
			continue
		if len0 < 0.0:
			len0 = s.get_length()
		elif absf(s.get_length() - len0) > 0.0005:
			_fail("score layer %s is %.4f s, the others %.4f s" % [name, s.get_length(), len0])
	for name in ["pause", "results", "sudden_death"]:
		if not load(Sfx.SCORE_DIR + "loop_%s.ogg" % name) is AudioStreamOggVorbis:
			_fail("score loop " + name)
	for name in Sfx.STINGS:
		var s: AudioStream = load(Sfx.SCORE_DIR + "sting_%s.ogg" % name)
		if not s is AudioStreamOggVorbis or s.get_length() < 1.0:
			_fail("score sting " + name)
	print("AUDIOTEST score layers %.4f s each" % len0)


func _sfx_playing() -> bool:
	for p in Sfx._pool:
		if p.playing:
			return true
	return false


## Sfx.play() and the helpers start a player for every name.
func _play_sfx() -> void:
	for name in _sfx_names():
		Sfx.play(name)
		if not _sfx_playing():
			_fail("Sfx.play(%s) didn't start" % name)
		await _wait(0.06)
	for v in [0.0, 0.33, 0.5, 0.97, 1.0]:
		Sfx.slide(v)
		await _wait(0.05)
	Sfx.toggle(true)
	Sfx.type_key()
	for id in ["airhorn", "confetti"]:  # a visual effect has no sound and is silently skipped
		Sfx.effect(id)
		await _wait(0.05)
	await _wait(0.5)
	print("AUDIOTEST sfx played")


func _current() -> AudioStreamPlayer:
	return Sfx._music_a if Sfx._music_a.has_meta("current") else Sfx._music_b


func _music_peak() -> float:
	var bus := AudioServer.get_bus_index("Music")
	return maxf(AudioServer.get_bus_peak_volume_left_db(bus, 0), AudioServer.get_bus_peak_volume_right_db(bus, 0))


## Every style and track plays through Sfx.set_music, and the mood switches the round loop.
func _play_music() -> void:
	for style in LOOP_STYLES:
		_pref("musicStyle", style)
		for track in Sfx.TRACKS:
			Sfx.set_music(track)
			await _wait(1.0)
			var p := _current()
			var peak := -200.0
			for i in 10:
				peak = maxf(peak, _music_peak())
				await _wait(0.05)
			print("AUDIOTEST music %s/%s playing=%s at %.2f s, Music bus peak %.1f dB" % [style, track, p.playing, p.get_playback_position(), peak])
			if not p.playing or Sfx._style != style or Sfx._track != track:
				_fail("set_music %s/%s" % [style, track])
			if track == "round":
				var sync := p.stream as AudioStreamSynchronized
				if sync == null:
					_fail("%s round has no tense layer" % style)
					continue
				Sfx.set_mood("tense")
				await _wait(0.6)
				print("AUDIOTEST mood tense: full %.1f dB, tense %.1f dB" % [sync.get_sync_stream_volume(0), sync.get_sync_stream_volume(1)])
				if sync.get_sync_stream_volume(1) < -1.0 or sync.get_sync_stream_volume(0) > -60.0:
					_fail("%s round didn't turn tense" % style)
				Sfx.set_mood("full")
				await _wait(0.6)
				if sync.get_sync_stream_volume(0) < -1.0 or sync.get_sync_stream_volume(1) > -60.0:
					_fail("%s round didn't turn back to full" % style)
	Sfx.set_music("")
	await _wait(2.5)
	if Sfx._music_a.playing or Sfx._music_b.playing:
		_fail("set_music('') left music playing")


func _levels(want: Dictionary, what: String) -> void:
	for name in Sfx.LAYERS:
		var goal: float = want.get(name, 0.0)
		if absf(Sfx.layer_level(name) - goal) > 0.06:
			_fail("%s: %s is at %.2f, wanted %.2f" % [what, name, Sfx.layer_level(name), goal])
	var got := []
	for name in Sfx.LAYERS:
		if Sfx.layer_level(name) > 0.02:
			got.append("%s %.2f" % [name, Sfx.layer_level(name)])
	print("AUDIOTEST score %-22s %s" % [what, ", ".join(got)])


func _cue(cue: Dictionary, secs: float, want: Dictionary, what: String) -> void:
	Sfx.set_cue(cue)
	await _wait(secs)
	_levels(want, what)


## The score style: the stems start together and every cue fades the right ones; stings and loops play.
func _score() -> void:
	_pref("musicStyle", "score")
	Sfx.set_cue({"scene": "off"})
	await _wait(1.5)
	if Sfx._layers != null and Sfx._layers.playing:
		_fail("layers still playing after scene off")
	Sfx.set_cue({"scene": "lobby"})
	await _wait(1.5)
	var sync := Sfx._sync
	if Sfx._layers == null or not Sfx._layers.playing or sync == null or sync.stream_count != Sfx.LAYERS.size():
		_fail("the stems didn't start together on one player")
		return
	var len0 := -1.0
	for i in sync.stream_count:
		var s := sync.get_sync_stream(i)
		if s == null or not (s as AudioStreamOggVorbis).loop:
			_fail("stem %d missing or not looping" % i)
		elif len0 < 0.0:
			len0 = s.get_length()
		elif absf(s.get_length() - len0) > 0.0005:
			_fail("stem %d length differs" % i)
	if Sfx._layers.get_playback_position() > 3.0:
		_fail("layers started late (%.2f s)" % Sfx._layers.get_playback_position())
	var calm := {"pad": 1.0, "keys": 1.0, "bass": 0.5, "drums_soft": 1.0}
	_levels(calm, "lobby")
	var peak := -200.0
	for i in 10:
		peak = maxf(peak, _music_peak())
		await _wait(0.05)
	print("AUDIOTEST score lobby Music bus peak %.1f dB" % peak)
	if peak < -60.0:
		_fail("the score is silent on the Music bus")
	await _cue({"scene": "build", "piles": 0.0}, 1.5, {"pad": 1.0, "keys": 1.0, "bass": 1.0, "drums_full": 1.0}, "build, no piles")
	await _cue({"scene": "build", "piles": 1.0}, 1.5, {"pad": 1.0, "keys": 1.0, "bass": 1.0, "drums_full": 1.0, "percussion": 0.71, "lead": 0.71}, "build, piles landed")
	await _cue({"scene": "build", "piles": 0.25, "urgent": true}, 1.0, {"pad": 1.0, "keys": 1.0, "bass": 1.0, "drums_full": 1.0, "percussion": 0.71, "lead": 0.71}, "build, timer under 10 s")
	await _cue({"scene": "judging"}, 1.8, {"pad": 0.5, "keys": 0.35, "bass": 1.0, "tension": 1.0}, "judging")
	await _cue({"scene": "judging", "match_point": true}, 1.5, {"pad": 0.5, "keys": 0.35, "bass": 1.0, "tension": 1.0, "drums_full": 0.5}, "judging, match point")
	await _cue({"scene": "vote"}, 2.0, {"pad": 0.5, "bass": 0.71, "tension": 0.71, "drumroll": 1.0}, "vote suspense")
	await _cue({"scene": "build", "hot_potato": true}, 1.8, {"pad": 1.0, "keys": 1.0, "bass": 1.0, "drums_full": 1.0, "tick": 1.0}, "hot potato")
	await _cue({"scene": "build", "hot_potato": true, "blackout": true}, 1.8, {"blackout": 1.0, "tick": 1.0}, "blackout")
	await _cue({"scene": "reveal"}, 2.0, {"pad": 1.0, "keys": 1.0, "bass": 1.0, "lead": 1.0, "drums_soft": 1.0, "percussion": 0.5}, "reveal")
	Sfx.set_cue({"scene": "build", "sudden_death": true})
	await _wait(1.5)
	_levels({}, "sudden death")
	if Sfx._loop_key != "sudden_death" or not _current().playing or not Sfx._layers.playing:
		_fail("sudden death loop (key %s, layers playing %s)" % [Sfx._loop_key, Sfx._layers.playing])
	Sfx.set_cue({"scene": "pause"})
	await _wait(1.0)
	if Sfx._loop_key != "pause" or not _current().playing:
		_fail("pause loop didn't play")
	Sfx.set_cue({"scene": "build"})
	await _wait(1.5)
	if Sfx._loop_key != "" or Sfx.layer_level("drums_full") < 0.9:
		_fail("layers didn't come back after the pause")
	for name in Sfx.STINGS:
		var before := Sfx.get_child_count()
		Sfx.sting(name)
		if Sfx.get_child_count() != before + 1:
			_fail("sting " + name + " didn't start")
		await _wait(0.3)
	await _wait(1.0)
	var duck := Sfx._layers.volume_db
	print("AUDIOTEST score ducked %.1f dB under the win sting" % duck)
	Sfx.set_cue({"scene": "results"})
	if Sfx._loop_key != "":
		_fail("results loop started before the game-win sting was done")
	await _wait(6.0)
	if Sfx._loop_key != "results" or not _current().playing:
		_fail("results loop didn't follow the game-win sting")
	await _wait(1.0)
	if Sfx._layers.playing:
		_fail("layers still playing on the results screen")
	# another style takes over, and back
	_pref("musicStyle", "chill")
	Sfx.set_cue({"scene": "build"})
	await _wait(1.0)
	if Sfx._style != "chill" or Sfx._layers.playing or not _current().playing:
		_fail("switching to chill left the score playing")
	_pref("musicStyle", "score")
	await _wait(1.5)
	if Sfx._style != "score" or not Sfx._layers.playing:
		_fail("switching back to score didn't restart the stems")
	Sfx.set_cue({"scene": "off"})
	await _wait(2.5)
	if Sfx._layers.playing or _current().playing:
		_fail("scene off left music playing")
	print("AUDIOTEST score done")


## Shuffle: a new style for each game, kept through the pause menu.
func _shuffle() -> void:
	_pref("musicStyle", "shuffle")
	var seen := []
	for game in 4:
		var styles := []
		for track in ["intermission", "round", "pause", "round", "intermission"]:
			Sfx.set_music(track)
			styles.append(Sfx._style)
		print("AUDIOTEST shuffle game %d: %s" % [game, styles])
		# the lobby keeps the last game's style; the round picks a new one and keeps it
		if not (styles[1] == styles[2] and styles[2] == styles[3] and styles[3] == styles[4]):
			_fail("shuffle changed style within a game")
		if game > 0 and styles[1] == seen[-1]:
			_fail("shuffle picked the same style twice in a row")
		seen.append(styles[1])
	Sfx.set_music("")
	_pref("musicStyle", "chill")
	await _wait(2.5)


## Records the mixer's output: the chill round loop across its wrap (with a mood change on the
## way back), and a few sound effects, for checking offline.
func _capture() -> void:
	var master := AudioServer.get_bus_index("Master")
	var rec := AudioEffectRecord.new()
	AudioServer.add_bus_effect(master, rec)
	Sfx.set_music("round")
	await _wait(3.0)  # past the fade-in
	var p := _current()
	var length: float = (load("res://audio/music/chill/round.ogg") as AudioStream).get_length()
	p.seek(length - 1.5)
	rec.set_recording_active(true)
	await _wait(3.0)
	Sfx.set_mood("tense")
	await _wait(2.0)
	Sfx.set_mood("full")
	await _wait(1.0)
	rec.set_recording_active(false)
	var wav := rec.get_recording()
	if wav == null or wav.get_length() < 5.0:
		_fail("nothing recorded from the mixer")
	else:
		wav.save_to_wav(out_dir.path_join("godot_round_wrap.wav"))
		print("AUDIOTEST recorded %.2f s, wrap at about 1.5 s, tense from about 3 s" % wav.get_length())
	Sfx.set_music("")
	await _wait(2.5)
	rec.set_recording_active(true)
	for name in ["click", "confirm", "win", "effect_rimshot"]:
		Sfx.play(name)
		await _wait(1.0)
	rec.set_recording_active(false)
	wav = rec.get_recording()
	if wav:
		wav.save_to_wav(out_dir.path_join("godot_sfx.wav"))


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
