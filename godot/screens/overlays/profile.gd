extends "res://screens/overlays/overlay_modal.gd"
## The web's ProfileModal (src/screens/Overlays.tsx): display name, avatar colour, photo (picked
## from disk, cropped to a centred square and shrunk like src/lib/photo.ts), stats, achievements
## (shared/achievements.ts), Card Points and signing out.

const Kit := preload("res://screens/overlays/kit.gd")
const PHOTO_SIZE := 192  ## photos are shrunk to this square before upload (~10-30 KB)

## shared/achievements.ts: id, name, desc, icon, stat, goal.
const ACHIEVEMENTS := [
	["first-game", "Pull up a chair", "Finish a game online", "🪑", "gamesPlayed", 1],
	["first-win", "Read the room", "Win a game", "🏆", "gamesWon", 1],
	["wins-10", "House favourite", "Win 10 games", "👑", "gamesWon", 10],
	["games-25", "Regular", "Finish 25 games", "🃏", "gamesPlayed", 25],
	["rounds-10", "On a roll", "Win 10 rounds", "🎯", "roundsWon", 10],
	["rounds-100", "Card shark", "Win 100 rounds", "🦈", "roundsWon", 100],
	["favs-10", "Crowd-pleaser", "Get 10 favourites on your cards", "❤️", "favsReceived", 10],
	["favs-50", "Fan club", "Get 50 favourites on your cards", "💘", "favsReceived", 50],
	["backed-10", "Called it", "Favourite 10 cards that went on to win", "🔮", "backed", 10],
	["giver-25", "Generous", "Favourite 25 cards", "🎁", "favsGiven", 25],
	["reactions-50", "Reaction machine", "Get 50 reactions on your cards", "😂", "reactionsReceived", 50],
	["crowd-5", "Audience darling", "Be the audience's favourite 5 times", "👏", "crowdWins", 5],
	["writer-5", "Wordsmith", "Write 5 cards", "✍️", "cardsWritten", 5],
	["shopper-10", "Big spender", "Buy 10 in-game extras", "💸", "purchases", 10],
	["hours-10", "Lost track of time", "Play for 10 hours", "⏳", "hoursPlayed", 10],
]

static var _gray: ShaderMaterial

var _name: LineEdit
var _avatar := 0
var _photo: Variant = null  ## the photo shown: an API path, a data: URL (new) or null
var _orig_photo: Variant = null
var _avatar_slot: Control
var _photo_btn: Button
var _remove_btn: Button
var _colour_title: Label
var _colours: Array[Control] = []
var _save: Button
var _busy := false


func _init() -> void:
	super("Profile", str(Auth.me.get("email", "")) if Auth.signed_in() else "Guest")
	_wrap_eyebrow()
	var me := Auth.me
	_avatar = int(me.get("avatar", 0))
	_photo = me.get("photo")
	_orig_photo = _photo

	# photo + name
	var top := UI.hbox(16)
	var pick := Button.new()
	pick.flat = true
	pick.tooltip_text = "Change photo"
	pick.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pick.custom_minimum_size = Vector2(72, 72)
	pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		pick.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	pick.pressed.connect(_pick_photo)
	_avatar_slot = Control.new()
	_avatar_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_avatar_slot.set_anchors_preset(Control.PRESET_FULL_RECT)
	pick.add_child(_avatar_slot)
	pick.add_child(_badge())
	top.add_child(pick)

	var right := UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name = UI.text_input("", str(me.get("name", "")), 24)
	_name.text_changed.connect(func(_t: String):
		_refresh_avatar()
		_refresh_buttons())
	right.add_child(Kit.field("Display name", _name))
	var btns := UI.hbox(8)
	_photo_btn = UI.button("Add a photo", "card", "sm")
	_photo_btn.pressed.connect(_pick_photo)
	btns.add_child(_photo_btn)
	_remove_btn = UI.button("Remove", "card", "sm")
	_remove_btn.pressed.connect(func():
		_photo = null
		_refresh_avatar())
	btns.add_child(_remove_btn)
	right.add_child(btns)
	top.add_child(right)
	body.add_child(UI.margin(top, 0, 0, 0, 2))

	# colour
	var colours := UI.hbox(6)
	for i in UI.AVATAR_COLORS.size():
		colours.add_child(_colour(i))
	var field := Kit.field("Colour", colours)
	_colour_title = field.get_child(0)
	body.add_child(UI.margin(field, 0, 0, 0, 2))

	if Auth.signed_in():
		_stats(me)
		if me.get("stats") is Dictionary:
			_achievements(me.stats)

	var foot := UI.hbox(10)
	var out := Kit.icon_first(UI.button("Sign out" if Auth.signed_in() else "Sign in", "card", "sm", "logout"))
	out.pressed.connect(func():
		close()
		Auth.sign_out())
	foot.add_child(out)
	foot.add_child(UI.spacer())
	var cancel := UI.button("Cancel")
	cancel.pressed.connect(close)
	foot.add_child(cancel)
	_save = UI.button("Save", "dark")
	_save.pressed.connect(_on_save)
	foot.add_child(_save)
	body.add_child(foot)
	_refresh_avatar()


