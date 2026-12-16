class_name RoomLight
## The card-room lighting shared by the table and the menu backdrop: a warm overhead lamp, a soft front light, and ambient light.


## A WorldEnvironment with the room's ambient light and tone mapping, over a flat background.
static func environment(background: Color) -> WorldEnvironment:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = background
	# Flat ambient (0.5, #fff4e6) plus a hemisphere light (#fff2df from above, 0.55): everything faces up, so the hemisphere
	# gives its sky colour, making one flat warm light of 1.05 (divided by π: three.js divides ambient by π, Godot doesn't).
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#fff3e2")
	e.ambient_light_energy = 1.05 / PI
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_ACES  # three.js's default
	# ACES as three.js has it: colour × 1/0.6, no white point. Godot's applies × 1.8 and rescales so `white` maps to
	# pure white; a far-off white and 0.6 × 1.8 exposure give the same curve, so highlights roll off softly.
	e.tonemap_exposure = 1.0 / (0.6 * 1.8)
	e.tonemap_white = 16.0
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# The fallback renderer (no Vulkan/Metal/D3D12) tone-maps inside each material pass, and the lamp
		# (which casts shadows) is an extra pass added on top, so lit cards come out over-bright and grey.
		# Glow switches it to tone mapping once, in post; with zero intensity it adds nothing.
		e.glow_enabled = true
		e.glow_intensity = 0.0
		e.glow_bloom = 0.0
	env.environment = e
	return env


## Adds the overhead lamp (with soft shadows unless quality is low) and the front light.
## Returns the lamp.
static func add_lights(parent: Node) -> SpotLight3D:
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 12, 2.5)
	parent.add_child(spot)
	spot.look_at_from_position(spot.position, Vector3(0, 0, 0.4))
	spot.spot_angle = rad_to_deg(0.72)
	spot.spot_attenuation = 2.0  # inverse square
	spot.spot_angle_attenuation = 1.5  # a soft-edged pool of light
	spot.spot_range = 40
	# light units are the three.js values divided by π (its lights are π dimmer than Godot's)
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
	return spot
