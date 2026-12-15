class_name TableCamera
extends Camera3D
## The camera over the table. It sits where it always has (TableLayout.CAM_POS), and gives a
## little to what's going on: it leans a touch toward the pointer (so the table has depth as you
## look around it), moves in while the answers are held up to be judged, and nods at the reveal.
## Cards held up to the camera ride with it exactly (Table3D carries them by step()'s result).
## With Reduce motion on it stays put.

const HOME := Vector3(0, 7.4, 7.6)
const LOOK := Vector3(0, -0.2, 0.2)
const LEAN := Vector2(0.55, 0.22)  ## how far it moves (across, up) with the pointer at the window's edge
const PUSH := 0.7  ## how far it moves in for judging and the reveal

var push := 0.0  ## 0 at rest .. 1 moved in
var _lean := Vector2.ZERO
var _push := 0.0
var _kick := 0.0  ## the nod at a reveal: a spring, in units along the view
var _kick_vel := 0.0


func _init() -> void:
	fov = TableLayout.FOV
	near = 0.1
	far = 100
	position = HOME


func _ready() -> void:
	look_at_from_position(HOME, LOOK)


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
	look_at_from_position(at, LOOK + right * _lean.x * 0.12)
	return global_transform * before.affine_inverse()
