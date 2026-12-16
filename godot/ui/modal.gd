class_name Modal
extends Control
## A dialog on card stock over the dimmed, blurred room: optional eyebrow + title, a close button, Esc / click-outside to close.
## Fill `body` (and `footer`, for buttons that stay in view while the body scrolls), then Nav.show_modal(modal).

signal closed

var body: VBoxContainer
## Under the body, outside its scroll area: always in view. Hidden while empty.
var footer: VBoxContainer
var closable := true
var _panel: PanelContainer
var _scroll: ScrollContainer
var _inner: MarginContainer
var _foot_wrap: MarginContainer
var _wide := false


const BACKDROP_SHADER := """
shader_type canvas_item;
// A gaussian blur of what's already drawn beneath, under a tint.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec4 tint : source_color;
uniform float sigma = 3.0;
void fragment() {
	vec3 acc = vec3(0.0);
	float total = 0.0;
	float step_px = sigma * 0.75;
	for (int x = -3; x <= 3; x++) {
		for (int y = -3; y <= 3; y++) {
			vec2 o = vec2(float(x), float(y)) * step_px;
			float w = exp(-dot(o, o) / (2.0 * sigma * sigma));
			acc += texture(screen_tex, SCREEN_UV + o * SCREEN_PIXEL_SIZE).rgb * w;
			total += w;
		}
	}
	vec3 blurred = sigma > 0.0 ? acc / total : texture(screen_tex, SCREEN_UV).rgb;
	// COLOR.a carries the node's fade (modulate)
	COLOR = vec4(mix(blurred, tint.rgb, tint.a), COLOR.a);
}
"""
static var _backdrop_shader: Shader


## A see-through tint that blurs what's behind it. Put it on a ColorRect whose color is white: the rect's alpha (and modulate) fade the whole effect.
static func backdrop_material(tint: Color, blur_px: float) -> ShaderMaterial:
	if _backdrop_shader == null:
		_backdrop_shader = Shader.new()
		_backdrop_shader.code = BACKDROP_SHADER
	var m := ShaderMaterial.new()
	m.shader = _backdrop_shader
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("sigma", blur_px)
	return m


func _init(title := "", eyebrow := "", wide := false, can_close := true) -> void:
	_wide = wide
	closable = can_close
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	# the room's own dark (the table theme's) over the page, blurred 3px
	dim.color = Color.WHITE
	dim.material = backdrop_material(Color(Look.table_theme().bg.lerp(UI.LEATHER, 0.5).darkened(0.35), 0.66), 3.0)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	add_child(dim)

	# The paper's 28px padding is 22 outside the scroll area and 6 inside it: the scroll area clips,
	# and a button's lift, a ring round a picked swatch or a focus outline reach past their box.
	_panel = UI.paper(PAD - INSET)
	add_child(_panel)
	var stack := UI.vbox(0)
	_panel.add_child(stack)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(_scroll)
	_foot_wrap = MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		_foot_wrap.add_theme_constant_override("margin_" + side, INSET)
	_foot_wrap.add_theme_constant_override("margin_top", 14)
	footer = UI.vbox(10)
	_foot_wrap.add_child(footer)
	_foot_wrap.visible = false
	stack.add_child(_foot_wrap)
	_inner = MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		_inner.add_theme_constant_override("margin_" + side, INSET)
	_inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_inner)
	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inner.add_child(col)

	if title != "" or can_close:
		var head := UI.hbox(12)
		var titles := UI.vbox(4)
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if eyebrow != "":
			titles.add_child(UI.eyebrow(eyebrow))
		if title != "":
			var h := UI.title(title, 32, UI.INK)
			h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			titles.add_child(h)
		head.add_child(titles)
		if can_close:
			var x := UI.icon_button("close", "Close", true)
			x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			x.set_meta("sfx", "none")
			x.pressed.connect(close)
			head.add_child(x)
		col.add_child(head)
		if title != "":
			col.add_child(_gap(12))
			col.add_child(UI.rule())
		col.add_child(_gap(16 if title != "" else 18))
	body = UI.vbox(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(body)


func _ready() -> void:
	Sfx.play("open")
	_layout()
	get_viewport().size_changed.connect(_layout)
	_panel.pivot_offset = _panel.size / 2
	if not Prefs.get_value("reduceMotion"):
		_panel.modulate.a = 0
		_panel.rotation = deg_to_rad(-1.5)
		_panel.scale = Vector2(0.97, 0.97)
		_deal_dy = 24.0
		var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_panel, "modulate:a", 1.0, 0.2)
		tw.tween_property(_panel, "rotation", 0.0, 0.32)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.32)
		tw.tween_property(self, "_deal_dy", 0.0, 0.32)  # an offset: the centre itself may still move


func _layout() -> void:
	var vp := get_viewport_rect().size
	var w := minf(760.0 if _wide else 520.0, vp.x * (0.94 if _wide else 0.92))
	var max_h := minf(vp.y * 0.88, vp.y - 24)
	_panel.custom_minimum_size.x = w
	_panel.size.x = w
	# the scroll area takes the content's height, capped so the dialog (footer and all) fits on screen
	var content_h: float = _scroll.get_child(0).get_combined_minimum_size().y
	_foot_wrap.visible = footer.get_child_count() > 0
	_scroll.custom_minimum_size.y = minf(content_h, max_h - 2 * (PAD - INSET) - _foot_h())
	_panel.reset_size()
	_panel.size.x = w
	_centre()


const PAD := 28  ## the paper's padding round the contents
const INSET := 6  ## the part of it inside the scroll area
var _deal_dy := 0.0  ## the deal-in's drop below the centre (animates to 0)


## Centred on the panel's real size (which settles a frame after contents change), plus the deal-in.
func _centre() -> void:
	var vp := get_viewport_rect().size
	var h := maxf(_panel.size.y, _panel.get_combined_minimum_size().y)
	var want := Vector2(roundf((vp.x - _panel.size.x) / 2), roundf((vp.y - h) / 2 + _deal_dy))
	if _panel.position != want:
		_panel.position = want


func _process(_d: float) -> void:
	# keep fitting as the contents change (tabs, async loads)
	var content_h: float = _scroll.get_child(0).get_combined_minimum_size().y
	var vp := get_viewport_rect().size
	_foot_wrap.visible = footer.get_child_count() > 0
	var want := minf(content_h, minf(vp.y * 0.88, vp.y - 24) - 2 * (PAD - INSET) - _foot_h())
	# a gap between the contents and the scroll bar when there is one
	var gutter := INSET + (10 if _scroll.get_v_scroll_bar().visible else 0)
	if _inner.get_theme_constant("margin_right") != gutter:
		_inner.add_theme_constant_override("margin_right", gutter)
		_foot_wrap.add_theme_constant_override("margin_right", gutter)
	if absf(_scroll.custom_minimum_size.y - want) > 0.5:
		_layout()
	_centre()


func _foot_h() -> float:
	return _foot_wrap.get_combined_minimum_size().y if footer.get_child_count() > 0 else 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and closable and _is_top():
		get_viewport().set_input_as_handled()
		close()


func _is_top() -> bool:
	var host := get_parent()
	return host and host.get_child(host.get_child_count() - 1) == self


func close() -> void:
	if not closable or is_queued_for_deletion():
		return
	Sfx.play("close")
	closed.emit()
	queue_free()


static func _gap(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c
