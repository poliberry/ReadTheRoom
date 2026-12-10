extends Node
## Renders cards up close (face, back, a deck) for checking how they look.

func _ready() -> void:
	var shots := OS.get_environment("RTR_SHOTS")
	DirAccess.make_dir_recursive_absolute(shots)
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
	for s in ["A tech CEO's shirtless sauna podcast.", "Ripped pants during a wedding dance.", "Being the only one who showed up in costume.", "The garter toss.", "A dorm room that smells like feet and ramen."]:
		hand.append({"id": s.md5_text(), "text": s, "packId": "base"})
	t.show_state(view, hand, "me", [], [], -1)
	await get_tree().create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("cards.png"))
	for c in t.get_children():
		if c is Card3D:
			print("CARD ", c.key, " up=", c.global_transform.basis.z.snappedf(0.01), " target_up=", c.target.basis.z.snappedf(0.01), " pos=", c.global_position.snappedf(0.01), " tpos=", c.target.origin.snappedf(0.01))
	# a close look at the face-down pile and a deck
	t.camera.position = Vector3(1.6, 2.4, 2.2)
	t.camera.look_at(Vector3(1.8, 0, -0.4))
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("backs.png"))
	get_tree().quit()
