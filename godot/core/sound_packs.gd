class_name SoundPacks
## Sound packs: music packs (a private room's music) and soundboard packs (clips anyone at the table
## plays for Card Points). The web's sound pack calls in src/lib/api.ts, src/lib/soundUpload.ts
## (uploads), src/ui/webClip.ts (download, decode, cache, play) and src/ui/usePreview.ts (listen to
## one sound yourself). Static, like Packs.
##
##   var r := await SoundPacks.list("public", "board")       # Api.Result, r.data an Array
##   SoundPacks.toggle_preview("f:12", url, "SFX", 10.0)    # listen (again to stop)
##   SoundPacks.play_clip(url)                               # a soundboard clip played to the table
##
## Files are MP3s (the server only takes MP3, the one format every player can play). Older uploads
## may be Ogg or WAV, which play here too; M4A, AAC, Opus and WebM don't.

## Kind names as the web shows them.
const KIND_NAME := {"music": "Music", "board": "Soundboard"}
## SOUND_LIMITS in shared/types.ts.
const LIMITS := {
	"music": {"fileBytes": 15 * 1024 * 1024, "files": 25},
	"board": {"fileBytes": 1024 * 1024, "files": 40, "seconds": 10},
}
## Card Points to play a clip to the table (SOUNDBOARD_COST).
const SOUNDBOARD_COST := 2
const CLIP_SECONDS := 10.0
## Biggest file we'll try to convert (soundUpload.ts INPUT_BYTES).
const INPUT_BYTES := {"music": 250 * 1024 * 1024, "board": 30 * 1024 * 1024}
## Short clips are kept decoded (a few); music tracks aren't.
const KEEP := 8
## The bus room music plays on: its own, so the built-in music (on "Music") can be faded out
## under it. Its level follows the music volume setting.
const ROOM_BUS := "RoomMusic"

## Signals for the static parts (a static class can't have its own).
class Events extends RefCounted:
	## The sound being previewed changed (its key, or null when nothing plays).
	signal preview_changed(key: Variant)
	## A preview couldn't load or play.
	signal preview_failed(key: Variant)


## One sound playing (the web's Playing). stop() ends it without `ended`.
class Playing extends RefCounted:
	signal ended  ## it finished by itself (or reached its cut-off)
	var player: AudioStreamPlayer
	var _done := false

	func stop() -> void:
		_done = true
		if is_instance_valid(player):
			player.stop()
			player.queue_free()
		player = null

	func is_playing() -> bool:
		return not _done and is_instance_valid(player) and player.playing

	func _finish() -> void:
		if _done:
			return
		stop()
		ended.emit()


static var events := Events.new()
static var _config: Variant = null
static var _clips := {}  ## url -> AudioStream (the KEEP most recent short clips)
static var _preview: Playing
static var _preview_key: Variant = null
static var _preview_seq := 0
static var _table_clips: Array = []  ## soundboard clips playing at the table now


# ---------------------------------------------------------------- server


## What the server offers, asked once: {search: Freesound search on, uploads: sound packs on}.
static func config() -> Dictionary:
	if _config is Dictionary:
		return _config
	var r: Api.Result = await Api.get_json("/config", false)
	if r.ok and r.data is Dictionary:
		_config = {"search": bool(r.data.get("soundboard", false)), "uploads": bool(r.data.get("uploads", false))}
		return _config
	return {"search": false, "uploads": false}


## GET /sound-packs: "public" (official and public ones) or "mine"; kind "music", "board" or "".
## Leaves out the packs this app can't play (see plays_here), so no list here shows them.
static func list(scope: String, kind := "", q := "") -> Api.Result:
	var path := "/sound-packs?scope=%s%s&q=%s" % [scope, "&kind=" + kind if kind != "" else "", q.uri_encode()]
	var r: Api.Result = await Api.get_json(path, scope == "mine")
	if r.ok and not r.data is Array:
		r.ok = false
		r.error = "Request failed"
	if r.ok:
		r.data = r.data.filter(func(p): return plays_here(p))
	return r


## False for a pack this app can't play: a music pack the web made from a YouTube link (the
## server sends its "youtube" field).
static func plays_here(p: Dictionary) -> bool:
	return p.get("youtube") == null


