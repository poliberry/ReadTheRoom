class_name Table3D
extends Node3D
## The 3D card table: walnut table with baize, warm lamp light, the two decks and every card in play. Call show_state() whenever the game changes.
## The baize, rail, woodwork and floor follow the table theme (TableSet dresses the rest); the decks follow the card theme.
## TableCamera leans with the pointer, moves in for judging and nods at the reveal; Reduce motion turns that and the lamp swell off.

signal card_clicked(spec: Dictionary)

## Navy baize: radial colour falloff, fine fibre grain from a mipmapped noise texture, and the printed dashed play-area circle.
const FELT_SHADER := """
shader_type spatial;
render_mode diffuse_lambert;  // keep the lamp's soft sheen: it lifts and greys the felt
uniform vec3 c0 : source_color = vec3(0.165, 0.235, 0.322);
uniform vec3 c1 : source_color = vec3(0.114, 0.169, 0.235);
uniform vec3 c2 : source_color = vec3(0.078, 0.118, 0.165);
uniform vec4 line_color = vec4(0.953, 0.929, 0.886, 0.07);  // sRGB
uniform float grain_scale = 6.0;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fibres : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float fibre_depth = 0.0;  // the nap's relief (0 on low quality, and where there's no map)
uniform float rail_shade = 0.0;  // 1 on the table: the baize darkens in under the rail's padding
uniform float nap = 0.0;  // brushed cloth: lighter and darker patches as the pile lies
vec3 to_srgb(vec3 c) { return mix(12.92 * c, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c)); }
vec3 to_linear(vec3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c)); }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec3 col = r < 0.65 ? mix(c0, c1, r / 0.65) : mix(c1, c2, clamp((r - 0.65) / 0.35, 0.0, 1.0));
	col += (texture(grain, UV * grain_scale).r - 0.5) * 0.011;  // ±5/255 of sRGB noise
	float lie = texture(grain, UV * grain_scale * 0.013 + vec2(0.37, 0.11)).r + texture(grain, UV * grain_scale * 0.031).r - 1.0;
	col *= 1.0 + lie * 0.085 * nap;
	col *= 1.0 + 0.22 * nap * (1.0 - smoothstep(0.0, 0.75, r));  // the lamp's pool, a little hotter in the middle
	// the printed dashed circle, widths in screen space so it stays crisp
	float ring = abs(r - 0.645);
	float aa = fwidth(r);
	float line = 1.0 - smoothstep(0.0049 - aa, 0.0049 + aa, ring);
	float t = atan(p.y, p.x) / 6.2831853 * 58.0;
	float dash = smoothstep(0.42 - fwidth(t), 0.42 + fwidth(t), fract(t)) * (1.0 - smoothstep(0.98 - fwidth(t), 0.98, fract(t)));
	// blended in sRGB (a linear blend would be several times brighter)
	col = to_linear(mix(to_srgb(max(col, 0.0)), line_color.rgb, line_color.a * line * dash));
	// occluded where it runs in under the rail (which starts at r = 1)
	col *= 1.0 - rail_shade * 0.6 * smoothstep(0.93, 1.0, r);
	ALBEDO = col;
	ROUGHNESS = 0.96;
	NORMAL_MAP = texture(fibres, UV * grain_scale * 3.0).rgb;
	NORMAL_MAP_DEPTH = fibre_depth;
}
"""

## The navy theme as the felt shader's defaults have it.
const NAVY_FELT := [Color(0.165, 0.235, 0.322), Color(0.114, 0.169, 0.235), Color(0.078, 0.118, 0.165)]
const NAVY_LINE := Color(0.953, 0.929, 0.886, 0.07)

var camera: TableCamera
## Where the pointer is taken to be, in viewport pixels, instead of the mouse (tests have none); negative = the real one.
var pointer_override := Vector2(-1, -1):
	set(v):
		pointer_override = v
		Card3D.pointer_override = v
