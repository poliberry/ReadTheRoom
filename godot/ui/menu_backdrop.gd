class_name MenuBackdrop
extends Node3D
## A messy card table seen from above, behind every menu (the web's MenuBackdrop): 22 cards from
## the base pack in a loose cluster on the right, under the room lamp, with a slow camera drift.
## Main keeps one and takes it out of the scene during games.


var camera: Camera3D
var _felt_mat: ShaderMaterial
var _t := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 42
	add_child(camera)
	var env := RoomLight.environment(Look.table_theme().bg)
	add_child(env)
	RoomLight.add_lights(self)

	var felt := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(26, 26)
	felt.mesh = plane
	felt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_felt_mat = Table3D.felt_material(13.0)  # the table's felt shader, in the table theme
	Look.bus().changed.connect(func():
		Table3D.style_felt(_felt_mat)
		env.environment.background_color = Look.table_theme().bg)
	felt.material_override = _felt_mat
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
	_drift(_t * 0.05)


func _drift(t: float) -> void:
	camera.position = Vector3(sin(t) * 0.8 + 1.4, 9.5, 3.2 + cos(t * 0.8) * 0.5)
	camera.look_at(Vector3(1.4 + sin(t) * 0.3, 0, 0))
