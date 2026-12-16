class_name TableChaos
extends Node3D
## Chaos on the table: the red Chaos deck in its tray, the event card that flips off it and is held up to the camera before
## it lies by the deck for the round, gold chips on Double or Nothing piles, and Hot Potato's bomb with its fuse burning down.
## It also says what the lamp should do (red for Sudden Death, nearly out for a Blackout); Table3D applies that.
## Models: tools/blender/make_chaos_props.py. Reduce motion skips the flip, the spin and the flicker; low quality drops sparks and the fuse's light.

const MODELS := "res://table/models/"
const DECK_AT := Vector3(-0.2, 0.0, -2.75)
const REST_AT := Vector3(1.5, 0.03, 0.15)  ## where the event card lies, from the deck
const BOMB_AT := Vector3(-1.45, 0.0, 0.35)  ## from the deck
const RED := Color("#b3261a")
const RED_DEEP := Color("#7d1710")
const GOLD := Color("#e9b23a")
const REST_SCALE := 1.3  ## lying that far off, it's shown a little over life size
const HOLD_S := 2.6  ## how long the card is held up (the server gives the round 3 s for it)
const HOT_POTATO_MS := 15000.0
## The fuse's path, as in make_chaos_props.py.
const FUSE := [Vector3(0.0, 0.76, 0.0), Vector3(0.02, 1.14, 0.0), Vector3(0.36, 1.04, 0.06)]
const EVENTS := {
	"doublePoints": ["✌️", "Double Points", "This round is worth 2."],
	"hotPotato": ["💣", "Hot Potato", "15 seconds to play. The last card played scores nothing."],
	"blackout": ["🌑", "Blackout", "Play blind: your hand is face down."],
	"overrule": ["📣", "Audience Overrule", "If ⅔ of the audience backs another card, the point flips to it."],
	"bankrupt": ["💸", "Bankrupt", "The leader puts a point in the pot. The round's winner takes it."],
	"mutiny": ["🏴‍☠️", "Mutiny", "No judge. Everyone plays, then votes (not for their own card)."],
	"rollover": ["🎰", "Rollover", "The point only counts if the winner also has the most favourites."],
	"suddenDeath": ["☠️", "Sudden Death", "Only the players on match point play. The winner takes the game."],
}

const FUSE_SHADER := """
shader_type spatial;
// The cord burns back from its tip: nothing past `left`, and a glow on the last of it.
uniform float left = 1.0;
void fragment() {
	float t = 1.0 - UV.y;
	if (t > left) discard;
	float hot = smoothstep(left - 0.14, left, t);
	ALBEDO = mix(vec3(0.72, 0.64, 0.5), vec3(0.08), hot * 0.7);
	EMISSION = vec3(1.0, 0.42, 0.08) * hot * 3.5;
	ROUGHNESS = 0.9;
}
"""

var table: Table3D
var low := false

var _deck: Node3D
var _card: Node3D
var _card_scale := 1.0
var _icon: Label3D
var _name: Label3D
var _text: Label3D
var _event := ""
var _event_key := ""
var _held_for := -1.0  ## seconds the card has been up; negative: lying by the deck
var _seen_view := false
var _chips := {}  ## pile index -> chip
var _chip_round := -1
var _chip_mesh: ArrayMesh
var _bomb: Node3D
var _fuse_mat: ShaderMaterial
var _spark: CPUParticles3D
var _spark_light: OmniLight3D
var _deadline := 0.0
var _burning := false
var _t := 0.0
var _mood := ""


func _ready() -> void:
	low = Prefs.get_value("quality") == "low"
	_build_deck()
	_build_card()
	_build_bomb()
	_deck.visible = false
	_card.visible = false
	_bomb.visible = false


static func _calm() -> bool:
	return bool(Prefs.get_value("reduceMotion"))


func _meshes(file: String) -> Dictionary:
	var root := (load(MODELS + file) as PackedScene).instantiate()
	var out := {}
	for n in root.find_children("*", "MeshInstance3D", true, false):
		out[str(n.name)] = (n as MeshInstance3D).mesh
	root.free()
	return out


