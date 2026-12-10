extends Node
## Drives a whole bots game to check the in-game HUD, saving screenshots of every phase: playing,
## the pause menu, choosing and judging (as a player and as the judge), the reveal, Card Point
## effects, game over and the leave confirmation.
## Run: RTR_SHOTS_DIR=/tmp/hud tools/run_local.sh res://tools/game_hud_test.gd "" 600

var shots := OS.get_environment("RTR_SHOTS")
var seen := {}
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	if not Auth.signed_in():
		print("HUDTEST not signed in")
		_quit(1)
		return
	# a short game: first to 2, quick reveals, bots that don't wait on the language model
	var err: String = await Room.create(false, {"pointsToWin": 2, "revealSeconds": 5, "smartBots": false})
	if err:
		print("HUDTEST create failed: ", err)
		_quit(1)
		return
	for i in 3:
		await Room.add_bot()
	await Room.start()
	await _until(func(): return Room.phase() not in ["", "lobby"], 30)
	print("HUDTEST started, phase=", Room.phase(), " points=", Room.view.get("settings", {}).get("pointsToWin"))

	var paused_once := false
	var fx_once := false
	var react_once := false
	var end := Time.get_ticks_msec() + 420 * 1000
	while Time.get_ticks_msec() < end:
		var phase := Room.phase()
		if phase == "gameOver":
			break
		if phase == "" or not Room.in_room():
			print("HUDTEST left the room unexpectedly")
			_quit(1)
			return
		var role := "judge" if Room.is_judge() else "player"
		var tag := "%s-%s" % [phase, role]
		if not seen.has(tag):
			await _wait(1.0 if phase == "judging" else 1.8)
			if Room.phase() != phase:
				continue
			await shot(tag)
		var me := Room.me()
		if phase == "submitting" and not Room.is_judge() and not me.get("submitted", false) and not me.get("waiting", false):
			if not paused_once:
				paused_once = true
				_key(KEY_ESCAPE)
				await _wait(0.9)
				await shot("50-pause")
				_key(KEY_ESCAPE)
				await _wait(0.5)
			var pick := 1
			if Room.view.get("prompt") is Dictionary:
				pick = int(Room.view.prompt.get("pick", 1))
			for i in pick:
				_key(KEY_1 + i)
				await _wait(0.3)
			await _wait(0.5)
			await shot("submitting-selected")
			_key(KEY_ENTER)
			await _wait(1.5)
			await shot("submitting-played")
		elif phase in ["choosing", "judging"] and Room.is_judge():
			_key(KEY_1)
			await _wait(0.8)
			await shot(phase + "-judge-picked")
			_key(KEY_ENTER)
			await _until(func(): return Room.phase() != phase, 10)
		elif phase == "judging" and not react_once and _game():
			# react to someone's card, and favourite it
			react_once = true
			var tags: Control = _game()._pile_tags
			var btn := _find_button(tags, func(b): return b.tooltip_text == "React")
			if btn:
				btn.pressed.emit()
				await _wait(0.8)
				await shot("55-react-picker")
				var laugh := _find_button(tags, func(b): return b.text == "😂")
				if laugh:
					laugh.pressed.emit()
				await _wait(0.5)
				var fav := _find_button(tags, func(b): return b.tooltip_text.begins_with("Favourite"))
				if fav:
					fav.pressed.emit()
				await _wait(1.5)
				await shot("56-reacted")
			else:
				print("HUDTEST no react button")
		elif phase == "judging" and not fx_once:
			fx_once = true
			# a Card Point effect, as if someone had bought it
			var game := _game()
			if game:
				game._effects.play_effect("fireworks", "Botty")
				game._effects.play_effect("confetti", "Botty")
				await _wait(1.2)
				await shot("60-effects")
		await _wait(0.6)

	if Room.phase() != "gameOver":
		print("HUDTEST no game over, phase=", Room.phase())
		_quit(1)
		return
	await _wait(2.5)
	await shot("90-gameover")
	print("HUDTEST winner=", Room.view.get("gameWinnerId"), " me=", Auth.my_id(), " rematch=", Room.view.get("rematch"))
	# rematch vote (only shows with two or more people; the host gets "Play again" instead)
	var game := _game()
	# the rematch vote needs two people: show it with a made-up second person who has voted
	if game:
		var v: Dictionary = Room.view.duplicate(true)
		v.players.append({"id": "fake-person", "name": "Pat", "isBot": false, "connected": true, "score": 0, "avatar": 5})
		v.rematch = ["fake-person"]
		game._results.update_view(v)
		await _wait(0.8)
		await shot("94-rematch-vote")
		game._results.update_view(Room.view)
	# pause over the results, then quit to the leave confirmation
	_key(KEY_ESCAPE)
	await _wait(0.9)
	await shot("91-pause-over-results")
	if game:
		game._pause.quit.emit()
		await _wait(0.9)
		await shot("92-confirm-leave")
	# reporting a player-written card
	if game:
		for m in Nav.modals():
			m.close()
		await _wait(0.5)
		game._show_modal(game.ReportModal.new("A card someone wrote"))
		await _wait(1.2)
		await shot("95-report")
		for m in Nav.modals():
			m.close()
	# the "67" easter egg
	NopeOverlay.nope(self, "six seven")
	await _wait(1.2)
	await shot("93-nope")
	print("HUDTEST done, errors=", errors, " fps=", Engine.get_frames_per_second())
	_quit(0)


func _find_button(root: Node, test: Callable) -> Button:
	for c in root.find_children("*", "Button", true, false):
		if c.is_visible_in_tree() and test.call(c):
			return c
	return null


func _game() -> Node:
	var main := get_tree().current_scene
	var s = main.get("_screen")
	return s if s and s.has_method("_render_dock") else null


func shot(name: String) -> void:
	if seen.has(name):
		return
	seen[name] = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))
	print("HUDTEST shot ", name, " phase=", Room.phase())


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
	if Room.in_room():
		Room.leave()
	await _wait(0.3)
	get_tree().quit(code)