## The official packs, then the player's own, then everyone else's, without repeats, keeping only
## those with something in them (the soundboard's and the room music picker's lists).
static func choices(kind: String) -> Api.Result:
	var pub: Api.Result = await list("public", kind)
	if not pub.ok:
		return pub
	var mine: Array = []
	if Auth.signed_in():
		var m: Api.Result = await list("mine", kind)
		if m.ok:
			mine = m.data
	var seen := {}
	var out := []
	var ordered: Array = pub.data.filter(func(p): return p.get("isOfficial")) + mine + pub.data.filter(func(p): return not p.get("isOfficial"))
	for p in ordered:
		if int(p.get("fileCount", 0)) > 0 and not seen.has(p.id):
			seen[p.id] = true
			out.append(p)
	pub.data = out
	return pub


static func get_pack(id: String) -> Api.Result:
	return await Api.get_json("/sound-packs/" + id.uri_encode())


## body: {kind, name, description, isPublic}
static func create(body: Dictionary) -> Api.Result:
	return await Api.post("/sound-packs", body)


## patch: {name?, description?, isPublic?}
static func update(id: String, patch: Dictionary) -> Api.Result:
	return await Api.request("PATCH", "/sound-packs/" + id.uri_encode(), patch)


static func delete(id: String) -> Api.Result:
	return await Api.request("DELETE", "/sound-packs/" + id.uri_encode())


static func delete_file(id: String, file_id: int) -> Api.Result:
	return await Api.request("DELETE", "/sound-packs/%s/files/%d" % [id.uri_encode(), file_id])


static func report(id: String, reason: String) -> Api.Result:
	return await Api.post("/sound-packs/%s/report" % id.uri_encode(), {"reason": reason})


## The soundboard's Freesound search (the server looks it up with its own key).
static func search(q: String) -> Api.Result:
	var r: Api.Result = await Api.get_json("/sounds?q=" + q.uri_encode())
	if r.ok:
		r.data = r.data.get("sounds", []) if r.data is Dictionary else []
	return r


# ---------------------------------------------------------------- uploads


## Uploads one audio file to a pack (soundUpload.ts uploadSound): an MP3 goes up as it is; anything
## else is converted to MP3 first with ffmpeg when this computer has it. Measures it, asks the server
## for a signed link, sends the file straight to storage, then tells the server it's there.
## progress(p: float, stage: "converting" | "uploading"). r.data is the pack afterwards.
static func upload(pack: Dictionary, path: String, progress: Callable) -> Api.Result:
	var kind := str(pack.kind)
	var file_name := path.get_file()
	var r := Api.Result.new()
	var size := FileAccess.open(path, FileAccess.READ).get_length() if FileAccess.file_exists(path) else 0
	var bytes := FileAccess.get_file_as_bytes(path) if size > 0 and size <= INPUT_BYTES[kind] else PackedByteArray()
	if size > INPUT_BYTES[kind]:
		r.error = "%s: too big (up to %d MB%s)." % [file_name, INPUT_BYTES[kind] / 1024 / 1024, " for clips" if kind == "board" else ""]
		return r
	if bytes.is_empty():
		r.error = "%s: couldn't read that file." % file_name
		return r
	if not is_mp3(bytes):
		if decode(bytes) == null and not _maybe_audio(file_name):
			r.error = "%s: not an audio file we can use." % file_name
			return r
		progress.call(0.0, "converting")
		bytes = await _to_mp3(path, 96 if kind == "board" else 128)
		if bytes.is_empty():
			r.error = "%s: couldn't convert it to MP3 here. Pick an MP3 file instead." % file_name
			return r
		progress.call(1.0, "converting")
	var mp3 := AudioStreamMP3.new()
	mp3.data = bytes
	var duration := mp3.get_length()
	if not duration > 0.0:
		r.error = "%s: that file is silent or empty." % file_name
		return r
	if kind == "board" and duration > LIMITS.board.seconds + 0.5:
		r.error = "%s: clips can be up to %d seconds (this one is %d)." % [file_name, LIMITS.board.seconds, roundi(duration)]
		return r
	var max_bytes: int = LIMITS[kind].fileBytes
	if bytes.size() > max_bytes:
		r.error = "%s: too big%s (up to %d MB%s)." % [file_name, "" if file_name.get_extension().to_lower() == "mp3" else " even as an MP3", max_bytes / 1024 / 1024, " for clips" if kind == "board" else ""]
		return r
	progress.call(0.0, "uploading")
	var start: Api.Result = await Api.post("/sound-packs/%s/files" % str(pack.id).uri_encode(),
		{"name": file_name, "type": "audio/mpeg", "bytes": bytes.size(), "duration": duration})
	if not start.ok:
		return start
	var up: Dictionary = start.data.get("upload", {})
	var headers := PackedStringArray()
	var given: Dictionary = up.get("headers", {})
	for k in given:
		headers.append("%s: %s" % [k, given[k]])
	var http := HTTPRequest.new()
	http.timeout = 300.0
	Api.add_child(http)
	var method := HTTPClient.METHOD_PUT if str(up.get("method", "PUT")) == "PUT" else HTTPClient.METHOD_POST
	if http.request_raw(str(up.get("url", "")), headers, method, bytes) != OK:
		http.queue_free()
		r.error = "Upload failed. Check your connection."
		return r
	var res: Array = await http.request_completed
	http.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		r.error = "Upload failed. Check your connection."
		return r
	if int(res[1]) < 200 or int(res[1]) >= 300:
		r.error = "Upload failed (%d). Try again." % res[1]
		return r
	progress.call(1.0, "uploading")
	return await Api.post("/sound-packs/%s/files/%d/done" % [str(pack.id).uri_encode(), int(start.data.get("fileId", 0))])