var _env: Environment
var _set: TableSet
var _lamp: SpotLight3D
var _lamp_energy := 1.0
var _lamp_color := Color.WHITE
var _swell := 0.0  ## the lamp's swell at a reveal, 1 fading to 0
var _chaos: TableChaos
var _mood := {"gain": 1.0, "tint": Color.WHITE, "amount": 0.0, "ambient": 1.0, "ambient_tint": Color.WHITE}  ## the lamp's Chaos mood, eased
var _ambient_energy := 1.0
var _ambient_color := Color.WHITE
var _base_push := 0.0
var _phase := ""
var _halo: MeshInstance3D
var _halo_mat: StandardMaterial3D
var _halo_now := 0.0
var _felt_mat: ShaderMaterial
var _cards := {}  ## key -> Card3D
var _specs := {}  ## key -> spec, for clicks
var _state := []  ## show_state's last arguments, to lay the hand out again as the pointer moves
var _hovered_key := ""
var _pointed := ""  ## the card the keyboard or controller cursor is on
var _submit_order := []
var _submit_round := -1
var _unhover_at := 0  ## when the pointer left a card (ms): the hand closes up a moment later
var _prompt_deck: Node3D
var _response_deck: Node3D


func _ready() -> void:
	camera = TableCamera.new()
	add_child(camera)
	_build_world()
	_build_lights()
	_prompt_deck = _deck("prompt", TableLayout.PROMPT_DECK)
	_response_deck = _deck("response", TableLayout.RESPONSE_DECK)
	_chaos = TableChaos.new()
	_chaos.table = self
	add_child(_chaos)
	_ambient_energy = _env.ambient_light_energy
	_ambient_color = _env.ambient_light_color
	_apply_table_look()
	Look.bus().changed.connect(_on_look_changed)


func _notification(what: int) -> void:
	# the set is shared (TableSet.take): hand it back rather than free it with the table
	if what == NOTIFICATION_PREDELETE:
		TableSet.release(self)


func _on_look_changed() -> void:
	_apply_table_look()
	for deck in [_prompt_deck, _response_deck]:
		_style_deck(deck)


static var _felt_shader: Shader
static var _grain: NoiseTexture2D


## A felt material (FELT_SHADER, in the table theme); grain_scale = noise repeats across the mesh's UVs.
static func felt_material(grain_scale: float) -> ShaderMaterial:
	if not _felt_shader:
		_felt_shader = Shader.new()
		_felt_shader.code = FELT_SHADER
		_grain = NoiseTexture2D.new()
		_grain.width = 512
		_grain.height = 512
		_grain.seamless = true
		_grain.generate_mipmaps = true
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_VALUE
		fn.frequency = 0.5
		_grain.noise = fn
	var sm := ShaderMaterial.new()
	sm.shader = _felt_shader
	sm.set_shader_parameter("grain", _grain)
	sm.set_shader_parameter("grain_scale", grain_scale)
	style_felt(sm)
	return sm


## Colours a felt material (FELT_SHADER) in the table theme; the menu backdrop uses it too.
static func style_felt(mat: ShaderMaterial) -> void:
	var t := Look.table_theme()
	var navy := Look.table_theme_id() == "navy"
	var felt: Array = NAVY_FELT if navy else t.felt
	mat.set_shader_parameter("c0", felt[0])
	mat.set_shader_parameter("c1", felt[1])
	mat.set_shader_parameter("c2", felt[2])
	mat.set_shader_parameter("line_color", NAVY_LINE if navy else t.line)


## Colours the baize, rail, table body, floor and background in the table theme.
func _apply_table_look() -> void:
	var t := Look.table_theme()
	style_felt(_felt_mat)
	_set.apply_look()
	_env.background_color = t.bg


func _build_world() -> void:
	var env := RoomLight.environment(Color("#0b1017"))
	_env = env.environment
	add_child(env)

	var low: bool = Prefs.get_value("quality") == "low"
	TableSet.add_reflections(_env)

	_set = TableSet.take(self)
	_set.room.show_haze(false)

	var felt := MeshInstance3D.new()
	felt.mesh = _disc(6.15, 256)
	felt.position.y = 0.005
	var sm := felt_material(6.0)
	felt.material_override = sm
	_felt_mat = sm
	felt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # it is the bottom surface: shadowing itself only makes acne
	add_child(felt)
	sm.set_shader_parameter("rail_shade", 1.0)
	sm.set_shader_parameter("nap", 1.0)
	if not low:
		sm.set_shader_parameter("fibres", load("res://table/models/tex/felt_normal.png"))
		sm.set_shader_parameter("fibre_depth", 0.22)


