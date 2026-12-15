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
## The card's words are ordinary glyph images (see Fonts3D.card_font), drawn this many times
## bigger than the card's own pixels and scaled down, so they stay sharp up close.
const TEXT_SCALE := 2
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
var dim := false

## How the card moves toward its pose: a spring that settles with a little give
## (damping under critical), checked often enough to stay steady at any frame rate.
const STIFFNESS := 150.0
const DAMPING := 20.0  ## critical would be 2 * sqrt(STIFFNESS), about 24.5
const SPIN_STIFFNESS := 170.0
const SPIN_DAMPING := 23.0
const STEP := 1.0 / 120.0
## A card flying a long way rises off the table on the way, so it arcs over the others.
const ARC := 0.11
const ARC_MAX := 0.4
## It tips a little with its speed, like a card skimming through the air.
const LEAN := 0.05
const LEAN_MAX := 0.2

var _text := ""
var _pack := ""
var _pick := 1
var _order := 0
var _narrow := false
var _hover := false
var _scale := 1.0
var _vel := Vector3.ZERO
var _spin := Vector3.ZERO  ## angular velocity, world space
var _scale_vel := 0.0
var _lean := Vector3.ZERO  ## world-space axis * angle, eased
var _dim_t := 0.0  ## 0 lit .. 1 dimmed, eased
var _glow_now := Color(1, 1, 1, 0)  ## the halo as drawn, eased toward its goal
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
	_apply_body()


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
	_face_mat.albedo_color = colors.bg.darkened(0.35 * _dim_t)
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
	_label = _text3d(colors.fg, 780, 100, PX / TEXT_SCALE)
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
	read.position = Vector3(0, 0.188, 0.003)
	var room := _text3d(ink, 900, 75, PX)
	room.text = "ROOM"
	room.font_size = 132
	room.position = Vector3(0, -0.204, 0.003)
	var the := _text3d(ink, 900, 75, PX)
	the.text = "THE"
	# THE on its stamp, with room to breathe between READ and ROOM
	the.font_size = 50
	the.position = Vector3(0, -0.014, 0.003)
	var stamp_w: float = (font.get_string_size("THE", HORIZONTAL_ALIGNMENT_LEFT, -1, 50).x + 30) * PX
	var stamp := _flat(CardMesh.face(stamp_w, 60 * PX, 9 * PX), stamp_color, 0.002)
	stamp.position.y = -0.014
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
	if _label and text == _text and pack == _pack and pick == _pick and order == _order and narrow == _narrow:
		return  # the table lays out again as the pointer moves: skip the text layout when nothing changed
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
	# as on the web: one size for every card; the words wrap, and whatever runs past the space
	# above the footer is cut off with "…". In a fanned hand only the left part of a card
	# shows, so wrap narrower there.
	var pad := 62.0 if _style == "framed" else PAD
	var centered := _style == "centered" and not narrow
	var scale := float(Look.card_font().scale)
	var max_w := 500 * 0.58 - pad if narrow else 500 - pad * 2
	var max_h := 700 - (90.0 if _style == "minimal" else FOOTER_SPACE)
	# hand cards (narrow) use a smaller size: only their left part shows, and at 36 hardly any
	# word needs breaking there
	var size := roundi((CardText.HAND_SIZE if narrow else (58 if centered else 50)) * scale)
	var lh := 1.08 if scale > 1.1 else 1.18
	var f: Font = _label.font
	# laid out at the size the label really draws at: a raster font's hinting doesn't scale
	# evenly, so a line that fits at 1x can spill at 2x
	var px := size * TEXT_SCALE
	var lines := CardText.layout(t, f, px, max_w * TEXT_SCALE, floori(max_h / (size * lh)))
	_label.text = "\n".join(lines)
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_label.font_size = px
	_label.width = max_w * TEXT_SCALE
	# the web's line height (size x 1.18, or 1.08 for big fonts)
	_label.line_spacing = px * lh - f.get_height(px)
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


## The halo the card should have now: its glow, or a faint white one under the pointer
## (as the web draws it).
func _glow_goal() -> Color:
	if glow.a > 0:
		var c: Color = Look.card_theme().glow if glow == SELECT_RED else glow
		return Color(c, 0.95 * glow.a)
	if _hover:
		return Color(1, 1, 1, 0.35)
	return Color(_glow_now, 0)


func _update_glow() -> void:
	if not _glow_mesh:
		return
	if _calm():
		_glow_now = _glow_goal()
	_draw_glow()


