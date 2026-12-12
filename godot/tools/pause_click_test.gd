extends Node
## The pause button opens the pause menu when clicked with the mouse (not only with Esc), in a
## classic game and in Room Temperature, and the pause menu's End game (and its confirm) ends the
## game for everyone with nobody winning.
## Run: tools/run_local.sh res://tools/pause_click_test.gd /tmp/pause 300

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	for mode in ["classic", "temperature"]:
		var err: String = await Room.create(false, {"mode": mode, "smartBots": false})
		if err:
			print("PAUSETEST create failed: ", err)
			_quit(1)
			return
		if mode == "classic":
			for i in 3:
				await Room.add_bot()
		await Room.start()
		await _until(func(): return Room.phase() not in ["", "lobby"], 20)
		await _wait(2.5)
		var game := _screen("screens/game.gd")
		var button: Control = game._top_left.get_child(0)
		var at := button.get_global_rect().get_center()
		_move(at)
		await _wait(0.3)
		var hovered := get_viewport().gui_get_hovered_control()
		print("PAUSETEST %s: button at %s, under the pointer: %s (%s)" % [mode, at, hovered, hovered.get_path() if hovered else ""])
		await _click(at)
		await _wait(0.8)
		await shot("%s-paused" % mode)
		print("PAUSETEST %s: paused after a click = %s" % [mode, Room.paused])
		if not Room.paused:
			errors += 1
		# End game (the host's): from the pause menu, then its confirm, both clicked
		var end := _button("End game", game._pause)
		if end == null:
			print("PAUSETEST %s: no End game button" % mode)
			errors += 1
		else:
			await _click(end.get_global_rect().get_center())
			await _wait(0.8)
			await shot("%s-end-confirm" % mode)
			var sure := _button("End game", Nav.modals()[0] if not Nav.modals().is_empty() else null)
			if sure == null:
				print("PAUSETEST %s: no confirm" % mode)
				errors += 1
			else:
				await _click(sure.get_global_rect().get_center())
				await _until(func(): return Room.phase() == "gameOver", 10)
				await _wait(2.0)
				await shot("%s-ended" % mode)
				var ok: bool = Room.phase() == "gameOver" and Room.view.get("endedEarly", false) and Room.view.get("gameWinnerId") == null and not Room.paused
				print("PAUSETEST %s: ended early = %s (phase %s)" % [mode, ok, Room.phase()])
				if not ok:
					errors += 1
		await Room.leave()
		await _until(func(): return not Room.in_room(), 10)
		await _wait(1.5)
	print("PAUSETEST done errors=%d" % errors)
	_quit(0 if errors == 0 else 1)


func _move(at: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	Input.parse_input_event(m)


func _click(at: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = pressed
		Input.parse_input_event(e)
		await get_tree().process_frame


func _button(text: String, under: Node) -> Button:
	if under == null:
		return null
	for b in under.find_children("*", "Button", true, false):
		if str(b.text).to_lower() == text.to_lower() and b.is_visible_in_tree():
			return b
	return null


func _screen(path: String) -> Node:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with(path):
			return n
	return null


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func _quit(code: int) -> void:
	get_tree().quit(code)