## A flat disc facing up, with UVs spanning its diameter.
func _disc(radius: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		for v in [Vector2.ZERO, Vector2(cos(a0), sin(a0)), Vector2(cos(a1), sin(a1))]:  # clockwise from above = facing up
			st.set_normal(Vector3.UP)
			st.set_tangent(Plane(Vector3.RIGHT, 1.0))
			st.set_uv(v * 0.5 + Vector2(0.5, 0.5))
			st.add_vertex(Vector3(v.x * radius, 0, v.y * radius))
	return st.commit()


func _build_lights() -> void:
	_lamp = RoomLight.add_lights(self)
	_lamp_energy = _lamp.light_energy
	_lamp_color = _lamp.light_color


func _mat(color: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


func _deck(kind: String, pos: Vector3) -> Node3D:
	# one rounded block for the stack, sized to the cards left, and a back-up top card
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
	var shade := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(Card3D.W + 0.24, Card3D.H + 0.24)
	shade.mesh = q
	var shade_mat := ShaderMaterial.new()
	shade_mat.shader = Card3D.blob_shader()
	shade_mat.set_shader_parameter("size", q.size)
	shade_mat.set_shader_parameter("half", Vector2(Card3D.W, Card3D.H) / 2)
	shade_mat.set_shader_parameter("soft", 0.11)
	shade_mat.set_shader_parameter("strength", 0.6)
	shade_mat.render_priority = -1
	shade.material_override = shade_mat
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.position.y = 0.0075 - pos.y
	n.add_child(shade)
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
	var m := Shaders.material(STACK_SHADER)
	m.set_shader_parameter("edge", color)
	return m


## Sets a deck's height from the number of cards left in it (a step per 8 cards).
func _set_deck_count(deck: Node3D, count: int) -> void:
	var height := clampi(ceili(count / 8.0), 1, 14) * 0.014
	var stack: Node3D = deck.get_node("Stack")
	stack.scale = Vector3(1, 1, height)
	stack.position.y = height / 2 - 0.007
	var top: Card3D = deck.get_node("Top")
	top.position = Vector3(0.012, height, 0.01)
	top.target = top.global_transform if top.is_inside_tree() else top.transform
	deck.visible = count > 0


func show_state(view: Dictionary, hand: Array, me_id: String, my_submitted: Array, selected: Array, judge_pick: int) -> void:
	if _phase == "" and int(view.get("round", 0)) <= 1:
		camera.establish()  # a new game (not a rejoin): open on the room
	_state = [view, hand, me_id, my_submitted, selected, judge_pick]
	_stage(str(view.get("phase", "")))
	_track_submits(view, me_id)
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var specs := TableLayout.compute(view, hand, me_id, my_submitted, selected, judge_pick, aspect, _hovered_key, _submit_order)
	_set_deck_count(_prompt_deck, int(view.get("promptsLeft", 80)))
	_set_deck_count(_response_deck, int(view.get("responsesLeft", 80)))
	var seen := {}
	var dealt := []  ## new cards coming out of a deck, dealt one after another below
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
			card.hovered.connect(_on_hover)
			var from: Card3D = _cards.get(spec.get("spawn_from", ""))
			if from:
				card.place(from.global_transform, from.target_scale)
			elif spec.has("spawn"):
				card.place(_pose_transform(spec.spawn), float(spec.spawn.scale))
				dealt.append(card)
			else:
				card.place(_pose_transform(spec.pose), float(spec.pose.scale))
			_cards[key] = card
		card.set_content(str(spec.get("text", "")), str(spec.get("pack", "")), int(spec.get("pick", 1)), bool(spec.get("narrow", false)), int(spec.get("order", 0)))
		card.interactive = bool(spec.get("interactive", false))
		card.hover_lift = bool(spec.get("hover_lift", false))
		card.glow = spec.get("glow", TableLayout.NONE)
		card.dim = bool(spec.get("dim", false))
	_deal(dealt)
	_chaos.show_view(view)
	for key in _cards.keys():
		if not seen.has(key):
			_cards[key].queue_free()
			_cards.erase(key)
			_specs.erase(key)
	_update_targets()


## Cards leaving a deck together go one after another: your hand first, then the prompts, then round the seats.
## Each waits unseen in the deck for its turn, so none pass through each other on the way out.
func _deal(cards: Array) -> void:
	if cards.size() < 2 or Card3D._calm():
		return
	var now := Card3D.deal_clock
	for slots in Table3D.deal_slots(cards.map(func(c: Card3D) -> String: return c.key)):
		for s in slots:
			var c: Card3D = cards[s[0]]
			c.hold(now + int(s[1]))
	var packets := {}
	for c: Card3D in cards:
		if c.key.begins_with("seat-"):
			var who := c.key.substr(0, c.key.rfind("-"))
			if not packets.has(who):
				packets[who] = []
			packets[who].append(c)
	for who in packets:
		var p: Array = packets[who]
		if p.size() > 1:
			(p[0] as Card3D).lead_packet(p)


## Cards dealt together leave their deck one after another, each far enough behind the last to be clear of the deck
## before the next turns out of it. Each deck deals at once. Returns, per deck, [index into keys, delay in ms] pairs.
static func deal_slots(keys: Array) -> Array:
	var prompts := []  # [index]
	var hand := []
	var seats := {}  # seat -> [index]
	var rest := []
	for i in keys.size():
		var k: String = keys[i]
		if k.begins_with("choice-") or k.begins_with("prompt-"):
			prompts.append(i)
		elif k.begins_with("seat-"):
			var who := k.substr(0, k.rfind("-"))
			if not seats.has(who):
				seats[who] = []
			seats[who].append(i)
		elif k.begins_with("pile-"):
			rest.append(i)
		else:
			hand.append(i)
	var out := []
	var p := []
	for n in prompts.size():
		p.append([prompts[n], n * 190.0])
	out.append(p)
	var gap := clampf(900.0 / maxf(hand.size(), 1), 45.0, 90.0)
	var a := []
	var t := 0.0
	for i in hand:
		a.append([i, t])
		t += gap
	# each seat's packet well clear of the last before it turns off toward another seat
	var seat_gap := clampf(1300.0 / maxf(seats.size(), 1), 120.0, 200.0)
	var order := seats.keys()
	order.sort()
	for who in order:
		for i in seats[who]:
			a.append([i, t])  # together: they fly as one packet
		t += seat_gap
	out.append(a)
	var r := []
	for n in rest.size():
		r.append([rest[n], n * 60.0])
	out.append(r)
	return out


## The camera moves in while the answers are up; when the winner is turned up it nods and the lamp swells.
func _stage(phase: String) -> void:
	if phase == _phase:
		return
	var was := _phase
	_phase = phase
	_base_push = 1.0 if phase in ["judging", "vote", "reveal"] else 0.0
	if phase == "reveal" and was != "" and not Card3D._calm():
		camera.kick()
		_swell = 1.0


## Any key, click or button cuts the opening shot short (and still does whatever it does).
func _input(event: InputEvent) -> void:
	if not camera.establishing():
		return
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton or event is InputEventScreenTouch) and event.is_pressed():
		camera.skip_establish()


func _process(delta: float) -> void:
	Card3D.deal_clock += int(minf(delta, 0.1) * 1000.0)  # as far as the cards move in a frame
	_move_camera(delta)
	camera.push = _base_push + (0.8 if _chaos.holding() else 0.0)
	_light(delta)
	_light_winner(delta)
	if _unhover_at and Time.get_ticks_msec() - _unhover_at > 90:
		_unhover_at = 0
		_set_hovered("")
	_update_targets()


## The lamp: its swell at a reveal, over the Chaos mood (red for Sudden Death, nearly out for a Blackout).
func _light(delta: float) -> void:
	var want := _chaos.lamp()
	var e := 1.0 if Card3D._calm() else 1.0 - exp(-delta * 2.5)
	for key in want:
		_mood[key] = lerp(_mood[key], want[key], e)
	var k := 0.0
	if _swell > 0.0:
		_swell = maxf(0.0, _swell - delta / 1.4)
		k = _swell * _swell * (0.6 + 0.4 * sin(_swell * 9.0) * _swell)  # a swell with a flutter in it
	_lamp.light_energy = _lamp_energy * float(_mood.gain) * (1.0 + 0.55 * k)
	_lamp.light_color = _lamp_color.lerp(_mood.tint, float(_mood.amount)).lerp(Color("#ffd27a"), 0.5 * k)
	_env.ambient_light_energy = _ambient_energy * float(_mood.ambient)
	_env.ambient_light_color = _ambient_color * (_mood.ambient_tint as Color)
	_set.room.set_mood(_lamp.light_color, _lamp.light_energy / _lamp_energy, float(_mood.ambient), _mood.ambient_tint)


## A soft golden light behind the winning answer: it flares with the lamp and then holds. One small quad, blended on top, so it works on every renderer.
func _light_winner(delta: float) -> void:
	var winners := []
	if _phase == "reveal":
		for key in _cards:
			if _specs[key].get("glow", TableLayout.NONE) == TableLayout.GOLD:
				winners.append(_cards[key])
	var goal := 0.0
	if winners.size():
		goal = 0.34 + 0.5 * _swell * _swell
	_halo_now = goal if Card3D._calm() else lerpf(_halo_now, goal, 1.0 - exp(-delta * 9.0))
	if _halo_now < 0.005:
		if _halo:
			_halo.visible = false
		return
	if not _halo:
		_halo = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		_halo.mesh = q
		_halo_mat = StandardMaterial3D.new()
		_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_halo_mat.no_depth_test = false
		var g := GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(1.0, 0.5)
		g.width = 128
		g.height = 128
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0)])
		g.gradient = grad
		_halo_mat.albedo_texture = g
		_halo.material_override = _halo_mat
		_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_halo)
	_halo.visible = true
	_halo_mat.albedo_color = Color(TableLayout.GOLD.lerp(Color("#fff1c9"), 0.35), _halo_now)
	if winners.size():
		# behind the winning cards (all of them, for a two-card answer), facing as they do
		var mid := Vector3.ZERO
		for c: Card3D in winners:
			mid += c.global_transform.origin
		mid /= winners.size()
		var first: Card3D = winners[0]
		var b := first.global_transform.basis.orthonormalized()
		var across: float = (winners[0].global_transform.origin - winners[-1].global_transform.origin).length() + Card3D.W * first._scale
		var size := Vector3((across + 2.0) * 1.25, (Card3D.H * first._scale + 2.0) * 1.2, 1.0)
		_halo.global_transform = Transform3D(b.scaled(size), mid - b.z * 0.5)


