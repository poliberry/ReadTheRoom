class_name Card3D
extends Node3D
## One playing card on the table. It glides toward a target pose (set by the table each frame),
## so moves between hand, pile and judging grid animate on their own.
##
## The face is +Z in local space, 1 wide and 1.4 tall (CARD_W x CARD_H), like the web version.

signal hovered(card: Card3D, on: bool)
signal clicked(card: Card3D)

const W := 1.0
const H := 1.4
const THICK := 0.012
## One web-version card pixel, in world units (cards are 500 px wide there).
const PX := W / 500.0
const PAD := 44.0
const TEXT_TOP := 48.0
const FOOTER_SPACE := 190.0

## The classic theme's colours (the current theme is Look.card_theme()).
const THEME := {
	"prompt": {"bg": Color("#e8472b"), "fg": Color("#fbf8f1"), "edge": Color("#b8361f"), "footer": Color(0.984, 0.973, 0.945, 0.85)},
	"response": {"bg": Color("#fbf8f1"), "fg": Color("#16130f"), "edge": Color("#e4dccb"), "footer": Color(0.086, 0.075, 0.059, 0.55)},
}
const BACK := {"prompt": Color("#e8472b"), "response": Color("#16130f")}
## The layout's "selected" red, which follows the card theme's glow colour (as on the web).
const SELECT_RED := Color("#e8472b")

var key := ""
var kind := "response"
var interactive := false:
	set(v):
		interactive = v
		if _area:
			_area.input_ray_pickable = v
var hover_lift := false
var target := Transform3D.IDENTITY
var target_scale := 1.0
var glow := Color(0, 0, 0, 0):
	set(v):
		glow = v
		_update_glow()
var dim := false:
	set(v):
		dim = v
		if _face_mat:
			_face_mat.albedo_color = _colors().bg.darkened(0.35 if v else 0.0)

var _text := ""
var _pack := ""
var _pick := 1
var _order := 0
var _narrow := false
var _hover := false
var _scale := 1.0
var _face_mat: StandardMaterial3D
var _glow_mesh: MeshInstance3D
var _glow_mat: StandardMaterial3D
var _label: Label3D
var _footer: Label3D
var _badge: Label3D
var _style := "classic"
var _area: Area3D
var _body: Node3D  ## everything that scales


func _init(card_kind := "response") -> void:
	kind = card_kind


func _ready() -> void:
	_build()
	Look.bus().changed.connect(_rebuild)


## This card's face colours in the current theme.
func _colors() -> Dictionary:
	return Look.card_theme()[kind]


## The look changed: rebuild the card in place (keeping its pose and size).
func _rebuild() -> void:
	if _body:
		remove_child(_body)
		_body.queue_free()
	_hover = false
	_build()
	_body.scale = Vector3.ONE * _scale