func _mat(color: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _painted(mesh: Mesh, mats: Array) -> MeshInstance3D:
	var m: ArrayMesh = (mesh as ArrayMesh).duplicate()
	for s in m.get_surface_count():
		m.surface_set_material(s, mats[mini(s, mats.size() - 1)])
	var inst := MeshInstance3D.new()
	inst.mesh = m
	if low:
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst


func _label(text: String, size: int, color: Color, weight := 900, width := 75) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Fonts3D.font(weight, width)
	l.font_size = size
	l.pixel_size = Card3D.PX
	l.outline_size = 0
	l.modulate = color
	l.shaded = false
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	l.render_priority = 1
	return l


## The red deck in a lacquered tray with brass corners.
func _build_deck() -> void:
	_deck = Node3D.new()
	_deck.position = DECK_AT
	_deck.rotation.y = -0.1
	add_child(_deck)
	var parts := _meshes("chaos_tray.glb")
	var lacquer := _mat(Color("#2a0d0a"), 0.22)
	lacquer.clearcoat_enabled = not low
	lacquer.clearcoat = 0.6
	_deck.add_child(_painted(parts.Tray, [lacquer, _mat(Color("#12100e"), 0.95)]))
	_deck.add_child(_painted(parts.Corners, [_mat(Color("#d9a74a"), 0.3, 1.0)]))
	var height := 0.15
	var meshes := CardMesh.block(Card3D.W, Card3D.H, 1.0, Look.corner())
	var stack := Node3D.new()
	stack.rotation.x = -PI / 2
	stack.scale = Vector3(1, 1, height)
	stack.position.y = 0.035 + height / 2
	var sides := MeshInstance3D.new()
	sides.mesh = meshes[0]
	sides.material_override = _mat(Color("#e9dfcc"), 0.8)
	stack.add_child(sides)
	_deck.add_child(stack)
	var top := _back()
	top.rotation.x = -PI / 2
	top.position.y = 0.035 + height + 0.002
	_deck.add_child(top)


## A Chaos card's back: red, a brass frame, CHAOS across it.
func _back() -> Node3D:
	var n := Node3D.new()
	var face := MeshInstance3D.new()
	face.mesh = CardMesh.face(Card3D.W, Card3D.H, Look.corner())
	face.material_override = _mat(RED, 0.5)
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(face)
	var frame := MeshInstance3D.new()
	frame.mesh = CardMesh.frame(0.86, 1.26, 0.04, 0.012)
	var fm := _mat(GOLD, 0.4)
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	frame.material_override = fm
	frame.position.z = 0.001
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(frame)
	var word := _label("CHAOS", 120, Color("#fbf8f1"), 900, 70)
	word.position.z = 0.002
	word.rotation.z = 0.05
	n.add_child(word)
	return n


## The event card: paper face with the event on it, a Chaos back.
func _build_card() -> void:
	_card = Node3D.new()
	add_child(_card)
	var corner := Look.corner()
	var rim := MeshInstance3D.new()
	rim.mesh = CardMesh.rim(Card3D.W, Card3D.H, Card3D.THICK, corner)
	var edge := _mat(Color("#e9dfcc"), 0.8)
	edge.cull_mode = BaseMaterial3D.CULL_DISABLED
	rim.material_override = edge
	_card.add_child(rim)
	var face := MeshInstance3D.new()
	face.mesh = CardMesh.face(Card3D.W, Card3D.H, corner)
	face.material_override = _mat(Color("#fbf8f1"), 0.55)
	face.position.z = Card3D.THICK / 2
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_card.add_child(face)
	var band := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(Card3D.W - 0.12, 0.2)
	band.mesh = q
	var bm := _mat(RED, 0.6)
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	band.material_override = bm
	band.position = Vector3(0, Card3D.H / 2 - 0.17, Card3D.THICK / 2 + 0.001)
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_card.add_child(band)
	var head := _label("CHAOS", 44, Color("#fbf8f1"), 900, 100)
	head.position = Vector3(0, Card3D.H / 2 - 0.17, Card3D.THICK / 2 + 0.002)
	_card.add_child(head)
	_icon = _label("", 150, Color.WHITE, 500, 100)
	_icon.position = Vector3(0, 0.2, Card3D.THICK / 2 + 0.002)
	_card.add_child(_icon)
	_name = _label("", 74, Color("#16130f"), 900, 70)
	_name.width = 430
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name.line_spacing = -14
	_name.position = Vector3(0, -0.18, Card3D.THICK / 2 + 0.002)
	_card.add_child(_name)
	_text = _label("", 26, Color("#5a5247"), 700, 100)
	_text.width = 400
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.position = Vector3(0, -0.47, Card3D.THICK / 2 + 0.002)
	_card.add_child(_text)
	var back := _back()
	back.position.z = -Card3D.THICK / 2
	back.rotation.y = PI
	_card.add_child(back)


func _build_bomb() -> void:
	_bomb = Node3D.new()
	_bomb.position = DECK_AT + BOMB_AT
	_bomb.rotation = Vector3(0.0, 0.5, -0.12)
	add_child(_bomb)
	var parts := _meshes("bomb.glb")
	_bomb.add_child(_painted(parts.Bomb, [_mat(Color("#15161a"), 0.32, 0.3), _mat(Color("#d9a74a"), 0.3, 1.0)]))
	_fuse_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FUSE_SHADER
	_fuse_mat.shader = sh
	var fuse := MeshInstance3D.new()
	fuse.mesh = parts.Fuse
	fuse.material_override = _fuse_mat
	fuse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bomb.add_child(fuse)
	if low:
		return
	_spark = CPUParticles3D.new()
	_spark.amount = 26
	_spark.lifetime = 0.45
	_spark.direction = Vector3.UP
	_spark.spread = 70.0
	_spark.gravity = Vector3(0, -2.4, 0)
	_spark.initial_velocity_min = 0.5
	_spark.initial_velocity_max = 1.3
	_spark.scale_amount_min = 0.5
	_spark.scale_amount_max = 1.2
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(1.0, 0.95, 0.7, 1), Color(1.0, 0.45, 0.1, 0)])
	_spark.color_ramp = fade
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	_spark.mesh = q
	_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spark.emitting = false
	_bomb.add_child(_spark)
	_spark_light = OmniLight3D.new()
	_spark_light.light_color = Color("#ff8a2a")
	_spark_light.omni_range = 2.4
	_spark_light.light_energy = 0.0
	_bomb.add_child(_spark_light)


