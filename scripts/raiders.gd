class_name Raiders
extends Builder
## Step 4: the Rig at risk.
## The raiders' camp sits at the far east of Larkfield: a fenced yard with a fire,
## tents, supply crates, three guards and their truck.
##
## While the Rig is left alone (nobody in it or within 40 m), every game hour there's
## a chance they come for it: 25% parked in the open, 5% under the town carport, never
## in the safe house yard (Tune "raid_chance" scales it). When they come you see them:
## their truck drives out of the camp to the Rig, two raiders get out, one breaks into
## the Rig and drives it back to the camp. Kill them first, or get in and drive off.
## A stolen Rig waits in the camp, its storage untouched: raid the camp to take it
## back, take their truck instead, or rebuild the junk wreck on the road.

signal raid_started
signal rig_stolen
signal raid_over(reason: String)

const CAMP := Vector3(175, 0, -190)
const PARK := CAMP + Vector3(5, 0, -3)          # where a stolen Rig ends up
const TRUCK_SPOT := CAMP + Vector3(-5, 0, 6)
const GATE := CAMP + Vector3(-16, 0, 0)
const WATCH_RANGE := 40.0                       # someone this close is watching the Rig
const YARD_RANGE := 14.0                        # safe house yard
const CHANCE_OPEN := 0.25
const CHANCE_HIDDEN := 0.05

## Tests switch raids off.
static var enabled := true

var main: Node                                  # the game scene (players, the Rig)
var truck: RaycastVehicle
var guards: Array = []
var phase := ""                                 # "", "drive_in", "steal", "escape", "go_home"
var thieves: Array = []
var rng := RandomNumberGenerator.new()
var _break_in := 0.0
var _hours := 0.0
var _last_hour := -1.0
var _phase_t := 0.0
var _engine_t := 0.0

func _ready() -> void:
	rng.randomize()
	_build_camp()
	spawn_truck()
	fill_guards()
	Clock.dawn.connect(_on_dawn)

func _build_camp() -> void:
	var c := CAMP
	var fence := Color(0.45, 0.38, 0.3)
	# 32 x 26 m yard, gate on the west side facing the town
	_wall(Vector3(32, 2.4, 0.4), c + Vector3(0, 1.2, -13), fence)
	_wall(Vector3(32, 2.4, 0.4), c + Vector3(0, 1.2, 13), fence)
	_wall(Vector3(0.4, 2.4, 26), c + Vector3(16, 1.2, 0), fence)
	_wall(Vector3(0.4, 2.4, 9), c + Vector3(-16, 1.2, -8.5), fence)
	_wall(Vector3(0.4, 2.4, 9), c + Vector3(-16, 1.2, 8.5), fence)
	# tents and the fire
	block(c + Vector3(8, 0, 8), Vector3(4, 2.2, 3), Color(0.5, 0.44, 0.3))
	block(c + Vector3(10, 0, -8), Vector3(4, 2.2, 3), Color(0.38, 0.42, 0.3))
	var fire := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(1.2, 0.3, 1.2)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1, 0.5, 0.15)
	fmat.emission_enabled = true
	fmat.emission = Color(1, 0.45, 0.1)
	fmat.emission_energy_multiplier = 2.5
	fm.material = fmat
	fire.mesh = fm
	fire.position = c + Vector3(-2, 0.15, -4)
	add_child(fire)
	var light := OmniLight3D.new()
	light.light_color = Color(1, 0.6, 0.3)
	light.light_energy = 2.0
	light.omni_range = 14.0
	light.position = c + Vector3(-2, 1.5, -4)
	add_child(light)
	# supply crates (well stocked: they take from everyone)
	for p in [Vector3(12, 0, 2), Vector3(13, 0, -2), Vector3(-8, 0, -11)]:
		_wall(Vector3(1.2, 1.0, 1.0), c + p + Vector3(0, 0.5, 0), Color(0.55, 0.42, 0.25))
		_loot(c + p + Vector3(-1.0, 0.9, 0), "crate")

func spawn_truck() -> void:
	truck = RaycastVehicle.new()
	truck.configure("raider")
	truck.name = "RaiderTruck"
	truck.uid = "raider_%d" % Time.get_ticks_usec()
	truck.add_to_group("vehicles")
	truck.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), TRUCK_SPOT + Vector3(0, 1.0, 0))
	truck.fuel = 40.0
	truck.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	main_parent().add_child(truck)

func main_parent() -> Node:
	return get_parent() if get_parent() else self

