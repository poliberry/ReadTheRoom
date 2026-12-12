extends Control
## The web's <PauseMenu> (src/screens/Game.tsx): Esc or the pause button. Only this player
## pauses; the game carries on. Resume, settings, how to play, the audience link, End game (the
## host, for everyone) and quit.

signal resume
signal settings
signal help
signal audience
signal end_game
signal quit

## A dim over the table that also blurs it a little, like the web's backdrop-filter: blur(3px).
const BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform vec4 dim : source_color = vec4(0.031, 0.043, 0.063, 0.62);
uniform float radius = 3.0;
void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * radius;
	vec3 c = vec3(0.0);
	float n = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			c += texture(screen, SCREEN_UV + vec2(float(x), float(y)) * px * 0.5).rgb;
			n += 1.0;
		}
	}
	COLOR = vec4(mix(c / n, dim.rgb, dim.a), 1.0);
}
"""


## A full-window dimmed, blurred backdrop (shared with the results screen).
static func backdrop() -> ColorRect:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = BLUR_SHADER
	m.shader = sh
	bg.material = m
	return bg


func _init(online := true, can_audience := true, watching := false, can_end := false) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := backdrop()
	bg.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			resume.emit())
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var col := UI.vbox(12)
	col.custom_minimum_size.x = 340
	center.add_child(col)
	var head := UI.vbox(6)
	var title := UI.label("PAUSED", 64, 860, UI.CARD, 72)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("line_spacing", -10)
	head.add_child(title)
	if online:
		var sub := UI.label("The bots keep playing" if watching else "Other players keep playing", 13, 700, UI.MUTED_2)
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(sub)
	col.add_child(UI.margin(head, 0, 0, 0, 10))
	col.add_child(_item("play", "Resume", resume, "primary"))
	col.add_child(_item("gear", "Settings", settings))
	col.add_child(_item("help", "How to play", help))
	if can_audience:
		col.add_child(_item("eye", "Copy watch link" if watching else "Copy audience link", audience))
	if can_end:
		col.add_child(_item("flag", "End game", end_game))
	col.add_child(_item("door", "Stop watching" if watching else "Quit to menu", quit, "dark"))
	# .stagger: the pieces rise in one after another
	if not Prefs.get_value("reduceMotion"):
		var i := 0
		for c in col.get_children():
			c.modulate.a = 0
			var tw := c.create_tween()
			tw.tween_interval(i * 0.05)
			tw.tween_property(c, "modulate:a", 1.0, 0.3)
			i += 1


func _ready() -> void:
	Sfx.play("open")
	if not Prefs.get_value("reduceMotion"):
		modulate.a = 0
		create_tween().tween_property(self, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Fades away rather than vanishing, and lets clicks through to the table at once.
func close() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in get_children():
		if c is Control:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if Prefs.get_value("reduceMotion"):
		queue_free()
		return
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.tween_callback(queue_free)


func _exit_tree() -> void:
	Sfx.play("close")


func _item(icon: String, text: String, sig: Signal, kind := "card") -> Button:
	var b := UI.button(text, kind, "lg", icon)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_constant_override("h_separation", 12)
	b.add_theme_constant_override("icon_max_width", 22)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# the web's .btn.lg is 15px padding inside its 2px border (the kit draws the border inside)
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb: StyleBox = b.get_theme_stylebox(st).duplicate()
		sb.content_margin_top += 3
		sb.content_margin_bottom += 3
		sb.content_margin_left += 2
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(func(): sig.emit())
	return b