## The camera leans toward the pointer; cards held up to it (your hand, the answers) go with it, so they stay put in the window.
func _move_camera(delta: float) -> void:
	var aim := Vector2.ZERO
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	var at := pointer_override if pointer_override.x >= 0 else vp.get_mouse_position()
	var using_mouse := pointer_override.x >= 0 or (Pad.last_input == "mouse" and DisplayServer.window_is_focused())
	if using_mouse and Rect2(Vector2.ZERO, size).has_point(at):
		aim = (at / size) * 2.0 - Vector2.ONE
	var moved := camera.step(delta, aim)
	if moved.is_equal_approx(Transform3D.IDENTITY):
		return
	for key in _cards:
		if _specs[key].pose.space == "camera":
			var c: Card3D = _cards[key]
			if c._held_until == 0:  # (one still waiting in its deck stays in the deck)
				c.global_transform = (moved * c.global_transform).orthonormalized()


func _track_submits(view: Dictionary, me_id: String) -> void:
	var r := int(view.get("round", 0))
	if r != _submit_round or view.get("phase") != "submitting":
		_submit_round = r
		_submit_order.clear()
	if view.get("phase") != "submitting":
		return
	for p in view.get("players", []):
		if p.id != me_id and bool(p.get("submitted", false)) and not _submit_order.has(p.id):
			_submit_order.append(p.id)


