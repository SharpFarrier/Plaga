class_name RaycastVehicle
extends RigidBody3D
## Raycast car: every wheel is a ray + spring/damper; tyre forces come from slip
## angle with a grip curve that peaks then falls off, combined through a friction
## circle. Weight transfer, body roll, squat and dive come out of the physics
## because forces act at the contact patches, below the centre of mass.
##
## Ported from the browser prototype (Heist src/vehicle.js). Godot convention:
## the car faces -Z, +X is its right, +Y is up.

const HX := 0.92
const HY := 0.3
const HZ := 2.15
const WHEEL_RADIUS := 0.34
const ATTACH_Y := -0.1
const ROLL_CENTRE_LIFT := 0.14
const WHEELBASE := 2.63
const GEARS := [3.3, 2.15, 1.55, 1.2, 0.97, 0.8]
const FINAL_DRIVE := 3.7
const IDLE_RPM := 900.0
const REDLINE := 7200.0

const LAYER_WORLD := 1      # static ground / walls / ramps (what the wheels ride on)
const LAYER_VEHICLES := 2
const LAYER_PROPS := 4      # loose objects: cones, crates, barrels

@export var paint := Color(0.18, 0.43, 0.93)
@export var player_controlled := true
## What this vehicle is: "rig" (your truck), "outrider" (light scout, co-op),
## "raider" (the raiders' truck; yours if you take it), "junk" (a wreck you rebuilt).
var role := "rig"
var display_name := "The Rig"
## Yours (you can drive it, it's saved). Raider trucks become yours when you drive one.
var owned := true
## Taken by raiders and parked in their camp.
var stolen := false
## Driven by the AI (raiders): the game doesn't write `input` while this is on.
var ai := false
## Stable id for saving.
var uid := ""
## Handling per vehicle: lighter and punchier for the Outrider.
var mass_k := 1.0
var power_k := 1.0
var open_top := false

## Driving input, written by the player (Controls) or by tests / AI.
var input := {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": false}

# Public state (HUD, camera, effects, tests)
var speed := 0.0          # m/s along heading, signed
var gear := 1             # -1 = reverse
var rpm := IDLE_RPM
## Fuel (litres). Only drains when uses_fuel (the game turns it on; tests leave it off)
## and the engine is running (someone is driving).
const TANK := 60.0
var fuel := 35.0
var uses_fuel := false
var engine_on := true
## The Rig's cargo: stays with the Rig wherever it's parked. Your death never touches it.
var storage := Inventory.new(24, "The Rig")
var throttle_applied := 0.0
var braking := false
var grounded_count := 0
var total_slip := 0.0
var air_time := 0.0
var jolt_kmh := 0.0       # instant horizontal velocity change this tick (crash severity)

var spawn_transform: Transform3D
var wheels: Array = []

var _steer_input := 0.0
var _shift_timer := 0.0
var _reversing := false
var _prev_vel := Vector3.ZERO
var _wheel_nodes: Array = []
var _tail_mat: StandardMaterial3D

const WHEEL_LAYOUT := [
	{"x": -0.80, "z": -1.33, "front": true},   # front-left
	{"x": 0.80, "z": -1.33, "front": true},    # front-right
	{"x": -0.82, "z": 1.30, "front": false},   # rear-left
	{"x": 0.82, "z": 1.30, "front": false},    # rear-right
]

func _ready() -> void:
	spawn_transform = global_transform
	collision_layer = LAYER_VEHICLES
	collision_mask = LAYER_WORLD | LAYER_VEHICLES | LAYER_PROPS | Layers.CORPSE
	continuous_cd = true
	can_sleep = false
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.02
	angular_damp = 0.25
	var pm := PhysicsMaterial.new()
	pm.friction = 0.35
	pm.bounce = 0.15
	physics_material_override = pm

	var chassis := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(HX * 2.0, HY * 2.0, HZ * 2.0)
	chassis.shape = box
	add_child(chassis)
	var cabin := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = Vector3(1.5, 0.56, 2.0)
	cabin.shape = cbox
	cabin.position = Vector3(0, 0.55, 0.15)
	add_child(cabin)

	for w in WHEEL_LAYOUT:
		wheels.append({
			"x": w.x, "z": w.z, "front": w.front,
			"grounded": false, "compression": 0.0, "prev_compression": 0.0,
			"fz": 0.0, "steer": 0.0, "spin": 0.0, "spin_rate": 0.0, "slip": 0.0,
			"contact": Vector3.ZERO, "normal": Vector3.UP,
			"hub_y": ATTACH_Y - Tune.g("rest_length"),
		})
	if storage.title == "The Rig" and display_name != "The Rig":
		storage.title = display_name
	apply_mass()
	Tune.changed.connect(func(k): if k == "mass" or k == "com_height": apply_mass())
	_build_visuals()

func apply_mass() -> void:
	var m := Tune.g("mass") * mass_k
	mass = m
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, Tune.g("com_height"), -0.05)
	# box-ish inertia for a 4.3 x 1.35 x 1.85 m car (x = pitch, y = yaw, z = roll)
	inertia = Vector3(
		m / 12.0 * (1.35 * 1.35 + 4.3 * 4.3),
		m / 12.0 * (1.85 * 1.85 + 4.3 * 4.3),
		m / 12.0 * (1.85 * 1.85 + 1.35 * 1.35))

