extends Control
## The web's <Timer> (src/screens/Game.tsx): the round's countdown, a paper dial whose ring runs
## down with the time left. Under ten seconds it turns red and the number throbs; the last five
## seconds tick.

const R := 24.0

var _deadline := 0.0
var _total := 1000.0
var _frac := 1.0
var _shown_frac := 1.0
var _secs := 0
var _last_tick := 0
var _number: Label
var _t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(58, 58)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_PASS
	tooltip_text = "Time left"
	_number = UI.label("", 18, 900, UI.INK)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_number.set_anchors_preset(Control.PRESET_FULL_RECT)
	_number.pivot_offset = Vector2(29, 29)
	_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_number)


func update_view(v: Dictionary) -> void:
	var d = v.get("deadline")
	var dl := float(d) if d != null else 0.0
	if dl != _deadline:
		_deadline = dl
		if dl > 0:
			_total = maxf(1000.0, dl - Api.server_now())
			_shown_frac = 1.0
	visible = dl > 0 and v.get("phase") != "reveal"


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	var left := maxf(0.0, _deadline - Api.server_now())
	_frac = minf(1.0, left / _total)
	_shown_frac = move_toward(_shown_frac, _frac, delta * 5.0)  # the web eases the ring over 0.2 s
	var secs := ceili(left / 1000.0)
	if secs <= 5 and secs > 0 and secs != _last_tick:
		_last_tick = secs
		Sfx.play("tick")
	var low := secs <= 10
	if secs != _secs:
		_secs = secs
		_number.text = str(secs)
	_number.add_theme_color_override("font_color", UI.ACCENT if low else UI.INK)
	# .timer.low .t: pop 0.5s infinite alternate
	if low and not Prefs.get_value("reduceMotion"):
		var k := pingpong(_t / 0.5, 1.0)
		var s := lerpf(0.6, 1.15, k / 0.6) if k < 0.6 else lerpf(1.15, 1.0, (k - 0.6) / 0.4)
		_number.scale = Vector2.ONE * s
		_number.modulate.a = clampf(k / 0.6 + 0.4, 0, 1)
	else:
		_number.scale = Vector2.ONE
		_number.modulate.a = 1
	queue_redraw()


func _draw() -> void:
	var c := Vector2(29, 29)
	var low := _secs <= 10
	draw_circle(c, 27, UI.CARD)
	draw_arc(c, 26, 0, TAU, 64, UI.INK, 2, true)
	draw_arc(c, R, 0, TAU, 64, Color(UI.INK, 0.1), 5, true)
	if _shown_frac > 0.001:
		draw_arc(c, R, -PI / 2, -PI / 2 + TAU * _shown_frac, 64, UI.ACCENT if low else UI.INK, 5, true)