func _on_hover(card: Card3D, on: bool) -> void:
	if on:
		_unhover_at = 0
		_set_hovered(card.key)
	elif card.key == _hovered_key:
		_unhover_at = Time.get_ticks_msec()  # wait a beat: the pointer is likely on its way to the next card


func _set_hovered(key: String) -> void:
	if key == _hovered_key:
		return
	_hovered_key = key
	if _state.size() == 6:
		show_state.callv(_state)


## The keyboard and controller cursor: hovers a card as the pointer would ("" lets go).
func point_at(key: String) -> void:
	if key == _pointed:
		var same: Card3D = _cards.get(key)  # (a card dealt in after the cursor got there)
		if same and same.interactive and not same._hover:
			same._set_hover(true)
		return
	var old: Card3D = _cards.get(_pointed)
	_pointed = key
	if old and is_instance_valid(old):
		old._set_hover(false)
	var c: Card3D = _cards.get(key)
	if c:
		c._set_hover(true)


func spec_for(key: String) -> Dictionary:
	return _specs.get(key, {})


## Camera-space poses follow the camera (and the window's shape), so recompute every frame.
func _update_targets() -> void:
	for key in _cards:
		var spec: Dictionary = _specs[key]
		var c: Card3D = _cards[key]
		c.target = _pose_transform(spec.pose)
		c.target_scale = float(spec.pose.scale)
		c.casts_shadow = spec.pose.space == "world"
		c.grounded = spec.pose.space == "world"


