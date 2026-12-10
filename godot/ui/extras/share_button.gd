class_name ShareButton
extends Button
## The web's <ShareButton> (src/ui/TableExtras.tsx): shares a winning round as an image.
## The web copies or shares the picture; Godot can't put an image on the clipboard, so this saves
## it to Downloads with the hall of fame's ShareCard and says where in a toast.
##   ShareButton.new({"prompt", "answers", "winnerName", "judgeName"})   # label "" = icon only

const ShareCard := preload("res://screens/overlays/share_card.gd")

var round_info := {}


func _init(r: Dictionary, label := "Share") -> void:
	round_info = r
	tooltip_text = "Share this card as an image"
	# .btn.sm with a 15px share icon before the label
	var b := UI.button(label, "card", "sm", "share")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		if b.has_theme_stylebox_override(st):
			add_theme_stylebox_override(st, b.get_theme_stylebox(st))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_disabled_color"]:
		add_theme_color_override(k, b.get_theme_color(k))
	add_theme_font_override("font", b.get_theme_font("font"))
	add_theme_font_size_override("font_size", b.get_theme_font_size("font_size"))
	text = b.text
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.free()
	if label == "":
		# icon only: a square .btn.sm
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var sb: StyleBox = get_theme_stylebox(st).duplicate()
			sb.content_margin_left = 9
			sb.content_margin_right = 9
			add_theme_stylebox_override(st, sb)
		custom_minimum_size = Vector2(34, 32)
	pressed.connect(_share)


func _draw() -> void:
	# the 15px icon, before the label (or centred), riding the face like UI.button's
	var mode := {DRAW_NORMAL: "normal", DRAW_HOVER: "hover", DRAW_PRESSED: "pressed", DRAW_HOVER_PRESSED: "hover_pressed", DRAW_DISABLED: "disabled"}
	var sb: StyleBox = get_theme_stylebox(mode.get(get_draw_mode(), "normal"))
	var iw := 15.0
	var cy := sb.content_margin_top + (size.y - sb.content_margin_top - sb.content_margin_bottom) / 2.0
	var x := (size.x - iw) / 2.0
	if text != "":
		var f := get_theme_font("font")
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
		x = sb.content_margin_left + (size.x - sb.content_margin_left - sb.content_margin_right - tw) / 2.0 - 10 - iw
	draw_texture_rect(UI.icon("share"), Rect2(x, cy - iw / 2, iw, iw), false, Color(UI.INK, 0.6 if disabled else 1.0))


func _share() -> void:
	disabled = true
	var msg: String = await ShareCard.share(self, round_info)
	if not is_inside_tree():
		return
	disabled = false
	if msg != "":
		UI.toast_main(self, msg, msg.begins_with("Couldn't"))
