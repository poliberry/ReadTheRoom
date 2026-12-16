extends Node
## Emoji in menu text at a few sizes, in each interface font, from the bundled Noto Color Emoji (UI.emoji_font).
## Run it with the computer's own emoji fonts hidden to see the bundled one at work: FONTCONFIG_FILE pointing at a
## fonts.conf that lists no emoji font. Saves emoji.png in RTR_SHOTS.
##   RTR_AUTOTEST=res://tools/emoji_test.gd RTR_SHOTS=/tmp/shots xvfb-run -a -s "-screen 0 1280x800x24" godot --path godot

const LINE := "GG 😂 🔥 👏 🎺 🦗 📯 🥁 😏 ❤️ 👍🏽 🇬🇧"


func _ready() -> void:
	var shots := OS.get_environment("RTR_SHOTS")
	DirAccess.make_dir_recursive_absolute(shots)
	var main := get_parent()
	for c in main.get_children():
		if c != self and c is CanvasItem:
			c.visible = false
	var layer := CanvasLayer.new()
	layer.layer = 100
	main.add_child(layer)
	var bg := ColorRect.new()
	bg.color = UI.PAPER
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var col := UI.vbox(10)
	col.position = Vector2(30, 24)
	layer.add_child(col)
	var was: Variant = Prefs.get_value("uiFont")
	for id in ["archivo", "fraunces", "caveat"]:
		if Look.CARD_FONTS.has(id):
			Prefs.set_value("uiFont", id)
		for size in [14, 22, 40]:
			col.add_child(UI.label("%s %d  %s" % [id, size, LINE], size, 600, UI.INK))
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join("emoji.png"))
	Prefs.set_value("uiFont", was)
	print("EMOJITEST done")
	get_tree().quit()
