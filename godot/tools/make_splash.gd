extends Node
## Draws boot_splash.png: the loading screen's wordmark, on transparent, at the window's design
## size (2x for sharpness). The boot splash scales it to fit the window as the UI is scaled
## (stretch "keep"), so the wordmark doesn't move when the loading screen takes over.
## RTR_AUTOTEST=res://tools/make_splash.gd xvfb-run -a godot --path .


func _ready() -> void:
	await get_tree().process_frame
	var w := int(ProjectSettings.get_setting("display/window/size/viewport_width"))
	var h := int(ProjectSettings.get_setting("display/window/size/viewport_height"))
	var vp := SubViewport.new()
	vp.size = Vector2i(w, h) * 2
	vp.size_2d_override = Vector2i(w, h)
	vp.size_2d_override_stretch = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_tree().root.add_child(vp)
	var ui := Control.new()
	ui.theme = UI.theme()
	ui.size = Vector2(w, h)
	vp.add_child(ui)
	var screen := LoadingScreen.new(false)
	ui.add_child(screen)
	screen.get_node("Felt").visible = false  # the splash's bg_color is the felt behind it
	for i in 6:
		await get_tree().process_frame
	var img := vp.get_texture().get_image()
	img.save_png("res://boot_splash.png")
	print("boot_splash.png ", img.get_size())
	get_tree().quit()