## Keep three guards at the camp.
func fill_guards() -> void:
	guards = guards.filter(func(g): return is_instance_valid(g) and g.is_alive())
	var posts := [Vector3(-12, 0, -3), Vector3(4, 0, 4), Vector3(-10, 0, 6)]
	while guards.size() < 3:
		var g := spawn("raider", CAMP + posts[guards.size()])
		g.home = g.global_position
		g.job_target = g.global_position
		guards.append(g)

func _on_dawn() -> void:
	fill_guards()
	if not is_instance_valid(truck) or truck.owned:
		spawn_truck()

# ---------------------------------------------------------------- the Rig
func _rig() -> RaycastVehicle:
	return main.car if main and is_instance_valid(main.car) else null

## How likely a raid is per game hour where the Rig is parked right now (0 if watched).
func risk_here() -> float:
	var rig := _rig()
	if rig == null or rig.stolen or rig.ai:
		return 0.0
	for p in main.player_positions():
		if p.distance_to(rig.global_position) < WATCH_RANGE:
			return 0.0
	if main.someone_in(rig):
		return 0.0
	var sh: SafeHouse = main.city.safe_house
	if sh and Vector2(rig.global_position.x - sh.center.x, rig.global_position.z - sh.center.z).length() < YARD_RANGE:
		return 0.0
	if Town.under_carport(rig.global_position):
		return CHANCE_HIDDEN * Tune.g("raid_chance")
	if rig.global_position.distance_to(CAMP) < 30.0:
		return 0.0
	return CHANCE_OPEN * Tune.g("raid_chance")

func _physics_process(dt: float) -> void:
	if main == null:
		return
	_phase_t += dt
	# roll once for every game hour the Rig sits alone
	if phase == "" and enabled and is_instance_valid(truck) and not truck.owned:
		if _last_hour < 0.0:
			_last_hour = Clock.hour + Clock.day * 24.0
		var now := Clock.hour + Clock.day * 24.0
		var p := risk_here()
		if p > 0.0:
			_hours += now - _last_hour
			while _hours >= 1.0:
				_hours -= 1.0
				if rng.randf() < p:
					start_raid()
					break
		else:
			_hours = 0.0
		_last_hour = now
	_run(dt)
	# guards wander their posts
	for g in guards:
		if is_instance_valid(g) and g.is_alive() and g.state == Infected.State.WANDER and rng.randf() < dt * 0.08:
			g.job_target = CAMP + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-10, 10))

func start_raid() -> void:
	if phase != "" or not is_instance_valid(truck) or truck.owned:
		return
	phase = "drive_in"
	_phase_t = 0.0
	truck.ai = true
	truck.engine_on = true
	thieves.clear()
	raid_started.emit()

