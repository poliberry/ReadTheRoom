extends Node
## Stages the 3D table for look-dev screenshots, with no server: a settled round in play (seats,
## a pile, the prompt, your hand), a hand card under the pointer, the judging row and the reveal.
## RTR_SHOTS is the folder, RTR_TAG a prefix for the file names ("before", "after"...),
## RTR_THEME a table theme to shoot in, RTR_QUALITY low | medium | high, RTR_CALM=1 Reduce motion,
## RTR_ONLY=table stops after the first shot.
##   RTR_AUTOTEST=res://tools/room3d_test.gd RTR_SHOTS=/tmp/shots RTR_TAG=after \
##   xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot --fixed-fps 30

var _shots := ""
var _tag := ""
var _vp: SubViewport
var _t: Table3D


func _ready() -> void:
	_shots = OS.get_environment("RTR_SHOTS")
	_tag = OS.get_environment("RTR_TAG")
	DirAccess.make_dir_recursive_absolute(_shots)
	var keep := {}
	for k in ["reduceMotion", "tableTheme", "quality", "cardTheme"]:
		keep[k] = Prefs.get_value(k)
	Prefs.set_value("reduceMotion", OS.get_environment("RTR_CALM") == "1")
	Prefs.set_value("cardTheme", "classic")
	Prefs.set_value("tableTheme", OS.get_environment("RTR_THEME") if OS.get_environment("RTR_THEME") else "navy")
	Prefs.set_value("quality", OS.get_environment("RTR_QUALITY") if OS.get_environment("RTR_QUALITY") else "high")
	var main := get_parent()
	for c in main.get_children():
		if c != self and c is CanvasItem:
			c.visible = false
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.add_child(vpc)
	_vp = SubViewport.new()
	_vp.own_world_3d = true  # not the menu backdrop's world (its cards and lamp would join the table's)
	var q: String = Prefs.get_value("quality")
	_vp.msaa_3d = Viewport.MSAA_4X if q == "high" else (Viewport.MSAA_2X if q == "medium" else Viewport.MSAA_DISABLED)
	vpc.add_child(_vp)
	_t = Table3D.new()
	_vp.add_child(_t)
	await get_tree().process_frame

	var names := ["Priya", "Marcus", "Jo", "Sam"]
	var players := [{"id": "me", "name": "You", "submitted": false}]
	for i in names.size():
		players.append({"id": "p%d" % i, "name": names[i], "submitted": i < 3})
	var view := {"phase": "submitting", "round": 3, "players": players, "settings": {"handSize": 7},
		"prompt": {"id": "p", "text": "My dating profile says I love hiking, but what I really love is _.", "pick": 1, "packId": "base"},
		"submissions": [{"cards": null}, {"cards": null}, {"cards": null}], "packNames": {"base": "Base pack"}, "czarId": "p3",
		"promptsLeft": 70, "responsesLeft": 52}
	var hand := []
	for s in ["A tech CEO's shirtless sauna podcast.", "Ripped pants during a wedding dance.", "Being the only one who showed up in costume.", "The garter toss.", "A dorm room that smells like feet and ramen.", "Microdosing.", "An inflatable T. rex costume."]:
		hand.append({"id": s.md5_text(), "text": s, "packId": "base"})

	# a round in play, everything at rest
	_t.show_state(view, hand, "me", [], [], -1)
	await _frames(75)
	await _shot("1-table")
	if OS.get_environment("RTR_ONLY") == "table":
		return _done(keep)

	# the pointer on a hand card (it lifts, the hand parts, the card tips toward the pointer)
	var key: String = hand[4].id
	var at: Vector2 = _t.card_screen_rect(key).get_center() + Vector2(72, -105)
	_point(at)
	var card: Card3D = _t._cards[key]
	card._set_hover(true)
	await _frames(40)
	await _shot("2-hover")
	card._set_hover(false)
	_point(Vector2(-1, -1))
	await _frames(20)

	# the pointer off to one side: the camera leans with it
	_point(Vector2(1180, 240))
	await _frames(50)
	await _shot("3-parallax")
	_point(Vector2(-1, -1))
	await _frames(30)

	# judging: everyone's answers held up
	var answers := ["Doing my taxes drunk.", "A ferret in my pants.", "Sixty feet of bubble wrap.", "The Loch Ness Monster's dating profile."]
	var judging := view.duplicate(true)
	judging.phase = "judging"
	judging.submissions = answers.map(func(a): return {"cards": [{"id": a.md5_text(), "text": a, "packId": "base"}]})
	for p in judging.players:
		p.submitted = p.id != "p3"
	hand.remove_at(2)
	_t.show_state(judging, hand, "me", [], [], -1)
	await _frames(80)
	await _shot("4-judging")

	# the reveal: the winner steps forward, the lamp swells
	var reveal := judging.duplicate(true)
	reveal.phase = "reveal"
	reveal.winningIndex = 1
	_t.show_state(reveal, hand, "me", [], [], -1)
	await _frames(9)
	await _shot("5-reveal-flash")
	await _frames(60)
	await _shot("6-reveal")

	_done(keep)


func _done(keep: Dictionary) -> void:
	for k in keep:
		Prefs.set_value(k, keep[k])  # (Prefs are saved: leave the player's settings as they were)
	print("ROOM3D done")
	get_tree().quit()


## Puts the pointer somewhere without a real mouse (xvfb has none to move).
func _point(at: Vector2) -> void:
	if "pointer_override" in _t:
		_t.set("pointer_override", at)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%s%s.png" % [(_tag + "-") if _tag else "", name]
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file))
	print("ROOM3D shot ", file)
