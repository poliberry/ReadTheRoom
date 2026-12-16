class_name LoadingScreen
extends Control
## The loading screen: the felt under the lamp (a radial gradient falling off into the dark room), the wordmark and a spinner.
## tools/make_splash.gd draws the boot splash from this, without the spinner.

const GAP := 40  ## between the wordmark and the spinner


func _init(spinner := true) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # nothing under it is ready yet
	var bg := TextureRect.new()
	bg.texture = _felt()
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.name = "Felt"
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", GAP)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var mark := Wordmark.new(72)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(mark)
	if spinner:
		col.add_child(Spinner.new())
	else:
		var gap := Control.new()  # where the spinner goes, so the wordmark sits where it will
		gap.custom_minimum_size = Spinner.new().custom_minimum_size
		col.add_child(gap)
	center.add_child(col)


## Radial gradient: 120% x 90% at 50% 40%, felt to felt-2 at 70%, then the room's warm dark.
static func _felt() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.42, 0.85])
	g.colors = PackedColorArray([UI.FELT, UI.FELT_2, Color("#0a0a0b")])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.4)
	tex.fill_to = Vector2(0.5 + 1.05, 0.4)  # the ellipse is 120% wide, 90% high
	tex.width = 512
	tex.height = 512
	return tex
