extends Node
## Card faces up close with awkward text (punctuation, blanks, long words) in every card font,
## for checking glyphs and wrapping. Saves card-text-<font>.png in RTR_SHOTS.

const TEXTS := [
	["prompt", "Why is there a _ in my soup?!"],
	["prompt", "Can you p l e a s e shut the fuck up about _!"],
	["response", "What? Who's asking?"],
	["response", "An unrestrained mood swing!!"],
	["response", "\"Quotes\", (brackets) & 100% $5 #tag @you; 50/50 — ok… ¿¡"],
	["response", "Supercalifragilistic expialidocious hyperventilating."],
	["response", "Emoji 😂🔥👏 on a card 🎺🦗 (bundled font)"],
	["response", "A very long answer that keeps going well past the space on the card, on and on about nothing in particular, so the end has to be cut off rather than shrunk."],
]


func _ready() -> void:
	var shots := OS.get_environment("RTR_SHOTS")
	DirAccess.make_dir_recursive_absolute(shots)
	var main := get_parent()
	for c in main.get_children():
		if c != self and c is CanvasItem:
			c.visible = false
	var was: Variant = Prefs.get_value("cardFont")
	var fonts: Array = OS.get_environment("RTR_FONTS").split(",", false) if OS.get_environment("RTR_FONTS") else Look.CARD_FONTS.keys()
	for font_id in fonts:
		Prefs.set_value("cardFont", font_id)
		var vpc := SubViewportContainer.new()
		vpc.stretch = true
		vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
		main.add_child(vpc)
		var vp := SubViewport.new()
		vp.msaa_3d = Viewport.MSAA_4X
		vpc.add_child(vp)
		var root := Node3D.new()
		vp.add_child(root)
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 3.2
		cam.position = Vector3(0, 0, 5)
		root.add_child(cam)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color("#1b2735")
		root.add_child(env)
		for i in TEXTS.size():
			var card := Card3D.new(TEXTS[i][0])
			root.add_child(card)
			card.set_content(TEXTS[i][1], "base", 1, i == 3, 0)
			var x := (i % 4 - 1.5) * 1.05
			var y := 0.78 - (i / 4) * 1.5
			var sc := float(OS.get_environment("RTR_CARD_SCALE")) if OS.get_environment("RTR_CARD_SCALE") else 1.0
			card.place(Transform3D(Basis(), Vector3(x, y, 0) * sc), sc)
			card.target = Transform3D(Basis(), Vector3(x, y, 0) * sc)
			card.target_scale = sc
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join("card-text-%s.png" % font_id))
		print("CARDTEXT ", font_id)
		vpc.queue_free()
		await get_tree().process_frame
	Prefs.set_value("cardFont", was)
	get_tree().quit()
