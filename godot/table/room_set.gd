class_name RoomSet
extends Node3D
## The card room the table stands in: panelled walls papered above the dado, a rug, a bar with bottles on lit shelves,
## a bookcase, a chesterfield and a club chair, wall lights, a floor lamp, pictures, a curtained window onto the city at
## night, and the lamp hanging over the table. Modelled and light-baked by tools/blender/make_room.py.
## Everything here is unshaded: the light is the bake (room_light.png, one light group per channel), mixed in the shader,
## so the room costs no lights or shadows. The table lamp's channel follows the real lamp (red for Sudden Death, nearly
## out for a Blackout); the rest dims with the room's ambient. Colours follow the table theme.
## On low quality: no cushions, bottles, glows or haze.

const MODELS := "res://table/models/"

const ROOM_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
// One shader for every baked surface. light_map holds the bake (gamma 2.2): R the table lamp, G the wall lights,
// bar and floor lamp, B the room's fill, A the window. pattern picks the surface:
// 0 plain (tint x vertex colour), 1 wood, 2 wallpaper, 3 rug, 4 floorboards, 5 picture, 6 velvet.
uniform sampler2D light_map : filter_linear, repeat_disable;
uniform vec3 lamp_light = vec3(1.0);
uniform vec3 warm_light = vec3(1.0);
uniform vec3 fill_light = vec3(0.1);
uniform vec3 window_light = vec3(0.1, 0.12, 0.2);
uniform vec3 lamp_at = vec3(0.0, 13.4, 0.6);
uniform int pattern = 0;
uniform vec3 tint : source_color = vec3(0.5);
uniform vec3 accent : source_color = vec3(0.6, 0.45, 0.25);
uniform vec3 accent2 : source_color = vec3(0.2);
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tex_scale = 1.0;
uniform float sheen = 0.0;  // a highlight from the table lamp (leather, lacquer, brass)
uniform float gloss = 24.0;
uniform vec3 haze_color : source_color = vec3(0.05, 0.035, 0.025);
uniform float haze = 0.35;  // the far end of the room lost a little in the smoky air
varying vec3 world;
float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec4 lm = pow(texture(light_map, UV2), vec4(2.2));
	vec3 light = lm.r * lamp_light + lm.g * warm_light + lm.b * fill_light + lm.a * window_light;
	vec3 col = tint * COLOR.rgb;
	float spec_mask = 1.0;
	if (pattern == 1) {
		vec3 t = texture(tex, UV * tex_scale).rgb;
		col = tint * (0.55 + 0.75 * t.r) * (1.0 - 0.35 * t.b);
		spec_mask = 1.0 - 0.5 * t.b;
	} else if (pattern == 2) {
		vec3 t = texture(tex, UV * vec2(1.0, 0.5) * tex_scale).rgb;
		// the motif printed a shade lighter with a slight shine, on a matt ground
		col = mix(tint, accent, t.r * 0.22) * (0.92 + 0.16 * t.g);
		spec_mask = t.r;
	} else if (pattern == 3) {
		vec3 t = texture(tex, UV).rgb;
		vec3 field = tint * (0.85 + 0.3 * t.b);
		vec3 border = mix(accent2, accent2 * 0.6, step(0.9, t.r));
		col = mix(field, border, step(0.3, t.r));
		col = mix(col, accent, t.g * 0.5);
		col *= 0.8 + 0.25 * t.b;
		spec_mask = 0.0;
	} else if (pattern == 4) {
		const float WIDTH = 1.9;
		const float LENGTH = 22.0;
		float ci = floor(world.x / WIDTH);
		float along = world.z / LENGTH + hash(ci) * 7.0;
		float id = hash(ci * 13.0 + floor(along) * 7.0);
		vec3 t = texture(tex, vec2(fract(along) + id * 3.0, fract(world.x / WIDTH) * 0.5 + id)).rgb;
		float gx = abs(fract(world.x / WIDTH) - 0.5) * WIDTH;
		float gz = abs(fract(along) - 0.5) * LENGTH;
		float wx = fwidth(world.x);
		float gap = smoothstep(WIDTH * 0.5 - 0.035 - wx, WIDTH * 0.5 - 0.01, gx);
		gap = max(gap, smoothstep(LENGTH * 0.5 - 0.035 - fwidth(world.z), LENGTH * 0.5 - 0.01, gz));
		gap *= 1.0 - smoothstep(0.15, 0.5, wx);
		col = tint * (0.5 + 0.8 * t.r) * (0.8 + 0.4 * id) * (1.0 - 0.7 * gap);
		spec_mask = 1.0 - gap;
	} else if (pattern == 5) {
		col = texture(tex, UV).rgb;
	} else if (pattern == 6) {
		// velvet: the pile catches light edge-on and goes dark face-on
		float f = 1.0 - abs(dot(NORMAL, VIEW));
		col = tint * (0.55 + 0.9 * f * f);
	}
	col *= light;
	if (sheen > 0.0) {
		vec3 l = normalize((VIEW_MATRIX * vec4(lamp_at, 1.0)).xyz - VERTEX);
		float s = pow(max(dot(NORMAL, normalize(l + VIEW)), 0.0), gloss);
		col += lamp_light * lm.r * s * sheen * spec_mask + warm_light * lm.g * s * sheen * 0.3 * spec_mask;
	}
	float far = smoothstep(14.0, 70.0, length(VERTEX));
	ALBEDO = mix(col, haze_color * (lamp_light * 0.3 + warm_light * 0.7), far * haze);
}
"""

const GLOW_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
// Things that give light: lamp shades lit from inside, the bulb, the bar's strips, the night outside the window.
uniform vec3 color : source_color = vec3(1.0, 0.8, 0.55);
uniform float energy = 1.0;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float use_tex = 0.0;
uniform float tex_blur = 0.0;  // out of focus, through the glass
uniform vec3 bulb = vec3(0.0);  // with falloff > 0: dimmer away from here (the inside of the lamp's dome)
uniform float falloff = 0.0;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = color;
	if (use_tex > 0.5) {
		c = textureLod(tex, UV, tex_blur).rgb;
	} else if (falloff > 0.0) {
		c *= 1.0 / (1.0 + pow(distance(world, bulb) / falloff, 2.0));
	} else {
		// lit fabric: brighter face-on, where the light comes straight through, a touch darker at the edges
		c *= 0.62 + 0.38 * abs(dot(NORMAL, VIEW));
	}
	ALBEDO = c * energy;
}
"""