func _fuse_point(t: float) -> Vector3:
	return FUSE[0].lerp(FUSE[1], t).lerp(FUSE[1].lerp(FUSE[2], t), t)


## Called with every view the table shows.
func show_view(view: Dictionary) -> void:
	var c: Dictionary = view.get("chaos") if view.get("chaos") is Dictionary else {}
	var phase := str(view.get("phase", ""))
	var in_game := not c.is_empty() and phase not in ["lobby", "gameOver", ""]
	_deck.visible = in_game
	var event := str(c.get("event")) if in_game and c.get("event") != null else ""
	var key := "%s|%s" % [view.get("round"), event] if event != "" else ""
	if key != _event_key:
		_event_key = key
		_event = event
		_card.visible = event != ""
		if event != "":
			var e: Array = EVENTS.get(event, ["⚡", event.capitalize(), ""])
			_icon.text = e[0]
			_name.text = str(e[1]).to_upper()
			_text.text = e[2]
			# flipped off the deck only when we saw the round start (not on joining mid-round)
			var fresh := _seen_view and phase in ["choosing", "submitting"] and not _calm()
			_held_for = 0.0 if fresh else -1.0
			if fresh:
				_card.global_transform = _deck_top()
				_card_scale = 1.0
				if table:
					table.camera.kick(0.7)
			else:
				_card.global_transform = _rest()
				_card_scale = REST_SCALE
			_card.scale = Vector3.ONE * _card_scale
	_seen_view = true

	_mood = ""
	if in_game and c.get("suddenDeath") is Array:
		_mood = "suddenDeath"
	elif event == "blackout" and phase in ["choosing", "submitting"]:
		_mood = "blackout"

	_burning = event == "hotPotato" and phase == "submitting" and view.get("deadline") != null
	_deadline = float(view.get("deadline")) if _burning else 0.0
	var bomb_on := event == "hotPotato" and phase in ["choosing", "submitting"]
	if bomb_on and not _bomb.visible and not _calm():
		_bomb.scale = Vector3.ONE * 0.01
		create_tween().tween_property(_bomb, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_bomb.visible = bomb_on

	_show_chips(view, phase)


func _show_chips(view: Dictionary, phase: String) -> void:
	var want := {}
	var subs: Array = view.get("submissions", []) if view.get("submissions") is Array else []
	if phase in ["judging", "vote", "reveal"]:
		for i in subs.size():
			var pc = subs[i].get("chaos")
			if pc is Dictionary and pc.get("chip", false):
				want[i] = true
	var round_n := int(view.get("round", 0))
	if round_n != _chip_round:
		_chip_round = round_n
		for i in _chips:
			_chips[i].queue_free()
		_chips.clear()
	for i in _chips.keys():
		if not want.has(i):
			_chips[i].queue_free()
			_chips.erase(i)
	for i in want:
		if not _chips.has(i):
			var chip := _gold_chip()
			chip.set_meta("born", _t)
			add_child(chip)
			_chips[i] = chip


## A gold chip, its face along +Z, "×2" on it.
func _gold_chip() -> Node3D:
	if _chip_mesh == null:
		_chip_mesh = _meshes("chip.glb").Chip
	var n := Node3D.new()
	var gold := _mat(GOLD, 0.28, 1.0)
	gold.emission_enabled = true  # it has to read as gold in a dark room too
	gold.emission = Color("#8a5a10")
	gold.emission_energy_multiplier = 0.5
	var inlay := _mat(Color("#f6d27a"), 0.35, 0.8)
	inlay.emission_enabled = true
	inlay.emission = Color("#8a5a10")
	inlay.emission_energy_multiplier = 0.6
	var body := _painted(_chip_mesh, [gold, _mat(Color("#16130f"), 0.4), inlay])
	body.rotation.x = PI / 2
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(body)
	var l := _label("×2", 150, Color("#16130f"), 900, 80)
	l.pixel_size = 0.0011
	l.position.z = 0.03
	n.add_child(l)
	return n


func _deck_top() -> Transform3D:
	var b := Basis.from_euler(Vector3(-PI / 2, 0, 0)) * Basis(Vector3.UP, PI)  # face down
	return Transform3D(Basis(Vector3.UP, _deck.rotation.y) * b, DECK_AT + Vector3(0, 0.2, 0))


func _rest() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, 0.16) * Basis.from_euler(Vector3(-PI / 2, 0, 0)), DECK_AT + REST_AT)


