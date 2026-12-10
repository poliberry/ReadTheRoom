extends Control
## The web's share image (src/lib/shareCard.ts): a winning round as a 1080px square, the prompt
## with the winning answers filled in (in mustard) on a black card, with who played it.
##   var msg: String = await ShareCard.share(host, {"prompt", "answers", "winnerName", "judgeName"})
## Godot can't put an image on the clipboard, so it is saved to the Downloads folder instead.

const SIZE := 1080
const PAD := 110

var round_info := {}


## Draws the share image for a round. host: any node in the tree (the drawing happens offscreen).
static func render(host: Node, r: Dictionary) -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var card = load("res://screens/overlays/share_card.gd").new()
	card.round_info = r
	card.size = Vector2(SIZE, SIZE)
	vp.add_child(card)
	host.add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


## Renders the image and saves it. Returns a message for a toast.
static func share(host: Node, r: Dictionary) -> String:
	var img: Image = await render(host, r)
	if img == null or img.is_empty():
		return "Couldn't make the image."
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = OS.get_user_data_dir()
	var path := dir.path_join("read-the-room.png")
	var n := 2
	while FileAccess.file_exists(path):
		path = dir.path_join("read-the-room (%d).png" % n)
		n += 1
	if img.save_png(path) != OK:
		return "Couldn't save the image."
	return "Image saved to %s." % ("Downloads" if dir == OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) else path.get_base_dir())


static func _font(weight: int) -> FontVariation:
	var f := FontVariation.new()
	f.base_font = UI.base_font()
	f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return f


## The prompt split around its blanks, answers marked bold (b = true).
static func segments(prompt: String, answers: Array) -> Array:
	var clean := answers.map(func(a): return str(a).trim_suffix("."))
	if not prompt.contains("_"):
		return [{"t": prompt + " ", "b": false}, {"t": " / ".join(answers.map(func(a): return str(a))), "b": true}]
	var out := []
	var pieces := []
	var last := 0
	for m in RegEx.create_from_string("_+").search_all(prompt):
		pieces.append(prompt.substr(last, m.get_start() - last))
		last = m.get_end()
	pieces.append(prompt.substr(last))
	for i in pieces.size():
		if i > 0:
			out.append({"t": str(clean[i - 1]) if i - 1 < clean.size() else "____", "b": true})
		if pieces[i] != "":
			out.append({"t": pieces[i], "b": false})
	return out


## Lays words out in lines of at most `width`, keeping each word's bold flag.
static func layout(segs: Array, width: float, size: int, regular: Font, bold: Font) -> Array:
	var words := []
	var ws := RegEx.create_from_string("(\\s+)")
	for s in segs:
		var t: String = s.t
		var last := 0
		for m in ws.search_all(t):
			if m.get_start() > last:
				words.append({"w": t.substr(last, m.get_start() - last), "b": s.b})
			words.append({"w": m.get_string(), "b": s.b})
			last = m.get_end()
		if last < t.length():
			words.append({"w": t.substr(last), "b": s.b})
	var lines := [[]]
	var x := 0.0
	for word in words:
		var f: Font = bold if word.b else regular
		var wd := f.get_string_size(word.w, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if word.w.strip_edges() == "":
			if x > 0:
				lines[-1].append(word)
				x += wd
			continue
		if x + wd > width and x > 0:
			var last_line: Array = lines[-1]
			while last_line.size() and last_line[-1].w.strip_edges() == "":
				last_line.pop_back()
			lines.append([])
			x = 0
		lines[-1].append(word)
		x += wd
	return lines


func _draw() -> void:
	var r := round_info
	# the table
	draw_rect(Rect2(0, 0, SIZE, SIZE), Color("#1b2a3a"))
	# radial gradient: a faint light in the middle (from r = 100) to a dark edge (r = 0.75 * SIZE)
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(Vector2(n, n) / 2) * SIZE / n
			var t := clampf((d - 100.0) / (SIZE * 0.75 - 100.0), 0, 1)
			img.set_pixel(x, y, Color(1, 1, 1, 0.06).lerp(Color(0, 0, 0, 0.35), t))
	draw_texture_rect(ImageTexture.create_from_image(img), Rect2(0, 0, SIZE, SIZE), false)

	# the card, tipped a touch
	var cw := SIZE - PAD * 2
	var ch := SIZE - PAD * 2 - 40
	draw_set_transform(Vector2(PAD, PAD - 10), -0.012)
	draw_style_box(UI.box(Color(0, 0, 0, 0.35), 36), Rect2(10, 18, cw, ch))
	var card := UI.box(Color("#16130f"), 36, 3, Color(0.953, 0.929, 0.886, 0.18))
	draw_style_box(card, Rect2(0, 0, cw, ch))

	# the text, shrinking until it fits
	var regular := _font(700)
	var bold := _font(900)
	var segs := segments(str(r.get("prompt", "")), r.get("answers", []))
	var inner := cw - 120
	var size := 76
	var lines := layout(segs, inner, size, regular, bold)
	while lines.size() * size * 1.22 > ch - 260 and size > 30:
		size -= 4
		lines = layout(segs, inner, size, regular, bold)
	var y := 70.0
	for line in lines:
		var x := 60.0
		for w in line:
			var f: Font = bold if w.b else regular
			draw_string(f, Vector2(x, y + f.get_ascent(size)), w.w, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color("#e9b23a") if w.b else Color("#fbf8f1"))
			x += f.get_string_size(w.w, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		y += size * 1.22

	# who won, who picked it, and the game's name
	var f800 := _font(800)
	draw_string(f800, Vector2(60, ch - 150 + f800.get_ascent(34)), "🏆 " + str(r.get("winnerName", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color("#e8472b"))
	if str(r.get("judgeName", "")) != "":
		draw_string(regular, Vector2(60, ch - 104 + regular.get_ascent(26)), "picked by " + str(r.judgeName), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(0.953, 0.929, 0.886, 0.55))
	draw_string(bold, Vector2(60, ch - 58 + bold.get_ascent(30)), "READ THE ROOM", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(0.953, 0.929, 0.886, 0.85))
	draw_set_transform(Vector2.ZERO)