## Put the car back on its wheels: at the spawn point, or here, upright.
func reset_car(to_spawn := false) -> void:
	var t: Transform3D
	if to_spawn:
		t = spawn_transform
	else:
		var f := -global_transform.basis.z
		var yaw := atan2(-f.x, -f.z)
		t = Transform3D(Basis(Vector3.UP, yaw), global_position + Vector3(0, 1.6, 0))
		t.origin.y = maxf(global_position.y, 0.0) + 1.6
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_vel = Vector3.ZERO
	gear = 1
	_steer_input = 0.0

## Make this a given kind of vehicle (call before adding to the tree).
func configure(kind: String) -> void:
	role = kind
	match kind:
		"rig":
			display_name = "The Rig"
			paint = Color(0.18, 0.43, 0.93)
			storage = Inventory.new(24, "The Rig")
		"outrider":
			display_name = "The Outrider"
			paint = Color(0.95, 0.55, 0.15)
			mass_k = 0.62
			power_k = 0.82
			open_top = true
			storage = Inventory.new(6, "The Outrider")
		"raider":
			display_name = "Raider truck"
			paint = Color(0.42, 0.12, 0.1)
			owned = false
			storage = Inventory.new(16, "Raider truck")
		"junk":
			display_name = "The rebuilt Rig"
			paint = Color(0.58, 0.36, 0.22)
			storage = Inventory.new(24, "The rebuilt Rig")
			fuel = 3.0

## Big enough to be your Rig (carry the load between cities).
func is_rig_class() -> bool:
	return storage.size() >= 12

## Steer toward a point like a careful driver. Returns true when within `stop_at` m.
## Writes `input`; call every physics tick while `ai` is on.
var _stuck_t := 0.0
var _reverse_t := 0.0
func ai_drive_to(target: Vector3, stop_at := 6.0, max_speed := 15.0, dt := 1.0 / 120.0) -> bool:
	var to := target - global_position
	to.y = 0.0
	var dist := to.length()
	if dist < stop_at:
		input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
		_stuck_t = 0.0
		return true
	var local := global_transform.basis.inverse() * to
	var ang := atan2(local.x, -local.z)            # + = target to the right
	var want := clampf(dist * 0.45, 4.0, max_speed) * (1.0 - clampf(absf(ang) / PI, 0.0, 0.6))
	var v := absf(speed)
	if _reverse_t > 0.0:
		_reverse_t -= dt
		input = {"throttle": 0.0, "brake": 0.8, "steer": -signf(ang), "handbrake": false}
		return false
	_stuck_t = _stuck_t + dt if v < 1.0 else 0.0
	if _stuck_t > 2.5:
		_stuck_t = 0.0
		_reverse_t = 1.4
	input = {
		"throttle": 0.85 if v < want else 0.0,
		"brake": 0.6 if v > want + 3.0 else 0.0,
		"steer": clampf(ang * 2.2, -1.0, 1.0),
		"handbrake": false,
	}
	return false

