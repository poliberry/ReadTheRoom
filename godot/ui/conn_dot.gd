class_name ConnDot
extends Control
## The connection, as one dot (the web's .conn-dot): green when live (pushed updates), amber
## while syncing (polling), red and pulsing while reconnecting. Hover for the words.
##   var d := ConnDot.new()
##   d.state = Room.connection   # "live" | "polling" | "reconnecting"

const LIVE := Color("#5bd17a")
const SYNCING := Color("#e9b23a")
const RECONNECTING := Color("#e8472b")
const D := 10.0

var state := "polling":
	set(v):
		if v == state:
			return
		state = v
		_update()

var _pulse: Tween


func _init() -> void:
	custom_minimum_size = Vector2(D, D) + Vector2(8, 8)  # room for the halo
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_PASS
	_update()


func _color() -> Color:
	match state:
		"live":
			return LIVE
		"reconnecting":
			return RECONNECTING
	return SYNCING


func _update() -> void:
	tooltip_text = {"live": "Live: moves arrive as they happen", "reconnecting": "Reconnecting…"}.get(state, "Syncing: checking for moves every few seconds")
	if _pulse and _pulse.is_valid():
		_pulse.kill()
	modulate.a = 1.0
	if state == "reconnecting" and is_inside_tree() and not Prefs.get_value("reduceMotion"):
		_pulse = create_tween().set_loops()
		_pulse.tween_property(self, "modulate:a", 0.35, 0.6).set_trans(Tween.TRANS_SINE)
		_pulse.tween_property(self, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	queue_redraw()


func _enter_tree() -> void:
	_update()


func _draw() -> void:
	var c := size / 2
	var col := _color()
	draw_circle(c, D / 2 + 3, Color(col, 0.25))  # the 3px halo (box-shadow: 0 0 0 3px)
	draw_circle(c, D / 2, col)
