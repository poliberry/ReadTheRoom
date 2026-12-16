class_name TableSet
extends Node3D
## The table as furniture and the room it stands in: a padded leather rail on a wooden racetrack with a brass inlay (table_rail.glb)
## on a turned pedestal, a few props on the baize (whisky tumbler, chip stacks, the game's box), and the card room round it (RoomSet).
## Models come from tools/blender/make_table_props.py and make_room.py, textures from make_textures.py; materials are built here
## to follow the table theme and the quality setting ("low" drops grain, lacquer, the room's small props and dust).
## Nothing reaches inside the old rail's outline (a tube of radius 0.2 round r = 6.35), which is what Card3D keeps the cards clear of;
## the props stand out on the flanks, clear of the decks, the pile and the seats.

const MODELS := "res://table/models/"

const LEATHER_SHADER := """
shader_type spatial;
// Padded leather: pebbled grain, a soft sheen at grazing angles, and a row of stitches by the welt.
uniform vec3 tint : source_color = vec3(0.35, 0.2, 0.13);
uniform vec3 thread : source_color = vec3(0.86, 0.72, 0.5);
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail = 1.0;
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	float r = length(local.xz);
	// stitches: short dashes round the rail just outside the welt, fading out when finer than a pixel
	float along = atan(local.z, local.x) * 6.27 / 0.085;
	float w = fwidth(along);
	float dash = smoothstep(0.18, 0.18 + w, fract(along)) * (1.0 - smoothstep(0.82 - w, 0.82, fract(along)));
	float rw = fwidth(r);
	float row = 1.0 - smoothstep(0.0045, 0.0045 + rw, abs(r - 6.266));
	float stitch = dash * row * (1.0 - smoothstep(0.5, 1.2, w)) * detail;
	// worn lighter along the top of the pad, darker down in the welt and where it meets the wood
	float top = smoothstep(0.05, 0.2, local.y);
	vec3 col = tint * mix(0.62, 1.12, top);
	col *= 1.0 - 0.45 * (1.0 - smoothstep(0.0, 0.006, abs(r - 6.242)));
	ALBEDO = mix(col, thread, stitch);
	NORMAL_MAP = texture(grain, UV).rgb;
	NORMAL_MAP_DEPTH = 0.55 * detail;
	ROUGHNESS = mix(0.42, 0.7, stitch);
	SPECULAR = 0.45;
	RIM = 0.25;
	RIM_TINT = 0.6;
}
"""

const WOOD_SHADER := """
shader_type spatial;
// Lacquered hardwood: wood.png's tone (R) times the theme's colour, its roughness (G), dark pores (B).
uniform vec3 tint : source_color = vec3(0.3, 0.17, 0.1);
uniform sampler2D wood : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float gloss = 1.0;
void fragment() {
	vec3 t = texture(wood, UV).rgb;
	ALBEDO = tint * (0.55 + 0.75 * t.r) * (1.0 - 0.35 * t.b);
	ROUGHNESS = mix(0.5, mix(0.2, 0.42, t.g), gloss);
	SPECULAR = 0.55;
	CLEARCOAT = 0.5 * gloss;
	CLEARCOAT_ROUGHNESS = 0.12;
}
"""

