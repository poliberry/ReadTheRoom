class_name NopeOverlay
extends Control
## The web's "67" easter egg (src/ui/Nope.tsx): try to write a card that just says "67" and a
## giant shaking red NO. fills the screen. Call it where a card is about to be made:
##   if NopeOverlay.nope(self, text): return

const SHAKE := [Vector3(0, 0, 0), Vector3(-9, 5, -1.5), Vector3(8, -6, 1.2), Vector3(-6, -4, -0.8), Vector3(7, 6, 1.4)]

var _label: Label
var _t := 0.0


## True for "67", "6 7", "6-7", "six seven", "67!!" and friends.
static func is_six_seven(text: String) -> bool:
	var t := ""
	for ch in text.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			t += ch
	return t == "67" or t == "sixseven" or t == "sixtyseven"


## Says NO. (over the whole window) and returns true when the card shouldn't be made.
static func nope(node: Node, text: String) -> bool:
	if not is_six_seven(text):
		return false
	var host := node.get_tree().current_scene
	for c in host.get_children():
		if c is NopeOverlay:
			c.queue_free()
	host.add_child(NopeOverlay.new())
	return true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	Sfx.play("denied")
	var bg := ColorRect.new()
	bg.color = Color(5 / 255.0, 4 / 255.0, 3 / 255.0, 0.78)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var vp := get_viewport_rect().size
	_label = UI.label("NO.", int(minf(vp.x * 0.42, vp.y * 0.68)), 900, Color("#ff1f1f"), 62)
	_label.add_theme_color_override("font_shadow_color", Color("#6b0000"))
	_label.add_theme_constant_override("shadow_offset_x", 0)
	_label.add_theme_constant_override("shadow_offset_y", 12)
	_label.add_theme_constant_override("line_spacing", -int(vp.y * 0.1))
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_label)
	modulate.a = 0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.18)
	# nope-in: drops in from 2.4x
	_label.pivot_offset = vp / 2
	_label.scale = Vector2(2.4, 2.4)
	create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(_label, "scale", Vector2.ONE, 0.35)
	get_tree().create_timer(2.4).timeout.connect(queue_free)


func _process(delta: float) -> void:
	_t += delta
	# nope-shake: five jolts every 0.09 s
	var f := fmod(_t / 0.09, 1.0) * 5.0
	var a: Vector3 = SHAKE[int(f) % 5]
	var b: Vector3 = SHAKE[(int(f) + 1) % 5]
	var s := a.lerp(b, f - floorf(f))
	_label.position = Vector2(s.x, s.y)
	_label.rotation = deg_to_rad(s.z)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		queue_free()
