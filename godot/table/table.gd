class_name Table3D
extends Node3D
## The 3D card table: walnut table with navy baize, warm lamp light, the two decks, and every
## card in play. Call show_state() whenever the game changes; cards then glide to their places.
## The baize, rail, table body and floor follow the table theme (Look.table_theme()), the decks
## the card theme; both change live.

signal card_clicked(spec: Dictionary)

## Navy baize: a radial colour falloff, fine fibre grain from a mipmapped noise texture (so it
## stays smooth at any distance), and the printed dashed play-area circle, anti-aliased.
const FELT_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform vec3 c0 : source_color = vec3(0.165, 0.235, 0.322);
uniform vec3 c1 : source_color = vec3(0.114, 0.169, 0.235);
uniform vec3 c2 : source_color = vec3(0.078, 0.118, 0.165);
uniform vec4 line_color : source_color = vec4(0.953, 0.929, 0.886, 0.09);
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec3 col = r < 0.65 ? mix(c0, c1, r / 0.65) : mix(c1, c2, (r - 0.65) / 0.35);
	col += (texture(grain, UV * 6.0).r - 0.5) * 0.05;
	// the printed dashed circle: widths in screen-space so it stays crisp and never shimmers
	float ring = abs(r - 0.645);
	float aa = fwidth(r);
	float line = 1.0 - smoothstep(0.0028 - aa, 0.0028 + aa, ring);
	float t = atan(p.y, p.x) / 6.2831853 * 58.0;
	float dash = smoothstep(0.42 - fwidth(t), 0.42 + fwidth(t), fract(t)) * (1.0 - smoothstep(0.98 - fwidth(t), 0.98, fract(t)));
	col = mix(col, line_color.rgb, line_color.a * line * dash * 2.0);
	ALBEDO = col;
	ROUGHNESS = 0.96;
}
"""

## The navy theme as the felt shader's defaults have it (kept exactly, so navy looks as before).
const NAVY_FELT := [Color(0.165, 0.235, 0.322), Color(0.114, 0.169, 0.235), Color(0.078, 0.118, 0.165)]
const NAVY_LINE := Color(0.953, 0.929, 0.886, 0.09)

var camera: Camera3D
var _env: Environment
var _floor_mat: StandardMaterial3D
var _body_mat: StandardMaterial3D
var _rail_mat: StandardMaterial3D
var _felt_mat: ShaderMaterial
var _cards := {}  ## key -> Card3D
var _specs := {}  ## key -> spec, for clicks
var _prompt_deck: Node3D
var _response_deck: Node3D


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = TableLayout.FOV
	camera.near = 0.1
	camera.far = 100
	add_child(camera)
	camera.position = Vector3(0, 7.4, 7.6)
	camera.look_at_from_position(camera.position, Vector3(0, -0.2, 0.2))
	_build_world()
	_build_lights()
	_prompt_deck = _deck("prompt", TableLayout.PROMPT_DECK)
	_response_deck = _deck("response", TableLayout.RESPONSE_DECK)
	_apply_table_look()
	Look.bus().changed.connect(_on_look_changed)


func _on_look_changed() -> void:
	_apply_table_look()
	for deck in [_prompt_deck, _response_deck]:
		_style_deck(deck)


## Colours the baize, rail, table body, floor and background in the table theme.
func _apply_table_look() -> void:
	var t := Look.table_theme()
	var navy := Look.table_theme_id() == "navy"
	var felt: Array = NAVY_FELT if navy else t.felt
	_felt_mat.set_shader_parameter("c0", felt[0])
	_felt_mat.set_shader_parameter("c1", felt[1])
	_felt_mat.set_shader_parameter("c2", felt[2])
	# the shader draws the line a touch stronger than the web's alpha (0.09 for navy's 0.07)
	var line: Color = t.line
	_felt_mat.set_shader_parameter("line_color", NAVY_LINE if navy else Color(line, line.a * 0.09 / 0.07))
	_rail_mat.albedo_color = t.rim
	_body_mat.albedo_color = t.body
	_floor_mat.albedo_color = t.floor
	_env.background_color = t.bg


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	_env = e
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0b1017")
	# The web lights the room with a flat ambient (0.5) plus a hemisphere light (warm from above,
	# dark from below, 0.55). A gradient sky that only lights things, never shows, does both.
	var grad := Gradient.new()
	grad.set_color(0, Color("#fff2df"))
	grad.set_color(1, Color("#0b1017"))
	var sky_tex := GradientTexture2D.new()
	sky_tex.gradient = grad
	sky_tex.fill_from = Vector2(0, 0.4)
	sky_tex.fill_to = Vector2(0, 0.6)
	sky_tex.width = 8
	sky_tex.height = 64
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = sky_tex
	e.sky = Sky.new()
	e.sky.sky_material = sky_mat
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_color = Color("#fff4e6")
	e.ambient_light_sky_contribution = 0.5
	e.ambient_light_energy = 1.05 / PI
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_ACES  # three.js's default, which the web build uses
	# three.js's ACES: colour × 1/0.6, no white point. Godot's applies × 1.8 and rescales so `white` maps to
	# pure white; a far-off white and 0.6 × 1.8 exposure give the same curve, so highlights roll off softly.
	e.tonemap_exposure = 1.0 / (0.6 * 1.8)
	e.tonemap_white = 16.0
	env.environment = e
	add_child(env)

	var floor := MeshInstance3D.new()
	var fm := PlaneMesh.new()
	fm.size = Vector2(80, 80)
	floor.mesh = fm
	floor.position.y = -1.2
	_floor_mat = _mat(Color("#0b1017"), 1.0)
	floor.material_override = _floor_mat
	add_child(floor)

	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 6.7
	cyl.bottom_radius = 6.5
	cyl.height = 0.52
	cyl.radial_segments = 256
	cyl.rings = 1
	body.mesh = cyl
	body.position.y = -0.28
	_body_mat = _mat(Color("#3b2418"), 0.55)
	body.material_override = _body_mat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)

	var felt := MeshInstance3D.new()
	felt.mesh = _disc(6.15, 256)
	felt.position.y = 0.005
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FELT_SHADER
	sm.shader = sh
	var noise := NoiseTexture2D.new()
	noise.width = 512
	noise.height = 512
	noise.seamless = true
	noise.generate_mipmaps = true
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_VALUE
	fn.frequency = 0.5
	noise.noise = fn
	sm.set_shader_parameter("grain", noise)
	felt.material_override = sm
	_felt_mat = sm
	felt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # it is the bottom surface: shadowing itself only makes acne
	add_child(felt)
	var rail := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 6.15
	torus.outer_radius = 6.55
	torus.rings = 256
	torus.ring_segments = 48
	rail.mesh = torus
	rail.position.y = 0.03
	_rail_mat = _mat(Color("#5a3422"), 0.38)
	rail.material_override = _rail_mat
	add_child(rail)


## A flat disc facing up, with UVs spanning its diameter.
func _disc(radius: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		for v in [Vector2.ZERO, Vector2(cos(a0), sin(a0)), Vector2(cos(a1), sin(a1))]:  # clockwise from above = facing up
			st.set_normal(Vector3.UP)
			st.set_uv(v * 0.5 + Vector2(0.5, 0.5))
			st.add_vertex(Vector3(v.x * radius, 0, v.y * radius))
	return st.commit()


func _build_lights() -> void:
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 12, 2.5)
	spot.look_at_from_position(spot.position, Vector3(0, 0, 0.4))
	spot.spot_angle = rad_to_deg(0.72)
	spot.spot_attenuation = 2.0  # inverse square, like the web's decay 2
	spot.spot_angle_attenuation = 1.5  # the web's penumbra 0.75: a soft-edged pool of light
	spot.spot_range = 40
	# Light units: the web's values divided by π (three.js lights are π dimmer than Godot's).
	spot.light_energy = 300.0 / PI
	spot.light_color = Color("#ffe7c7")
	spot.shadow_enabled = Prefs.get_value("quality") != "low"
	spot.shadow_blur = 2.0
	spot.shadow_bias = 0.06
	spot.shadow_normal_bias = 1.5
	add_child(spot)
	var dir := DirectionalLight3D.new()
	dir.position = Vector3(0, 5, 10)
	dir.look_at_from_position(dir.position, Vector3.ZERO)
	dir.light_energy = 0.85 / PI
	dir.light_color = Color("#fff8ee")
	add_child(dir)


func _mat(color: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


## A deck: one block for the stack and a back on top.
func _deck(kind: String, pos: Vector3) -> Node3D:
	# Like the web: one rounded block for the stack, sized to the cards left, and a back-up top card
	# skewed a touch so it reads as a pile rather than a brick.
	var n := Node3D.new()
	n.position = pos
	var stack := Node3D.new()
	stack.name = "Stack"
	stack.rotation.x = -PI / 2  # the block's +Z (its top face) points up
	var sides := MeshInstance3D.new()
	sides.name = "Sides"
	sides.material_override = _stack_sides(Color.WHITE)
	stack.add_child(sides)
	var top_face := MeshInstance3D.new()
	top_face.name = "TopFace"
	top_face.material_override = _mat(Color.WHITE, 0.8)
	top_face.position.z = 0.5
	stack.add_child(top_face)
	n.add_child(stack)
	n.set_meta("kind", kind)
	_style_deck(n)
	add_child(n)
	var top := Card3D.new(kind)
	top.name = "Top"
	n.add_child(top)
	# back up, with the card's head away from the camera so the wordmark reads upright
	top.rotation = Vector3(PI / 2, 0, PI - 0.03)
	_set_deck_count(n, 80)
	return n


const STACK_SHADER := """
shader_type spatial;
// The sides of a deck: the edge colour with a faint line between each card, faded out where
// the lines would be finer than a pixel (so far-off decks don't shimmer).
uniform vec3 edge : source_color;
uniform float pitch = 0.009;
varying float world_y;
void vertex() { world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() {
	float u = world_y / pitch;
	float w = fwidth(u);
	float line = 1.0 - smoothstep(0.0, max(w, 0.0001) * 1.5, abs(fract(u) - 0.5) - 0.32);
	line *= 1.0 - smoothstep(0.35, 0.7, w);
	ALBEDO = edge * (1.0 - 0.22 * line);
	ROUGHNESS = 0.8;
}
"""


## A deck's block in the card theme: its edge colour and corner radius.
func _style_deck(deck: Node3D) -> void:
	var edge: Color = Look.card_theme()[deck.get_meta("kind")].edge
	var meshes := CardMesh.block(Card3D.W, Card3D.H, 1.0, Look.corner())
	var sides: MeshInstance3D = deck.get_node("Stack/Sides")
	sides.mesh = meshes[0]
	(sides.material_override as ShaderMaterial).set_shader_parameter("edge", edge)
	var top_face: MeshInstance3D = deck.get_node("Stack/TopFace")
	top_face.mesh = meshes[1]
	(top_face.material_override as StandardMaterial3D).albedo_color = edge


func _stack_sides(color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = STACK_SHADER
	m.shader = sh
	m.set_shader_parameter("edge", color)
	return m


## Sets a deck's height from the number of cards left in it (as the web: a step per 8 cards).
func _set_deck_count(deck: Node3D, count: int) -> void:
	var height := clampi(ceili(count / 8.0), 1, 14) * 0.014
	var stack: Node3D = deck.get_node("Stack")
	stack.scale = Vector3(1, 1, height)
	stack.position.y = height / 2 - 0.007
	var top: Card3D = deck.get_node("Top")
	top.position = Vector3(0.012, height, 0.01)
	top.target = top.global_transform if top.is_inside_tree() else top.transform
	deck.visible = count > 0


## Lays the table out for this game state.
func show_state(view: Dictionary, hand: Array, me_id: String, my_submitted: Array, selected: Array, judge_pick: int) -> void:
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var specs := TableLayout.compute(view, hand, me_id, my_submitted, selected, judge_pick, aspect)
	_set_deck_count(_prompt_deck, int(view.get("promptsLeft", 80)))
	_set_deck_count(_response_deck, int(view.get("responsesLeft", 80)))
	var seen := {}
	for spec in specs:
		var key: String = spec.key
		seen[key] = true
		_specs[key] = spec
		var card: Card3D = _cards.get(key)
		if card == null:
			card = Card3D.new(spec.kind)
			card.key = key
			add_child(card)
			card.clicked.connect(func(c: Card3D): card_clicked.emit(_specs.get(c.key, {})))
			var from: Card3D = _cards.get(spec.get("spawn_from", ""))
			if from:
				card.place(from.global_transform, from.target_scale)
			elif spec.has("spawn"):
				card.place(_pose_transform(spec.spawn), float(spec.spawn.scale))
			else:
				card.place(_pose_transform(spec.pose), float(spec.pose.scale))
			_cards[key] = card
		card.set_content(str(spec.get("text", "")), str(spec.get("pack", "")), int(spec.get("pick", 1)), bool(spec.get("narrow", false)), int(spec.get("order", 0)))
		card.interactive = bool(spec.get("interactive", false))
		card.hover_lift = bool(spec.get("hover_lift", false))
		card.glow = spec.get("glow", TableLayout.NONE)
		card.dim = bool(spec.get("dim", false))
	for key in _cards.keys():
		if not seen.has(key):
			_cards[key].queue_free()
			_cards.erase(key)
			_specs.erase(key)
	_update_targets()


func _process(_delta: float) -> void:
	_update_targets()


## Camera-space poses follow the camera (and the window's shape), so recompute every frame.
func _update_targets() -> void:
	for key in _cards:
		var spec: Dictionary = _specs[key]
		var c: Card3D = _cards[key]
		c.target = _pose_transform(spec.pose)
		c.target_scale = float(spec.pose.scale)


func _pose_transform(pose: Dictionary) -> Transform3D:
	var rot: Vector3 = pose.rot
	var basis := Basis.from_euler(rot, EULER_ORDER_XYZ)  # the same as three.js "XYZ"
	if not pose.get("face_up", true):
		basis = basis * Basis(Vector3.UP, PI)
	var t := Transform3D(basis, pose.pos)
	if pose.space == "camera" and camera:
		return camera.global_transform * t
	return t


## Screen position (in this viewport's pixels) of the middle-bottom of a card, for name tags.
func card_screen_point(key: String) -> Variant:
	var c: Card3D = _cards.get(key)
	if not c or not camera:
		return null
	var bottom := c.global_transform * Vector3(0, -Card3D.H / 2 * c.target_scale, 0)
	if camera.is_position_behind(bottom):
		return null
	return camera.unproject_position(bottom)