const GLASS_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
// Cut glass, cheaply: clear face-on, bright and solid at grazing angles, with sharp highlights.
uniform vec3 tint : source_color = vec3(0.85, 0.92, 0.95);
void fragment() {
	float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.5);
	ALBEDO = tint * mix(0.25, 1.0, f);
	ALPHA = mix(0.06, 0.6, f);
	ROUGHNESS = 0.06;
	SPECULAR = 0.9;
}
"""

const SKY_SHADER := """
shader_type sky;
// What the room looks like in a polished surface: dark, with the lamp's glow overhead and a row
// of warm lights round the walls. Only ever seen in reflections (the background stays a colour).
void sky() {
	vec3 d = EYEDIR;
	vec3 col = vec3(0.012, 0.011, 0.01);
	col += vec3(1.0, 0.8, 0.56) * pow(max(d.y, 0.0), 5.0) * 3.0;
	float a = atan(d.z, d.x);
	float band = exp(-pow((d.y - 0.2) / 0.09, 2.0));
	col += vec3(1.0, 0.58, 0.28) * band * pow(0.5 + 0.5 * sin(a * 9.0), 6.0) * 1.6;
	col += vec3(0.35, 0.5, 0.9) * band * pow(0.5 + 0.5 * sin(a * 4.0 + 1.0), 10.0) * 0.9;
	COLOR = col;
}
"""

## The chips left on the table: [colour, where the stack stands, how many, a seed for the jitter].
const CHIP_RED := Color("#c23a25")
const CHIP_INK := Color("#1d1a17")
const CHIP_CREAM := Color("#efe6d2")
const CHIP_STACKS := [
	[0, Vector3(4.50, 0, 0.42), 7], [1, Vector3(5.14, 0, 0.22), 5], [2, Vector3(4.86, 0, 0.98), 4],
	[0, Vector3(4.30, 0, 1.14), 1], [1, Vector3(5.34, 0, 0.94), 2],
]
const CHIP_THICK := 0.052
const TUMBLER_AT := Vector3(-4.7, 0.012, 1.0)
const BOX_AT := Vector3(-4.75, 0.012, -1.55)

var low := false
var _leather: ShaderMaterial
var _wood: ShaderMaterial
var room: RoomSet
var _brass: StandardMaterial3D
var _dust: CPUParticles3D


func _ready() -> void:
	low = Prefs.get_value("quality") == "low"
	_build_table()
	_build_room()
	_build_tumbler()
	_build_chips()
	_build_box()
	if not low:
		_build_dust()
	apply_look()
	Prefs.changed.connect(_on_pref)


func _on_pref(key: String) -> void:
	if key == "reduceMotion" and _dust:
		_dust.emitting = not Prefs.get_value("reduceMotion")
		_dust.visible = _dust.emitting


static var _sky: Sky
static var _shared: TableSet


## The run's one table set. It is built the first time it's asked for, then handed between the menu backdrop and the game's
## table, so starting or leaving a game moves it rather than building the room again. A change of quality builds it afresh.
static func take(new_parent: Node) -> TableSet:
	var want_low: bool = Prefs.get_value("quality") == "low"
	if is_instance_valid(_shared) and _shared.low != want_low:
		if _shared.get_parent():
			_shared.get_parent().remove_child(_shared)
		_shared.queue_free()
		_shared = null
	if not is_instance_valid(_shared):
		_shared = TableSet.new()
	var p := _shared.get_parent()
	if p != new_parent:
		if p:
			p.remove_child(_shared)
		new_parent.add_child(_shared)
	return _shared


## Lets go of the set without freeing it, for a holder that is about to be freed.
static func release(holder: Node) -> void:
	if is_instance_valid(_shared) and _shared.get_parent() == holder:
		holder.remove_child(_shared)


## Reflections of the room for polished things (brass, glass, lacquer): a small sky never drawn as the background. Rendered once.
static func add_reflections(e: Environment) -> void:
	# one sky for every table and backdrop, so its radiance is worked out once a run rather than once a game
	if not _sky:
		_sky = Sky.new()
		_sky.sky_material = Shaders.material(SKY_SHADER)
		_sky.radiance_size = Sky.RADIANCE_SIZE_64
		_sky.process_mode = Sky.PROCESS_MODE_QUALITY
	e.sky = _sky
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY


## Colours everything in the table theme: rail leather from the rim colour, woodwork from the body colour; the room follows.
func apply_look() -> void:
	var t := Look.table_theme()
	var rim: Color = t.rim
	_leather.set_shader_parameter("tint", rim)
	# stitched in a paler shade of the same hide
	_leather.set_shader_parameter("thread", rim.lerp(Color("#e8d2a6"), 0.7))
	var body: Color = t.body
	_wood.set_shader_parameter("tint", body.lightened(0.06))
	room.apply_look()


func _shader_mat(code: String) -> ShaderMaterial:
	return Shaders.material(code)


func _meshes(file: String) -> Dictionary:
	var scene: PackedScene = load(MODELS + file)
	var root := scene.instantiate()
	var out := {}
	for n in root.find_children("*", "MeshInstance3D", true, false):
		out[str(n.name)] = (n as MeshInstance3D).mesh
	root.free()
	return out


func _part(mesh: Mesh, mat: Material, shadow := true) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


func _build_table() -> void:
	var parts := _meshes("table_rail.glb")
	_leather = _shader_mat(LEATHER_SHADER)
	_leather.set_shader_parameter("grain", load(MODELS + "tex/leather_normal.png"))
	_leather.set_shader_parameter("detail", 0.0 if low else 1.0)
	add_child(_part(parts.Pad, _leather))
	_wood = _shader_mat(WOOD_SHADER)
	_wood.set_shader_parameter("wood", load(MODELS + "tex/wood.png"))
	_wood.set_shader_parameter("gloss", 0.0 if low else 1.0)
	add_child(_part(parts.Wood, _wood))
	_brass = StandardMaterial3D.new()
	_brass.albedo_color = Color("#d9a74a")
	_brass.metallic = 1.0
	_brass.roughness = 0.28
	add_child(_part(parts.Inlay, _brass, false))


func _build_room() -> void:
	room = RoomSet.new(low)
	add_child(room)
	add_child(_part(RoomSet.table_base(), _wood))


func _build_tumbler() -> void:
	var parts := _meshes("tumbler.glb")
	var n := Node3D.new()
	n.position = TUMBLER_AT
	n.rotation.y = 0.6
	n.scale = Vector3.ONE * 0.86
	add_child(n)
	var whisky := StandardMaterial3D.new()
	whisky.albedo_color = Color("#6e3308")
	whisky.roughness = 0.08
	whisky.emission_enabled = true  # the lamp coming through it
	whisky.emission = Color("#b85a0a")
	whisky.emission_energy_multiplier = 0.16
	n.add_child(_part(parts.Liquid, whisky, false))
	var ice := StandardMaterial3D.new()
	ice.albedo_color = Color(0.93, 0.96, 0.98, 0.72)
	ice.roughness = 0.15
	ice.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ice.render_priority = 1
	for k in ["Ice0", "Ice1"]:
		n.add_child(_part(parts[k], ice, false))
	var glass := _shader_mat(GLASS_SHADER)
	glass.render_priority = 2
	n.add_child(_part(parts.Glass, glass))
	# a coaster's worth of shade where it stands
	n.add_child(_contact(0.62, 0.5))


## A soft round shadow on the baize under something standing on it.
func _contact(radius: float, strength: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2.ONE * radius * 2.6
	m.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0, 0, 0, strength)
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.width = 64
	g.height = 64
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0)])
	g.gradient = grad
	mat.albedo_texture = g
	mat.render_priority = -1
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position.y = 0.002
	return m


func _build_chips() -> void:
	var chip: ArrayMesh = _meshes("chip.glb").Chip
	var colors := [[CHIP_RED, CHIP_CREAM], [CHIP_INK, CHIP_RED], [CHIP_CREAM, CHIP_INK]]
	var where := [[], [], []]  # colour -> [Transform3D]
	for s in CHIP_STACKS:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(s[1])
		for i in int(s[2]):
			var at: Vector3 = s[1] + Vector3(rng.randf_range(-0.012, 0.012), 0.012 + CHIP_THICK * (i + 0.5), rng.randf_range(-0.012, 0.012))
			where[s[0]].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), at))
		add_child(_contact(0.33, 0.42 if int(s[2]) > 1 else 0.3).duplicate())
		get_child(get_child_count() - 1).position = s[1] + Vector3(0, 0.014, 0)
	for c in 3:
		var mesh: ArrayMesh = chip.duplicate()
		var mats := [colors[c][0], colors[c][1], colors[c][0].lerp(Color("#f4ead0"), 0.12)]
		for surface in mesh.get_surface_count():
			var m := StandardMaterial3D.new()
			m.albedo_color = mats[mini(surface, 2)]
			m.roughness = 0.42  # clay composite: a dull shine
			mesh.surface_set_material(surface, m)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = where[c].size()
		for i in where[c].size():
			mm.set_instance_transform(i, where[c][i])
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		add_child(inst)


func _build_box() -> void:
	var parts := _meshes("deck_box.glb")
	var n := Node3D.new()
	n.position = BOX_AT
	n.rotation.y = 0.42  # lying on its back (as modelled), turned a little
	add_child(n)
	var mesh: ArrayMesh = (parts.Box as ArrayMesh).duplicate()
	var ink := Color("#16130f")
	var red := Color("#e8472b")
	for surface in mesh.get_surface_count():
		var m := StandardMaterial3D.new()
		m.albedo_color = ink if surface == 0 else red
		m.roughness = 0.5
		mesh.surface_set_material(surface, m)
	var box := MeshInstance3D.new()
	box.mesh = mesh
	n.add_child(box)
	var shade := _contact(0.75, 0.5)
	shade.scale = Vector3(1.0, 1.0, 1.3)
	n.add_child(shade)
	var lines := [["READ", 118, 0.03], ["THE", 44, -0.155], ["ROOM", 118, -0.34]]
	for l in lines:
		var label := Label3D.new()
		label.text = l[0]
		label.font = Fonts3D.font(900, 75)
		label.font_size = l[1]
		label.pixel_size = Card3D.PX
		label.outline_size = 0
		label.modulate = red if l[0] == "THE" else Color("#fbf8f1")
		label.shaded = false
		label.double_sided = false
		label.alpha_cut = Label3D.ALPHA_CUT_DISABLED
		label.position = Vector3(0.0, 0.423, -l[2] - 0.12)
		label.rotation = Vector3(-PI / 2, 0, 0.06)
		n.add_child(label)


## Dust drifting in the lamplight, well above the cards: a few dozen faint specks.
func _build_dust() -> void:
	var p := CPUParticles3D.new()
	p.amount = 28
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(6.5, 1.4, 5.0)
	p.position = Vector3(0, 2.6, -0.8)
	p.direction = Vector3(0.3, 0.1, 0.1)
	p.spread = 180.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.03
	p.initial_velocity_max = 0.1
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	p.color_ramp = fade
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(1.0, 0.9, 0.72, 0.1)
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.width = 16
	g.height = 16
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	g.gradient = grad
	m.albedo_texture = g
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = not Prefs.get_value("reduceMotion")
	p.visible = p.emitting
	_dust = p
	add_child(p)