func _pose_transform(pose: Dictionary) -> Transform3D:
	var rot: Vector3 = pose.rot
	var basis := Basis.from_euler(rot, EULER_ORDER_XYZ)  # the same as three.js "XYZ"
	if not pose.get("face_up", true):
		basis = basis * Basis(Vector3.UP, PI)
	var t := Transform3D(basis, pose.pos)
	if pose.space == "camera" and camera:
		return camera.global_transform * t
	return t


## Whether a card in play (the prompt, a choice, a played card) covers this part of the screen.
func covers(r: Rect2) -> bool:
	for key in _cards:
		if key.begins_with("seat-") or not _cards[key].visible:
			continue  # the fans the plates belong to (a picked hand card lifted over yours counts)
		if _specs[key].pose.space != "camera":
			continue  # lying on the table, under the plates
		var cr = card_screen_rect(key)
		if cr is Rect2 and cr.intersects(r):
			return true
	return false


## The card's outline on screen (in this viewport's pixels), or null when it's behind the camera.
func card_screen_rect(key: String) -> Variant:
	var c: Card3D = _cards.get(key)
	if not c or not camera:
		return null
	var hw := Card3D.W / 2 * c.target_scale
	var hh := Card3D.H / 2 * c.target_scale
	var r := Rect2()
	var first := true
	for corner in [Vector3(-hw, -hh, 0), Vector3(hw, -hh, 0), Vector3(hw, hh, 0), Vector3(-hw, hh, 0)]:
		var w: Vector3 = c.global_transform * corner
		if camera.is_position_behind(w):
			return null
		var pt := camera.unproject_position(w)
		r = Rect2(pt, Vector2.ZERO) if first else r.expand(pt)
		first = false
	return r


## Screen position (in this viewport's pixels) of the middle-bottom of a card, for name tags.
func card_screen_point(key: String) -> Variant:
	var c: Card3D = _cards.get(key)
	if not c or not camera:
		return null
	var bottom := c.global_transform * Vector3(0, -Card3D.H / 2 * c.target_scale, 0)
	if camera.is_position_behind(bottom):
		return null
	return camera.unproject_position(bottom)
