extends Node
## Room Temperature against bots, at the table: builds a line from the keyboard when it's our turn
## in the spotlight, predicts and reacts with keys 1–4, and saves a screenshot of every phase as
## the spotlight and as a player (the Pitch, the Predict, the React, the Read and game over).
## Run: tools/run_local.sh res://tools/temperature_test.gd /tmp/temp-shots 400

var shots := OS.get_environment("RTR_SHOTS")
var seen := {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	if not Auth.signed_in():
		print("TEMPTEST not signed in")
		_quit(1)
		return
	var err: String = await Room.create(false, {"mode": "temperature", "pointsToWin": 5, "smartBots": false})
	if err:
		print("TEMPTEST create failed: ", err)
		_quit(1)
		return
	await _wait(1.5)
	await shot("00-lobby")
	print("TEMPTEST mode=", Room.view.get("settings", {}).get("mode"), " temp=", Room.is_temperature())
	# nobody else here: starting fills the seats with bots
	await Room.start()
	await _until(func(): return Room.phase() not in ["", "lobby"], 30)
	print("TEMPTEST started, phase=", Room.phase(), " players=", (Room.view.get("players", []) as Array).size())

	var pitched := -1
	var predicted := -1
	var reacted := -1
	var errors := 0
	var last := ""
	var end := Time.get_ticks_msec() + 330 * 1000
	while Time.get_ticks_msec() < end:
		var phase := Room.phase()
		if phase == "gameOver":
			break
		if phase == "" or not Room.in_room():
			print("TEMPTEST left the room unexpectedly")
			_quit(1)
			return
		var rnd := int(Room.view.get("round", 0))
		var role := "spotlight" if Room.is_judge() or str(Room.temp_view().get("spotlightId", "")) == str(Auth.me.get("id", "")) else "player"
		var tag := "%s-%s" % [phase, role]
		if tag + str(rnd) != last:
			last = tag + str(rnd)
			print("TEMPTEST round %d %s spotlight=%s me=%s" % [rnd, tag, Room.temp_view().get("spotlightId"), Auth.me.get("id")])
		if phase == "pitch" and role == "spotlight":
			if pitched != rnd and await _until(func(): return not Room.temp.get("choices", []).is_empty(), 10):
				pitched = rnd
				await _wait(1.2)
				_key(KEY_2)  # the second prompt
				await _wait(0.6)
				await shot("pitch-spotlight-prompt")
				print("TEMPTEST choices ", (Room.temp.get("choices", []) as Array).map(func(c): return [c.id, c.pick]))
				_key(KEY_ENTER)
				await _wait(0.8)
				_key(KEY_1)  # the first hand card (a pick-2 prompt keeps both)
				await _wait(0.3)
				_key(KEY_2)
				await _wait(0.8)
				await shot("pitch-spotlight-cards")
				_key(KEY_ENTER)
				await _wait(1.0)
				print("TEMPTEST pitched round ", rnd, " phase now ", Room.phase())
				if Room.phase() == "pitch":
					errors += 1
					print("TEMPTEST the pitch didn't go through")
		elif phase == "predict" and predicted != rnd:
			predicted = rnd
			await _wait(1.2)
			await shot("predict-" + role)
			_key(KEY_1)  # laugh
			await _wait(1.0)
			await shot("predict-" + role + "-locked")
			if Room.temp.get("predicted") != "laugh":
				errors += 1
				print("TEMPTEST predict didn't stick: ", Room.temp)
		elif phase == "react" and reacted != rnd:
			reacted = rnd
			await _wait(0.8)
			_key(KEY_3)  # gasp
			await _wait(1.0)
			await shot("react-" + role)
			if Room.temp.get("reacted") != "gasp":
				errors += 1
				print("TEMPTEST tap didn't stick: ", Room.temp)
		elif not seen.has(tag):
			await _wait(2.0 if phase == "read" else 1.5)
			if Room.phase() == phase:
				await shot(tag)
		await get_tree().process_frame

	var ok := Room.phase() == "gameOver" and errors == 0
	await _wait(2.5)
	await shot("zz-gameover")
	var players: Array = Room.view.get("players", [])
	print("TEMPTEST scores ", players.map(func(p): return "%s=%s" % [p.name, p.score]))
	print("TEMPTEST done ", "ok" if ok else "FAILED", " errors=", errors, " phase=", Room.phase())
	_quit(0 if ok else 1)


func shot(name: String) -> void:
	if seen.has(name):
		return
	seen[name] = true
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))
	print("TEMPTEST shot ", name, " phase=", Room.phase())


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout_s: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func _quit(code: int) -> void:
	if Room.in_room():
		Room.leave()
	await _wait(0.3)
	get_tree().quit(code)

