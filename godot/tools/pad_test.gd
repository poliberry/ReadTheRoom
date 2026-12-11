extends Node
## Controller support: plays a bots game with simulated controller buttons only (Input.parse_input_event),
## checking each step did what it should and saving screenshots: the card cursor and button hints,
## picking and playing, the judge's choice and crown, the emoji picker, favourites, pause, the action
## bar, chat, and the settings and help overlays with the glyphs. Then the same hints in PlayStation
## and keyboard prompts.
## Run: tools/run_local.sh res://tools/pad_test.gd /tmp/pad 420

var shots := OS.get_environment("RTR_SHOTS")
var errors := 0
var done := {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	Room.failed.connect(func(m): print("PAD room failed: ", m))
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.0)
	if not Auth.signed_in():
		print("PAD not signed in")
		_quit(1)
		return
	# the menus first: a button press focuses the home screen's first button
	await _btn(JOY_BUTTON_DPAD_DOWN)
	await _wait(0.3)
	_check(Pad.last_input == "pad", "a button press makes the controller the input")
	_check(Pad.style() == "xbox", "an unnamed pad shows Xbox prompts (got %s)" % Pad.style())
	var f := get_viewport().gui_get_focus_owner()
	_check(f != null, "the home screen has a focused control")
	await shot("00-home-focus")

	var err: String = await Room.create(false, {"pointsToWin": 2, "revealSeconds": 5, "smartBots": false})
	if err:
		print("PAD create failed: ", err)
		_quit(1)
		return
	for i in 3:
		await Room.add_bot()
	await Room.start()
	await _until(func(): return Room.phase() not in ["", "lobby"], 30)
	await _wait(1.0)
	await _btn(JOY_BUTTON_DPAD_LEFT)  # (the lobby's mouse moves don't count: back on the pad)
	var end := Time.get_ticks_msec() + 300 * 1000
	while Time.get_ticks_msec() < end and Room.phase() != "gameOver":
		var g: Node = Nav.screen
		if g == null or not g.has_method("pad_focus_root"):
			await _wait(0.5)
			continue
		var phase := Room.phase()
		var me := Room.me()
		if phase == "submitting" and not Room.is_judge() and not me.get("submitted", false) and not me.get("waiting", false):
			await _play(g)
		elif phase == "choosing" and Room.is_judge():
			await _wait(1.5)
			await _btn(JOY_BUTTON_DPAD_RIGHT)
			await _wait(0.4)
			_check(g._judge_pick >= 0, "the d-pad moves the judge's prompt choice")
			if not done.has("choose"):
				done.choose = true
				await shot("20-choose")
			await _btn(JOY_BUTTON_Y)
			await _until(func(): return Room.phase() != "choosing", 10)
			_check(Room.phase() != "choosing", "Y uses the prompt")
		elif phase == "judging" and Room.is_judge():
			await _wait(2.0)
			await _btn(JOY_BUTTON_DPAD_RIGHT)
			await _btn(JOY_BUTTON_DPAD_RIGHT)
			await _wait(0.4)
			_check(g._judge_pick == 1, "two d-pad presses pick the second play (got %d)" % g._judge_pick)
			if not done.has("crown"):
				done.crown = true
				await shot("30-judge")
			await _btn(JOY_BUTTON_Y)
			await _until(func(): return Room.phase() != "judging", 10)
			_check(Room.phase() != "judging", "Y crowns")
		elif phase == "judging" and not done.has("react"):
			done.react = true
			await _wait(2.0)
			await _react(g)
		elif phase == "submitting" and not done.has("menus"):
			done.menus = true
			await _menus(g)
		else:
			await _wait(0.4)
	print("PAD reached ", Room.phase())
	await _wait(2.5)
	if Room.phase() == "gameOver":
		var g: Node = Nav.screen
		await _wait(1.0)
		var fo := get_viewport().gui_get_focus_owner()
		_check(fo != null and g._results.is_ancestor_of(fo), "game over: the results take the focus")
		await shot("80-results")
	# glyphs in the other styles
	Prefs.set_value("buttonPrompts", "playstation")
	await _wait(0.3)
	_check(Pad.style() == "playstation", "the setting pins PlayStation prompts")
	Nav.open("help")
	await _wait(1.0)
	await shot("90-help")
	for m in Nav.modals():
		m.close()
	await _wait(0.5)
	Nav.open("settings")
	await _wait(0.6)
	var s: Node = Nav.modals()[-1]
	s.show_tab("gameplay")
	await _wait(0.6)
	await shot("91-settings")
	Prefs.set_value("buttonPrompts", "auto")
	print("PAD done, errors=%d" % errors)
	_quit(1 if errors else 0)