func _build() -> void:
	_body = Node3D.new()
	add_child(_body)
	var colors := _colors()
	var theme := Look.card_theme()
	var corner := Look.corner()
	_style = Look.card_style()

	# rounded rim (the card's thickness) and both faces
	var slab := MeshInstance3D.new()
	slab.mesh = CardMesh.rim(W, H, THICK, corner)
	var edge_mat := StandardMaterial3D.new()
	edge_mat.albedo_color = colors.edge
	edge_mat.roughness = 0.8
	edge_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	slab.material_override = edge_mat
	slab.cast_shadow = _shadow_setting()
	_slab = slab
	_body.add_child(slab)

	_face_mat = StandardMaterial3D.new()
	_face_mat.albedo_color = colors.bg.darkened(0.35 if dim else 0.0)
	_face_mat.roughness = 0.55  # same as the web: a soft sheen where the lamp catches the card
	var face := MeshInstance3D.new()
	face.mesh = CardMesh.face(W, H, corner)
	face.material_override = _face_mat
	face.position.z = THICK / 2
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # as on the web, only the rim casts
	_body.add_child(face)

	var back_mat := StandardMaterial3D.new()
	back_mat.albedo_color = theme.backPrompt if kind == "prompt" else theme.backResponse
	back_mat.roughness = 0.55
	var back := MeshInstance3D.new()
	back.mesh = CardMesh.face(W, H, corner)
	back.material_override = back_mat
	back.position.z = -THICK / 2
	back.rotation.y = PI
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(back)
	_body.add_child(_back_logo())

	# selection / winner glow: a slightly larger card behind this one
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_mesh = MeshInstance3D.new()
	_glow_mesh.mesh = CardMesh.face(W + 0.1, H + 0.1, corner + 0.05)
	_glow_mesh.material_override = _glow_mat
	_glow_mesh.position.z = -THICK / 2 - 0.002
	_body.add_child(_glow_mesh)
	_update_glow()

	# text is laid out in the web version's card pixels: the card is 500 x 700 px. The layout
	# (Look.CARD_STYLES) moves the text: framed cards get a printed border and more padding,
	# centred cards big middle text, minimal cards just the words.
	var pad := PAD
	var top := TEXT_TOP
	var lift := 0.0
	if _style == "framed":
		pad = 62.0
		top = 62.0
		lift = 10.0
		var frame := _flat(CardMesh.frame(444 * PX, 644 * PX, (18 if corner > 0.03 else 2) * PX, 4 * PX), Color(colors.fg, 0.5), 0.0)
		frame.position.z = THICK / 2 + 0.001
		_body.add_child(frame)
	_label = _text3d(colors.fg, 780, 100, PX)
	_label.font = Fonts3D.card_font(Look.card_font_id())
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_label.position = Vector3(-W / 2 + pad * PX, H / 2 - top * PX, THICK / 2 + 0.002)
	_body.add_child(_label)

	_footer = _text3d(colors.footer, 850, 100, PX)
	_footer.font_size = 21
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_footer.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_footer.position = Vector3(-W / 2 + pad * PX, -H / 2 + (40 + lift) * PX, THICK / 2 + 0.002)
	if _style == "minimal":
		# no brand mark: just the pack, small
		_footer.font = Fonts3D.font(700)
		_footer.font_size = 19
		_footer.modulate = Color(colors.footer, colors.footer.a * 0.8)
		_footer.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_footer.position.y = H / 2 - 656 * PX
	_body.add_child(_footer)

	_badge = _text3d(colors.fg, 900, 100, PX)
	_badge.font_size = 26
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_badge.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_badge.position = Vector3(W / 2 - pad * PX, -H / 2 + (40 + lift) * PX, THICK / 2 + 0.002)
	_body.add_child(_badge)

	_area = Area3D.new()
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(W, H, 0.05)
	shape.shape = bs
	_area.add_child(shape)
	_area.input_ray_pickable = interactive
	_area.mouse_entered.connect(func(): _set_hover(true))
	_area.mouse_exited.connect(func(): _set_hover(false))
	_area.input_event.connect(_on_input)
	_body.add_child(_area)
	_refresh_text(_narrow)


func _text3d(color: Color, weight: int, width: int, pixel: float) -> Label3D:
	var l := Label3D.new()
	l.font = Fonts3D.font(weight, width)
	l.modulate = color
	l.outline_size = 0
	l.pixel_size = pixel
	l.double_sided = false
	l.shaded = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	l.render_priority = 1
	return l


## The back's printing, as the web draws it: an inset frame, the stacked READ / THE / ROOM
## wordmark (condensed, tipped a little) with THE on a stamp, and two corner pips.
func _back_logo() -> Node3D:
	var n := Node3D.new()
	n.rotation.y = PI
	n.position.z = -THICK / 2
	var prompt := kind == "prompt"
	var t := Look.card_theme()
	var ink: Color = t.backInk
	var accent: Color = t.backAccent
	var bg: Color = t.backPrompt if prompt else t.backResponse
	var stamp_color: Color = t.backResponse if prompt else accent
	if stamp_color == bg:
		stamp_color = accent

	var frame := _flat(CardMesh.frame(448 * PX, 648 * PX, (22 if Look.corner() > 0.03 else 2) * PX, 4 * PX), Color(ink, 0.55 if prompt else 0.22), 0.001)
	n.add_child(frame)
	var pip_color := Color(ink, 0.8) if prompt else accent
	for at in [Vector2(-191, 291), Vector2(191, -291)]:
		var pip := _flat(CardMesh.face(14 * PX, 14 * PX, 0.0001), pip_color, 0.001)
		pip.position = Vector3(at.x * PX, at.y * PX, pip.position.z)
		n.add_child(pip)

	var mark := Node3D.new()
	mark.rotation.z = 0.06  # canvas rotate(-0.06): a slight anticlockwise tip
	n.add_child(mark)
	var font := Fonts3D.font(900, 75)
	var read := _text3d(ink, 900, 75, PX)
	read.text = "READ"
	read.font_size = 132
	read.position = Vector3(0, 0.176, 0.003)
	var room := _text3d(ink, 900, 75, PX)
	room.text = "ROOM"
	room.font_size = 132
	room.position = Vector3(0, -0.18, 0.003)
	var the := _text3d(ink, 900, 75, PX)
	the.text = "THE"
	the.font_size = 44
	the.position = Vector3(0, -0.012, 0.003)
	var stamp_w: float = (font.get_string_size("THE", HORIZONTAL_ALIGNMENT_LEFT, -1, 44).x + 26) * PX
	var stamp := _flat(CardMesh.face(stamp_w, 52 * PX, 8 * PX), stamp_color, 0.002)
	stamp.position.y = -0.012
	for node in [stamp, read, the, room]:
		mark.add_child(node)
	return n