## The extensions soundUpload.ts knows (BY_EXT).
static func _maybe_audio(file_name: String) -> bool:
	return file_name.get_extension().to_lower() in ["mp3", "m4a", "aac", "ogg", "oga", "opus", "webm", "wav", "flac"]


## Converts a file to MP3 with ffmpeg on a thread (the web encodes in a worker). Empty if there's
## no ffmpeg on this computer or it can't read the file.
static func _to_mp3(path: String, kbps: int) -> PackedByteArray:
	var out := OS.get_user_data_dir().path_join("sound-convert.mp3")
	var args := ["-y", "-loglevel", "error", "-i", path, "-vn", "-ac", "2", "-ar", "44100", "-c:a", "libmp3lame", "-b:a", "%dk" % kbps, out]
	var t := Thread.new()
	t.start(func() -> int:
		for exe in ["ffmpeg", "ffmpeg.exe", "/usr/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/homebrew/bin/ffmpeg"]:
			var code := OS.execute(exe, args, [], true)
			if code != -1:
				return code
		return -1)
	var tree := Engine.get_main_loop() as SceneTree
	while t.is_alive():
		await tree.process_frame
	var code: int = t.wait_to_finish()
	if code != 0 or not FileAccess.file_exists(out):
		return PackedByteArray()
	var bytes := FileAccess.get_file_as_bytes(out)
	DirAccess.remove_absolute(out)
	return bytes


# ---------------------------------------------------------------- audio


## An MP3 (ID3 tag or an MPEG audio frame at the start)?
static func is_mp3(b: PackedByteArray) -> bool:
	if b.size() < 4:
		return false
	if b[0] == 0x49 and b[1] == 0x44 and b[2] == 0x33:  # "ID3"
		return true
	return b[0] == 0xFF and (b[1] & 0xE0) == 0xE0 and (b[1] & 0x06) != 0


## MP3, Ogg Vorbis or WAV bytes to a stream (null for anything else).
static func decode(b: PackedByteArray) -> AudioStream:
	if b.size() < 12:
		return null
	if b.slice(0, 4).get_string_from_ascii() == "OggS":
		return AudioStreamOggVorbis.load_from_buffer(b)
	if b.slice(0, 4).get_string_from_ascii() == "RIFF" and b.slice(8, 12).get_string_from_ascii() == "WAVE":
		return AudioStreamWAV.load_from_buffer(b)
	if is_mp3(b):
		var s := AudioStreamMP3.new()
		s.data = b
		return s if s.get_length() > 0.0 else null
	return null


## Downloads and decodes a sound file (webClip.ts loadBuffer). keep: remember it (short clips
## played again and again). null when it can't be loaded or played.
static func load_stream(url: String, keep := false) -> AudioStream:
	if _clips.has(url):
		var hit: AudioStream = _clips[url]
		_clips.erase(url)
		_clips[url] = hit
		return hit
	var s := decode(await Api.fetch_bytes(url))
	if s and keep:
		_clips[url] = s
		while _clips.size() > KEEP:
			_clips.erase(_clips.keys()[0])
	return s


