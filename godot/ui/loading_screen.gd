class_name LoadingScreen
extends Control
## The web's loading screen: the felt (.screen's radial gradient), the wordmark and a spinner.
## tools/make_splash.gd draws the boot splash from this, without the spinner.

const GAP := 40  ## between the wordmark and the spinner, as on the web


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


## radial-gradient(120% 90% at 50% 40%, --felt 0%, --felt-2 70%, #0b1017 100%)
static func _felt() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	g.colors = PackedColorArray([UI.FELT, UI.FELT_2, Color("#0b1017")])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.4)
	tex.fill_to = Vector2(0.5 + 1.05, 0.4)  # the web's ellipse is 120% wide, 90% high
	tex.width = 512
	tex.height = 512
	return tex