## Whether the card throws a shadow on the table. The web turns it off for cards held up to the
## camera (hand, judging row): lifted that high, their shadows land far from them as dark blocks.
var casts_shadow := true:
	set(v):
		if v == casts_shadow:
			return
		casts_shadow = v
		if _slab:
			_slab.cast_shadow = _shadow_setting()
var _slab: MeshInstance3D


func _shadow_setting() -> GeometryInstance3D.ShadowCastingSetting:
	return GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## A flat printed shape lying just above the card's surface.
func _flat(mesh: Mesh, color: Color, lift: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.55
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position.z = lift
	return m


## Sets what the card says. pick > 1 shows "PICK n" on prompt cards; pack names the card's pack.
func set_content(text: String, pack := "", pick := 1, narrow := false, order := 0) -> void:
	_text = text
	_pack = pack
	_pick = pick
	_order = order
	_narrow = narrow
	if _label:
		_refresh_text(narrow)


func _refresh_text(narrow := false) -> void:
	var t := _text
	if kind == "prompt":
		t = t.replace("_", "\u2009__________")
	_label.text = t
	# like the web version: start big and shrink until the text fits above the footer.
	# In a fanned hand only the left part of a card shows, so wrap narrower there.
	var pad := 62.0 if _style == "framed" else PAD
	var centered := _style == "centered" and not narrow
	var scale := float(Look.card_font().scale)
	var max_w := 500 * 0.58 - pad if narrow else 500 - pad * 2
	var max_h := 700 - (90.0 if _style == "minimal" else FOOTER_SPACE)
	var size := roundi((44 if narrow else (58 if centered else 50)) * scale)
	var min_size := roundi(24 * scale)
	var f: Font = _label.font
	while size > min_size:
		var dim := f.get_multiline_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, max_w, size)
		if dim.y * 1.08 <= max_h:
			break
		size -= 2
	_label.font_size = size
	_label.width = max_w
	_label.line_spacing = size * (0.0 if scale > 1.1 else 0.1)
	if centered:
		# in the middle of the space above the footer
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.position.x = 0
		_label.position.y = H / 2 - (700 - 70) / 2.0 * PX
	if _style == "minimal":
		_footer.text = _pack_label(_pack).to_upper() if _pack and _text else ""
	else:
		# as on the web: the pack without the game's own prefix, or the game's name
		var label := _pack_label(_pack) if _pack else ""
		_footer.text = ("\u25a0 " + (label if label else "Read The Room").to_upper()) if _text else ""
	_footer.width = max_w
	_footer.autowrap_mode = TextServer.AUTOWRAP_OFF
	_badge.text = ("PICK %d" % _pick) if kind == "prompt" and _pick > 1 and _text else (str(_order) if _order else "")


## The game's own packs drop the "Read The Room:" prefix.
static func _pack_label(pack: String) -> String:
	var re := RegEx.create_from_string("(?i)^read the room\\s*[:\\-\u2013\u2014]\\s*")
	return re.sub(pack, "").strip_edges()


func _update_glow() -> void:
	if not _glow_mesh:
		return
	_glow_mesh.visible = glow.a > 0
	_glow_mat.albedo_color = Look.card_theme().glow if glow == SELECT_RED else glow


func _set_hover(on: bool) -> void:
	_hover = on and interactive
	hovered.emit(self, _hover)


func _on_input(_cam: Node, event: InputEvent, _pos: Vector3, _normal: Vector3, _idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and interactive:
		clicked.emit(self)


## Snap straight to a pose (new cards appear at their spawn point).
func place(t: Transform3D, s: float) -> void:
	global_transform = t
	_scale = s
	_body.scale = Vector3.ONE * s


func _process(delta: float) -> void:
	var goal := target
	if _hover and hover_lift:
		goal.origin += goal.basis.y.normalized() * 0.25 * target_scale + goal.basis.z.normalized() * 0.08
	var k := 1.0 - exp(-delta * 11.0)
	var cur := global_transform
	var q := Quaternion(cur.basis.orthonormalized()).slerp(Quaternion(goal.basis.orthonormalized()), k)
	global_transform = Transform3D(Basis(q), cur.origin.lerp(goal.origin, k))
	_scale = lerpf(_scale, target_scale, k)
	_body.scale = Vector3.ONE * _scale
