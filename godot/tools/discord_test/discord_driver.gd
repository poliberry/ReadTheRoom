extends Node
## Drives core/discord.gd against tools/discord_test/fake_discord.py and checks what reaches
## "Discord": the presence for the menus, the lobby, a round and game over; the throttle; the
## prefs; ping/pong; Discord restarting; and a join request joining the room.
## Run through tools/discord_test/run.sh, which starts the fake server and sets the environment.
##
## RTR_DISCORD_TEST_MODE=quick only checks the connection, a join and a restart (the sync-reads run).

const LOGO := "https://raw.githubusercontent.com/poliberry/ReadTheRoom/main/assets/discord/logo.png"

var dir := OS.get_environment("XDG_RUNTIME_DIR")
var log_path := dir.path_join("fake-discord.log")
var ctl_path := dir.path_join("fake-discord.ctl")
var join_code := OS.get_environment("RTR_JOIN_CODE")
var quick := OS.get_environment("RTR_DISCORD_TEST_MODE") == "quick"
var d: Node
var failures := 0


func _ready() -> void:
	d = get_node_or_null("/root/Discord")
	if not d:
		d = load("res://core/discord.gd").new()
		d.name = "DiscordUnderTest"
		add_child(d)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	if not Auth.signed_in():
		_fail("signed in", "not signed in")
		_quit()
		return
	if OS.get_environment("RTR_EXPECT_LAUNCH") == "1":
		_check("launched by Discord", d.launched_by_discord, "launched_by_discord is false")

	# ---- handshake
	await _until(func(): return _sets().size() > 0, 10)
	var hello := _frames().filter(func(f): return f.get("op") == 0)
	_check("handshake", hello.size() > 0 and str(hello[0].data.get("client_id")) == d.client_id and int(hello[0].data.get("v", 0)) == 1, str(hello))
	var subs := _frames().filter(func(f): return f.get("op") == 1 and f.data.get("cmd") == "SUBSCRIBE" and f.data.get("evt") == "ACTIVITY_JOIN")
	_check("subscribe ACTIVITY_JOIN", subs.size() > 0, "no SUBSCRIBE")

	# ---- menus
	var a: Variant = await _activity(func(a): return a and a.details == "In the menus")
	if a:
		_check("menus presence", a.get("instance") == false and a.assets.large_image == LOGO and a.assets.large_text == "Read The Room" and a.buttons[0].label == "Get the game" and not a.has("party") and not a.has("secrets") and absf(float(a.timestamps.start) - Time.get_unix_time_from_system()) < 60, JSON.stringify(a))
		_check("pid sent", int(_sets()[-1].data.args.pid) == OS.get_process_id(), "")

	if quick:
		await _restart_and_join()
		_quit()
		return

	for page in [["packs", "Browsing card packs"], ["editor", "Writing a card pack"], ["rooms", "Looking for a game"], ["soundpacks", "In the menus"]]:
		Nav.go(page[0])
		await _activity(func(a): return a and a.details == page[1], "page " + page[0])
	Nav.home()
	# throttle: two quick changes send one update, a second after the last one
	await _wait(1.5)
	var before := _sets().size()
	Nav.go("packs")
	await _wait(0.3)
	Nav.go("editor")
	await _wait(0.8)
	_check("throttle waits a second", _sets().size() == before, "sent %d early" % (_sets().size() - before))
	await _activity(func(a): return a and a.details == "Writing a card pack", "throttled update")
	await _wait(1.5)
	_check("throttle sends once", _sets().size() == before + 1, "sent %d" % (_sets().size() - before))
	Nav.home()

	# ---- lobby
	var err: String = await Room.create(false)
	if err:
		_fail("create room", err)
		_quit()
		return
	a = await _activity(func(a): return a and a.details == "In the lobby", "lobby")
	if a:
		_check("lobby presence", a.get("state") == "Waiting for players" and a.party.id == Room.room_id and int(a.party.privacy) == 1 and _pair(a.party.size) == "1/8" and a.secrets.join == Room.code and not a.has("buttons") and a.assets.small_image.ends_with("badge-lobby.png") and a.assets.small_text == "In the lobby", JSON.stringify(a))
	before = _sets().size()
	await _wait(5.0)  # the room polls every 2 s; nothing changed, so nothing is sent
	_check("no repeats while nothing changes", _sets().size() == before, "sent %d" % (_sets().size() - before))

	d.bots_room_id = Room.room_id
	a = await _activity(func(a): return a and a.get("state") == "Setting up a game", "bots lobby")
	if a:
		_check("bots lobby presence", not a.has("party") and not a.has("secrets") and a.buttons[0].url.ends_with("/releases/latest"), JSON.stringify(a))
	d.bots_room_id = ""
	await _activity(func(a): return a and a.get("state") == "Waiting for players", "back to online")

	Prefs.set_value("discordJoin", false)
	a = await _activity(func(a): return a and a.details == "In the lobby" and not a.has("secrets"), "discordJoin off")
	if a:
		_check("join off: no secret, button back", not a.party.has("id") and _pair(a.party.size) == "1/8" and a.has("buttons"), JSON.stringify(a))
	Prefs.set_value("discordJoin", true)
	await _activity(func(a): return a and a.has("secrets"), "discordJoin on")

	Prefs.set_value("discordPresence", false)
	await _until(func(): return _sets().size() > 0 and _sets()[-1].data.args.activity == null, 5)
	_check("presence off clears the activity", _sets()[-1].data.args.activity == null, JSON.stringify(_sets()[-1]))
	Prefs.set_value("discordPresence", true)
	await _activity(func(a): return a and a.details == "In the lobby", "presence back on")

	# ---- ping
	_ctl("ping")
	var ponged := await _until(func(): return _frames().any(func(f): return f.get("op") == 4), 5)
	_check("pong", ponged, "no op 4 frame")

	# ---- a round, then game over
	await Room.set_settings({"pointsToWin": 1})
	for i in 3:
		await Room.add_bot()
	await Room.start()
	await _until(func(): return Room.phase() in ["submitting", "choosing"], 30)
	a = await _activity(func(a): return a and a.details == "Online · Round 1", "round", 30)
	var game_start := 0
	if a:
		var judging := Room.is_judge()
		game_start = int(a.timestamps.start)
		_check("round presence", _pair(a.party.size) == "4/8" and a.secrets.join == Room.code and (a.get("state") == "Judging" if judging else a.get("state") == "0/1 points") and a.assets.small_image.ends_with("badge-judging.png" if judging else "badge-playing.png"), "judge=%s %s" % [judging, JSON.stringify(a)])
	await _play_to_game_over()
	a = await _activity(func(a): return a and a.details == "Online · Game over", "game over", 10)
	if a:
		var won: bool = Room.view.get("gameWinnerId") == Auth.my_id()
		var ok: bool = int(a.timestamps.start) == game_start and (a.get("state") == "Won the game" if won else str(a.get("state")).begins_with("Finished ")) and (a.assets.get("small_image", "").ends_with("badge-winner.png") if won else not a.assets.has("small_image"))
		_check("game over presence", ok, "won=%s %s" % [won, JSON.stringify(a)])

	await _restart_and_join()
	_quit()


