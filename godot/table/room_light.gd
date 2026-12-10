class_name RoomLight
## The card-room lighting shared by the table and the menu backdrop (the web's <Lighting>):
## a warm overhead lamp, a soft front light, and flat + hemisphere ambient, tone-mapped like three.js.


## A WorldEnvironment with the room's ambient light and tone mapping, over a flat background.
static func environment(background: Color) -> WorldEnvironment:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = background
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
	return env


## Adds the overhead lamp (with soft shadows unless quality is low) and the front light.
static func add_lights(parent: Node) -> void:
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 12, 2.5)
	parent.add_child(spot)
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
	var dir := DirectionalLight3D.new()
	dir.position = Vector3(0, 5, 10)
	parent.add_child(dir)
	dir.look_at_from_position(dir.position, Vector3.ZERO)
	dir.light_energy = 0.85 / PI
	dir.light_color = Color("#fff8ee")