func _draw_glow() -> void:
	if not _glow_mesh:
		return
	_glow_mesh.visible = _glow_now.a > 0.004
	_glow_mat.albedo_color = _glow_now


func _set_hover(on: bool) -> void:
	_hover = on and interactive
	_update_glow()
	hovered.emit(self, _hover)


func _on_input(_cam: Node, event: InputEvent, _pos: Vector3, _normal: Vector3, _idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and interactive:
		clicked.emit(self)


## How far a card under the pointer tips (radians at its edge): the side you point at dips away.
const TILT := Vector2(0.3, 0.2)
## Where the pointer is taken to be, in viewport pixels (Table3D.pointer_override); negative = the mouse.
static var pointer_override := Vector2(-1, -1)


## The tip of a hovered card toward where the pointer is on it (world-space axis * angle).
func _pointer_tilt() -> Vector3:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if not cam:
		return Vector3.ZERO
	var at := pointer_override if pointer_override.x >= 0 else vp.get_mouse_position()
	var from := cam.project_ray_origin(at)
	var dir := cam.project_ray_normal(at)
	var b := global_transform.basis.orthonormalized()
	var facing := dir.dot(b.z)
	if absf(facing) < 0.05:
		return Vector3.ZERO
	var hit := from + dir * ((global_transform.origin - from).dot(b.z) / facing)
	var local := b.inverse() * (hit - global_transform.origin)
	var u := local.x / (W / 2 * _scale)
	var v := local.y / (H / 2 * _scale)
	if absf(u) > 1.5 or absf(v) > 1.5:
		return Vector3.ZERO  # the keyboard's cursor is on it, not the pointer
	return b * Vector3(v * TILT.y, clampf(u, -1.0, 1.0) * TILT.x, 0.0).limit_length(TILT.x)


const BLOB_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;
// The shade under a card: a soft rounded rectangle, tight and dark for a card lying on the
// baize, wide and faint for one in the air.
uniform vec2 size = vec2(1.0, 1.4);  // the quad's size
uniform vec2 half = vec2(0.5, 0.7);  // the card's half-size
uniform float soft = 0.05;
uniform float strength = 0.4;
void fragment() {
	vec2 p = (UV - 0.5) * size;
	vec2 q = abs(p) - half + 0.07;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.07;
	float a = 1.0 - smoothstep(-soft * 0.5, soft, d);
	ALBEDO = vec3(0.0);
	ALPHA = a * a * strength;
}
"""
static var _blob_shader: Shader


## The contact-shadow shader (the decks use it too).
static func blob_shader() -> Shader:
	if not _blob_shader:
		_blob_shader = Shader.new()
		_blob_shader.code = BLOB_SHADER
	return _blob_shader


static var _blob_mesh: PlaneMesh
## Lying on (or flying low over) the table: the card shades the baize under it. Set by the table.
var grounded := false
var _blob: MeshInstance3D
var _blob_mat: ShaderMaterial


func _update_blob() -> void:
	var o := global_transform.origin
	var h := o.y - 0.02
	var r := Vector2(o.x, o.z).length()
	var strength := 0.0
	if grounded and visible and h < 1.8:
		strength = 0.62 * (1.0 - smoothstep(0.0, 1.8, h)) * (1.0 - smoothstep(5.2, 5.75, r))
	if strength < 0.01:
		if _blob:
			_blob.visible = false
		return
	if not _blob:
		if not _blob_mesh:
			_blob_mesh = PlaneMesh.new()
			_blob_mesh.size = Vector2.ONE
		_blob = MeshInstance3D.new()
		_blob.mesh = _blob_mesh
		_blob.top_level = true
		_blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_blob_mat = ShaderMaterial.new()
		_blob_mat.shader = blob_shader()
		_blob_mat.render_priority = -1
		_blob.material_override = _blob_mat
		add_child(_blob)
	_blob.visible = true
	# the card's outline as it falls on the table: its own axes, flattened
	var b := global_transform.basis.orthonormalized()
	var ax := Vector3(b.x.x, 0, b.x.z)
	var ay := Vector3(b.y.x, 0, b.y.z)
	var half := Vector2(maxf(ax.length(), 0.05) * W / 2, maxf(ay.length(), 0.05) * H / 2) * _scale
	var soft := 0.035 + maxf(h, 0.0) * 0.3
	var size := (half + Vector2.ONE * soft) * 2.0
	var x := ax.normalized() if ax.length() > ay.length() else ay.normalized().cross(Vector3.UP)
	var z := x.cross(Vector3.UP)
	_blob.global_transform = Transform3D(Basis(x * size.x, Vector3.UP, z * size.y), Vector3(o.x, 0.0075, o.z))
	_blob_mat.set_shader_parameter("size", size)
	_blob_mat.set_shader_parameter("half", half)
	_blob_mat.set_shader_parameter("soft", soft)
	_blob_mat.set_shader_parameter("strength", strength)


var _held_until := 0  ## (msec of deal_clock) waiting in the deck to be dealt: unseen and still till then
## Game time for dealing, in msec: it advances by the frames drawn, not the wall clock, so a slow
## or hitched frame can't let several cards out of the deck at once.
static var deal_clock := 0


## Keep the card unseen where it was placed (in the deck) until then, ms on the ticks clock.
func hold(until_ms: int) -> void:
	_held_until = maxi(until_ms, 1)  # (0 means not held: the first deal of all starts at clock 0)
	visible = false


## Snap straight to a pose (new cards appear at their spawn point).
func place(t: Transform3D, s: float) -> void:
	global_transform = t
	_scale = s
	_vel = Vector3.ZERO
	_spin = Vector3.ZERO
	_scale_vel = 0.0
	_lean = Vector3.ZERO
	_dim_t = 1.0 if dim else 0.0
	_glow_now = _glow_goal()
	if _face_mat:
		_face_mat.albedo_color = _colors().bg.darkened(0.35 * _dim_t)
	_draw_glow()
	_apply_body()


static func _calm() -> bool:
	return bool(Prefs.get_value("reduceMotion"))


func _goal() -> Transform3D:
	var goal := target
	if _hover and hover_lift:
		goal.origin += goal.basis.y.normalized() * 0.25 * target_scale + goal.basis.z.normalized() * 0.08
	return goal


func _goal_scale() -> float:
	if _hover:
		return target_scale * (1.08 if hover_lift else 1.06)
	return target_scale


func _process(delta: float) -> void:
	if _lead:
		if is_instance_valid(_lead) and _lead.is_inside_tree() and _lead._followers.has(self):
			return  # flying in its leader's packet: placed by the leader
		_lead = null
		visible = true
		_held_until = 0
	if _held_until:
		if deal_clock < _held_until:
			_update_blob()
			return
		_held_until = 0
		visible = true
		# lifted off the deck before it turns, clear of the next card coming off it
		if not _calm():
			_vel.y = maxf(_vel.y, 3.0)
	delta = minf(delta, 0.1)  # after a hitch, carry on rather than leap
	var goal := _goal()
	var goal_scale := _goal_scale()
	if _calm():
		_ease(delta, goal, goal_scale)
	else:
		var steps := maxi(1, ceili(delta / STEP))
		var dt := delta / steps
		for i in steps:
			_spring(dt, goal, goal_scale)
		# tip with the speed, eased so it never snaps
		var lean_goal := Vector3.ZERO
		var flat := Vector3(_vel.x, 0, _vel.z)
		if flat.length() > 0.05:
			var angle := minf(flat.length() * LEAN, LEAN_MAX)
			lean_goal = Vector3.UP.cross(flat).normalized() * -angle
		if _hover:
			lean_goal += _pointer_tilt()
		_lean = _lean.lerp(lean_goal, 1.0 - exp(-delta * 10.0))
	_keep_above_table()
	_carry()
	var k := 1.0 - exp(-delta * (60.0 if _calm() else 12.0))
	# dimming and the halo fade rather than switch
	var dim_goal := 1.0 if dim else 0.0
	if not is_equal_approx(_dim_t, dim_goal):
		_dim_t = dim_goal if absf(_dim_t - dim_goal) < 0.004 else lerpf(_dim_t, dim_goal, k)
		_face_mat.albedo_color = _colors().bg.darkened(0.35 * _dim_t)
	var glow_goal := _glow_goal()
	if _glow_now != glow_goal:
		# a halo that isn't showing yet fades in at its new colour
		var from := _glow_now if _glow_now.a > 0.004 else Color(glow_goal, 0.0)
		var g := from.lerp(glow_goal, k)
		var near := absf(g.r - glow_goal.r) + absf(g.g - glow_goal.g) + absf(g.b - glow_goal.b) + absf(g.a - glow_goal.a) < 0.01
		_glow_now = glow_goal if near else g
		_draw_glow()
	_apply_body()
	_update_blob()


## Coming down onto a pile or a deck: how far to hold the card up so it can't cut through the
## cards it lands on. A card lying flat dips no lower than its centre, but one still turning or
## tipped reaches down by a corner: it keeps that much higher until it has turned flat, and so
## drops onto the pile rather than slicing into it. Cards headed anywhere but flat on the table
## (your hand, the seats, cards held up to you) need none.
func _lands_flat(goal: Transform3D) -> bool:
	return absf(goal.basis.z.normalized().y) >= 0.9 and goal.origin.y <= 1.5


func _clearance(goal: Transform3D) -> float:
	if not _lands_flat(goal):
		return 0.0
	var b: Basis = _body.global_transform.basis if _body else global_transform.basis
	var dip := absf(b.x.y) * W / 2 + absf(b.y.y) * H / 2 + absf(b.z.y) * THICK / 2
	var g := goal.basis.scaled(Vector3.ONE * target_scale)
	var rest := absf(g.x.y) * W / 2 + absf(g.y.y) * H / 2 + absf(g.z.y) * THICK / 2
	return maxf(0.0, dip - rest)


## Whatever the motion, no corner goes through the baize or the rail: a card turning near the
## table (leaving a deck, landing on a pile, swinging up into a seat's fan) is held up by however
## far its turn reaches below its centre.
func _keep_above_table() -> void:
	var d := _below_table()
	if d > 0.0:
		global_transform.origin.y += d
		if _vel.y < 0:
			_vel.y = 0.0


## How far the card's lowest corner is down through the baize or the rail (0 when clear).
func _below_table() -> float:
	var o := global_transform.origin
	var r := Vector2(o.x, o.z).length()
	if r > 6.75 or o.y > 2.0:
		return 0.0
	var b := global_transform.basis.orthonormalized()
	var a := _lean.length()
	if a > 0.0001:
		b = Basis(_lean / a, a) * b
	b = b.scaled(Vector3.ONE * _scale)
	var reach := absf(b.x.y) * W / 2 + absf(b.y.y) * H / 2 + absf(b.z.y) * THICK / 2
	# the rail is a tube of radius 0.2 round r = 6.35, centred 0.03 up; a card's corner can reach
	# past its centre by up to its own half-size, so take the highest surface it could be over
	var span := (absf(b.x.x) + absf(b.x.z)) * W / 2 + (absf(b.y.x) + absf(b.y.z)) * H / 2
	var top := 0.005
	var near := clampf(6.35, r - span, r + span)
	if absf(near - 6.35) < 0.2:
		top = 0.03 + sqrt(0.04 - pow(near - 6.35, 2))
	return maxf(0.0, top + 0.002 + reach - o.y)


## A seat's hand is dealt as one packet: the first card flies and the others ride with it,
## each where it will sit in the finished fan relative to the first, but closed up while far
## off and opening out as the packet arrives. They're only ever turned within their own plane
## and kept a card's thickness apart along it, so however the packet swings they never cross.
var _lead: Card3D = null  ## riding in this card's packet
var _followers: Array = []


func lead_packet(cards: Array) -> void:
	for c: Card3D in cards:
		if c != self:
			c._lead = self
			_followers.append(c)


func _carry() -> void:
	if _followers.is_empty():
		return
	var rest := Transform3D(target.basis.orthonormalized(), target.origin)
	var inv := rest.affine_inverse()
	var dist := global_transform.origin.distance_to(rest.origin)
	var p := smoothstep(1.6, 0.12, dist)  # 0 far off, 1 arriving
	var me := Transform3D(global_transform.basis.orthonormalized(), global_transform.origin)
	var k := _scale / maxf(target_scale, 0.001)
	var tip := Basis.IDENTITY
	if _lean.length() > 0.0001:
		tip = Basis(_lean.normalized(), _lean.length())
	var cards: Array = []
	var lowest := 0.0
	for c in _followers.duplicate():
		if not is_instance_valid(c) or not c.is_inside_tree():
			_followers.erase(c)
			continue
		var rel := inv * Transform3D(c.target.basis.orthonormalized(), c.target.origin)
		var turn := atan2(rel.basis.x.y, rel.basis.x.x)
		var off := Vector3(rel.origin.x * p, rel.origin.y * p, rel.origin.z)
		c.global_transform = Transform3D(me.basis * Basis(Vector3(0, 0, 1), turn * p), me.origin + tip * (me.basis * (off * k)))
		c._lean = _lean
		c._scale = _scale * c.target_scale / maxf(target_scale, 0.001)
		c._scale_vel = _scale_vel
		c._vel = _vel
		c._spin = Vector3.ZERO
		c._held_until = 0
		c.visible = visible
		lowest = maxf(lowest, c._below_table())
		cards.append(c)
	# the packet stays up off the table as a whole
	if lowest > 0.0:
		global_transform.origin.y += lowest
		for c: Card3D in cards:
			c.global_transform.origin.y += lowest
		_vel.y = maxf(_vel.y, 0.0)
	for c: Card3D in cards:
		c._apply_body()
	# landed: each settles the last hair on its own
	if p >= 1.0 and dist < 0.02 and _vel.length() < 0.05:
		for c: Card3D in cards:
			c._lead = null
		_followers.clear()


## Reduce motion: glide straight there, no give, arc or tip.
func _ease(delta: float, goal: Transform3D, goal_scale: float) -> void:
	var k := 1.0 - exp(-delta * 11.0)
	var cur := global_transform
	var q := Quaternion(cur.basis.orthonormalized()).slerp(Quaternion(goal.basis.orthonormalized()), k)
	global_transform = Transform3D(Basis(q), cur.origin.lerp(goal.origin, k))
	_scale = lerpf(_scale, goal_scale, k)
	_vel = Vector3.ZERO
	_spin = Vector3.ZERO
	_scale_vel = 0.0
	_lean = Vector3.ZERO


func _spring(dt: float, goal: Transform3D, goal_scale: float) -> void:
	var cur := global_transform
	var to := goal.origin - cur.origin
	# close enough and all but still: sit exactly on the pose (float noise would leave it
	# hunting a hair away forever)
	if to.length_squared() < 0.000001 and _vel.length_squared() < 0.0001 and _spin.length_squared() < 0.0001 \
			and absf(goal_scale - _scale) < 0.0005 and absf(_scale_vel) < 0.01 \
			and Quaternion(cur.basis.orthonormalized()).angle_to(Quaternion(goal.basis.orthonormalized())) < 0.005:
		global_transform = Transform3D(goal.basis.orthonormalized(), goal.origin)
		_vel = Vector3.ZERO
		_spin = Vector3.ZERO
		_scale = goal_scale
		_scale_vel = 0.0
		return
	# rise while there's far to go across the table, settling back as it lands (a card
	# already lifting toward the camera, or dropping from it, needs no extra rise)
	var across := Vector2(to.x, to.z).length()
	var flatness := across / maxf(to.length(), 0.0001)
	var aim := goal.origin + Vector3.UP * minf(across * ARC, ARC_MAX) * flatness * flatness
	var lift := _clearance(goal)
	aim.y += lift
	_vel += ((aim - cur.origin) * STIFFNESS - _vel * DAMPING) * dt
	var pos := cur.origin + _vel * dt
	# landing flat on the table or a pile, the spring's give mustn't carry it down into the
	# cards beneath: it settles onto its place from above
	if _lands_flat(goal) and Vector2(pos.x - goal.origin.x, pos.z - goal.origin.z).length() < 1.5:
		var floor_y := goal.origin.y + lift
		if pos.y < floor_y:
			pos.y = floor_y
			_vel.y = maxf(_vel.y, 0.0)
	# turning: the same spring, on the angle still to go
	var q := Quaternion(cur.basis.orthonormalized())
	var err := Quaternion(goal.basis.orthonormalized()) * q.inverse()
	if err.w < 0:
		err = -err  # the short way round
	# the turn still to go, as axis * angle (worked out here: Quaternion.get_axis() stops
	# normalising for tiny angles, which would stall the last fraction of a degree)
	var v := Vector3(err.x, err.y, err.z)
	var sin_half := v.length()
	var to_turn := v / sin_half * 2.0 * atan2(sin_half, err.w) if sin_half > 1e-7 else Vector3.ZERO
	_spin += (to_turn * SPIN_STIFFNESS - _spin * SPIN_DAMPING) * dt
	var turn := _spin.length() * dt
	if turn > 0.000001:
		q = (Quaternion(_spin / _spin.length(), turn) * q).normalized()
	global_transform = Transform3D(Basis(q), pos)
	_scale_vel += ((goal_scale - _scale) * STIFFNESS - _scale_vel * DAMPING) * dt
	_scale += _scale_vel * dt


## The body carries the size and the tip (the card's own pose stays exact for picking).
func _apply_body() -> void:
	if not _body:
		return
	var b := Basis.IDENTITY
	var a := _lean.length()
	if a > 0.0001:
		var local := (global_transform.basis.orthonormalized().inverse() * _lean).normalized()
		b = Basis(local, a)
	_body.transform.basis = b.scaled(Vector3.ONE * _scale)
