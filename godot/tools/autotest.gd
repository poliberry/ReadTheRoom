extends Node
## Drives the game through a bots match and saves screenshots, for automated checks.
## Run with RTR_AUTOTEST=res://tools/autotest.gd and RTR_SHOTS=<folder> (see tools/README.md).

var shots := OS.get_environment("RTR_SHOTS")


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	await shot("01-home")
	if not Auth.signed_in():
		print("AUTOTEST not signed in")
		return _quit(1)
	var err: String = await Room.create(false)
	if err:
		print("AUTOTEST create failed: ", err)
		return _quit(1)
	for i in 3:
		await Room.add_bot()
	await _wait(1.0)
	await shot("02-lobby")
	await Room.start()
	# the judge may be us (choose a prompt) or a bot
	var ok: bool = await _until(func(): return Room.phase() in ["submitting", "choosing"], 30)
	print("AUTOTEST phase after start: ", Room.phase(), " ok=", ok)
	if Room.phase() == "choosing":
		await _wait(1.5)
		await shot("03-choosing")
		if Room.is_judge():
			await Room.choose_prompt(0)
	await _until(func(): return Room.phase() == "submitting", 40)
	await _wait(1.5)
	await shot("04-table")
	if not Room.is_judge():
		_key(KEY_1)
		await _wait(0.8)
		await shot("05-selected")
		_key(KEY_ENTER)
		await _wait(1.5)
		await shot("06-played")
	await _until(func(): return Room.phase() in ["judging", "reveal"], 90)
	await _wait(1.5)
	await shot("07-judging")
	if Room.is_judge() and Room.phase() == "judging":
		_key(KEY_1)
		await _wait(0.5)
		_key(KEY_ENTER)
	await _until(func(): return Room.phase() == "reveal", 90)
	await _wait(1.5)
	await shot("08-reveal")
	print("AUTOTEST done, phase=", Room.phase(), " fps=", Engine.get_frames_per_second())
	_quit(0)


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))
	print("AUTOTEST shot ", name)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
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
	await _wait(0.2)
	get_tree().quit(code)