## The eyebrow is the account's e-mail: let a long one wrap rather than widen the dialog.
func _wrap_eyebrow() -> void:
	for l in find_children("*", "Label", true, false):
		if l.text != "" and l.text == str(Auth.me.get("email", "")).to_upper():
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.text = l.text.replace("-", "-\u200b")  # (a place to break, as the browser does)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.custom_minimum_size.x = 100


## .avatar-pick-badge: a small ink disc with a pencil, at the avatar's bottom right.
func _badge() -> Control:
	var b := Panel.new()
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_stylebox_override("panel", UI.box(UI.INK, 13, 2, UI.CARD))
	b.size = Vector2(26, 26)
	b.position = Vector2(72 - 24, 72 - 24)
	var ic := Kit.icon("edit", 13, UI.CARD)
	ic.position = Vector2(6.5, 6.5)
	ic.size = Vector2(13, 13)
	b.add_child(ic)
	return b


func _refresh_avatar() -> void:
	for c in _avatar_slot.get_children():
		c.queue_free()
	var name := _name.text if _name.text != "" else "?"
	var av := UI.avatar({"avatar": _avatar, "name": name, "photo": _photo}, 72)
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_avatar_slot.add_child(av)
	# (UI.avatar hides the initials once the photo loads, but misses an already-cached photo)
	if Api.photo_url(_photo) != "":
		Api.image(Api.photo_url(_photo), func(tex: Texture2D):
			if tex and is_instance_valid(av):
				for l in av.get_children():
					if l is Label:
						l.visible = false)
	var has_photo: bool = _photo != null and str(_photo) != ""
	_photo_btn.text = ("Change photo" if has_photo else "Add a photo").to_upper()
	_remove_btn.visible = has_photo
	_colour_title.text = ("Colour (shows behind your photo and on your plate)" if has_photo else "Colour").to_upper()
	for c in _colours:
		c.queue_redraw()
	_refresh_buttons()


func _refresh_buttons() -> void:
	if _save:
		_save.disabled = _busy or _name.text.strip_edges().length() < 2


## One colour dot; the chosen one gets a card-and-ink ring.
func _colour(i: int) -> Control:
	var b := Button.new()
	b.flat = true
	b.tooltip_text = "Colour %d" % (i + 1)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(24, 33)
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.resized.connect(func(): b.custom_minimum_size.y = b.size.x)
	b.draw.connect(func():
		var r := b.size.x / 2.0
		var c := b.size / 2.0
		if i == _avatar:
			b.draw_circle(c, r + 5, UI.INK, true, -1, true)
			b.draw_circle(c, r + 3, UI.CARD, true, -1, true)
		b.draw_circle(c, r, UI.INK, true, -1, true)
		b.draw_circle(c, r - 2, UI.avatar_color(i), true, -1, true))
	b.pressed.connect(func():
		_avatar = i
		_refresh_avatar())
	_colours.append(b)
	return b


func _stats(me: Dictionary) -> void:
	var rows := [["Games", me.get("gamesPlayed", 0)], ["Wins", me.get("gamesWon", 0)], ["Rounds won", me.get("roundsWon", 0)], ["Card Points", me.get("cardPoints", 0)]]
	var st = me.get("stats")
	if st is Dictionary:
		rows.append_array([["Favourites", st.get("favsReceived", 0)], ["Reactions", st.get("reactionsReceived", 0)], ["Backed winners", st.get("backed", 0)], ["Hours played", st.get("hoursPlayed", 0)]])
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for r in rows:
		var t := PanelContainer.new()
		var sb := Kit.tile_box(10)
		sb.content_margin_bottom = 8
		t.add_theme_stylebox_override("panel", sb)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var col := UI.vbox(2)
		col.add_child(Kit.display(str(int(r[1])), 28))
		var l := UI.label(str(r[0]).to_upper(), 10, 800, UI.MUTED)
		l.add_theme_font_override("font", UI.font(800, 100, 1))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(l)
		t.add_child(col)
		grid.add_child(t)
	body.add_child(UI.margin(grid, 0, 0, 0, 0))


func _achievements(stats: Dictionary) -> void:
	var have_n := 0
	for a in ACHIEVEMENTS:
		if int(stats.get(a[4], 0)) >= int(a[5]):
			have_n += 1
	var box := UI.vbox(8)
	box.add_child(UI.eyebrow("Achievements · %d/%d" % [have_n, ACHIEVEMENTS.size()]))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = 220
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for a in ACHIEVEMENTS:
		grid.add_child(_achievement(a, int(stats.get(a[4], 0))))
	sc.add_child(grid)
	box.add_child(sc)
	var note := UI.label("Stats and achievements count online games.", 12, 650, UI.MUTED)
	box.add_child(note)
	body.add_child(UI.margin(box, 0, 0, 0, 4))


