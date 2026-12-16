class_name MenuBackdrop
extends Node3D
## The card table between games, behind every menu: the table set (rail, tumbler, chips, box, and the card room round it)
## with a loose scatter of base-pack cards left on the baize, under the lamp. A camera stands back by the near wall and
## drifts slowly round, looking across the table into the room.
## Main keeps one and takes it out of the scene during games.

## Where the camera rests: off to the right, a little above the table, so the table sits low in the frame with the bar, the
## bookcase, the floor lamp and the window beyond it and the lamp hanging at the top.
const ORBIT_FROM := 0.68  ## radians round the table from straight on
const ORBIT_SWING := 0.16
const ORBIT_RADIUS := 19.0
const EYE_HEIGHT := 7.0
const LOOK_HEIGHT := 3.8
const LOOK_BEYOND := 18.0  ## the camera looks at a point this far past the table's middle, on the far side

var camera: Camera3D
var _felt_mat: ShaderMaterial
var _set: TableSet
var _t := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 44
	camera.near = 0.1
	camera.far = 120
	add_child(camera)
	var env := RoomLight.environment(Look.table_theme().bg)
	TableSet.add_reflections(env.environment)
	add_child(env)
	RoomLight.add_lights(self)
	take_set()
	var low: bool = Prefs.get_value("quality") == "low"
	var felt := MeshInstance3D.new()
	felt.mesh = _disc(6.15, 128)
	felt.position.y = 0.005
	felt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_felt_mat = Table3D.felt_material(6.0)  # the table's baize, set up as Table3D does its own
	_felt_mat.set_shader_parameter("rail_shade", 1.0)
	_felt_mat.set_shader_parameter("nap", 1.0)
	if not low:
		_felt_mat.set_shader_parameter("fibres", load("res://table/models/tex/felt_normal.png"))
		_felt_mat.set_shader_parameter("fibre_depth", 0.22)
	felt.material_override = _felt_mat
	add_child(felt)
	Look.bus().changed.connect(func():
		Table3D.style_felt(_felt_mat)
		_set.apply_look()
		env.environment.background_color = Look.table_theme().bg)
	_scatter()
	_drift(0.0)


## Takes the table set back (from the game that had it) and puts the room's light and haze back as the menus show it.
func take_set() -> void:
	_set = TableSet.take(self)
	_set.room.show_haze(true)
	_set.room.reset_mood()
	_set.apply_look()


## A flat disc facing up, with UVs spanning its diameter (what the felt shader expects).
func _disc(radius: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		for v in [Vector2.ZERO, Vector2(cos(a0), sin(a0)), Vector2(cos(a1), sin(a1))]:
			st.set_normal(Vector3.UP)
			st.set_tangent(Plane(Vector3.RIGHT, 1.0))
			st.set_uv(v * 0.5 + Vector2(0.5, 0.5))
			st.add_vertex(Vector3(v.x * radius, 0, v.y * radius))
	return st.commit()


## A seeded scatter, so the same cards land in the same places: a loose heap in the middle of the baize, clear of the props on the flanks.
func _scatter() -> void:
	var pack: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/base.json"))
	var prompts: Array = pack.prompts
	var responses: Array = pack.responses
	var seed := [7]  # in an array: lambdas capture plain locals by value
	var rnd := func() -> float:
		seed[0] = (seed[0] * 16807) % 2147483647
		return seed[0] / 2147483647.0
	for i in 18:
		var prompt := i % 4 == 0
		var p: Dictionary = prompts[int(rnd.call() * prompts.size())]
		var ang: float = rnd.call() * TAU
		var rad: float = 0.3 + rnd.call() * 2.7
		var face_up: bool = rnd.call() > 0.3
		var text: String = p.text if prompt else str(responses[int(rnd.call() * responses.size())])
		var x := 0.2 + cos(ang) * rad
		var z := 0.3 + sin(ang) * rad * 0.8
		var y := 0.02 + i * 0.014  # a card's thickness apart: overlapping cards lie on each other, not through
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
	_drift(_t)


## The camera t seconds in: a slow swing round the near end of the table, rising and sinking a little as it goes.
func _drift(t: float) -> void:
	var a := ORBIT_FROM + sin(t * 0.045) * ORBIT_SWING
	var r := ORBIT_RADIUS + sin(t * 0.031 + 1.0) * 0.6
	camera.position = Vector3(sin(a) * r, EYE_HEIGHT + sin(t * 0.037) * 0.4, cos(a) * r)
	camera.look_at(Vector3(-sin(a) * LOOK_BEYOND, LOOK_HEIGHT, -cos(a) * LOOK_BEYOND))