const GLASS_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
// The window pane: a faint cool sheen and a streak of reflected lamplight, mostly at an angle.
uniform vec3 warm = vec3(1.0, 0.7, 0.45);
void fragment() {
	float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	float streak = smoothstep(0.08, 0.0, abs(fract(UV.x * 1.3 + UV.y * 0.7) - 0.5) - 0.18);
	ALBEDO = vec3(0.025, 0.03, 0.04) + warm * (0.04 * streak + 0.12 * f);
}
"""

const HAZE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
uniform vec3 color = vec3(1.0, 0.85, 0.65);
uniform float strength = 0.07;
varying float h;
void vertex() { h = VERTEX.y / 12.0 + 0.5; }
void fragment() {
	// most where you look through the middle of it, nothing at its outline; thinning toward the table, gone at the top
	float through = pow(abs(dot(NORMAL, VIEW)), 2.0);
	float a = smoothstep(0.0, 0.5, h) * (1.0 - smoothstep(0.7, 1.0, h));
	ALBEDO = color * strength * a * through;
}
"""

const BOTTLE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
// Bottles on the lit shelves (one MultiMesh per shape). COLOR is the drink, CUSTOM.x how full it is (0..1 of the
// bottle's height), CUSTOM.y the light where it stands. part: 0 glass, 1 drink, 2 label.
uniform int part = 0;
uniform float height = 4.0;
uniform vec3 warm_light = vec3(1.0);
varying float h;
varying vec4 drink;
varying vec2 custom;
void vertex() {
	h = VERTEX.y / height;
	drink = COLOR;
	custom = INSTANCE_CUSTOM.xy;
}
void fragment() {
	float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec3 light = warm_light * custom.y;
	if (part == 1) {
		if (h > custom.x) discard;
		// lit through from the strip above and behind: glowing where it's thin, at the edges
		ALBEDO = drink.rgb * light * (0.35 + 1.1 * f) + drink.rgb * light * 0.25;
		ALPHA = 0.92;
	} else if (part == 2) {
		float band = step(0.45, fract(h * 9.0)) * 0.25;
		ALBEDO = vec3(0.82, 0.76, 0.62) * (0.8 - band) * light * 0.55;
		ALPHA = 1.0;
	} else {
		// the glass: clear face-on, a bright rim at the edges, a highlight down one side
		float side = smoothstep(0.75, 0.95, abs(NORMAL.x)) * step(0.0, NORMAL.x);
		ALBEDO = mix(drink.rgb, vec3(1.0), 0.6) * light * (0.12 + 0.9 * f) + light * side * 0.5;
		ALPHA = clamp(0.08 + 0.55 * f + side * 0.4, 0.0, 1.0);
	}
}
"""

## Light colours for the channels (sRGB) and how strong each is, at the table lamp's normal brightness.
const LAMP := Color("#ffe2bd")
const WARM := Color("#ffc286")
const FILL := Color("#ffe2c4")
const WINDOW := Color("#7d95d0")
const LAMP_GAIN := 1.6
const WARM_GAIN := 1.5
const FILL_GAIN := 0.3
const WINDOW_GAIN := 0.6

var low := false
var _mats := []  ## every ROOM_SHADER material, to push the light into
var _by_slot := {}  ## slot name -> its material
var _bottle_mats := []
var _glows := []  ## [material, base energy, which light it follows]
var _halo_mat: StandardMaterial3D
var _haze_mat: ShaderMaterial
var _haze: MeshInstance3D
var _props: Dictionary
var _mood_key := ""


func _init(quality_low := false) -> void:
	low = quality_low


func _ready() -> void:
	_props = JSON.parse_string(FileAccess.get_file_as_string(MODELS + "room_props.json"))
	var scene: PackedScene = load(MODELS + "room.glb")
	var root := scene.instantiate()
	var light_map: Texture2D = load(MODELS + "tex/room_light.png")
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.name == "TableBase":
			continue  # TableSet lights it with the rail's wood
		if str(mi.name).begins_with("Detail") and low:
			continue
		var inst := MeshInstance3D.new()
		inst.name = mi.name
		inst.mesh = mi.mesh
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for i in mi.mesh.get_surface_count():
			var slot := _slot_name(mi.mesh, i)
			inst.set_surface_override_material(i, _material(slot, light_map))
		add_child(inst)
	root.free()
	if not low:
		_build_bottles()
		_build_halos()
	apply_look()
	set_mood(LAMP, 1.0, 1.0, Color.WHITE)


## The pedestal under the table, for TableSet to give its wood.
static func table_base() -> Mesh:
	var scene: PackedScene = load(MODELS + "room.glb")
	var root := scene.instantiate()
	var mesh: Mesh = (root.find_child("TableBase", true, false) as MeshInstance3D).mesh
	root.free()
	return mesh


func _slot_name(mesh: Mesh, i: int) -> String:
	var m := mesh.surface_get_material(i)
	return m.resource_name if m else ""


func _material(slot: String, light_map: Texture2D) -> Material:
	if _by_slot.has(slot):
		return _by_slot[slot]
	var m: ShaderMaterial
	match slot:
		"City":
			m = _shader_mat(GLOW_SHADER)
			m.set_shader_parameter("tex", load(MODELS + "tex/city.png"))
			m.set_shader_parameter("use_tex", 1.0)
			m.set_shader_parameter("tex_blur", 0.0 if low else 1.2)
			m.set_shader_parameter("energy", 0.9)
			_glows.append([m, 0.9, "cool"])
		"Shade", "ShadeInside", "Bulb", "Strip":
			m = _shader_mat(GLOW_SHADER)
			var c: Color = {"Shade": Color("#ffc890"), "ShadeInside": Color("#ffd9a8"), "Bulb": Color("#fff6e8"), "Strip": Color("#ffb060")}[slot]
			var e: float = {"Shade": 1.15, "ShadeInside": 2.6, "Bulb": 4.0, "Strip": 2.2}[slot]
			m.set_shader_parameter("color", c)
			m.set_shader_parameter("energy", e)
			if slot == "ShadeInside":
				m.set_shader_parameter("bulb", Vector3(0, 13.6, 0.6))
				m.set_shader_parameter("falloff", 1.6)
			_glows.append([m, e, "lamp" if slot in ["ShadeInside", "Bulb"] else "warm"])
		"Glass":
			m = _shader_mat(GLASS_SHADER)
		_:
			m = _shader_mat(ROOM_SHADER)
			m.set_shader_parameter("light_map", light_map)
			_mats.append(m)
			_setup_room_slot(m, slot)
	_by_slot[slot] = m
	return m


## Each baked slot's pattern, texture and shine. (Colours come from apply_look.)
func _setup_room_slot(m: ShaderMaterial, slot: String) -> void:
	var wood: Texture2D = load(MODELS + "tex/wood.png")
	match slot:
		"Floor":
			m.set_shader_parameter("pattern", 4)
			m.set_shader_parameter("tex", wood)
			m.set_shader_parameter("sheen", 0.0 if low else 0.25)
			m.set_shader_parameter("gloss", 40.0)
		"PanelWood", "Trim", "DoorWood", "BarWood", "BarTop", "TableWood":
			m.set_shader_parameter("pattern", 1)
			m.set_shader_parameter("tex", wood)
			m.set_shader_parameter("tex_scale", 1.0)
			m.set_shader_parameter("sheen", 0.0 if low else (0.6 if slot == "BarTop" else 0.25))
			m.set_shader_parameter("gloss", 60.0 if slot == "BarTop" else 30.0)
		"Paper":
			m.set_shader_parameter("pattern", 2)
			m.set_shader_parameter("tex", load(MODELS + "tex/damask.png"))
			m.set_shader_parameter("tex_scale", 6.0)  # a 17 cm repeat
			m.set_shader_parameter("sheen", 0.0 if low else 0.18)
			m.set_shader_parameter("gloss", 12.0)
		"Rug", "RugEdge":
			m.set_shader_parameter("pattern", 3 if slot == "Rug" else 0)
			m.set_shader_parameter("tex", load(MODELS + "tex/rug.png"))
		"Painting":
			m.set_shader_parameter("pattern", 5)
			m.set_shader_parameter("tex", load(MODELS + "tex/paintings.png"))
		"Curtain":
			m.set_shader_parameter("pattern", 6)
		"Leather":
			m.set_shader_parameter("sheen", 0.0 if low else 0.35)
			m.set_shader_parameter("gloss", 18.0)
		"Brass", "Gilt":
			m.set_shader_parameter("sheen", 1.6)
			m.set_shader_parameter("gloss", 30.0)
		"Mirror":
			m.set_shader_parameter("sheen", 1.2)
			m.set_shader_parameter("gloss", 80.0)
		"LampMetal":
			m.set_shader_parameter("sheen", 0.8)
			m.set_shader_parameter("gloss", 40.0)


func _shader_mat(code: String) -> ShaderMaterial:
	return Shaders.material(code)


## Colours the room in the table theme: wallpaper and curtains from the baize, leather from the rail, woodwork from the
## table's body, the rug from all three.
func apply_look() -> void:
	var t := Look.table_theme()
	var felt: Array = t.felt
	var rim: Color = t.rim
	var body: Color = t.body
	var warm_dark := Color("#2b2119")
	_param("Paper", "tint", (felt[1] as Color).lerp(warm_dark, 0.5).darkened(0.1))
	_param("Paper", "accent", (felt[0] as Color).lerp(Color("#b8935a"), 0.45))
	for slot in ["PanelWood", "Trim", "DoorWood"]:
		_param(slot, "tint", body.lerp(Color("#4a2c1a"), 0.35).lightened(0.08))
	_param("BarWood", "tint", body.lightened(0.1))
	_param("BarTop", "tint", body.darkened(0.25))
	_param("TableWood", "tint", body.lightened(0.06))
	_param("Floor", "tint", (t.floor as Color).lerp(body, 0.55).lightened(0.03))
	_param("Plaster", "tint", Color("#3a3129"))
	_param("Ceiling", "tint", Color("#2a241f"))
	_param("Leather", "tint", rim.lerp(Color("#3a2418"), 0.3).darkened(0.3))
	_param("Cushion", "tint", (felt[0] as Color).lerp(Color("#c9a46a"), 0.3))
	_param("Curtain", "tint", (felt[1] as Color).lerp(rim, 0.25).lightened(0.04))
	_param("Rug", "tint", (felt[2] as Color).lerp(rim, 0.35))
	_param("Rug", "accent2", rim.lerp(Color("#5a2a1c"), 0.5).darkened(0.15))
	_param("Rug", "accent", Color("#9c805a"))
	_param("RugEdge", "tint", rim.darkened(0.3))
	_param("Brass", "tint", Color("#b8873a"))
	_param("Gilt", "tint", Color("#a87a34"))
	_param("Books", "tint", Color(1, 1, 1))
	_param("Mirror", "tint", Color("#1a1612"))
	_param("LampMetal", "tint", Color("#1c1a18"))


func _param(slot: String, param: String, value: Variant) -> void:
	if _by_slot.has(slot):
		(_by_slot[slot] as ShaderMaterial).set_shader_parameter(param, value)


## The room's light: the table lamp's colour and brightness (1 = normal), and the rest of the room's (ambient, tint).
## Cheap to call every frame: nothing is set unless it changed.
func set_mood(lamp_color: Color, lamp_gain: float, ambient: float, ambient_tint: Color) -> void:
	var key := "%s|%.3f|%.3f|%s" % [lamp_color.to_html(), lamp_gain, ambient, ambient_tint.to_html()]
	if key == _mood_key:
		return
	_mood_key = key
	var lamp := _lin(lamp_color) * LAMP_GAIN * lamp_gain
	var tint := _lin(Color.WHITE.lerp(ambient_tint, 0.6))
	var warm := _lin(WARM) * WARM_GAIN * ambient * tint
	var fill := _lin(FILL) * FILL_GAIN * ambient * tint
	var window := _lin(WINDOW) * WINDOW_GAIN * lerpf(0.6, 1.0, ambient)
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter("lamp_light", lamp)
		m.set_shader_parameter("warm_light", warm)
		m.set_shader_parameter("fill_light", fill)
		m.set_shader_parameter("window_light", window)
	for g in _glows:
		var k: float = lamp_gain if g[2] == "lamp" else (ambient if g[2] == "warm" else 1.0)
		(g[0] as ShaderMaterial).set_shader_parameter("energy", float(g[1]) * k)
		if g[2] == "lamp":
			(g[0] as ShaderMaterial).set_shader_parameter("color", lamp_color.lerp(Color.WHITE, 0.3))
	for m: ShaderMaterial in _bottle_mats:
		m.set_shader_parameter("warm_light", warm)
	if _halo_mat:
		_halo_mat.albedo_color = Color(1.0, 0.7, 0.42, 0.16 * ambient)
	if _haze_mat:
		var c := lamp_color.srgb_to_linear()
		_haze_mat.set_shader_parameter("color", Vector3(c.r, c.g, c.b) * lamp_gain)


func _lin(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


## Smoke in the air under the lamp: a faint cone of light, brightest at its edges. Only for the menu's camera, which
## sees it from the side; from the game's it would lie over the cards.
func show_haze(on: bool) -> void:
	if _haze:
		_haze.visible = on
	elif on:
		add_haze()


## Back to the room's own light, after a game has dimmed or tinted it.
func reset_mood() -> void:
	set_mood(LAMP, 1.0, 1.0, Color.WHITE)


func add_haze() -> void:
	if low or _haze:
		return
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 2.4
	cm.bottom_radius = 8.5
	cm.height = 12.0
	cm.radial_segments = 32
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	cone.mesh = cm
	cone.position = Vector3(0, 6.3, 0.6)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := _shader_mat(HAZE_SHADER)
	cone.material_override = m
	_haze_mat = m
	_haze = cone
	add_child(cone)


## The bar's bottles and glasses, a MultiMesh per shape, as make_room.py stood them.
func _build_bottles() -> void:
	var scene: PackedScene = load(MODELS + "bottles.glb")
	var root := scene.instantiate()
	var meshes := {}
	for n in root.find_children("*", "MeshInstance3D", true, false):
		meshes[str(n.name)] = (n as MeshInstance3D).mesh
	root.free()
	var by_kind := {}
	for b in _props.bottles:
		var k := int(b.kind)
		if not by_kind.has(k):
			by_kind[k] = []
		by_kind[k].append(b)
	for k in by_kind:
		var src: Mesh = meshes.get("Bottle%d" % k, meshes.get("Glass%d" % k))
		if not src:
			continue
		var mesh: ArrayMesh = src.duplicate()
		var height := mesh.get_aabb().size.y
		for i in mesh.get_surface_count():
			var slot := _slot_name(mesh, i)
			var m := _shader_mat(BOTTLE_SHADER)
			m.set_shader_parameter("part", {"Glass": 0, "Liquid": 1, "Label": 2}.get(slot, 0))
			m.set_shader_parameter("height", height)
			m.render_priority = 1 if slot == "Glass" else 0
			mesh.surface_set_material(i, m)
			_bottle_mats.append(m)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = mesh
		var list: Array = by_kind[k]
		mm.instance_count = list.size()
		for i in list.size():
			var b: Dictionary = list[i]
			var at := Vector3(b.at[0], b.at[1], b.at[2])
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(b.yaw)), at))
			var c: Array = b.color
			mm.set_instance_color(i, Color(c[0], c[1], c[2]))
			# the top row stands nearest its strip; the ones on the sideboard get the glow along the back
			mm.set_instance_custom_data(i, Color(float(b.fill), 0.55 if at.y < -3.0 else 0.8, 0, 0))
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)


## A soft glow round each light that hangs in the air (sprites, added on top).
func _build_halos() -> void:
	_halo_mat = StandardMaterial3D.new()
	_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_halo_mat.no_depth_test = false
	_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_halo_mat.disable_fog = true
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.width = 64
	g.height = 64
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
	g.gradient = grad
	_halo_mat.albedo_texture = g
	for l in _props.lights:
		if not (l.kind in ["sconce", "lamp"]):
			continue
		var q := QuadMesh.new()
		var r := float(l.r) * (5.0 if l.kind == "sconce" else 4.0)
		q.size = Vector2(r, r)
		var h := MeshInstance3D.new()
		h.mesh = q
		h.material_override = _halo_mat
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.position = Vector3(l.at[0], l.at[1], l.at[2])
		add_child(h)
