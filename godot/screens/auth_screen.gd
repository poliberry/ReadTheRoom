extends Control
## Sign in or create an account (the same accounts as the web version).

var _mode := "signIn"
var _title: Label
var _eyebrow: Label
var _name_row: Control
var _name: LineEdit
var _email: LineEdit
var _password: LineEdit
var _error: Label
var _submit: Button
var _switch: Button


func _ready() -> void:
	var row := UI.hbox(80)
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(row)

	var left := UI.vbox(22)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(Wordmark.new(124))
	var tagline := UI.label("The party card game where the judge decides what's funny.", 18, 600, Color(UI.PAPER, 0.75))
	tagline.custom_minimum_size.x = 420
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(tagline)
	row.add_child(left)

	var form := UI.paper(30)
	form.custom_minimum_size.x = 420
	var col := UI.vbox(16)
	form.add_child(col)
	_eyebrow = UI.eyebrow("")
	_title = UI.heading("", 34, UI.INK)
	col.add_child(UI.vbox(4, [_eyebrow, _title]))

	_name = _field("Shown to other players")
	_name.max_length = 24
	_name_row = _labelled("Your name", _name)
	col.add_child(_name_row)
	_email = _field("you@example.com")
	_email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	col.add_child(_labelled("Email", _email))
	_password = _field("At least 8 characters")
	_password.secret = true
	col.add_child(_labelled("Password", _password))

	_error = UI.label("", 14, 700, UI.ACCENT_2)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.visible = false
	col.add_child(_error)

	_submit = UI.button("Sign in", "primary", "lg")
	_submit.pressed.connect(_go)
	col.add_child(_submit)
	_switch = Button.new()
	_switch.flat = true
	_switch.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_switch.add_theme_font_override("font", UI.font(700))
	_switch.add_theme_font_size_override("font_size", 14)
	for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_switch.add_theme_color_override(s, UI.INK)
	_switch.pressed.connect(func(): _set_mode("signUp" if _mode == "signIn" else "signIn"))
	col.add_child(_switch)
	row.add_child(form)

	for f in [_name, _email, _password]:
		f.text_submitted.connect(func(_t): _go())
	_set_mode("signIn")
	_email.grab_focus.call_deferred()


func _field(placeholder: String) -> LineEdit:
	var f := LineEdit.new()
	f.placeholder_text = placeholder
	f.custom_minimum_size.y = 46
	return f


func _labelled(text: String, field: Control) -> Control:
	return UI.vbox(6, [UI.label(text, 13, 800, UI.INK), field])


func _set_mode(mode: String) -> void:
	_mode = mode
	var up := mode == "signUp"
	_eyebrow.text = ("Create an account" if up else "Welcome back").to_upper()
	_title.text = ("Join the table" if up else "Sign in").to_upper()
	_name_row.visible = up
	_submit.text = ("Create account" if up else "Sign in").to_upper()
	_switch.text = "Have an account? Sign in" if up else "New here? Create an account"
	_error.visible = false


func _go() -> void:
	if _submit.disabled:
		return
	var email := _email.text.strip_edges()
	if not email or not _password.text:
		return _show_error("Enter your email and password.")
	if _mode == "signUp" and _name.text.strip_edges().length() < 2:
		return _show_error("Pick a name of at least 2 letters.")
	_submit.disabled = true
	_error.visible = false
	var err: String
	if _mode == "signUp":
		err = await Auth.sign_up(email, _password.text, _name.text)
	else:
		err = await Auth.sign_in(email, _password.text)
	if is_instance_valid(_submit):
		_submit.disabled = false
		if err:
			_show_error(err)


func _show_error(msg: String) -> void:
	_error.text = msg
	_error.visible = true
