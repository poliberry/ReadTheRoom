extends Node
## The whole game, start to finish: every page and dialog, then a full game against bots, filmed.
## Every frame of the game is checked for cards passing through each other or the table (a card's
## edge crossing another card's face, a corner dipping under the felt); each kind of clash is
## printed once with its frame saved as clip-<n>.png. Screens are saved as <n>-<name>.png and the
## moving frames (half size) under film/. Run with RTR_GODOT_ARGS="--fixed-fps 30" so every frame
## is 1/30 s of game time:
##   RTR_GODOT_ARGS="--fixed-fps 30" tools/run_local.sh res://tools/walkthrough.gd /tmp/rtr-walk 900
## RTR_BOTS (default 3) sets the bots, RTR_ONLY=screens|game runs one half.

var shots := OS.get_environment("RTR_SHOTS")
var _n := 0
var _filming := false
var _frame := 0
var _clips := {}  ## "kind/kind" -> times seen
var _clip_shots := 0
var _phase := ""
var errors := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots.path_join("film"))
	await _until(func(): return Auth.status != Auth.Status.LOADING, 15)
	await _wait(1.5)
	if not Auth.signed_in():
		print("WALK not signed in")
		return _quit(1)
	var only := OS.get_environment("RTR_ONLY")
	if only == "" or only == "screens":
		await _screens()
	if only == "" or only == "game":
		await _game()
	print("WALK clashes: ", _clips if _clips else "none")
	print("WALK done, errors=", errors)
	_quit(0)


# ---------------------------------------------------------------- pages and dialogs


func _screens() -> void:
	await shot("home")
	var home: Node = _screen()
	home._create()
	await _wait(0.8)
	await shot("home-create-room")
	_top().close()
	await _wait(0.5)
	home._join()
	await _wait(0.8)
	await shot("home-join-code")
	_top().close()
	await _wait(0.5)
	for o in ["settings", "help", "profile", "hall"]:
		Nav.open(o)
		await _wait(1.5)
		await shot("overlay-" + o)
		if o == "settings":
			var m: Node = _top()
			for tab in ["look", "graphics", "gameplay", "system"]:
				m.show_tab(tab)
				await _wait(0.6)
				await shot("overlay-settings-" + tab)
		_top().close()
		await _wait(0.6)
	for p in ["rooms", "packs", "soundpacks"]:
		Nav.go(p)
		await _wait(2.0)
		await shot("page-" + p)
		Nav.home()
		await _wait(1.0)


# ---------------------------------------------------------------- a whole game


func _game() -> void:
	var err: String = await Room.create(false)
	if err:
		print("WALK create failed: ", err)
		errors += 1
		return
	await _wait(1.0)
	await shot("lobby-alone")
	var bots := int(OS.get_environment("RTR_BOTS")) if OS.get_environment("RTR_BOTS") else 3
	for i in bots:
		await Room.add_bot()
	Room.set_settings({"pointsToWin": 2})
	await _wait(1.5)
	await shot("lobby-bots")
	_filming = true
	await Room.start()
	var seen := {}
	var rounds := 0
	var end := Time.get_ticks_msec() + 600 * 1000
	while Time.get_ticks_msec() < end and Room.phase() != "gameOver":
		var ph := Room.phase()
		var r := int(Room.view.get("round", 0))
		var tag := "r%d-%s" % [r, ph]
		_phase = tag
		if not seen.has(tag):
			seen[tag] = true
			rounds = maxi(rounds, r)
			await _wait(1.6)  # let the cards land
			await shot(tag + ("-judge" if Room.is_judge() else ""))
			# act as a player would, with the keys
			if ph == "choosing" and Room.is_judge():
				_key(KEY_2)
				await _wait(0.6)
				await shot(tag + "-picked")
				_key(KEY_ENTER)
			elif ph == "submitting" and not Room.is_judge():
				_key(KEY_1)
				await _wait(0.7)
				await shot(tag + "-selected")
				_key(KEY_ENTER)
				await _wait(1.2)
				await shot(tag + "-played")
			elif ph == "judging" and Room.is_judge():
				_key(KEY_1)
				await _wait(0.7)
				await shot(tag + "-picked")
				_key(KEY_ENTER)
			elif ph == "reveal" and r == 1:
				_key(KEY_ESCAPE)  # the pause menu, once
				await _wait(0.8)
				await shot(tag + "-pause")
				_key(KEY_ESCAPE)
		await get_tree().process_frame
	_phase = "gameOver"
	await _wait(2.5)
	await shot("game-over")
	_filming = false
	print("WALK game over after %d rounds, phase=%s" % [rounds, Room.phase()])
	if Room.phase() != "gameOver":
		errors += 1