func is_upside_down() -> bool:
	return global_transform.basis.y.y < 0.2

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var dt := state.step
	var xf := state.transform
	var bs := xf.basis
	var up := bs.y.normalized()
	var fwd := -bs.z.normalized()
	var right := bs.x.normalized()
	var origin := xf.origin
	var com := origin + state.center_of_mass
	var v := state.linear_velocity
	var av := state.angular_velocity
	var m := mass

	# crash severity: instant horizontal velocity change since last tick
	var dvh := Vector3(v.x - _prev_vel.x, 0, v.z - _prev_vel.z)
	jolt_kmh = dvh.length() * 3.6

	var v_fwd := v.dot(fwd)
	var speed_abs := v.length()
	speed = v_fwd

	# ---------------- steering ----------------
	var steer_target := clampf(float(input.steer), -1.0, 1.0)
	var max_delta := Tune.g("steer_speed") * dt
	_steer_input += clampf(steer_target - _steer_input, -max_delta, max_delta)
	var k := pow(clampf(absf(v_fwd) / 55.0, 0.0, 1.0), 0.8)
	var max_steer := deg_to_rad(lerpf(Tune.g("steer_max_deg"), Tune.g("steer_high_speed_deg"), k))
	var assist := Tune.g("steer_assist")
	if assist > 0.0:
		# never ask the front tyres for much more angle than they can use
		var v2s := maxf(v_fwd * v_fwd, 1.0)
		var usable := atan((WHEELBASE * Tune.g("grip") * 9.81 * (1.0 + Tune.g("extra_gravity"))) / v2s) + deg_to_rad(Tune.g("peak_slip_deg")) * 1.15
		max_steer = lerpf(max_steer, minf(max_steer, usable), clampf(assist, 0.0, 1.0))
	var steer_angle := _steer_input * max_steer

	# ---------------- drive / brake requests ----------------
	var throttle := clampf(float(input.throttle), 0.0, 1.0)
	if uses_fuel:
		if engine_on and fuel > 0.0:
			fuel = maxf(0.0, fuel - (0.012 + throttle * 0.2) * Tune.g("fuel_use") * dt)
		if fuel <= 0.0 or not engine_on:
			throttle = 0.0
	var brake := clampf(float(input.brake), 0.0, 1.0)
	var handbrake := bool(input.handbrake)
	if brake > 0.1 and throttle < 0.05 and v_fwd < 1.0:
		_reversing = true
	if throttle > 0.05 or v_fwd > 2.0:
		_reversing = false
	var drive_total := 0.0
	var brake_total := 0.0
	if _reversing:
		drive_total = -brake * Tune.g("reverse_force") * (1.0 if v_fwd > -9.0 else 0.0)
		brake_total = throttle * Tune.g("brake_force")
	else:
		if throttle > 0.0 and v_fwd < -1.0:
			brake_total += throttle * Tune.g("brake_force")
			throttle = 0.0
		var engine_force := minf(Tune.g("max_drive_force") * power_k, Tune.g("power_kw") * power_k * 1000.0 / maxf(absf(v_fwd), 1.0))
		var shift_cut := 0.25 if _shift_timer > 0.0 else 1.0
		drive_total = throttle * engine_force * shift_cut
		brake_total += brake * Tune.g("brake_force")
	braking = brake > 0.1 and not _reversing
	throttle_applied = throttle

	# ---------------- gearbox (sound/HUD; force comes from the power model) ----------------
	_shift_timer = maxf(0.0, _shift_timer - dt)
	var wheel_rpm := absf(v_fwd) / WHEEL_RADIUS * 60.0 / TAU
	if _reversing:
		gear = -1
	else:
		if gear < 1:
			gear = 1
		var rpm_in_gear: float = wheel_rpm * GEARS[gear - 1] * FINAL_DRIVE
		if rpm_in_gear > 6900.0 and gear < GEARS.size():
			gear += 1
			_shift_timer = 0.16
		elif gear > 1 and wheel_rpm * GEARS[gear - 2] * FINAL_DRIVE < 4300.0:
			gear -= 1
	var ratio: float = 3.4 if gear == -1 else GEARS[gear - 1]
	var target_rpm := maxf(IDLE_RPM, wheel_rpm * ratio * FINAL_DRIVE)
	if grounded_count == 0:
		target_rpm = maxf(target_rpm, IDLE_RPM + throttle * 5800.0)
	target_rpm = minf(target_rpm, REDLINE)
	rpm = lerpf(rpm, target_rpm, 1.0 - exp(-dt * 14.0))

	# ---------------- suspension raycasts ----------------
	var rest := Tune.g("rest_length")
	var ray_len := rest + WHEEL_RADIUS
	var space := state.get_space_state()
	var grounded := 0
	for w in wheels:
		var attach: Vector3 = xf * Vector3(w.x, ATTACH_Y, w.z)
		var q := PhysicsRayQueryParameters3D.create(attach, attach - up * ray_len, LAYER_WORLD, [get_rid()])
		var hit := space.intersect_ray(q)
		w.prev_compression = w.compression
		if hit.is_empty():
			w.grounded = false
			w.compression = 0.0
			w.contact = attach - up * ray_len
		else:
			var d := attach.distance_to(hit.position)
			w.grounded = true
			w.compression = ray_len - d
			w.contact = hit.position
			w.normal = hit.normal
			grounded += 1
		w.hub_y = ATTACH_Y - (ray_len - w.compression) + WHEEL_RADIUS
	grounded_count = grounded

	var spring_k := Tune.g("spring_k")
	for w in wheels:
		if not w.grounded:
			w.fz = 0.0
			continue
		var cv: float = (w.compression - w.prev_compression) / dt
		var f: float = spring_k * w.compression + (Tune.g("damper_bump") if cv > 0.0 else Tune.g("damper_rebound")) * cv
		var over: float = w.compression - rest * 0.92
		if over > 0.0:
			f += over * spring_k * 12.0 # bump stop
		w.fz = maxf(0.0, f)
	var arb := Tune.g("anti_roll")
	for i in [0, 2]:
		var l: Dictionary = wheels[i]
		var r: Dictionary = wheels[i + 1]
		var a: float = arb * (l.compression - r.compression)
		if l.grounded:
			l.fz = maxf(0.0, l.fz + a)
		if r.grounded:
			r.fz = maxf(0.0, r.fz - a)

	# ---------------- tyres ----------------
	var peak_slip := deg_to_rad(Tune.g("peak_slip_deg"))
	var grip := Tune.g("grip")
	var slip_sum := 0.0
	for w in wheels:
		w.steer = steer_angle if w.front else 0.0
		if not w.grounded:
			w.slip = 0.0
			var tgt: float = v_fwd / WHEEL_RADIUS if w.front else throttle * 60.0 + v_fwd / WHEEL_RADIUS
			w.spin_rate = lerpf(w.spin_rate, tgt, 1.0 - exp(-dt * 2.0))
			w.spin += w.spin_rate * dt
			continue
		var n: Vector3 = w.normal
		var wf := fwd
		if w.steer != 0.0:
			wf = fwd.rotated(up, -w.steer)
		wf = (wf - n * wf.dot(n)).normalized()
		var ws := n.cross(wf).normalized()

		# suspension force along the body's up axis at the contact patch
		state.apply_force(up * w.fz, w.contact - origin)

		var p: Vector3 = w.contact + up * ROLL_CENTRE_LIFT
		var vp := v + av.cross(p - com)
		var vf := vp.dot(wf)
		var vs := vp.dot(ws)

		var axle_grip: float = grip * (1.0 if w.front else Tune.g("rear_grip"))
		var max_f: float = axle_grip * w.fz

		# longitudinal
		var drive_share: float = Tune.g("drive_front") if w.front else 1.0 - Tune.g("drive_front")
		var fx: float = drive_total * drive_share / 2.0
		var brake_share: float = (Tune.g("brake_front") if w.front else 1.0 - Tune.g("brake_front")) / 2.0
		var brake_f := brake_total * brake_share
		if brake_f > 0.0:
			fx += -clampf(vf * 2500.0, -brake_f, brake_f)
		if handbrake and not w.front:
			fx += -clampf(vf * 1200.0, -max_f * 0.85, max_f * 0.85)
		fx += -signf(vf) * minf(absf(vf) * 60.0, w.fz * 0.013) # rolling resistance
		var fx_req := fx
		fx = clampf(fx, -max_f, max_f)

		# lateral: slip angle with a peak and a falloff
		var slip_angle := atan2(vs, maxf(absf(vf), 4.0))
		var x := absf(slip_angle) / peak_slip
		var curve := sin(x * PI / 2.0) if x < 1.0 else 1.0 - Tune.g("slide_falloff") * clampf((x - 1.0) / 2.5, 0.0, 1.0)
		var lat_mu := axle_grip
		if handbrake and not w.front:
			lat_mu *= Tune.g("handbrake_grip")
		var fy: float = -signf(vs) * lat_mu * w.fz * curve

		# traction control: driving force can't take the grip the tyre needs to corner
		var tc := Tune.g("traction_control")
		if tc > 0.0 and fx * signf(vf if vf != 0.0 else 1.0) > 0.0 and drive_total != 0.0:
			var room := sqrt(maxf(0.0, max_f * max_f - fy * fy))
			var cap := maxf(room * 0.92, max_f * 0.2)
			fx = lerpf(fx, clampf(fx, -cap, cap), clampf(tc, 0.0, 1.0))
		# friction circle
		var fy_max := sqrt(maxf(0.0, max_f * max_f - fx * fx))
		fy = clampf(fy, -fy_max, fy_max)

		var long_sat := 0.0
		if absf(fx_req) > max_f:
			long_sat = minf(1.5, absf(fx_req) / maxf(max_f, 1.0) - 1.0 + 0.6)
		var lat_slip := 0.0
		if x > 1.0:
			lat_slip = minf(2.0, (x - 1.0) * 0.8 + 0.3) * clampf(absf(vs) / 3.0, 0.0, 1.0)
		w.slip = maxf(lat_slip, long_sat)
		slip_sum += w.slip

		state.apply_force(wf * fx + ws * fy, p - origin)

		var spin_t := vf / WHEEL_RADIUS
		if handbrake and not w.front:
			spin_t = 0.0
		if not w.front and long_sat > 0.0 and drive_total > 0.0:
			spin_t += 25.0 * long_sat
		w.spin_rate = spin_t
		w.spin += w.spin_rate * dt
	total_slip = slip_sum

	# ---------------- aero + extra gravity ----------------
	if speed_abs > 0.1:
		var drag := 0.5 * 1.2 * Tune.g("drag_cda") * speed_abs
		state.apply_central_force(-v * drag)
	if grounded > 0:
		state.apply_central_force(-up * Tune.g("downforce") * speed_abs * speed_abs)
	var eg := Tune.g("extra_gravity")
	if eg > 0.0:
		state.apply_central_force(Vector3.DOWN * m * 9.81 * eg)

	# ---------------- air control (light, arcade) ----------------
	if grounded == 0:
		air_time += dt
		state.apply_torque(-up * _steer_input * m * 1.2)
		var pitch_err := fwd.y   # + = nose up
		var roll_err := right.y  # + = right side up
		var kk := m * 2.2
		state.apply_torque(-right * pitch_err * kk + fwd * roll_err * kk)
	else:
		air_time = 0.0

	_prev_vel = v

