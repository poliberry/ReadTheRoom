extends Node
## Checks the recordings of the web's sounds (res://audio, made by tools/audio_export): every
## sound and loop loads, the loops loop, the full and tense round loops line up, and Sfx plays
## each one. With no sound card it can't listen, so it records what the mixer outputs instead
## (AudioEffectRecord on the Master bus) across a loop's wrap and a mood change, and saves the WAVs
## to $RTR_SHOTS for a look with ffprobe or numpy.
## Run: RTR_SHOTS_DIR=/tmp/rtr-audio godot/tools/run_local.sh res://tools/audio_test.gd
## Exit code 0 when everything passed.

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
	for style in Sfx.STYLES:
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
	for style in Sfx.STYLES:
		var full: AudioStream = load("res://audio/music/%s/round.ogg" % style)
		var tense: AudioStream = load("res://audio/music/%s/round_tense.ogg" % style)
		if full and tense and absf(full.get_length() - tense.get_length()) > 0.001:
			_fail("%s round and round_tense differ in length" % style)
	print("AUDIOTEST sfx total %.1f s" % total)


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
	for style in Sfx.STYLES:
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


## Shuffle, as in music.ts: a new style for each game, kept through the pause menu.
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
