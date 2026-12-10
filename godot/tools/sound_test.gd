extends Node
## Drives the sound packs page, the soundboard and room music, saving a screenshot of each state:
## the page (browse, mine, new pack, a pack with uploads, a preview playing, delete confirm, a
## YouTube pack), then a private room with bots: the lobby's Room music row and pack picker, a
## YouTube pick, a music pack playing over the faded built-in music, and in the game the
## soundboard (search, results, packs, a pack, playing a clip to the table for Card Points).
## lobby.gd and game.gd don't mount these yet, so this mounts them where they go.
## With no sound card it checks the players and the buses' peak meters (the mixer still runs).
## Cleans up the packs it made. Run:
##   RTR_SHOTS_DIR=/tmp/snd tools/run_local.sh res://tools/sound_test.gd "" 600
## RTR_SOUND_FILES: a folder with "Test Beep.mp3", "Test Track.mp3", "Test Wav.wav", "Test Ogg.ogg".

var shots := OS.get_environment("RTR_SHOTS")
var files := OS.get_environment("RTR_SOUND_FILES")
var fails := 0
var made: Array = []  ## pack ids to delete at the end


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	if not Auth.signed_in():
		print("SOUNDTEST not signed in")
		get_tree().quit(1)
		return
	for kv in [["volume", 1.0], ["musicVolume", 1.0], ["sfxVolume", 1.0], ["muted", false], ["roomMusic", true], ["reduceMotion", true]]:
		Prefs._cfg.set_value("prefs", kv[0], kv[1])
		Prefs.changed.emit(kv[0])
	await _page()
	await _room()
	await _cleanup()
	print("SOUNDTEST done, failures=", fails)
	get_tree().quit(1 if fails else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("SOUNDTEST ok   ", what)
	else:
		fails += 1
		print("SOUNDTEST FAIL ", what)


# ---------------------------------------------------------------- the page


func _page() -> void:
	Nav.go("soundpacks")
	await _wait(2.0)
	await shot("01-browse")
	var page := _screen()
	page._tabs.select("mine", true)
	await _wait(1.5)
	await shot("02a-mine-empty")

	# New sound pack: music first, then soundboard
	page._new_pack()
	await _wait(0.8)
	await shot("03-new")
	var m: Control = Nav.modals()[-1]
	var kinds: Seg = _find(m, func(n): return n is Seg)
	kinds.select("board", true)
	await _wait(0.3)
	await shot("03b-new-board")
	m._name.text = "Office classics"
	m._name.text_changed.emit(m._name.text)
	m._desc.text = "Clips for the office."
	m._create()
	await _until(func(): return Nav.modals().size() > 0 and Nav.modals()[-1] is SoundPackModal and not Nav.modals()[-1].pack.is_empty(), 10)
	var pm: SoundPackModal = Nav.modals()[-1]
	made.append(str(pm.pack.id))
	await _wait(0.6)
	await shot("04a-pack-empty")

	# uploads: an MP3 goes up as it is; the WAV and Ogg are converted (ffmpeg) first
	var paths := ["Test Beep.mp3", "Test Wav.wav", "Test Ogg.ogg"].map(func(f): return files.path_join(f))
	pm.add_files(paths)
	await _wait(0.15)
	await shot("04b-uploading")
	await _until(func(): return pm.pack.get("files", []).size() == 3 and pm._uploads.is_empty(), 40)
	_check(pm.pack.get("files", []).size() == 3, "three clips uploaded (mp3, wav->mp3, ogg->mp3): %s" % [pm.pack.get("files", []).map(func(f): return [f.name, f.url.get_extension(), f.duration])])
	await _wait(0.5)
	await shot("04-pack")

	# a clip that's too long for the soundboard is refused before it goes up
	pm.add_files([files.path_join("Test Long.mp3")])
	await _until(func(): return pm._uploads.size() == 1 and pm._uploads[0].get("error"), 20)
	_check(pm._uploads.size() == 1 and str(pm._uploads[0].get("error", "")).contains("10 seconds"), "12 s file refused as a clip: %s" % [pm._uploads])
	await _wait(0.3)
	await shot("04c-upload-error")
	pm._uploads.clear()
	pm._fill_files()

	# listen
	var first: Dictionary = pm.pack.files[0]
	var key := "f:%d" % int(first.id)
	var listen: Button = pm._listen[key][0]
	listen.pressed.emit()
	await _until(func(): return SoundPacks.preview_player() != null, 10)
	await _wait(0.5)
	var p := SoundPacks.preview_player()
	_check(p != null and p.playing and p.get_playback_position() > 0.1 and p.bus == "SFX", "preview plays on SFX (pos %.2f)" % (p.get_playback_position() if p else -1.0))
	_check(_peak("SFX") > -40.0, "SFX bus has signal while previewing (peak %.1f dB)" % _peak("SFX"))
	await shot("05-playing")
	_check(pm._listen[key][0].icon == UI.icon("pause"), "listen button shows pause")
	await _until(func(): return SoundPacks.previewing() == null, 5)
	_check(SoundPacks.previewing() == null and pm._listen[key][0].icon == UI.icon("play"), "preview ends by itself, button back to play")

	# delete: confirm, keep
	_press(pm, "Delete pack")
	await _wait(0.4)
	await shot("05b-confirm")
	_press(pm, "Keep")
	await _wait(0.2)
	pm.close()
	await _wait(0.5)

	# a music pack, made and filled through the same calls
	var r := await SoundPacks.create({"kind": "music", "name": "Road trip bangers", "description": "Songs for the car.", "isPublic": false})
	_check(r.ok, "music pack created")
	made.append(str(r.data.id))
	var up := await SoundPacks.upload(r.data, files.path_join("Test Track.mp3"), func(_p, _s): pass)
	_check(up.ok, "music track uploaded: %s" % up.error)
	page._load()
	await _wait(1.5)
	await shot("02-mine")
	var music_modal: SoundPackModal = page._open(str(r.data.id))
	await _wait(1.2)
	await shot("04d-music-pack")
	# leaving the page stops a preview
	var mk := "f:%d" % int(music_modal.pack.files[0].id)
	music_modal._listen[mk][0].pressed.emit()
	await _until(func(): return SoundPacks.preview_player() != null, 10)
	var mp := SoundPacks.preview_player()
	await _wait(0.4)
	_check(mp != null and mp.bus == "Music" and mp.playing, "music preview plays on Music bus")
	music_modal.close()
	await _wait(0.4)
	_check(SoundPacks.previewing() == null, "closing the pack stops its preview")

	page._tabs.select("browse", true)
	await _wait(1.2)
	var yt := await SoundPacks.list("public", "music")
	var official: Array = yt.data.filter(func(x): return x.get("youtube") is Dictionary) if yt.ok else []
	if not official.is_empty():
		page._open(str(official[0].id))
		await _wait(1.2)
		await shot("04e-youtube-pack")
		Nav.modals()[-1].close()
		await _wait(0.4)
	Nav.back()
	await _wait(0.5)


# ---------------------------------------------------------------- the room


func _room() -> void:
	await Api.post("/me/card-points", {"delta": 10})
	await Auth.refresh_me()
	var err: String = await Room.create(false, {"smartBots": false, "pointsToWin": 3})
	if err:
		_check(false, "room created: " + err)
		return
	for i in 3:
		await Room.add_bot()
	await _until(func(): return _screen() != null and _screen().get("_rules") != null, 10)
	await _wait(1.0)
	var lobby := _screen()
	# where lobby.gd will mount it (see the report)
	var line := ColorRect.new()
	line.color = Color(UI.INK, 0.1)
	line.custom_minimum_size.y = 2
	lobby._rules.add_child(UI.margin(line, 0, 2, 0, 2))
	var setting := RoomMusicSetting.new()
	lobby._rules.add_child(setting)
	Sfx.set_music("intermission")
	await _wait(1.2)
	var sc: ScrollContainer = lobby._rules.get_parent().get_parent().get_parent()
	sc.ensure_control_visible(setting)
	await _wait(0.5)
	sc.scroll_vertical = maxi(0, sc.scroll_vertical + 60)
	await _wait(0.3)
	await shot("06-lobby-music")
	var built_in := _peak("Music")
	_check(built_in > -50.0, "built-in music plays in the lobby (Music peak %.1f dB)" % built_in)

	_press(setting, "Packs")
	await _until(func(): return setting._packs != null, 10)
	await _wait(0.6)
	sc.ensure_control_visible(setting)
	await _wait(0.3)
	await shot("07-lobby-picker")

	# a YouTube playlist: shown, can't play here, built-in music carries on
	setting._input_text = "https://www.youtube.com/playlist?list=PL7aKM3QWuS4VJXHaotCLrEBpGwuKwSaRQ"
	setting.save(setting._input_text)
	await _until(func(): return RoomMusicPlayer.room_music().get("kind") == "playlist", 10)
	await _wait(1.0)
	await shot("07b-lobby-youtube")
	var player := RoomMusicPlayer.ensure()
	_check(not RoomMusicPlayer.active() and player.duck_level() < 0.05, "YouTube: built-in music not faded (duck %.2f)" % player.duck_level())

	# the music pack
	setting.picking = true
	setting._refresh()
	await _wait(0.3)
	var music_id: String = made[1] if made.size() > 1 else ""
	setting.pick_pack(music_id)
	await _until(func(): return player.playing != null and player.playing.is_playing(), 15)
	await _wait(1.5)
	var rp := player.playing.player if player.playing else null
	_check(rp != null and rp.playing and rp.bus == SoundPacks.ROOM_BUS and rp.get_playback_position() > 0.5, "room music pack plays on its bus (pos %.2f)" % (rp.get_playback_position() if rp else -1.0))
	_check(_peak(SoundPacks.ROOM_BUS) > -40.0, "RoomMusic bus has signal (peak %.1f dB)" % _peak(SoundPacks.ROOM_BUS))
	_check(player.duck_level() > 0.99 and _peak("Music") < -60.0, "built-in music faded out under it (duck %.2f, Music peak %.1f dB)" % [player.duck_level(), _peak("Music")])
	sc.ensure_control_visible(setting)
	await shot("08-lobby-playing")
	# turned off for me, then back on
	Prefs.set_value("roomMusic", false)
	await _wait(1.0)
	_check(player.playing == null and player.duck_level() < 0.05, "room music off: stops, built-in music back")
	await shot("08b-lobby-music-off")
	Prefs.set_value("roomMusic", true)
	await _until(func(): return player.playing != null and player.playing.is_playing(), 15)
	_check(player.playing != null, "room music back on")

	# the game
	await Room.start()
	await _until(func(): return Room.phase() not in ["", "lobby"] and _screen() != null and _screen().get("_soundboard_slot") != null, 30)
	await _wait(2.5)
	var game := _screen()
	var sb := SoundboardButton.new()
	game._soundboard_slot.add_child(sb)
	await _until(func(): return sb.visible, 10)
	await _wait(0.8)
	await _until(func(): return player.playing != null and player.playing.is_playing(), 8)
	_check(player.playing != null and player.playing.is_playing(), "room music still playing in the game (music %s, problem '%s')" % [RoomMusicPlayer.room_music().get("kind"), player.problem])
	await shot("09-game")
	sb.set_open(true)
	await _wait(0.6)
	await shot("10-sb-search")
	sb.search("bruh")
	await _until(func(): return sb._sounds != null, 10)
	await _wait(0.6)
	await shot("11-sb-results")
	_check(sb._sounds is Array and sb._sounds.size() > 0, "Freesound search through the server: %d results" % (sb._sounds.size() if sb._sounds is Array else -1))
	if sb._sounds is Array and sb._sounds.size() > 0:
		var k := "fs:%d" % int(sb._sounds[0].id)
		sb._listen[k][0].pressed.emit()
		await _until(func(): return SoundPacks.preview_player() != null, 10)
		await _wait(0.3)
		var fp := SoundPacks.preview_player()
		_check(fp != null and fp.playing, "Freesound preview plays")
		SoundPacks.stop_preview()
	var seg: Seg = _find(sb._pop, func(n): return n is Seg)
	seg.select("packs", true)
	await _until(func(): return sb._packs != null, 10)
	await _wait(0.6)
	await shot("12-sb-packs")
	sb.open_pack(made[0])
	await _until(func(): return sb._pack is Dictionary, 10)
	await _wait(0.6)
	await shot("13-sb-pack")
	var before := int(Room.me().get("cardPoints", 0))
	var clip: Dictionary = {"id": int(sb._pack.files[0].id), "name": str(sb._pack.files[0].name), "preview": str(sb._pack.files[0].url), "pack": str(sb._pack.name)}
	await sb.play_sound(clip)
	_check(not sb.is_open, "soundboard closes after playing")
	_check(int(Room.me().get("cardPoints", 0)) == before - SoundPacks.SOUNDBOARD_COST, "Card Points %d -> %d" % [before, int(Room.me().get("cardPoints", 0))])
	# the clip comes back through the view; the effects layer plays it (once)
	var fx: Control = game._effects
	await _until(func(): return fx._clips.any(func(c): return is_instance_valid(c) and c.playing) or SoundPacks.table_clips().size() > 0, 10)
	var clips: Array = fx._clips.filter(func(c): return is_instance_valid(c) and c.playing) + SoundPacks.table_clips()
	_check(clips.size() == 1, "the clip plays once at the table (%d players)" % clips.size())
	_check(_peak("SFX") > -40.0, "SFX bus has signal for the table clip (peak %.1f dB)" % _peak("SFX"))
	await _wait(0.4)
	await shot("14-sb-played")
	sb.set_open(true)
	await _wait(0.4)
	await shot("15-sb-cooling")
	sb.set_open(false)


func _cleanup() -> void:
	if Room.in_room():
		Room.leave()
	await _wait(1.0)
	var player := RoomMusicPlayer.ensure()
	_check(player.playing == null and player.duck_level() < 0.05, "leaving the room stops room music")
	for id in made:
		var r := await SoundPacks.delete(id)
		_check(r.ok, "deleted pack " + id)


# ---------------------------------------------------------------- helpers


func _screen() -> Control:
	var main := get_tree().current_scene
	return main.get("_screen") if main else null


func _peak(bus: String) -> float:
	var i := AudioServer.get_bus_index(bus)
	if i == -1:
		return -200.0
	return maxf(AudioServer.get_bus_peak_volume_left_db(i, 0), AudioServer.get_bus_peak_volume_right_db(i, 0))


func _find(n: Node, pred: Callable) -> Node:
	for c in n.get_children():
		if pred.call(c):
			return c
		var f := _find(c, pred)
		if f:
			return f
	return null


func _press(root: Node, text: String) -> void:
	var b: Button = _find(root, func(n): return n is Button and n.text == text.to_upper() and n.is_visible_in_tree())
	if b:
		b.pressed.emit()
	else:
		_check(false, "button " + text)


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))
	print("SOUNDTEST shot ", name)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + timeout_s * 1000
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false