## Discord restarting reconnects; then a friend's "Join" puts us in their room.
func _restart_and_join() -> void:
	var details: String = _sets()[-1].data.args.activity.details
	var handshakes := _frames().filter(func(f): return f.get("op") == 0).size()
	_ctl("restart 2")
	var back := await _until(func(): return _frames().filter(func(f): return f.get("op") == 0).size() > handshakes, 20)
	_check("reconnects after Discord restarts", back, "no new handshake")
	var a: Variant = await _activity(func(a): return a and a.details == details, "presence after restart", 5)
	_check("presence restored after restart", a != null, "")

	if join_code == "":
		_fail("join", "no RTR_JOIN_CODE")
		return
	if Room.in_room():
		Room.leave()
		await _activity(func(a): return a and a.details == "In the menus", "left the room")
	_ctl("join " + join_code)
	var joined := await _until(func(): return Room.code == join_code, 15)
	_check("join request joins the room", joined, "Room.code=%s" % Room.code)
	if joined:
		a = await _activity(func(a): return a and a.details == "In the lobby" and a.get("secrets", {}).get("join") == join_code, "presence in the joined room")
		if a:
			_check("joined room presence", _pair(a.party.size) == "2/8", JSON.stringify(a))
		Room.leave()
		await _wait(1.5)


