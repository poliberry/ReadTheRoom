extends Node
## Every font the game can use (the bundled card fonts and every font installed here), measured
## the way the game draws it (UI.font's FontVariation over the base, and as SystemFont for an
## installed one): each one's line height and the width of a sample, next to Archivo's. A font
## much bigger or smaller than Archivo at the same size is flagged. Also saves a sheet of samples.
##   RTR_AUTOTEST=res://tools/font_size_test.gd RTR_SHOTS=/tmp/rtr-fonts xvfb-run -a godot --path .

const SAMPLE := "Hamburgefonstiv"
const SIZE := 40

var shots := OS.get_environment("RTR_SHOTS")


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(shots)
	var ref := UI.base_font()
	var ref_h := ref.get_height(SIZE)
	var ref_w := ref.get_string_size(SAMPLE, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
	var fonts := []  # [label, Font]
	for id in Look.CARD_FONTS:
		fonts.append(["card:" + id, Look.font_file(id)])
	var names := OS.get_system_fonts()
	names.sort()
	for n in names:
		fonts.append(["system:" + n, Look.system_font(n, 400)])
		fonts.append(["system:" + n + "@700", Look.system_font(n, 700)])
	var flagged := 0
	var grid := VBoxContainer.new()
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color.WHITE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	add_child(scroll)
	scroll.add_child(grid)
	for pair in fonts:
		var f: Font = pair[1]
		# as UI.font hands it out: a variation over the base with weight and width set
		var v := FontVariation.new()
		v.base_font = f
		var ts := TextServerManager.get_primary_interface()
		v.variation_opentype = {ts.name_to_tag("wght"): 500, ts.name_to_tag("wdth"): 100}
		var h := v.get_height(SIZE)
		var w := v.get_string_size(SAMPLE, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
		var hr := h / ref_h
		var wr := w / ref_w
		var bad := hr > 1.45 or hr < 0.6 or wr > 1.6 or wr < 0.5
		if bad:
			flagged += 1
		print("FONTSIZE %s %s height x%.2f width x%.2f" % ["FLAG" if bad else "ok  ", pair[0], hr, wr])
		var row := HBoxContainer.new()
		var name := Label.new()
		name.text = pair[0]
		name.custom_minimum_size.x = 360
		name.add_theme_color_override("font_color", Color.BLACK)
		name.add_theme_font_size_override("font_size", 13)
		row.add_child(name)
		var s := Label.new()
		s.text = SAMPLE
		s.add_theme_font_override("font", v)
		s.add_theme_font_size_override("font_size", 24)
		s.add_theme_color_override("font_color", Color.RED if bad else Color.BLACK)
		row.add_child(s)
		grid.add_child(row)
	print("FONTSIZE done: %d fonts, %d flagged" % [fonts.size(), flagged])
	await get_tree().process_frame
	await get_tree().process_frame
	var page := 0
	while true:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join("fonts-%d.png" % page))
		page += 1
		var before := scroll.scroll_vertical
		scroll.scroll_vertical += int(get_viewport().get_visible_rect().size.y) - 40
		await get_tree().process_frame
		if scroll.scroll_vertical == before or page > 8:
			break
	get_tree().quit()