## Your turn: move the cursor, pick with A, play with Y.
func _play(g: Node) -> void:
	await _wait(1.6)
	var pick: int = g._pick_count()
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _wait(0.5)
	_check(g._cursor == 1, "two presses put the cursor on the second card (got %d)" % g._cursor)
	_check(g._cursor_mark.visible, "the cursor ring shows")
	_check(g._controls.visible and g._controls.get_child_count() > 0, "the button hints show")
	if not done.has("cursor"):
		done.cursor = true
		await shot("10-cursor")
	for i in pick:
		await _btn(JOY_BUTTON_A)
		if i < pick - 1:
			await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _wait(0.4)
	_check(g._selected.size() == pick, "A picked %d card(s) (got %d)" % [pick, g._selected.size()])
	if not done.has("picked"):
		done.picked = true
		await shot("11-picked")
		# B clears the pick, A picks again
		await _btn(JOY_BUTTON_B)
		await _wait(0.2)
		_check(g._selected.is_empty(), "B clears the pick")
		for i in pick:
			await _btn(JOY_BUTTON_A)
			if i < pick - 1:
				await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _btn(JOY_BUTTON_Y)
	await _until(func(): return Room.me().get("submitted", false), 10)
	_check(Room.me().get("submitted", false), "Y plays the cards")


## Someone else judging: the emoji picker on LB, closed with B; a favourite on X.
func _react(g: Node) -> void:
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _wait(0.3)
	var t: Variant = g._cursor_target()
	_check(t != null and t.kind == "pile", "the cursor moves over the played cards")
	# your own play can't take reactions: move off it
	for i in 4:
		if g._pile_tags._reactable.has(int(g._cursor_target().index)):
			break
		await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _btn(JOY_BUTTON_LEFT_SHOULDER)
	await _wait(0.5)
	var picker: Control = g._pile_tags.picker()
	_check(picker != null, "LB opens the emoji picker")
	var fo := get_viewport().gui_get_focus_owner()
	_check(picker != null and fo != null and picker.is_ancestor_of(fo), "the picker takes the focus")
	await shot("40-picker")
	await _btn(JOY_BUTTON_B)
	await _wait(0.4)
	_check(g._pile_tags.picker() == null, "B closes the picker")
	_check(Room.paused == false, "B didn't pause")
	# (the bot judge may already have crowned: check the button asks for the favourite)
	var asked := [-1]
	var on_fav := func(i: int): asked[0] = i
	g._pile_tags.favourite.connect(on_fav)
	var want := int(g._cursor_target().index)
	await _btn(JOY_BUTTON_X)
	await _wait(1.0)
	g._pile_tags.favourite.disconnect(on_fav)
	_check(asked[0] == want, "X favourites the play under the cursor (asked %d, cursor on %d)" % [asked[0], want])
	await shot("41-favourite")


## Pause (Menu / B), the action bar (View), chat (RB).
func _menus(g: Node) -> void:
	await _btn(JOY_BUTTON_START)
	await _wait(0.6)
	_check(Room.paused, "Menu pauses")
	var fo := get_viewport().gui_get_focus_owner()
	_check(fo != null and g._pause.is_ancestor_of(fo), "the pause menu takes the focus")
	await shot("50-pause")
	await _btn(JOY_BUTTON_B)
	await _wait(0.4)
	_check(not Room.paused, "B resumes")
	await _btn(JOY_BUTTON_BACK)
	await _wait(0.4)
	_check(g._hud_mode, "View goes to the action bar")
	fo = get_viewport().gui_get_focus_owner()
	_check(fo != null and g._top_left.is_ancestor_of(fo), "the action bar takes the focus")
	var first := fo
	await _btn(JOY_BUTTON_DPAD_RIGHT)
	await _wait(0.2)
	_check(get_viewport().gui_get_focus_owner() != first, "the d-pad moves along the action bar")
	await shot("60-hud")
	await _btn(JOY_BUTTON_B)
	await _wait(0.3)
	_check(not g._hud_mode, "B goes back to the cards")
	await _btn(JOY_BUTTON_RIGHT_SHOULDER)
	await _wait(0.6)
	var chat: DockPop = g._chat_slot.get_child(0)
	_check(chat.is_open, "RB opens the chat")
	await shot("70-chat")
	await _btn(JOY_BUTTON_B)
	await _wait(0.4)
	_check(not chat.is_open, "B closes the chat")
	await _wait(0.2)
	_check(not g._hud_mode, "closing the chat goes back to the cards")


func _btn(b: int) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = true
	e.device = 0
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame
	var r := InputEventJoypadButton.new()
	r.button_index = b
	r.pressed = false
	r.device = 0
	Input.parse_input_event(r)
	await get_tree().process_frame
	await get_tree().process_frame


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PAD ok   ", what)
	else:
		errors += 1
		print("PAD FAIL ", what)


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _until(cond: Callable, timeout: float) -> void:
	var end := Time.get_ticks_msec() + timeout * 1000
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _quit(code: int) -> void:
	if Room.in_room():
		Room.leave()
	await _wait(0.5)
	get_tree().quit(code)
