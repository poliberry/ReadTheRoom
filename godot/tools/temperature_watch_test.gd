extends Node
## Room Temperature from the audience: starts a game against bots, watches it from the Watch
## screen, taps along at the React and checks the Read shows the audience's counts. Also opens
## the Home screen's Room Temperature tile and its Create room picker.
## Run: tools/run_local.sh res://tools/temperature_watch_test.gd /tmp/temp-watch 300

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.5)
	if not Auth.signed_in():
		print("TWATCH not signed in")
		_quit(1)
		return
	await shot("00-home")
	# the tile's Create room opens the picker on Room Temperature
	var home := _screen("screens/home.gd")
	if home:
		home._create("temperature")
		await _wait(1.0)
		await shot("01-create-temperature")
		for m in Nav.modals():
			m.close()
		await _wait(0.6)

	var err: String = await Room.create(false, {"mode": "temperature", "pointsToWin": 3, "smartBots": false})
	if err:
		print("TWATCH create failed: ", err)
		_quit(1)
		return
	await _wait(1.0)
	await shot("02-lobby")
	Nav.go("watch", {"code": Room.code})
	await _wait(2.5)
	await Room.start()

	var seen := {}
	var tapped := -1
	var read_ok := false
	var end := Time.get_ticks_msec() + 220 * 1000
	while Time.get_ticks_msec() < end:
		var phase := Room.phase()
		if phase == "":
			print("TWATCH room ended")
			break
		var rnd := int(Room.view.get("round", 0))
		# our own seat still plays: a line when we're the spotlight, a prediction and a tap
		var choices: Array = Room.temp.get("choices", []) if Room.temp.get("choices") is Array else []
		if phase == "pitch" and not choices.is_empty():
			var pick := int(choices[0].get("pick", 1))
			await Room.pitch(0, Room.hand.slice(0, pick).map(func(c): return c.id))
		elif phase == "predict" and Room.temp.get("predicted") == null:
			await Room.predict("laugh")
		elif phase == "react" and Room.temp.get("reacted") == null:
			await Room.tap("groan")
		var w := _screen("screens/watch.gd")
		var wphase := str(w._snap.get("view", {}).get("phase", "")) if w else ""
		if wphase == "react" and tapped != rnd:
			tapped = rnd
			w._send_tap("gasp")
			await _wait(1.2)
			await shot("%02d-tapped" % (seen.size() + 3))
			if w._my_tap() != "gasp":
				errors += 1
				print("TWATCH tap didn't stick")
		if wphase != "" and not seen.has(wphase):
			seen[wphase] = true
			await _wait(1.5)
			await shot("%02d-%s" % [seen.size() + 3, wphase])
		if wphase == "read" and w:
			var tv: Dictionary = w._snap.view.get("temperature", {})
			if tv.get("crowdCounts") is Dictionary and int(tv.crowdCounts.get("gasp", 0)) >= 1:
				read_ok = true
		if phase == "gameOver":
			await _wait(3.0)
			await shot("90-gameover")
			break
		await _wait(0.4)
	print("TWATCH phases seen: ", seen.keys(), " audience gasp counted=", read_ok)
	if not read_ok:
		errors += 1
	for p in ["pitch", "predict", "react", "read"]:
		if not seen.has(p):
			errors += 1
			print("TWATCH never saw ", p)
	await Room.leave()
	print("TWATCH done errors=%d" % errors)
	_quit(0 if errors == 0 else 1)


func _screen(path: String) -> Node:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with(path):
			return n
	return null


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))
	print("TWATCH shot ", name)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _quit(code: int) -> void:
	get_tree().quit(code)