# ---------------------------------------------------------------- filming and the clash check


func _process(_delta: float) -> void:
	if not _filming:
		return
	_frame += 1
	var t: Node = _table()
	if not t:
		return
	var cards: Array = []
	for c in t.get_children():
		if c is Card3D and c.visible and c._body:
			cards.append(c)
	var moving := false
	var quads := []
	for c: Card3D in cards:
		if c._vel.length() > 0.05 or c._spin.length() > 0.05:
			moving = true
		var b: Transform3D = c._body.global_transform
		quads.append([b * Vector3(-0.5, -0.7, 0), b * Vector3(0.5, -0.7, 0), b * Vector3(0.5, 0.7, 0), b * Vector3(-0.5, 0.7, 0)])
	var found := []
	for i in cards.size():
		# a corner under the felt (cards rest at y 0.02 or above; the felt is at 0.005)
		var low := INF
		for p: Vector3 in quads[i]:
			low = minf(low, p.y)
		if low < -0.01 and _near_table(quads[i]):
			found.append(["%s/felt" % _kind(cards[i].key), cards[i].key, "", low])
		for j in range(i + 1, cards.size()):
			if _cross(quads[i], quads[j]) or _cross(quads[j], quads[i]):
				var ka := _kind(cards[i].key)
				var kb := _kind(cards[j].key)
				var pair := "%s/%s" % [ka, kb] if ka <= kb else "%s/%s" % [kb, ka]
				found.append([pair, cards[i].key, cards[j].key, 0.0])
	for f in found:
		var what: String = "%s@%s" % [f[0], _phase]
		_clips[what] = int(_clips.get(what, 0)) + 1
		if _clips[what] == 1:
			print("WALK clash %s frame %d: %s x %s %s" % [what, _frame, f[1], f[2], ("y=%.3f" % f[3]) if f[3] else ""])
			if _clip_shots < 40:
				_clip_shots += 1
				var name := "clip-%02d-%s" % [_clip_shots, what.replace("/", "-").replace("@", "-")]
				_save_after_draw(shots.path_join(name + ".png"), false)
	if moving and _frame % 3 == 0:
		_save_after_draw(shots.path_join("film/%05d-%s.jpg" % [_frame, _phase]), true)


## Does an edge of quad a pass through the face of quad b?
func _cross(a: Array, b: Array) -> bool:
	var o: Vector3 = b[0]
	var u: Vector3 = b[1] - b[0]
	var v: Vector3 = b[3] - b[0]
	var n := u.cross(v)
	if n.length_squared() < 1e-10:
		return false
	n = n.normalized()
	var uu := u.length_squared()
	var vv := v.length_squared()
	for k in 4:
		var p0: Vector3 = a[k]
		var p1: Vector3 = a[(k + 1) % 4]
		var d0 := (p0 - o).dot(n)
		var d1 := (p1 - o).dot(n)
		# a real crossing, not two cards lying a hair apart
		if d0 * d1 >= 0 or absf(d0) < 0.004 or absf(d1) < 0.004:
			continue
		var p := p0 + (p1 - p0) * (d0 / (d0 - d1))
		var s := (p - o).dot(u) / uu
		var t := (p - o).dot(v) / vv
		if s > 0.04 and s < 0.96 and t > 0.03 and t < 0.97:  # inside, clear of the rounded corners
			return true
	return false


func _near_table(q: Array) -> bool:
	for p: Vector3 in q:
		if Vector2(p.x, p.z).length() < 6.2:
			return true
	return false


func _kind(key: String) -> String:
	for k in ["seat", "pile", "choice", "prompt"]:
		if key.begins_with(k + "-"):
			return k
	return "hand" if key.contains(":") or key.length() > 12 else key


func _save_after_draw(path: String, small: bool) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if small:
		img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_BILINEAR)
		img.save_jpg(path, 0.8)
	else:
		img.save_png(path)


func _table() -> Node:
	var s: Node = _screen()
	return s.get("_table") if s else null


func _screen() -> Node:
	return get_tree().current_scene.get("_screen")


func _top() -> Node:
	var ms: Array = Nav.modals()
	return ms[ms.size() - 1] if ms else null


func shot(name: String) -> void:
	_n += 1
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("%02d-%s.png" % [_n, name]))
	print("WALK shot ", name)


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
