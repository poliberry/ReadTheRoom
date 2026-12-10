extends Node
## Drives the table extras (chat, emotes, Card Point extras, Write a card, Share) through a bots
## game and saves screenshots. The components are mounted the way the lobby and game should
## mount them: the lobby's chat on the lobby screen, the dock buttons in game.gd's slots.
## Run: RTR_SHOTS_DIR=<folder> tools/run_local.sh res://tools/extras_test.gd "" 600

var shots := OS.get_environment("RTR_SHOTS")
var _fails := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	if not Auth.signed_in():
		print("EXTRAS not signed in")
		return _quit(1)
	# Card Points to spend (the endpoint offline games report their winnings to)
	for i in 2:
		var r := await Api.post("/me/card-points", {"delta": 40})
		print("EXTRAS points: ", r.data)
	var err: String = await Room.create(false)
	if err:
		print("EXTRAS create failed: ", err)
		return _quit(1)
	for i in 3:
		await Room.add_bot()
	await _wait(1.5)
	await _lobby()
	await _game()
	print("EXTRAS done, failures=", _fails)
	_quit(1 if _fails else 0)


func _screen() -> Control:
	return get_tree().current_scene.get("_screen")


# ---------------------------------------------------------------- lobby


func _lobby() -> void:
	var lobby := _screen()
	var chat := ChatDock.new("lobby")
	lobby.add_child(chat)
	await _wait(0.5)
	await shot("01-lobby")
	chat.button.pressed.emit()
	await _wait(0.6)
	await shot("02-lobby-chat-open")
	chat._field.insert_text_at_caret("hello table")
	chat._field.text_changed.emit(chat._field.text)  # (typing emits this; inserting doesn't)
	await _wait(0.3)
	await shot("03-lobby-chat-typed")
	chat._send.pressed.emit()
	await _until(func(): return (Room.view.get("chat", []) as Array).any(func(m): return m.get("text") == "hello table"), 5)
	await _wait(0.8)
	await shot("04-lobby-chat-sent")
	_check(chat._field.text == "", "chat input cleared after sending")
	chat.button.pressed.emit()
	await _wait(0.3)
	_check(not chat.is_open, "chat closes")

	# Write a card, the way lobby.gd opens it
	var m = load("res://ui/write_card.gd").new()
	Nav.show_modal(m)
	await _wait(0.9)
	await shot("05-write-card")
	m._seg.select("prompt", true)
	m._box.text = "My therapist charges extra for _."
	m._on_text()
	await _wait(0.5)
	await shot("06-write-card-prompt")
	_check(not m._create.disabled, "create enabled for a valid prompt")
	var before: int = (Room.view.get("customCards", []) as Array).size()
	var pts := int(Room.me().get("cardPoints", 0))
	m._create.pressed.emit()
	await _until(func(): return (Room.view.get("customCards", []) as Array).size() > before, 5)
	await _wait(0.8)
	_check((Room.view.get("customCards", []) as Array).size() == before + 1, "custom card written")
	_check(int(Room.me().get("cardPoints", 0)) == pts - 10, "10 points spent")
	_check(not is_instance_valid(m) or m.is_queued_for_deletion(), "write card dialog closed")
	await shot("07-lobby-after-write")

	# both CardPointsButton looks, on paper and on the felt
	var layer := ColorRect.new()
	layer.color = UI.FELT
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var row := UI.hbox(24)
	row.position = Vector2(40, 40)
	var paper := UI.paper(16)
	paper.add_child(CardPointsButton.new())
	row.add_child(paper)
	row.add_child(CardPointsButton.new(true))
	row.add_child(ShareButton.new({"prompt": "x _", "answers": ["y"]}))
	row.add_child(ShareButton.new({"prompt": "x _", "answers": ["y"]}, ""))
	layer.add_child(row)
	get_tree().current_scene.add_child(layer)
	await _wait(0.5)
	await shot("08-buttons")
	layer.queue_free()


# ---------------------------------------------------------------- game