# ------------------------------------------------------------------ visuals
func _build_visuals() -> void:
	var root := Node3D.new()
	root.name = "Visual"
	add_child(root)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = paint
	body_mat.metallic = 0.35
	body_mat.roughness = 0.35
	body_mat.clearcoat_enabled = true
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.11, 0.13, 0.15)
	dark.roughness = 0.7
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.1, 0.15, 0.2)
	glass.roughness = 0.08
	glass.metallic = 0.3

	_box(root, Vector3(1.8, 0.44, 4.3), Vector3(0, 0.12, 0), body_mat)           # lower body
	_box(root, Vector3(1.78, 0.12, 1.2), Vector3(0, 0.36, -1.45), body_mat, Vector3(-0.12, 0, 0)) # bonnet slope
	if open_top:
		# roll cage and seats instead of a cabin
		var cage := StandardMaterial3D.new()
		cage.albedo_color = Color(0.15, 0.16, 0.17)
		cage.metallic = 0.6
		for sx in [-0.7, 0.7]:
			_box(root, Vector3(0.07, 0.75, 0.07), Vector3(sx, 0.7, 0.55), cage)
			_box(root, Vector3(0.07, 0.07, 1.4), Vector3(sx, 1.05, -0.1), cage, Vector3(-0.25, 0, 0))
		_box(root, Vector3(1.47, 0.07, 0.07), Vector3(0, 1.06, 0.55), cage)
		_box(root, Vector3(1.4, 0.3, 0.5), Vector3(0, 0.48, 0.45), dark)
	else:
		_box(root, Vector3(1.56, 0.44, 2.0), Vector3(0, 0.56, 0.15), glass)          # glasshouse
		_box(root, Vector3(1.5, 0.06, 1.3), Vector3(0, 0.8, 0.2), body_mat)          # roof
	_box(root, Vector3(1.3, 0.16, 3.6), Vector3(0, -0.14, 0), dark)              # underbody
	_box(root, Vector3(1.7, 0.14, 0.2), Vector3(0, -0.06, -HZ), dark)            # bumpers
	_box(root, Vector3(1.7, 0.14, 0.2), Vector3(0, -0.06, HZ), dark)
	var head := StandardMaterial3D.new()
	head.albedo_color = Color.WHITE
	head.emission_enabled = true
	head.emission = Color(1, 0.96, 0.85)
	head.emission_energy_multiplier = 1.5
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.35, 0, 0)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1, 0.1, 0.1)
	_tail_mat.emission_energy_multiplier = 0.6
	for sx in [-0.62, 0.62]:
		_box(root, Vector3(0.42, 0.09, 0.05), Vector3(sx, 0.2, -HZ - 0.02), head)
		_box(root, Vector3(0.44, 0.1, 0.05), Vector3(sx, 0.24, HZ + 0.02), _tail_mat)

	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.08, 0.09, 0.1)
	tyre_mat.roughness = 0.9
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.78, 0.8, 0.83)
	rim_mat.metallic = 0.8
	rim_mat.roughness = 0.3
	for w in wheels:
		var steer_node := Node3D.new()
		steer_node.position = Vector3(signf(w.x) * 0.88, 0, w.z)
		root.add_child(steer_node)
		var spin_node := Node3D.new()
		steer_node.add_child(spin_node)
		var tyre := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = WHEEL_RADIUS
		tm.bottom_radius = WHEEL_RADIUS
		tm.height = 0.26
		tm.radial_segments = 24
		tm.material = tyre_mat
		tyre.mesh = tm
		tyre.rotation.z = PI / 2.0
		spin_node.add_child(tyre)
		var rim := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = WHEEL_RADIUS * 0.66
		rm.bottom_radius = WHEEL_RADIUS * 0.66
		rm.height = 0.27
		rm.radial_segments = 6
		rm.material = rim_mat
		rim.mesh = rm
		rim.rotation.z = PI / 2.0
		spin_node.add_child(rim)
		_wheel_nodes.append({"steer": steer_node, "spin": spin_node, "w": w})

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _process(_delta: float) -> void:
	for n in _wheel_nodes:
		n.steer.position.y = n.w.hub_y
		n.steer.rotation.y = -n.w.steer
		# forward is -Z: rolling forward turns the wheel top toward -Z = negative rotation about +X
		n.spin.rotation.x = -n.w.spin
	if _tail_mat:
		_tail_mat.emission_energy_multiplier = 3.0 if braking else 0.6
