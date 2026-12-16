extends Node
## Stages the lobby and a Classic game for look-dev screenshots, with no server (a fake API behind Room, as in chaos_test.gd):
## the lobby, a round to play, played and waiting, judging, the reveal with the mouse and with a controller, your own win, the
## final scores, Room Temperature (predict and the read) and the bot arena.
## RTR_SHOTS is the folder, RTR_TAG a prefix, RTR_THEME a table theme, RTR_QUALITY low | medium | high, RTR_CALM=1 Reduce motion,
## RTR_ONLY a comma list of scene names. RTR_MODES=<dir> also saves the home screen's mode pictures (classic, bots, arena,
## temperature) there at 960x600, as .webp.
##   RTR_AUTOTEST=res://tools/hud_look_test.gd RTR_SHOTS=/tmp/hud RTR_TAG=after \
##   xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30


class FakeApi extends "res://core/api.gd":
	var snapshot := {}

	func server_now() -> float:
		return 1.8e12 + Engine.get_process_frames() * 1000.0 / 30.0

	func request(method: String, path: String, _body: Variant = null, _auth := true, _extra := PackedStringArray()) -> Result:
		await get_tree().process_frame
		var r := Result.new()
		r.ok = path.begins_with("/rooms/room-1")
		r.status = 200 if r.ok else 404
		r.data = {}
		if not r.ok:
			r.error = "Not here"
		elif path.ends_with("/live"):
			r.data = {"sealed": null}
		elif method == "GET" or path.ends_with("/tick"):
			r.data = snapshot.duplicate(true)
		else:
			r.data = snapshot.duplicate(true)
		return r


const NAMES := ["Priya", "Marcus", "Jo", "Sam"]
const BOTS := ["Sir Chips-a-Lot", "Botany Bay", "Glitchy Ritchie", "Unit 404", "Clanky", "Byte Me"]
const HAND := ["A tech CEO's shirtless sauna podcast.", "Ripped pants during a wedding dance.", "Being the only one who showed up in costume.", "The garter toss.", "A dorm room that smells like feet and ramen.", "Microdosing.", "An inflatable T. rex costume."]
const ANSWERS := ["Doing my taxes drunk.", "A ferret in my pants.", "Sixty feet of bubble wrap.", "The Loch Ness Monster's dating profile."]
const PROMPT := "My dating profile says I love hiking, but what I really love is _."

var _shots := ""
var _tag := ""
var _modes := ""
var _api: FakeApi
var _version := 1
var _keep := {}
var _watch: Control


