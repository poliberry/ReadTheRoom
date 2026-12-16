class_name TableCamera
extends Camera3D
## The camera over the table, at TableLayout.CAM_POS. It leans a touch toward the pointer, moves in while the answers are held up
## to be judged, and nods at the reveal. Cards held up to it ride with it exactly (Table3D carries them by step()'s result).
## At the start of a game it can open on the room (establish()): low by the near wall, looking across at the bar, then up
## and over onto the table. It's only the camera: nothing waits for it, and any key, click or button cuts it short.
## Reduce motion keeps it still and skips the opening.

const HOME := Vector3(0, 7.4, 7.6)
const LOOK := Vector3(0, -0.2, 0.2)
const LEAN := Vector2(0.55, 0.22)  ## how far it moves (across, up) with the pointer at the window's edge
const PUSH := 0.7  ## how far it moves in for judging and the reveal
const INTRO_FROM := Vector3(10.5, 3.6, 21.5)  ## where the opening shot starts, and what it looks at
const INTRO_LOOK := Vector3(-8.0, 5.0, -24.0)
const INTRO_VIA := Vector3(4.0, 11.0, 15.0)  ## the crane's path bends through here
const INTRO_S := 2.6
const INTRO_CUT_S := 0.35  ## how long a skipped opening takes to finish

var push := 0.0  ## 0 at rest .. 1 moved in
var _lean := Vector2.ZERO
var _push := 0.0
var _kick := 0.0  ## the nod at a reveal: a spring, in units along the view
var _kick_vel := 0.0
var _intro := -1.0  ## seconds into the opening shot, -1 when there isn't one
var _intro_len := INTRO_S


func _init() -> void:
	fov = TableLayout.FOV
	near = 0.1
	far = 100
	position = HOME


func _ready() -> void:
	look_at_from_position(HOME, LOOK)


## Opens on the room and settles onto the table (skipped with Reduce motion).
func establish() -> void:
	if Card3D._calm():
		return
	_intro = 0.0
	_intro_len = INTRO_S
	step(0.0, Vector2.ZERO)


func establishing() -> bool:
	return _intro >= 0.0


## Cuts the opening short: it finishes in a moment from wherever it's got to.
func skip_establish() -> void:
	if _intro < 0.0:
		return
	var k := _intro / _intro_len
	_intro_len = INTRO_CUT_S / maxf(1.0 - k, 0.05)  # the same progress, sped up to end in INTRO_CUT_S
	_intro = k * _intro_len


## A nod toward the table (the winner's turned up).
func kick(strength := 1.0) -> void:
	if not Card3D._calm():
		_kick_vel += 3.2 * strength


## Moves the camera on by a frame. pointer is where the pointer is in the window, -1..1 each way
## (zero when there isn't one). Returns the change, as new * old⁻¹, for whatever rides with it.
func step(delta: float, pointer: Vector2) -> Transform3D:
	var before := global_transform
	if Card3D._calm():
		_lean = Vector2.ZERO
		_push = 0.0
		_kick = 0.0
		_kick_vel = 0.0
		_intro = -1.0
	else:
		delta = minf(delta, 0.1)
		_lean = _lean.lerp(pointer.limit_length(1.2), 1.0 - exp(-delta * 3.5))
		_push = lerpf(_push, push, 1.0 - exp(-delta * 2.2))
		_kick_vel += (-_kick * 60.0 - _kick_vel * 9.0) * delta
		_kick += _kick_vel * delta
		if _lean.length() < 0.0005 and pointer == Vector2.ZERO:
			_lean = Vector2.ZERO
		if absf(_push - push) < 0.0005:
			_push = push
		if absf(_kick) < 0.0005 and absf(_kick_vel) < 0.005:
			_kick = 0.0
			_kick_vel = 0.0
	var fwd := (LOOK - HOME).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	var at := HOME + right * _lean.x * LEAN.x - up * _lean.y * LEAN.y + fwd * (_push * PUSH + _kick)
	var look := LOOK + right * _lean.x * 0.12
	if _intro >= 0.0:
		_intro += minf(delta, 0.1)
		var k := clampf(_intro / _intro_len, 0.0, 1.0)
		var e := k * k * (3.0 - 2.0 * k)
		# along a curve, so it cranes up and over rather than sliding straight in; the eye settles a beat after
		var p := INTRO_FROM.lerp(INTRO_VIA, e).lerp(INTRO_VIA.lerp(at, e), e)
		var aim := INTRO_LOOK.lerp(look, pow(e, 1.4))
		at = p
		look = aim
		if k >= 1.0:
			_intro = -1.0
	look_at_from_position(at, look)
	return global_transform * before.affine_inverse()
