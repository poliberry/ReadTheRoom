class_name Glyph
extends TextureRect
## A button glyph for one of Pad's actions (or a glyph name in Pad.EXTRA_GLYPHS), drawn in the
## prompts in use (keyboard, Xbox or PlayStation) and swapped when they change. Hidden when the
## style has no glyph for it.

var action := ""
var style := ""  ## pin a style ("keyboard", "xbox", "playstation"); "" follows Pad


func _init(for_action := "", height := 26.0, pinned_style := "") -> void:
	action = for_action
	style = pinned_style
	expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	custom_minimum_size.y = height
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	if style == "":
		Pad.prompts_changed.connect(_on_prompts)
	_refresh()


func _on_prompts(_style: String) -> void:
	_refresh()


func set_action(a: String) -> void:
	action = a
	_refresh()


func _refresh() -> void:
	texture = Pad.glyph(action, style)
	visible = texture != null


## A glyph and what it does, side by side: [A] Pick card.
static func hint(for_action: String, text := "", height := 24.0, color := Color("#f3ede2")) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(Glyph.new(for_action, height))
	var l := UI.label(text if text != "" else Pad.label(for_action), 12, 750, color)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	return row