func _ready() -> void:
	_shots = OS.get_environment("RTR_SHOTS")
	_tag = OS.get_environment("RTR_TAG")
	_modes = OS.get_environment("RTR_MODES")
	DirAccess.make_dir_recursive_absolute(_shots)
	for k in ["reduceMotion", "tableTheme", "quality", "cardTheme", "tableHints", "muted"]:
		_keep[k] = Prefs.get_value(k)
	Prefs.set_value("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	Prefs.set_value("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	Prefs.set_value("tableTheme", OS.get_environment("RTR_THEME") if OS.get_environment("RTR_THEME") else "navy")
	Prefs.set_value("cardTheme", "classic")
	Prefs.set_value("tableHints", true)
	Prefs.set_value("muted", true)

	Api.set_script(FakeApi)
	_api = Api as Node
	Auth.me = {"id": "me", "name": "Dillon", "cardPoints": 12, "avatar": 3}
	Auth.status = Auth.Status.SIGNED_IN
	Auth.changed.emit()
	await _frames(20)

	var only := OS.get_environment("RTR_ONLY").split(",", false)
	var scenes := {"lobby": _lobby, "round": _round, "judging": _judging, "reveal": _reveal, "results": _results, "temperature": _temperature, "arena": _arena}
	for name in scenes:
		if only.is_empty() or only.has(name):
			await scenes[name].call()

	for k in _keep:
		Prefs.set_value(k, _keep[k])
	print("HUDLOOK done, errors=0")
	get_tree().quit()


func _players(submitted := [], scores := [2, 3, 1, 4, 2], names := NAMES, bots_from := 2) -> Array:
	var out := [{"id": "me", "name": "Dillon", "avatar": 3, "score": scores[0], "submitted": submitted.has("me"), "connected": true, "cardPoints": 12}]
	for i in names.size():
		out.append({"id": "p%d" % i, "name": names[i], "avatar": i * 2, "score": scores[i + 1], "submitted": submitted.has("p%d" % i), "connected": true, "isBot": i >= bots_from})
	return out


func _view(phase: String, extra := {}) -> Dictionary:
	var v := {"phase": phase, "round": 4, "hostId": "me", "czarId": "p3", "players": _players(),
		"settings": {"handSize": 7, "pointsToWin": 5, "submitSeconds": 60, "judgeSeconds": 60, "maxPlayers": 8, "choosePrompt": true, "chaos": "off", "packIds": ["base"]},
		"prompt": {"id": "pr", "text": PROMPT, "pick": 1, "packId": "base"},
		"promptChoices": [], "submissions": [], "packNames": {"base": "Base pack"}, "sharedPacks": [], "doubles": [],
		"promptsLeft": 60, "responsesLeft": 300, "deadline": null, "nextTimerAt": null, "audience": 4,
		"effects": [], "emotes": [], "chat": [], "winningIndex": null, "roundWinnerId": null}
	v.merge(extra, true)
	return v


func _hand(without := []) -> Array:
	var out := []
	for i in HAND.size():
		if not without.has(i):
			out.append({"id": "c%d" % i, "text": HAND[i], "packId": "base"})
	return out


func _subs(n: int, up: bool, owners := []) -> Array:
	var out := []
	for i in n:
		var s := {"cards": [{"id": "a%d" % i, "text": ANSWERS[i], "packId": "base"}] if up else null, "reactions": {}, "favouritedBy": []}
		if i < owners.size():
			s.playerId = owners[i]
		out.append(s)
	return out


## A snapshot arrives, as an action's reply or a poll would bring it.
func _push(view: Dictionary, hand: Array, submitted := [], temp: Variant = null) -> void:
	_version += 1
	view.version = _version
	var snap := {"room": {"id": "room-1", "code": "WXYZ", "isPublic": false}, "view": view, "hand": hand, "submitted": submitted}
	if temp is Dictionary:
		snap.temp = temp
	_api.snapshot = snap
	if Room.in_room():
		Room._apply(snap.duplicate(true))
	else:
		var r := Api.Result.new()
		r.ok = true
		r.data = snap.duplicate(true)
		Room._enter(r)
		Room.updated.emit()


func _lobby() -> void:
	_push(_view("lobby", {"round": 0, "prompt": null, "czarId": null, "players": _players([], [0, 0, 0, 0, 0])}), [])
	await _frames(50)
	await _shot("01-lobby")


func _round() -> void:
	_push(_view("submitting", {"deadline": Api.server_now() + 42000, "submissions": _subs(2, false), "players": _players(["p0", "p1"])}), _hand())
	await _frames(90)
	await _shot("02-round")
	await _mode_shot("bots")
	Nav.screen._toggle("c4")
	await _frames(30)
	await _shot("03-round-picked")
	_push(_view("submitting", {"submissions": _subs(3, false), "players": _players(["me", "p0", "p1"])}), _hand([4]), [{"id": "c4", "text": HAND[4]}])
	await _frames(70)
	await _shot("04-round-played")


func _judging() -> void:
	_push(_view("judging", {"round": 5, "czarId": "me", "submissions": _subs(4, true), "players": _players(["p0", "p1", "p2", "p3"])}), _hand())
	await _frames(90)
	Nav.screen._choose(1)
	await _frames(30)
	await _shot("05-judging-judge")
	_push(_view("judging", {"round": 6, "submissions": _subs(4, true), "players": _players(["me", "p0", "p1", "p2"])}), _hand([2]))
	await _frames(80)
	await _shot("06-judging-waiting")


func _reveal() -> void:
	var owners := ["me", "p1", "p0", "p2"]
	_push(_view("reveal", {"round": 6, "winningIndex": 1, "roundWinnerId": "p1", "submissions": _subs(4, true, owners), "players": _players(["me", "p0", "p1", "p2"], [2, 3, 2, 4, 2])}), _hand([2]))
	await _frames(90)
	await _shot("07-reveal")
	await _mode_shot("classic")
	# with a controller the hints bar comes up beside the answer sheet
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _frames(30)
	await _shot("08-reveal-pad")
	_mouse()
	_push(_view("judging", {"round": 7, "submissions": _subs(4, true), "players": _players(["me", "p0", "p1", "p2"])}), _hand([2]))
	await _frames(30)
	_push(_view("reveal", {"round": 7, "winningIndex": 0, "roundWinnerId": "me", "submissions": _subs(4, true, owners), "players": _players(["me", "p0", "p1", "p2"], [3, 3, 2, 4, 2])}), _hand([2]))
	await _frames(90)
	await _shot("09-reveal-mine")


func _results() -> void:
	_push(_view("gameOver", {"round": 9, "gameWinnerId": "p2", "winningIndex": 0, "roundWinnerId": "p2", "submissions": _subs(4, true, ["p2", "p1", "p0", "me"]), "players": _players([], [3, 3, 2, 5, 2])}), [])
	await _frames(110)
	await _shot("10-results")
	await Room.leave()
	await _frames(30)


## Room Temperature: everyone predicts how the room takes the spotlight's line, then the read.
func _temperature() -> void:
	var names := ["Mo", "Jordan", "Alex", "Priya", "Sky"]
	var players := []
	for i in names.size():
		players.append({"id": "me" if i == 0 else "t%d" % i, "name": "Dillon" if i == 0 else names[i], "avatar": i * 2 + 1, "score": [3, 5, 2, 4, 1][i], "submitted": false, "connected": true})
	var line := {"prompt": {"id": "pr", "text": "My therapist says the real reason I can't keep a houseplant alive is _.", "pick": 1, "packId": "base"},
		"cards": [{"id": "x", "text": "A deep, personal grudge against the sun.", "packId": "base"}]}
	var settings := {"handSize": 7, "pointsToWin": 7, "submitSeconds": 60, "judgeSeconds": 60, "maxPlayers": 8, "mode": "temperature", "chaos": "off", "packIds": ["base"]}
	var t := {"spotlightId": "t2", "line": line, "predicted": ["t1", "t4"], "reacted": [], "counts": null, "crowdCounts": null, "crowdTaps": 0, "results": []}
	var v := _view("predict", {"czarId": "t2", "players": players, "settings": settings, "prompt": line.prompt, "temperature": t, "deadline": Api.server_now() + 20000})
	_push(v, [], [], {"predicted": null, "reacted": null})
	await _frames(100)
	await _shot("11-temperature-predict")
	Room.temp = {"predicted": "laugh", "reacted": null}
	Room.updated.emit()
	await _frames(30)
	await _shot("12-temperature-predicted")
	await _mode_shot("temperature")
	var results := [{"id": "me", "predicted": "laugh", "reacted": "laugh", "points": 2}, {"id": "t1", "predicted": "laugh", "reacted": "laugh", "points": 2},
		{"id": "t3", "predicted": "groan", "reacted": "laugh", "points": 0}, {"id": "t4", "predicted": "silence", "reacted": "gasp", "points": 0}, {"id": "t2", "points": 3, "clean": false}]
	t = {"spotlightId": "t2", "line": line, "predicted": ["me", "t1", "t3", "t4"], "reacted": ["me", "t1", "t3", "t4"], "counts": {"laugh": 3, "groan": 0, "gasp": 1, "silence": 0},
		"crowdCounts": {"laugh": 4, "groan": 1, "gasp": 0, "silence": 0}, "crowdTaps": 5, "results": results}
	_push(_view("read", {"czarId": "t2", "players": players, "settings": settings, "prompt": line.prompt, "temperature": t}), [], [], {"predicted": "laugh", "reacted": "laugh"})
	await _frames(110)
	await _shot("13-temperature-read")
	await Room.leave()
	await _frames(30)


## The bot arena, as the watch page shows it: the game screen fed by Room.watch_view.
func _arena() -> void:
	var players := []
	for i in BOTS.size():
		players.append({"id": "b%d" % i, "name": BOTS[i], "avatar": i, "score": [1, 0, 2, 1, 0, 1][i], "submitted": i != 3, "connected": true, "isBot": true})
	var subs := []
	var lines := ["Streaking at a graduation.", "A 401(k) worth eleven dollars.", "A dating app algorithm that hates me.", "Splitting rent with five strangers.", "A make-out session with a lot of spit."]
	for i in lines.size():
		subs.append({"cards": [{"id": "s%d" % i, "text": lines[i], "packId": "base"}], "reactions": {}, "favouritedBy": []})
	var v := _view("judging", {"round": 3, "czarId": "b3", "players": players, "arena": true, "submissions": subs, "deadline": Api.server_now() + 41000,
		"prompt": {"id": "pr", "text": "My psychic says I'll die surrounded by _.", "pick": 1, "packId": "base"},
		"chat": [{"id": "m1", "playerId": "b2", "name": "Glitchy Ritchie", "text": "Was there ever any doubt? No. Next.", "at": Api.server_now(), "isBot": true}]})
	v.version = 1
	Room.watch_view(v, "ARENA", "live")
	var main := get_parent()
	_watch = load("res://screens/game.gd").new()
	_watch.set_anchors_preset(Control.PRESET_FULL_RECT)
	Nav.table_shown.emit(true)
	for c in main.get_children():
		if c is Control and c.get_child_count() and c.get_child(0) == Nav.screen:
			c.add_child(_watch)
			Nav.screen.visible = false
	await _frames(110)
	await _shot("14-arena")
	await _mode_shot("arena")
	_watch.queue_free()
	Room.stop_watching()
	Nav.table_shown.emit(false)
	await _frames(10)


## A home-screen mode picture: the frame as it is, at 960x600.
func _mode_shot(name: String) -> void:
	if _modes == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.resize(960, 600, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(_modes)
	img.save_webp(_modes.path_join(name + ".webp"), true, 0.82)
	print("HUDLOOK mode picture ", name)


func _btn(button: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(3)


## Back to the mouse (the hints bar and the pad cursor go away).
func _mouse() -> void:
	var e := InputEventMouseMotion.new()
	e.position = Vector2(640, 300)
	e.relative = Vector2(4, 4)
	Input.parse_input_event(e)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%shud-%s.png" % [(_tag + "-") if _tag else "", name]
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file))
	print("HUDLOOK shot ", file)