## Plays a stream once on a bus ("SFX", "Music" or ROOM_BUS). max_seconds cuts it off.
static func play(stream: AudioStream, bus: String, max_seconds := 0.0) -> Playing:
	var tree := Engine.get_main_loop() as SceneTree
	var p := AudioStreamPlayer.new()
	if bus == ROOM_BUS:
		ensure_room_bus()
	p.bus = bus
	p.stream = stream
	if stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = false
	tree.root.add_child(p)
	var h := Playing.new()
	h.player = p
	p.finished.connect(h._finish)
	if max_seconds > 0.0 and stream.get_length() > max_seconds:
		tree.create_timer(max_seconds).timeout.connect(h._finish)
	p.play()
	return h


## The room music bus, made once: sends to Master, at the music volume.
static func ensure_room_bus() -> void:
	if AudioServer.get_bus_index(ROOM_BUS) != -1:
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, ROOM_BUS)
	AudioServer.set_bus_send(i, "Master")
	_room_bus_volume()
	Prefs.changed.connect(func(key: String):
		if key == "musicVolume":
			_room_bus_volume())


static func _room_bus_volume() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(ROOM_BUS), linear_to_db(maxf(float(Prefs.get_value("musicVolume")), 0.0001)))


# ---------------------------------------------------------------- previews (usePreview.ts)


## Listen to a sound yourself, one at a time: starts it, or stops it when it is the one playing.
## bus "SFX" for clips, "Music" for tracks.
static func toggle_preview(key: Variant, url: String, bus := "SFX", max_seconds := 0.0) -> void:
	if _preview_key != null and _preview_key == key:
		stop_preview()
		return
	stop_preview()
	_preview_seq += 1
	var seq := _preview_seq
	_preview_key = key
	events.preview_changed.emit(key)
	var s := await load_stream(url, bus == "SFX")
	if seq != _preview_seq:
		return
	if s == null:
		stop_preview()
		events.preview_failed.emit(key)
		return
	_preview = play(s, bus, max_seconds)
	_preview.ended.connect(func():
		if seq == _preview_seq:
			stop_preview())


static func stop_preview() -> void:
	_preview_seq += 1
	if _preview:
		_preview.stop()
		_preview = null
	if _preview_key != null:
		_preview_key = null
		events.preview_changed.emit(null)


## The key of the sound being previewed, or null.
static func previewing() -> Variant:
	return _preview_key


## The preview's player (for tests), or null.
static func preview_player() -> AudioStreamPlayer:
	return _preview.player if _preview and is_instance_valid(_preview.player) else null


# ---------------------------------------------------------------- the table's clips (Effects.tsx)


## Plays a soundboard clip someone played to the table: at most three at once (the oldest stop),
## cut off at ten seconds, silent when sound effects are off.
static func play_clip(url: String, max_seconds := CLIP_SECONDS) -> void:
	var level: float = 0.0 if Prefs.get_value("muted") else float(Prefs.get_value("volume")) * float(Prefs.get_value("sfxVolume"))
	if url == "" or level <= 0.0:
		return
	_table_clips = _table_clips.filter(func(c: Playing): return c.is_playing())
	while _table_clips.size() > 2:
		_table_clips.pop_front().stop()
	var s := await load_stream(url, true)
	if s == null:
		return
	_table_clips.append(play(s, "SFX", max_seconds))


## The clips playing at the table now (for tests).
static func table_clips() -> Array:
	return _table_clips.filter(func(c: Playing): return c.is_playing())


# ---------------------------------------------------------------- text


## 1:05
static func format_time(s: float) -> String:
	return "%d:%02d" % [floori(s / 60.0), floori(fmod(s, 60.0))]


## 18 KB, 2.4 MB
static func format_size(b: int) -> String:
	return "%d KB" % maxi(1, roundi(b / 1024.0)) if b < 1024 * 1024 else "%.1f MB" % (b / 1024.0 / 1024.0)


## "3 clips", "1 track".
static func count_text(p: Dictionary) -> String:
	var n := int(p.get("fileCount", 0))
	return "%d %s%s" % [n, "track" if p.get("kind") == "music" else "clip", "" if n == 1 else "s"]


## Who made it: "Read The Room" for official packs.
static func owner_text(p: Dictionary) -> String:
	if p.get("isOfficial"):
		return "Read The Room"
	return str(p.ownerName) if p.get("ownerName") else "Anonymous"