func _run(dt: float) -> void:
	var rig := _rig()
	if phase == "":
		return
	if not is_instance_valid(truck) or truck.owned:
		_end("truck")
		return
	_engine_noise(dt)
	match phase:
		"drive_in":
			if rig == null or main.someone_in(rig) or rig.stolen:
				_go_home()
				return
			var at := _drive(truck, rig.global_position, 10.0, dt)
			if not at and _phase_t > 40.0 and not _seen(truck):
				_teleport(truck, rig.global_position + (truck.global_position - rig.global_position).normalized() * 10.0)
				at = true
			if at:
				phase = "steal"
				_phase_t = 0.0
				_break_in = 0.0
				var side := truck.global_transform.basis.x
				for i in 2:
					var r := spawn("raider", truck.global_position + side * (-2.2 - i * 0.8) + Vector3(0, -0.8, 0))
					thieves.append(r)
		"steal":
			thieves = thieves.filter(func(t): return is_instance_valid(t) and t.is_alive())
			if thieves.is_empty():
				_end("beaten")
				truck.ai = false
				return
			if rig == null or main.someone_in(rig) or rig.stolen:
				_send_thieves_home()
				_go_home()
				return
			var door: Vector3 = rig.global_transform * Vector3(-1.35, 0, -0.3)
			var lead: Infected = thieves[0]
			lead.job_target = door
			lead.job_speed = 3.2
			for i in range(1, thieves.size()):
				thieves[i].job_target = door + (truck.global_position - door).normalized() * 3.0
				thieves[i].job_speed = 3.0
			var close := Vector2(lead.global_position.x - door.x, lead.global_position.z - door.z).length() < 1.4
			if close and lead.state == Infected.State.WANDER:
				_break_in += dt
				if _break_in >= 2.5:
					lead.queue_free()            # in the driver's seat
					thieves.remove_at(0)
					rig.ai = true
					rig.engine_on = true
					phase = "escape"
					_phase_t = 0.0
			elif _phase_t > 60.0 and not _seen(lead):
				lead.global_position = door + Vector3(0, 0.1, 0)
		"escape":
			if rig == null:
				_end("gone")
				return
			if main.someone_in(rig):
				rig.ai = false
				_go_home()
				return
			var parked := _drive(rig, PARK, 3.0, dt)
			# the truck waits outside until the Rig is through the gate
			if in_camp(rig.global_position):
				_drive(truck, TRUCK_SPOT, 4.0, dt)
			else:
				truck.ai_drive_to(GATE + Vector3(-16, 0, 8), 4.0, 12.0, dt)
			for t in thieves:
				if is_instance_valid(t) and t.is_alive():
					t.job_target = CAMP
					t.job_speed = 3.5
			if not parked and _phase_t > 50.0 and not _seen(rig):
				_teleport(rig, PARK)
				parked = true
			if parked:
				rig.ai = false
				rig.stolen = true
				rig.engine_on = false
				rig.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
				for t in thieves:
					if is_instance_valid(t) and t.is_alive():
						guards.append(t)
				thieves.clear()
				_go_home()
				rig_stolen.emit()
		"go_home":
			var home := _drive(truck, TRUCK_SPOT, 4.0, dt)
			if not home and _phase_t > 50.0 and not _seen(truck):
				_teleport(truck, TRUCK_SPOT)
				home = true
			if home:
				truck.ai = false
				truck.engine_on = false
				truck.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
				_end("home")

## Drive somewhere, going through the camp gate when the trip crosses the fence.
func _drive(v: RaycastVehicle, target: Vector3, stop: float, dt: float) -> bool:
	var pt := _next_point(v.global_position, target)
	if pt == target:
		return v.ai_drive_to(target, stop, 16.0, dt)
	var far := v.global_position.distance_to(pt) > 22.0
	v.ai_drive_to(pt, 0.3, 14.0 if far else 5.5, dt)
	return false

static func in_camp(p: Vector3) -> bool:
	return absf(p.x - CAMP.x) < 16.0 and absf(p.z - CAMP.z) < 13.0

static func _next_point(at: Vector3, target: Vector3) -> Vector3:
	var a_in := in_camp(at)
	if a_in == in_camp(target):
		return target
	if a_in:
		return GATE + Vector3(3, 0, 0) if at.x > GATE.x + 2.5 else GATE + Vector3(-12, 0, 0)
	# coming in: line up with the middle of the gate, drive straight through, then on
	if at.x < GATE.x - 11.0 or absf(at.z - GATE.z) > 6.0 and at.x < GATE.x - 1.0:
		return GATE + Vector3(-14, 0, 0)
	if at.x < GATE.x + 3.0:
		return GATE + Vector3(6, 0, 0)
	return target

func _go_home() -> void:
	if phase == "go_home":
		return
	phase = "go_home"
	_phase_t = 0.0

func _send_thieves_home() -> void:
	for t in thieves:
		if is_instance_valid(t) and t.is_alive():
			t.job_target = CAMP
			guards.append(t)
	thieves.clear()

func _end(reason: String) -> void:
	phase = ""
	_phase_t = 0.0
	_hours = 0.0
	raid_over.emit(reason)

func _engine_noise(dt: float) -> void:
	_engine_t -= dt
	if _engine_t > 0.0:
		return
	_engine_t = 0.3
	for v in [truck, _rig()]:
		if v and v.ai and v.fuel > 0.0:
			NoiseBus.emit(v.global_position, NoiseBus.engine_radius(v.rpm, v.throttle_applied), "engine")

## Is any player close enough to see this happen (no teleport cheats then)?
func _seen(n: Node3D) -> bool:
	for p in main.player_positions():
		if p.distance_to(n.global_position) < 90.0:
			return true
	return false

func _teleport(v: RaycastVehicle, at: Vector3) -> void:
	var yaw := atan2(-(-v.global_transform.basis.z).x, -(-v.global_transform.basis.z).z)
	PhysicsServer3D.body_set_state(v.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(Vector3.UP, yaw), at + Vector3(0, 1.0, 0)))
	v.linear_velocity = Vector3.ZERO
	v.angular_velocity = Vector3.ZERO