## .ach: icon, name and goal; faded with a dashed outline until done.
func _achievement(a: Array, have: int) -> Control:
	var done := have >= int(a[5])
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.tooltip_text = a[2]
	if done:
		p.add_theme_stylebox_override("panel", UI.pad(UI.box(Color(UI.MUSTARD, 0.18), 10, 2, UI.INK), 9, 7))
	else:
		p.add_theme_stylebox_override("panel", UI.pad(StyleBoxEmpty.new(), 9, 7))
		p.modulate.a = 0.6
		p.draw.connect(func(): _dashed(p, Rect2(Vector2(0.75, 0.75), p.size - Vector2(1.5, 1.5)), 10, Color(UI.INK, 0.25)))
	var row := UI.hbox(8)
	var ic := UI.label(a[3], 20, 500, UI.INK)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not done:
		ic.material = _grayscale()
	row.add_child(ic)
	var text := UI.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UI.label(a[1], 13, 800, UI.INK))
	var d := UI.label(a[2], 11, 650, UI.MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(d)
	row.add_child(text)
	if done:
		row.add_child(Kit.icon("check", 16, UI.INK))
	else:
		var prog := UI.label("%d/%d" % [mini(have, int(a[5])), int(a[5])], 11, 800, UI.INK)
		prog.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(prog)
	p.add_child(row)
	return p


## A 1.5px dashed rounded rectangle (border: 1.5px dashed).
static func _dashed(c: CanvasItem, r: Rect2, radius: float, color: Color) -> void:
	var pts := PackedVector2Array()
	var corners := [Vector2(r.end.x - radius, r.position.y + radius), Vector2(r.end.x - radius, r.end.y - radius), Vector2(r.position.x + radius, r.end.y - radius), Vector2(r.position.x + radius, r.position.y + radius)]
	for k in 4:
		for s in 9:
			var ang := -PI / 2 + (k + s / 8.0) * PI / 2
			pts.append(corners[k] + Vector2(cos(ang), sin(ang)) * radius)
	pts.append(pts[0])
	# walk the outline, drawing 4px dashes with 3px gaps
	var on := true
	var left := 4.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		var t := 0.0
		while t < seg:
			var step := minf(left, seg - t)
			if on:
				c.draw_line(a.lerp(b, t / seg), a.lerp(b, (t + step) / seg), color, 1.5, true)
			t += step
			left -= step
			if left <= 0.001:
				on = not on
				left = 4.0 if on else 3.0


static func _grayscale() -> ShaderMaterial:
	if _gray == null:
		var sh := Shader.new()
		sh.code = "shader_type canvas_item;\nvoid fragment() {\n\tvec4 c = texture(TEXTURE, UV) * COLOR;\n\tCOLOR = vec4(vec3(dot(c.rgb, vec3(0.299, 0.587, 0.114))), c.a);\n}\n"
		_gray = ShaderMaterial.new()
		_gray.shader = sh
	return _gray


# ---------------------------------------------------------------- photo


func _pick_photo() -> void:
	var fd := FileDialog.new()
	fd.use_native_dialog = true
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.title = "Choose a photo"
	fd.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	fd.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	fd.file_selected.connect(func(path: String):
		use_photo_file(path)
		fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered_ratio(0.7)


## Crops a picked image to a centred square, shrinks it and shows it (saved with Save), as the
## web's squarePhoto(). Returns "" or a message for the player.
func use_photo_file(path: String) -> String:
	var err := _square_photo(path)
	if err is String and err.begins_with("data:"):
		_photo = err
		_refresh_avatar()
		return ""
	UI.toast_main(self, err, true)
	return err


func _square_photo(path: String) -> String:
	if not path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "gif", "bmp", "tga", "svg"]:
		return "That file isn't an image."
	var img := Image.new()
	if img.load(path) != OK or img.is_empty():
		return "Couldn't read that image. Try a PNG or JPEG."
	var side := mini(img.get_width(), img.get_height())
	img = img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
	img.convert(Image.FORMAT_RGBA8)
	img.resize(PHOTO_SIZE, PHOTO_SIZE, Image.INTERPOLATE_LANCZOS)
	var bytes := img.save_webp_to_buffer(true, 0.85)
	if bytes.is_empty():
		bytes = img.save_jpg_to_buffer(0.86)
		return "data:image/jpeg;base64," + Marshalls.raw_to_base64(bytes)
	return "data:image/webp;base64," + Marshalls.raw_to_base64(bytes)


func _on_save() -> void:
	_busy = true
	_refresh_buttons()
	var err := await save()
	_busy = false
	if is_instance_valid(_save):
		_refresh_buttons()
	if err != "":
		UI.toast_main(self, err, true)
	else:
		close()


## Uploads a changed photo, then the name and colour, and reloads the profile. "" when saved.
func save() -> String:
	if _photo != _orig_photo:
		var r: Api.Result
		if _photo:
			r = await Api.request("PUT", "/me/photo", {"data": _photo})
		else:
			r = await Api.request("DELETE", "/me/photo")
		if not r.ok:
			return r.error
		_orig_photo = _photo
	var r2: Api.Result = await Api.request("PUT", "/me", {"name": _name.text.strip_edges(), "avatar": _avatar})
	if not r2.ok:
		return r2.error
	await Auth.refresh_me()
	return ""