func _held() -> Transform3D:
	var cam := table.camera.global_transform if table else Transform3D.IDENTITY
	return cam * Transform3D(Basis.from_euler(Vector3(0, 0, -0.03)), Vector3(0, 0.42, -4.3))


## True while the event card is held up: the camera moves in for it.
func holding() -> bool:
	return _held_for >= 0.0


## What the lamp does now: {gain, tint, tint_amount, ambient}.
func lamp() -> Dictionary:
	match _mood:
		"suddenDeath":
			return {"gain": 0.95, "tint": Color("#ff2a1a"), "amount": 0.82, "ambient": 0.6, "ambient_tint": Color("#ff5a48")}
		"blackout":
			return {"gain": 0.07, "tint": Color("#7a8cff"), "amount": 0.5, "ambient": 0.3, "ambient_tint": Color("#8f9cff")}
	return {"gain": 1.0, "tint": Color.WHITE, "amount": 0.0, "ambient": 1.0, "ambient_tint": Color.WHITE}


func _process(delta: float) -> void:
	_t += delta
	if _card.visible:
		var goal := _rest()
		var goal_scale := REST_SCALE
		if _held_for >= 0.0:
			_held_for += delta
			if _held_for < HOLD_S:
				goal = _held()
				goal_scale = 1.0
			else:
				_held_for = -1.0
		var k := 1.0 - exp(-delta * (7.0 if _held_for >= 0.0 else 5.0))
		var now := _card.global_transform
		var q := now.basis.orthonormalized().get_rotation_quaternion().slerp(goal.basis.get_rotation_quaternion(), k)
		_card_scale = lerpf(_card_scale, goal_scale, k)
		_card.global_transform = Transform3D(Basis(q).scaled(Vector3.ONE * _card_scale), now.origin.lerp(goal.origin, k))
	_move_chips()
	_burn()


func _move_chips() -> void:
	if _chips.is_empty() or table == null:
		return
	var calm := _calm()
	for i in _chips:
		var chip: Node3D = _chips[i]
		var card: Card3D = table._cards.get("pile-%d-%d-0" % [_chip_round, i])
		chip.visible = card != null and card.visible
		if not chip.visible:
			continue
		var s := card._scale
		var age: float = _t - float(chip.get_meta("born"))
		var drop := 0.0 if calm else maxf(0.0, 1.0 - age / 0.35)  # it lands on the card
		var wobble := Basis.IDENTITY if calm else Basis(Vector3.UP, sin(_t * 1.7 + i) * 0.35) * Basis(Vector3.RIGHT, sin(_t * 1.3 + i * 2.0) * 0.12)
		var at := Vector3((Card3D.W / 2 - 0.01) * s, (Card3D.H / 2 - 0.01) * s, 0.06 * s + drop * 0.6)
		chip.global_transform = card.global_transform * Transform3D(wobble.scaled(Vector3.ONE * s * 0.62), at)


func _burn() -> void:
	if not _bomb.visible:
		return
	var left := 1.0
	if _burning:
		left = clampf((_deadline - Api.server_now()) / HOT_POTATO_MS, 0.0, 1.0)
	_fuse_mat.set_shader_parameter("left", left)
	if _spark:
		var lit := _burning and left > 0.0
		_spark.position = _fuse_point(left)
		_spark.emitting = lit
		var flick := 1.0 if _calm() else 0.75 + 0.25 * sin(_t * 31.0) * sin(_t * 17.0)
		_spark_light.position = _spark.position
		_spark_light.light_energy = (1.6 * flick) if lit else 0.0
	if _burning and not _calm() and left < 0.34:
		# the last five seconds: it shakes
		_bomb.rotation.z = -0.12 + sin(_t * 40.0) * 0.03 * (1.0 - left / 0.34)
	else:
		_bomb.rotation.z = -0.12
