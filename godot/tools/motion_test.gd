extends Node
## Films the cards moving: a hand dealt from the deck, a card picked and played, the hand
## reshuffling. Saves a frame every few ticks and checks that every card settles exactly on
## its pose with no tip left over. Run with RTR_GODOT_ARGS="--fixed-fps 30" so each frame is
## 1/30 s of game time however slowly the test machine draws. RTR_CALM=1 turns on Reduce motion.

var _shots := ""
var _frame := 0
var _errors := 0


func _ready() -> void:
	_shots = OS.get_environment("RTR_SHOTS")
	DirAccess.make_dir_recursive_absolute(_shots)
	var was: Variant = Prefs.get_value("reduceMotion")
	Prefs.set_value("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	var main := get_parent()
	for c in main.get_children():
		if c != self and c is CanvasItem:
			c.visible = false
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.add_child(vpc)
	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vpc.add_child(vp)
	var t := Table3D.new()
	vp.add_child(t)
	await get_tree().process_frame
	var view := {"phase": "submitting", "round": 1, "players": [], "prompt": {"id": "p", "text": "My dating profile says I love hiking, but what I really love is _.", "pick": 1, "packId": "base"},
		"submissions": [{"cards": null}, {"cards": null}], "packNames": {"base": "Base pack"}, "czarId": "x"}
	var hand := []
	for s in ["A tech CEO's shirtless sauna podcast.", "Ripped pants during a wedding dance.", "Being the only one who showed up in costume.", "The garter toss.", "A dorm room that smells like feet and ramen.", "Microdosing."]:
		hand.append({"id": s.md5_text(), "text": s, "packId": "base"})
	# dealt from the deck
	t.show_state(view, hand, "me", [], [], -1)
	await _film("deal", 45)
	await _check_settled(t, "deal", 45)
	# one picked (it rises and glows), then played onto the pile
	t.show_state(view, hand, "me", [], [hand[2].id], -1)
	await _film("pick", 24)
	await _check_settled(t, "pick", 30)
	var played := view.duplicate(true)
	played.submissions = [{"cards": null}, {"cards": null}, {"cards": null}]
	var rest := hand.duplicate()
	rest.remove_at(2)
	t.show_state(played, rest, "me", [hand[2]], [], -1)
	await _film("play", 36)
	await _check_settled(t, "play", 45)
	print("MOTION done, errors=%d" % _errors)
	Prefs.set_value("reduceMotion", was)  # (Prefs are saved: leave the player's setting as it was)
	get_tree().quit()


## n frames, keeping every third one.
func _film(name: String, n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw
		if i % 3 == 0:
			get_viewport().get_texture().get_image().save_png(_shots.path_join("%s-%02d.png" % [name, i / 3]))
		_frame += 1


## Gives the cards more time, then every one must sit on its pose: no drift, no tip.
func _check_settled(t: Table3D, name: String, extra: int) -> void:
	for i in extra:
		await get_tree().process_frame
	var worst := 0.0
	var worst_turn := 0.0
	var worst_lean := 0.0
	for c in t.get_children():
		if not c is Card3D:
			continue
		var card: Card3D = c
		if not card.global_transform.origin.is_finite():
			_errors += 1
			print("MOTION ", name, " card ", card.key, " position is not a number")
			continue
		var off := card.global_transform.origin.distance_to(card._goal().origin)
		if off > 0.003:
			print("MOTION ", name, " card ", card.key.left(8), " off ", off, " hover=", card._hover, " vel=", card._vel.length())
		worst = maxf(worst, off)
		var a := Quaternion(card.global_transform.basis.orthonormalized())
		var b := Quaternion(card._goal().basis.orthonormalized())
		if a.angle_to(b) > 0.004:
			print("MOTION ", name, " card ", card.key.left(8), " turned ", a.angle_to(b), " spin=", card._spin.length(), " a=", a, " b=", b)
		worst_turn = maxf(worst_turn, a.angle_to(b))
		worst_lean = maxf(worst_lean, card._lean.length())
	print("MOTION %s settled: off by %.4f, turned %.4f rad, tipped %.4f rad" % [name, worst, worst_turn, worst_lean])
	if worst > 0.003 or worst_turn > 0.004 or worst_lean > 0.004:
		_errors += 1
