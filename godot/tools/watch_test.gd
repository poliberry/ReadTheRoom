extends Node
## Audience mode: starts a bots game, then watches it from the Watch screen through every phase,
## votes in judging, and checks a bad code shows the error page.
## Run: tools/run_local.sh res://tools/watch_test.gd /tmp/watch 400

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	if not Auth.signed_in():
		print("WATCHTEST not signed in")
		_quit(1)
		return

	# a bad code first: the error page
	Nav.go("watch", {"code": "ZZZZZ"})
	await _wait(3.0)
	await shot("00-bad-code")
	Nav.home()
	await _wait(0.5)

	var err: String = await Room.create(false, {"pointsToWin": 2, "revealSeconds": 6, "smartBots": false})
	if err:
		print("WATCHTEST create failed: ", err)
		_quit(1)
		return
	for i in 3:
		await Room.add_bot()
	var code := Room.code
	Nav.go("watch", {"code": code})
	await _wait(3.0)
	await shot("01-lobby")
	await Room.start()

	var seen := {}
	var voted := false
	var end := Time.get_ticks_msec() + 300 * 1000
	while Time.get_ticks_msec() < end:
		var phase := Room.phase()
		if phase == "":
			print("WATCHTEST room ended")
			break
		# the player's own seat still has to play (the bots do the rest)
		var me := Room.me()
		if phase == "submitting" and not Room.is_judge() and not me.get("submitted", false) and not me.get("waiting", false):
			var pick := 1
			if Room.view.get("prompt") is Dictionary:
				pick = int(Room.view.prompt.get("pick", 1))
			var ids := []
			for i in pick:
				ids.append(Room.hand[i].get("id") if Room.hand[i] is Dictionary else Room.hand[i])
			await Room.submit(ids)
		elif phase in ["choosing", "judging"] and Room.is_judge():
			await _wait(2.5)
			await shot("%02d-%s-judge" % [seen.size() + 2, phase])
			if phase == "choosing":
				await Room.choose_prompt(0)
			else:
				await Room.judge(0)
		if not seen.has(phase):
			seen[phase] = true
			await _wait(3.0)
			await shot("%02d-%s" % [seen.size() + 1, phase])
		if phase == "judging" and not voted and not Room.is_judge():
			var w := _watch()
			if w and w._snap.get("view", {}).get("phase") == "judging":
				voted = true
				w._send_vote(0)
				await _wait(1.5)
				await shot("%02d-voted" % (seen.size() + 2))
				print("WATCHTEST voted, my vote=", w._my_vote())
				if w._my_vote() != 0:
					errors += 1
		if phase == "gameOver":
			await _wait(3.5)
			await shot("90-gameover")
			break
		await _wait(0.4)
	print("WATCHTEST phases seen: ", seen.keys())
	var w2 := _watch()
	if w2 == null:
		print("WATCHTEST watch screen not showing")
		errors += 1
	await Room.leave()
	print("WATCHTEST done errors=%d" % errors)
	_quit(0 if errors == 0 else 1)


func _watch() -> Node:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with("screens/watch.gd"):
			return n
	return null


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))
	print("WATCHTEST shot ", name)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _quit(code: int) -> void:
	get_tree().quit(code)
