class_name ChaseCamera
extends Camera3D
## Chase camera ported from the prototype: follows the car's heading with a little
## lag (so drifts swing the view), widens FOV with speed, shakes on crashes.
## Modes: 0 = chase, 1 = far chase, 2 = bonnet.

var target: RaycastVehicle
var mode := 0
var _yaw := 0.0
var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _shake := 0.0
var _first := true
var _t := 0.0

func cycle() -> void:
	mode = (mode + 1) % 3
	_first = true

func snap() -> void:
	_first = true

func bump(amount: float) -> void:
	_shake = minf(1.2, _shake + amount)

## Vertical FOV that keeps the horizontal view sensible for any viewport shape.
static func base_fov(aspect: float) -> float:
	var v := 62.0
	var h := rad_to_deg(2.0 * atan(tan(deg_to_rad(v / 2.0)) * aspect))
	if h > 100.0:
		v = rad_to_deg(2.0 * atan(tan(deg_to_rad(50.0)) / aspect))
	elif h < 72.0:
		v = rad_to_deg(2.0 * atan(tan(deg_to_rad(36.0)) / aspect))
	return v

func _process(dt: float) -> void:
	if target == null:
		return
	_t += dt
	var xf := target.global_transform
	var fwd := -xf.basis.z
	var car_pos := xf.origin
	var vel := target.linear_velocity
	var hvel := Vector3(vel.x, 0, vel.z)
	var spd := hvel.length()

	var target_yaw := atan2(fwd.x, fwd.z)
	# blend a little toward the travel direction so drifts swing the camera
	if spd > 4.0 and target.speed > 0.0:
		var vy := atan2(hvel.x, hvel.z)
		target_yaw += wrapf(vy - target_yaw, -PI, PI) * 0.18
	if _first:
		_yaw = target_yaw
	_yaw += wrapf(target_yaw - _yaw, -PI, PI) * (1.0 - exp(-dt * (30.0 if mode == 2 else 9.0)))

	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var sp := minf(spd / 60.0, 1.0)
	var hf := Vector3(sin(_yaw), 0, cos(_yaw))
	var want: Vector3
	var look_at_pt: Vector3
	var fov_base := base_fov(aspect)
	if mode == 2:
		want = xf * Vector3(0, 0.95, -0.35)
		look_at_pt = want + fwd * 10.0
		fov_base *= 1.12
	else:
		var base_d := Tune.g("cam_distance")
		var base_h := Tune.g("cam_height")
		# keep the car the same apparent size in any viewport shape
		var fov_scale := maxf(1.0, tan(deg_to_rad(31.0)) / tan(deg_to_rad(fov_base / 2.0)))
		var dist := ((base_d if mode == 0 else base_d * 1.65) + sp * 0.9) * fov_scale
		var height := (base_h if mode == 0 else base_h * 1.8) * sqrt(fov_scale)
		want = car_pos - hf * dist
		want.y = maxf(car_pos.y + height, 0.6)
		look_at_pt = car_pos + hf * (2.5 + sp * 4.0) + Vector3(0, 0.75, 0)

	var k := 1.0 if (_first or mode == 2) else 1.0 - exp(-dt * 12.0)
	_pos = _pos.lerp(want, k)
	_look = _look.lerp(look_at_pt, 1.0 if _first else 1.0 - exp(-dt * 14.0))
	var snap_fov := _first
	_first = false

	_shake = maxf(0.0, _shake - dt * 2.8)
	var buzz := sp * sp * 0.012
	var s := _shake * _shake * 0.35 + buzz
	var off := Vector3(sin(_t * 61.0) * s, sin(_t * 47.0 + 1.0) * s, sin(_t * 53.0 + 2.0) * s * 0.5)
	global_position = _pos + off
	if global_position.distance_to(_look) > 0.01:
		look_at(_look, Vector3.UP)
	var f := fov_base * (1.0 + sp * 0.24)
	fov = f if snap_fov else lerpf(fov, f, 1.0 - exp(-dt * 4.0))
