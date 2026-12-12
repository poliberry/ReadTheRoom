extends Control
## Sign in or create an account (the same accounts as the web version). Mirrors AuthScreen.tsx:
## the wordmark and tagline on the left, the paper form (Seg tabs, fields, submit) beside it.
## The web's Guest tab plays a local offline engine; the desktop client plays bots on the server,
## which needs an account, so it isn't offered here.

var _mode := "signIn"
var _title: Label
var _eyebrow: Label
var _seg: Seg
var _name_row: Control
var _name: LineEdit
var _email: LineEdit
var _password: LineEdit
var _error: Label
var _submit: Button


func _ready() -> void:
	# .menu: a two-column grid, minmax(380px, 440px) then the form, 40px apart, padding 0 64 48
	var outer := UI.margin(UI.hbox(40), 64, 0, 64, 48)
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(outer)
	var row: HBoxContainer = outer.get_child(0)

	var left := UI.vbox(22)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.custom_minimum_size.x = 440
	var mark := Wordmark.new(124)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(mark)
	var tagline := UI.label("A card game for terrible people.", 19, 650, Color(UI.PAPER, 0.85))
	tagline.custom_minimum_size.x = 380
	tagline.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(tagline)
	row.add_child(left)
	_stagger(left)

	var form := UI.paper(30)
	form.custom_minimum_size.x = 420
	form.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col := UI.vbox(16)
	form.add_child(col)
	_eyebrow = UI.eyebrow("")
	_title = UI.heading("", 34, UI.INK)
	col.add_child(UI.vbox(4, [_eyebrow, _title]))

	_seg = Seg.new([["signIn", "Sign in"], ["signUp", "New account"]], "signIn", false, true)
	_seg.changed.connect(_set_mode)
	col.add_child(_seg)
	var brand := UI.label("One account for every Wildmouth game, Read The Room and Sleight of Pen included.", 14, 600, UI.MUTED)
	brand.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(brand)

	_email = UI.text_input()
	_email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	col.add_child(UI.field("Email", _email))
	_password = UI.text_input()
	_password.secret = true
	col.add_child(UI.field("Password", _password))
	_name = UI.text_input("Shown to other players", "", 24)
	_name_row = UI.field("Display name", _name)
	col.add_child(_name_row)

	_error = UI.label("", 14, 700, UI.ACCENT_2)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.visible = false
	col.add_child(_error)

	_submit = UI.button("Sign in", "primary", "lg")
	_submit.set_meta("sfx", "confirm")
	_submit.pressed.connect(_go)
	col.add_child(UI.margin(_submit, 0, 4, 0, 0))
	row.add_child(form)
	_deal_in(form)

	for f in [_name, _email, _password]:
		f.text_submitted.connect(func(_t): _go())
	_set_mode("signIn")
	_email.grab_focus.call_deferred()


func _set_mode(mode: String) -> void:
	_mode = mode
	var up := mode == "signUp"
	_eyebrow.text = "Wildmouth Account".to_upper()
	_title.text = ("Sign up" if up else "Sign in").to_upper()
	_name_row.visible = up
	_submit.text = ("Create account" if up else "Sign in").to_upper()
	_error.visible = false


func _go() -> void:
	if _submit.disabled:
		return
	var email := _email.text.strip_edges()
	if not email or not _password.text:
		return _show_error("Enter your email and password.")
	if _mode == "signUp" and _password.text.length() < 8:
		return _show_error("Use a password of at least 8 characters.")
	if _mode == "signUp" and _name.text.strip_edges().length() < 2:
		return _show_error("Pick a name of at least 2 letters.")
	_submit.disabled = true
	_submit.text = "LOADING…"
	_error.visible = false
	var err: String
	if _mode == "signUp":
		err = await Auth.sign_up(email, _password.text, _name.text)
	else:
		err = await Auth.sign_in(email, _password.text)
	if is_instance_valid(_submit):
		_submit.disabled = false
		_set_mode(_mode)
		if err:
			_show_error(err)


func _show_error(msg: String) -> void:
	_error.text = msg
	_error.visible = true
	Sfx.play("nope")


## The wordmark and tagline fade in one after the other (.stagger).
func _stagger(box: Control) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	var i := 0
	for c in box.get_children():
		c.modulate.a = 0
		var tw := c.create_tween()
		tw.tween_interval(0.06 * i)
		tw.tween_property(c, "modulate:a", 1.0, 0.3)
		i += 1


## The form deals in like a card (deal-in 0.5s).
func _deal_in(c: Control) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	c.modulate.a = 0
	await get_tree().process_frame
	if not is_instance_valid(c):
		return
	c.pivot_offset = c.size / 2
	c.position.y += 40
	c.rotation = deg_to_rad(-4)
	var y := c.position.y - 40
	var tw := c.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.3)
	tw.tween_property(c, "position:y", y, 0.5)
	tw.tween_property(c, "rotation", 0.0, 0.5)
