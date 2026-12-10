class_name MenuBackdrop
extends Node3D
## A messy card table seen from above, behind every menu (the web's MenuBackdrop): 22 cards from
## the base pack in a loose cluster on the right, under the room lamp, with a slow camera drift.
## Main keeps one and takes it out of the scene during games.

const FELT := """
shader_type spatial;
render_mode diffuse_lambert;  // keep the lamp's soft sheen: it lifts and greys the felt, as on the web
uniform vec3 c0 : source_color = vec3(0.165, 0.235, 0.322);
uniform vec3 c1 : source_color = vec3(0.114, 0.169, 0.235);
uniform vec3 c2 : source_color = vec3(0.078, 0.118, 0.165);
uniform vec4 line_color : source_color = vec4(0.953, 0.929, 0.886, 0.09);
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec3 col = r < 0.65 ? mix(c0, c1, r / 0.65) : mix(c1, c2, clamp((r - 0.65) / 0.35, 0.0, 1.0));
	col += (texture(grain, UV * 13.0).r - 0.5) * 0.011;  // the web: ±5/255 of sRGB noise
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

var camera: Camera3D
var _t := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 42
	add_child(camera)
	add_child(RoomLight.environment(Color("#0b1017")))
	RoomLight.add_lights(self)

	var felt := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(26, 26)
	felt.mesh = plane
	felt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = FELT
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
	add_child(felt)
	_scatter()
	_drift(0.0)


## The web's scatter, with the same seeded generator so the same cards land in the same places.
func _scatter() -> void:
	var pack: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/base.json"))
	var prompts: Array = pack.prompts
	var responses: Array = pack.responses
	var seed := [7]  # in an array: lambdas capture plain locals by value
	var rnd := func() -> float:
		seed[0] = (seed[0] * 16807) % 2147483647
		return seed[0] / 2147483647.0
	for i in 22:
		var prompt := i % 4 == 0
		var p: Dictionary = prompts[int(rnd.call() * prompts.size())]
		var ang: float = rnd.call() * TAU
		var rad: float = 0.6 + rnd.call() * 3.6
		var face_up: bool = rnd.call() > 0.3
		var text: String = p.text if prompt else str(responses[int(rnd.call() * responses.size())])
		var x := 3.2 + cos(ang) * rad * 1.2
		var z := sin(ang) * rad * 0.8
		var y := 0.02 + i * 0.004
		var yaw: float = (rnd.call() - 0.5) * 1.6
		var card := Card3D.new("prompt" if prompt else "response")
		add_child(card)
		card.set_content(text, "", int(p.get("pick", 1)) if prompt else 1)
		var basis := Basis.from_euler(Vector3(-PI / 2, 0, yaw), EULER_ORDER_XYZ)
		if not face_up:
			basis = basis * Basis(Vector3.UP, PI)
		var t := Transform3D(basis, Vector3(x, y, z))
		card.place(t, 1.0)
		card.target = t
		card.set_process(false)  # they never move


func _process(delta: float) -> void:
	if Prefs.get_value("reduceMotion"):
		return
	_t += delta
	_drift(_t * 0.05)


func _drift(t: float) -> void:
	camera.position = Vector3(sin(t) * 0.8 + 1.4, 9.5, 3.2 + cos(t * 0.8) * 0.5)
	camera.look_at(Vector3(1.4 + sin(t) * 0.3, 0, 0))