func _game() -> void:
	await Room.set_settings({"pointsToWin": 2})
	await Room.start()
	await _until(func(): return Room.phase() in ["submitting", "choosing"], 30)
	if Room.phase() == "choosing" and Room.is_judge():
		await _wait(1.0)
		await Room.choose_prompt(0)
	await _until(func(): return Room.phase() == "submitting", 40)
	await _wait(2.0)
	var game := _screen()
	var chat := ChatDock.new()
	var emote := EmoteButton.new()
	var extras := ExtrasButton.new()
	game.find_child("ChatSlot", true, false).add_child(chat)
	game.find_child("EmoteSlot", true, false).add_child(emote)
	game.find_child("ExtrasSlot", true, false).add_child(extras)
	await _wait(0.6)
	await shot("10-table")

	chat.button.pressed.emit()
	await _wait(0.6)
	await shot("11-hud-chat")
	chat.button.pressed.emit()

	emote.button.pressed.emit()
	await _wait(0.5)
	await shot("12-emote-pop")
	var first: Button = emote._pop.get_child(0).get_child(0)
	first.pressed.emit()
	await _until(func(): return (Room.view.get("emotes", []) as Array).any(func(e): return e.get("by") == Auth.my_id()), 5)
	await _wait(0.6)
	await shot("13-emote-sent")
	_check(not emote.is_open, "emote picker closes")

	# buying needs a round we're playing in; if we're judging this one, play on to the next
	var end_wait := Time.get_ticks_msec() + 90 * 1000
	while ExtrasButton.blocked("blank") != "" and Time.get_ticks_msec() < end_wait:
		await _step(false)
		await _wait(0.5)
	extras.button.pressed.emit()
	await _wait(0.5)
	await shot("14-extras")
	# the blank card: open its form, type, add
	extras._blank_open = true
	extras._rebuild()
	await _wait(0.4)
	await shot("15-extras-blank")
	var hand_before := Room.hand.size()
	var pts := int(Room.me().get("cardPoints", 0))
	extras._buy("blank", "A suspiciously wet sock")
	await _until(func(): return int(Room.me().get("cardPoints", 0)) == pts - 4, 5)
	await _wait(0.5)
	_check(Room.hand.size() == hand_before + 1, "blank card in hand")
	_check(not extras.is_open, "extras close after buying")
	await shot("16-blank-bought")
	# an effect for the whole table
	extras.button.pressed.emit()
	await _wait(0.3)
	await extras._play("confetti")
	await _wait(0.6)
	await shot("17-effect")
	_check(extras._cooling and not extras.is_open, "effect played, extras closed and cooling down")
	# a click anywhere else closes a pop-out (the web's useOutside)
	emote.button.pressed.emit()
	await _wait(0.3)
	_click(Vector2(900, 420))
	await _wait(0.3)
	_check(not emote.is_open, "click outside closes the emote picker")

	var m := WriteCardModal.new()
	Nav.show_modal(m)
	await _wait(0.9)
	await shot("18-write-ingame")
	m.close()
	await _wait(0.4)

	# play out the game; catch a bot's chat line peeking out beside the chat button
	var peeked := false
	var end := Time.get_ticks_msec() + 300 * 1000
	while Time.get_ticks_msec() < end and Room.phase() != "gameOver":
		await _step()
		if not peeked and is_instance_valid(chat._peek):
			peeked = true
			await _wait(0.5)
			await shot("19-peek")
			await _wait(5.5)
			await shot("20-unread")
			_check(chat.button._badge.visible, "unread badge after a bot's message")
			chat.button.pressed.emit()
			await _wait(0.6)
			await shot("21-hud-chat-bots")
			chat.button.pressed.emit()
		await _wait(0.5)
	_check(peeked, "a bot's message peeked out")
	if Room.phase() != "gameOver":
		print("EXTRAS game didn't end")
		_fails += 1
		return
	await _wait(2.5)
	game = _screen()
	_check(not extras.is_visible_in_tree() if is_instance_valid(extras) else true, "extras hidden at game over")
	for slot in game.find_children("ShareSlot", "", true, false):
		slot.add_child(ShareButton.new(slot.get_meta("round")))
	await _wait(0.6)
	await shot("22-results")
	var share: Array = game.find_children("ShareSlot", "", true, false)
	if share.size():
		share[0].get_child(0).pressed.emit()
		await _wait(2.5)
		await shot("23-shared")
	else:
		print("EXTRAS no ShareSlot at game over")


# ---------------------------------------------------------------- helpers


## One move of the game: pick a prompt or a winner as judge, or play our first card(s).
func _step(play := true) -> void:
	var ph := Room.phase()
	if ph == "choosing" and Room.is_judge():
		await Room.choose_prompt(0)
	elif play and ph == "submitting" and not Room.is_judge() and Room.submitted.is_empty() and Room.hand.size() and not Room.me().get("waiting", false):
		var pick := 1
		if Room.view.get("prompt") is Dictionary:
			pick = int(Room.view.prompt.get("pick", 1))
		await Room.submit(Room.hand.slice(0, pick).map(func(c): return c.id))
	elif ph == "judging" and Room.is_judge():
		await Room.judge(0)


func _check(ok: bool, what: String) -> void:
	print("EXTRAS %s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))
	print("EXTRAS shot ", name)


func _click(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)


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