func _play_to_game_over() -> void:
	var end := Time.get_ticks_msec() + 180_000
	var played_round := -1
	while Time.get_ticks_msec() < end and Room.phase() != "gameOver":
		var ph := Room.phase()
		if ph == "choosing" and Room.is_judge():
			await Room.choose_prompt(0)
		elif ph == "submitting" and not Room.is_judge() and Room.submitted.is_empty() and played_round != int(Room.view.round):
			played_round = int(Room.view.round)
			var pick := int(Room.view.get("prompt", {}).get("pick", 1)) if Room.view.get("prompt") else 1
			var ids := Room.hand.slice(0, pick).map(func(c): return c.id)
			await Room.submit(ids)
		elif ph == "judging" and Room.is_judge():
			await Room.judge(0)
		await _wait(0.5)
	print("DISCORD_TEST phase=", Room.phase())


# ---------------------------------------------------------------- helpers


func _pair(v: Variant) -> String:
	return "%d/%d" % [int(v[0]), int(v[1])] if v is Array and v.size() == 2 else str(v)


func _frames() -> Array:
	var out := []
	var text := FileAccess.get_file_as_string(log_path)
	for line in text.split("\n", false):
		var v = JSON.parse_string(line)
		if v is Dictionary and v.has("op"):
			out.append(v)
	return out


func _sets() -> Array:
	return _frames().filter(func(f): return f.get("op") == 1 and f.data is Dictionary and f.data.get("cmd") == "SET_ACTIVITY")


## Waits for the latest activity sent to match; returns it (or null, recording a failure).
func _activity(pred: Callable, what := "", timeout := 6.0) -> Variant:
	var box := [null]  # lambdas capture by value
	var ok := await _until(func():
		var s := _sets()
		box[0] = s[-1].data.args.activity if s else null
		return s.size() > 0 and pred.call(box[0]), timeout)
	var got: Variant = box[0]
	if not ok:
		if what:
			_fail(what, "last activity: " + JSON.stringify(got))
		return null
	if what:
		print("DISCORD_TEST PASS ", what, ": ", JSON.stringify(got))
	return got


func _ctl(cmd: String) -> void:
	var s := StreamPeerUDS.new()
	if s.connect_to_host(ctl_path) != OK:
		_fail("control " + cmd, "can't reach the fake server")
		return
	s.put_data((cmd + "\n").to_utf8_buffer())
	var end := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < end:
		s.poll()
		if s.get_available_bytes() > 0:
			print("DISCORD_TEST control ", cmd, ": ", s.get_utf8_string(s.get_available_bytes()).strip_edges())
			break
		OS.delay_msec(10)
	s.disconnect_from_host()


func _check(what: String, ok: bool, detail: String) -> void:
	if ok:
		print("DISCORD_TEST PASS ", what)
	else:
		_fail(what, detail)


func _fail(what: String, detail: String) -> void:
	failures += 1
	print("DISCORD_TEST FAIL ", what, ": ", detail)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
	return false


func _quit() -> void:
	print("DISCORD_TEST done, failures=", failures)
	await _wait(0.3)
	get_tree().quit(1 if failures else 0)
