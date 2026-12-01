class_name PlayerFP
extends CharacterBody3D
## First-person survivor. Walk, sprint, crouch, jump; swing a pipe, shove, throw
## bottles, stomp downed infected. Every action makes noise at a known radius (see
## NoiseBus.RADIUS). Origin is at the feet; the camera looks along -Z.
##
## Combat feel (step 2.1): the swing starts the instant you click, a click during a
## swing is queued, swings alternate right-to-left / left-to-right, the camera leans
## into each swing, and a hit freezes time for a split second, shakes the view,
## sprays, makes a sound and shows a hit marker. Tunables live in Tune ("Combat: ...").

signal died
signal damaged(amount: float)
signal hit_landed(kind: String)   # "hit", "limb", "kill"
signal used_item(id: String)
signal got_sick

const START_POCKETS := [["bottle", 3], ["water", 1]]
const START_BACKPACK := [["bottle", 2], ["food", 1], ["bandage", 1]]
const SICK_TIME := 150.0
const STARVE_DAMAGE := 0.5        # health per second while hunger or water is empty
const REGEN := 0.25               # health per second when fed, watered and well

const STAND_H := 1.8
const CROUCH_H := 1.15
const EYE_STAND := 1.62
const EYE_CROUCH := 1.02
const RADIUS := 0.35
const SPEED_WALK := 3.4
const SPEED_SPRINT := 6.2
const SPEED_CROUCH := 1.7
const ACCEL_GROUND := 40.0
const ACCEL_AIR := 8.0
const GRAVITY := 9.81 * 1.6
const JUMP_VELOCITY := 5.0
const STRIDE := 1.35
const SWING_REACH := 2.3
const SHOVE_COOLDOWN := 0.7
const SHOVE_REACH := 1.9
const STOMP_REACH := 2.3
const BUFFER_WINDOW := 0.3      # a click this early is remembered for the next swing

# swing timeline (seconds at swing_speed 1.0)
const T_WINDUP := 0.04
const T_STRIKE := 0.06
const T_FOLLOW := 0.12
const T_RECOVER := 0.22
const HIT_AT := 0.09            # when the pipe connects, from the click

var health := 100.0
var alive := true
var crouching := false
var sprinting := false
## Throwable bottles you're carrying (pockets + backpack).
var bottles: int:
	get: return pockets.count("bottle") + backpack.count("bottle")
var pockets := Inventory.new(4, "Pockets")
var backpack := Inventory.new(12, "Backpack")
var hunger := 100.0
var water := 100.0
var sick := 0.0                   # seconds of sickness left
## What you're using right now: {id, t, total, inv, slot, target}; empty = nothing.
var using := {}
var rng := RandomNumberGenerator.new()
var torch_on := false
## Player 2's controller (-1 = player 1: Controls decides).
var pad_device := -1
var torch: SpotLight3D
const BOIL_TIME := 5.0
var active := true
var grabbed_timer := 0.0
var noise_level := 0.0
var swings := 0                 # total swings started (tests)

var head: Node3D
var cam: Camera3D
var _shape: CapsuleShape3D
var _col: CollisionShape3D
var _pitch := 0.0
var _stride_acc := 0.0
var _fall_speed := 0.0
var spawn_xf: Transform3D

# combat state
var _swing_t := -1.0            # time since the current swing started; <0 = idle
var _swing_side := 1.0          # +1 right-to-left, -1 left-to-right
var _swing_hit_done := true
var _since_swing := 99.0
var _buffered := -1.0           # time left on a queued click
var _shove_cd := 0.0
var _shove_anim := 0.0
var _stomp_anim := 0.0
var _pipe: Node3D
var _kick := Vector3.ZERO       # camera pitch/yaw/roll kick (radians), springs back
var _shake := 0.0

func _ready() -> void:
	collision_layer = Layers.PLAYER
	collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS | Layers.INFECTED
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50)
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = STAND_H
	_col = CollisionShape3D.new()
	_col.shape = _shape
	_col.position.y = STAND_H / 2.0
	add_child(_col)
	head = Node3D.new()
	head.position.y = EYE_STAND
	add_child(head)
	cam = Camera3D.new()
	cam.fov = 75.0
	cam.near = 0.05
	cam.far = 1500.0
	head.add_child(cam)
	_build_pipe()
	torch = SpotLight3D.new()
	torch.light_color = Color(1.0, 0.95, 0.82)
	torch.light_energy = 1.6
	torch.spot_attenuation = 1.4
	torch.spot_range = 28.0
	torch.spot_angle = 26.0
	torch.shadow_enabled = true
	torch.position = Vector3(0.2, -0.15, 0)
	torch.visible = false
	cam.add_child(torch)
	spawn_xf = global_transform
	for e in START_POCKETS:
		pockets.add(e[0], e[1])
	for e in START_BACKPACK:
		backpack.add(e[0], e[1])

func look_dir() -> Vector3:
	return -cam.global_transform.basis.z

func eye_pos() -> Vector3:
	return cam.global_position

# ---------------------------------------------------------------- per-tick control
func control(dt: float, inp: Dictionary) -> void:
	if not alive:
		velocity = Vector3.ZERO
		return
	rotate_y(inp.look.x)
	_pitch = clampf(_pitch + inp.look.y, deg_to_rad(-85), deg_to_rad(85))
	head.rotation.x = _pitch
	if inp.crouch_pressed:
		set_crouch(not crouching)
	sprinting = inp.sprint and inp.move.y > 0.3 and not crouching
	if sprinting and crouching:
		set_crouch(false)

	var speed := SPEED_CROUCH if crouching else (SPEED_SPRINT if sprinting else SPEED_WALK)
	if grabbed_timer > 0.0:
		speed *= 0.45
		grabbed_timer -= dt
	if sick > 0.0:
		speed *= 0.85
	if not using.is_empty():
		speed *= 0.5
		sprinting = false
	var wish := Basis(Vector3.UP, rotation.y) * Vector3(inp.move.x, 0, -inp.move.y) * speed
	var on_floor := is_on_floor()
	var accel := ACCEL_GROUND if on_floor else ACCEL_AIR
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(wish.x, wish.z), accel * dt)
	velocity.x = hv.x
	velocity.z = hv.y
	if on_floor:
		if inp.jump and not crouching:
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= GRAVITY * dt
		_fall_speed = maxf(_fall_speed, -velocity.y)
	var was_air := not on_floor
	move_and_slide()

	if is_on_floor():
		if was_air and _fall_speed > 6.0:
			make_noise("land")
		_fall_speed = 0.0
		_stride_acc += Vector2(velocity.x, velocity.z).length() * dt
		if _stride_acc >= STRIDE:
			_stride_acc = 0.0
			make_noise("step_crouch" if crouching else ("step_sprint" if sprinting else "step_walk"))

	var eye := EYE_CROUCH if crouching else EYE_STAND
	head.position.y = lerpf(head.position.y, eye, 1.0 - exp(-dt * 14.0))

	_tick_survival(dt)
	_tick_use(dt)
	if using.is_empty():
		_tick_combat(dt, inp)
	noise_level = maxf(0.0, noise_level - dt * 12.0)

func _tick_combat(dt: float, inp: Dictionary) -> void:
	_shove_cd = maxf(0.0, _shove_cd - dt)
	_since_swing += dt
	if inp.attack:
		_buffered = BUFFER_WINDOW
	_buffered -= dt
	if _buffered > 0.0 and _since_swing >= Tune.g("swing_interval"):
		_buffered = -1.0
		var downed := downed_target()
		if downed:
			stomp(downed)
		else:
			_start_swing()
	if _swing_t >= 0.0:
		_swing_t += dt * Tune.g("swing_speed")
		if not _swing_hit_done and _swing_t >= HIT_AT:
			_swing_hit_done = true
			swing_hit()
		if _swing_t > T_WINDUP + T_STRIKE + T_FOLLOW + T_RECOVER:
			_swing_t = -1.0
	if inp.shove and _shove_cd <= 0.0:
		_shove_cd = SHOVE_COOLDOWN
		shove()
	if inp.throw:
		throw_bottle()

func _start_swing() -> void:
	swings += 1
	_since_swing = 0.0
	_swing_t = 0.0
	_swing_hit_done = false
	_swing_side = -_swing_side
	_kick.z += deg_to_rad(2.5) * _swing_side    # lean into the swing
	Sfx.play("whoosh", eye_pos() + look_dir(), -6.0, 1.0 + randf() * 0.1)

# ---------------------------------------------------------------- survival
## Hunger empties over 1.5 days, water over 0.75 days (twice as fast). Sick: water
## drains twice as fast again, you're slower and health doesn't come back.
func _tick_survival(dt: float) -> void:
	var day := maxf(Tune.g("day_minutes") * 60.0, 1.0)
	var k := Tune.g("drain") * dt
	hunger = maxf(0.0, hunger - 100.0 / (1.5 * day) * k)
	water = maxf(0.0, water - 100.0 / (0.75 * day) * k * (2.0 if sick > 0.0 else 1.0))
	sick = maxf(0.0, sick - dt)
	if hunger <= 0.0 or water <= 0.0:
		_lose_health(STARVE_DAMAGE * dt)
	elif hunger > 50.0 and water > 50.0 and sick <= 0.0 and health < 100.0:
		health = minf(100.0, health + REGEN * dt)

func _lose_health(amount: float) -> void:
	if not alive:
		return
	health -= amount
	if health <= 0.0:
		health = 0.0
		alive = false
		died.emit()

## Start using the item in inv[slot]. `target` is the Rig for a fuel can.
func start_use(inv: Inventory, slot: int, target: Node = null) -> bool:
	if not alive or not using.is_empty():
		return false
	var s = inv.get_slot(slot)
	if s == null:
		return false
	var total: float = Items.info(s.id).use
	if total <= 0.0:
		return false
	if s.id == "fuel" and target == null:
		return false
	using = {"id": s.id, "t": 0.0, "total": total, "inv": inv, "slot": slot, "target": target}
	return true

## Quick use from pockets first, then the backpack (D-pad / 1 2 3).
func quick_use(id: String) -> bool:
	for inv in [pockets, backpack]:
		for i in inv.size():
			var s = inv.get_slot(i)
			if s != null and s.id == id:
				return start_use(inv, i)
	return false

## Boil one dirty water at the stove (takes 5 s, the stove makes some noise).
func start_boil() -> bool:
	if not alive or not using.is_empty():
		return false
	for inv in [pockets, backpack]:
		for i in inv.size():
			var s = inv.get_slot(i)
			if s != null and s.id == "dirty_water":
				using = {"id": "dirty_water", "t": 0.0, "total": BOIL_TIME, "inv": inv, "slot": i, "target": null, "action": "boil", "noise_t": 0.0}
				return true
	return false

func dirty_water_count() -> int:
	return pockets.count("dirty_water") + backpack.count("dirty_water")

func set_torch(on: bool) -> void:
	torch_on = on
	if torch:
		torch.visible = on

func cancel_use() -> void:
	using = {}

func use_progress() -> float:
	return 0.0 if using.is_empty() else using.t / using.total

func _tick_use(dt: float) -> void:
	if using.is_empty():
		return
	using.t += dt
	if using.get("action", "") == "boil":
		using.noise_t -= dt
		if using.noise_t <= 0.0:
			using.noise_t = 1.0
			make_noise("stove")
	if using.t < using.total:
		return
	var u := using
	using = {}
	if u.get("action", "") == "boil":
		var binv: Inventory = u.inv
		var bs = binv.get_slot(u.slot)
		if bs != null and bs.id == "dirty_water":
			binv.take_one(u.slot)
		elif binv.remove("dirty_water", 1) == 0:
			return
		if binv.add("water", 1) > 0:
			(backpack if binv == pockets else pockets).add("water", 1)
		used_item.emit("boil")
		return
	var inv: Inventory = u.inv
	var s = inv.get_slot(u.slot)
	if s == null or s.id != u.id:
		if inv.remove(u.id, 1) == 0:
			return   # it was moved away mid-use
	else:
		inv.take_one(u.slot)
	apply_item(u.id, u.target)

## The effect of an item (separate so tests can call it directly).
func apply_item(id: String, target: Node = null) -> void:
	match id:
		"food":
			hunger = minf(100.0, hunger + Items.HUNGER_FOOD)
		"water":
			water = minf(100.0, water + Items.WATER_DRINK)
		"dirty_water":
			water = minf(100.0, water + Items.WATER_DRINK)
			if rng.randf() < Items.SICK_CHANCE:
				sick = SICK_TIME
				got_sick.emit()
		"bandage":
			health = minf(100.0, health + Items.HEAL_BANDAGE)
		"fuel":
			if target and "fuel" in target:
				target.fuel = minf(target.TANK, target.fuel + Items.FUEL_CAN_L)
	used_item.emit(id)

func set_crouch(on: bool) -> void:
	if on == crouching:
		return
	if not on:
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, CROUCH_H, 0), global_position + Vector3(0, STAND_H + 0.05, 0), Layers.WORLD | Layers.VEHICLES, [get_rid()])
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return
	crouching = on
	_shape.height = CROUCH_H if on else STAND_H
	_col.position.y = _shape.height / 2.0

func make_noise(kind: String) -> void:
	var r: float = NoiseBus.RADIUS[kind]
	NoiseBus.emit(global_position, r, kind)
	noise_level = maxf(noise_level, r)

# ---------------------------------------------------------------- combat
## What the pipe connects with: the centre ray first (what you aim at is what you
## hit), then a small fan of rays so a swing between the legs still catches a leg.
const FAN := [Vector2(0, 0), Vector2(0.14, 0), Vector2(-0.14, 0), Vector2(0, 0.12), Vector2(0, -0.12)]

func melee_target() -> Dictionary:
	var space := get_world_3d().direct_space_state
	var from := eye_pos()
	var dir := look_dir()
	var right := cam.global_transform.basis.x
	var up := cam.global_transform.basis.y
	var best := {}
	var best_d := INF
	for i in FAN.size():
		var off: Vector2 = FAN[i]
		var aim := (dir * 1.5 + right * off.x + up * off.y).normalized()
		var q := PhysicsRayQueryParameters3D.create(from, from + aim * SWING_REACH, Layers.WORLD | Layers.HITBOX | Layers.PROPS, [get_rid()])
		q.collide_with_areas = true
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		if not (hit.collider is Area3D):
			if i == 0 and hit.collider is RigidBody3D:
				hit.collider.apply_impulse(dir * 120.0, hit.position - hit.collider.global_position)
			continue
		var r := _resolve_hit(hit.collider, hit.shape, hit.position)
		if r.is_empty():
			continue
		if i == 0:
			return r
		var d := from.distance_to(hit.position)
		if d < best_d:
			best_d = d
			best = r
	return best

func _resolve_hit(collider: Object, shape_idx: int, point: Vector3) -> Dictionary:
	if collider is Area3D and collider.has_meta("infected"):
		var inf: Node = collider.get_meta("infected")
		var parts: Array = collider.get_meta("parts")
		if shape_idx >= 0 and shape_idx < parts.size():
			return {"infected": inf, "part": parts[shape_idx], "shape": shape_idx, "point": point}
	return {}

func swing_hit() -> Dictionary:
	var t := melee_target()
	if t.is_empty():
		make_noise("swing")
		return {}
	var dir := look_dir()
	var flat := Vector3(dir.x, 0, dir.z).normalized()
	# the swing pushes sideways as well as forward, so bodies fly the way you swung
	var side := cam.global_transform.basis.x * -_swing_side * 0.6
	var push := (flat + Vector3(side.x, 0, side.z)).normalized()
	var inf: Infected = t.infected
	var killed := inf.take_hit(t.part, push, t.get("shape", -1))
	make_noise("hit")
	_impact_fx(t.point, push, t.part, killed)
	return t

func _impact_fx(point: Vector3, dir: Vector3, part: String, killed: bool) -> void:
	var head_hit := part == "head"
	Sfx.play("crack" if head_hit or killed else "thud", point, 0.0 if killed else -3.0)
	if not killed:
		Sfx.play("grunt", point + Vector3.UP * 0.3, -8.0)
	_spray(point, dir, 26 if killed else 14)
	var ms := Tune.g("kill_stop_ms") if killed else Tune.g("hit_stop_ms")
	hit_stop(ms / 1000.0)
	_shake = minf(1.0, _shake + (0.9 if killed else 0.55) * Tune.g("hit_shake"))
	_kick.x -= deg_to_rad(2.2 if killed else 1.4)
	_rumble(0.6, 1.0 if killed else 0.7, 0.16 if killed else 0.1)
	hit_landed.emit("kill" if killed else ("limb" if part == "arms" or part == "legs" else "hit"))

## Freeze the world for a moment so a hit lands with weight.
func hit_stop(seconds: float) -> void:
	if seconds <= 0.0:
		return
	Engine.time_scale = 0.05
	var timer := get_tree().create_timer(seconds, true, false, true)
	timer.timeout.connect(func(): Engine.time_scale = 1.0)

func _spray(point: Vector3, dir: Vector3, amount: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = amount
	p.lifetime = 0.6
	p.direction = (dir + Vector3.UP * 0.6).normalized()
	p.spread = 38.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var sm := SphereMesh.new()
	sm.radius = 0.025
	sm.height = 0.05
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.28, 0.03, 0.03)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = m
	p.mesh = sm
	get_parent().add_child(p)
	p.global_position = point
	p.emitting = true
	get_tree().create_timer(1.2, true, false, true).timeout.connect(p.queue_free)

## A downed infected close in front of you, if any (swinging at it stomps instead).
func downed_target() -> Infected:
	var fwd := look_dir()
	fwd.y = 0
	fwd = fwd.normalized()
	for inf in get_tree().get_nodes_in_group("infected"):
		if not inf.is_alive() or not inf.is_down():
			continue
		var to: Vector3 = inf.global_position - global_position
		to.y = 0
		if to.length() < STOMP_REACH and fwd.dot(to.normalized()) > 0.3:
			return inf
	return null

func stomp(inf: Infected) -> void:
	_since_swing = 0.0
	_stomp_anim = 1.0
	_kick.x -= deg_to_rad(7.0)
	var point := inf.global_position + Vector3(0, 0.3, 0)
	var dir := (inf.global_position - global_position)
	dir.y = 0
	inf.stomped(dir.normalized())
	make_noise("hit")
	Sfx.play("stomp", point, 2.0)
	_spray(point, Vector3.UP, 30)
	hit_stop(Tune.g("kill_stop_ms") / 1000.0)
	_shake = minf(1.0, _shake + 1.0 * Tune.g("hit_shake"))
	_rumble(0.8, 1.0, 0.2)
	hit_landed.emit("kill")

func shove() -> int:
	make_noise("shove")
	_shove_anim = 1.0
	var n := 0
	var fwd := look_dir()
	fwd.y = 0
	fwd = fwd.normalized()
	for inf in get_tree().get_nodes_in_group("infected"):
		if not inf.is_alive():
			continue
		var to: Vector3 = inf.global_position - global_position
		to.y = 0
		if to.length() < SHOVE_REACH and fwd.dot(to.normalized()) > 0.5:
			inf.take_shove(fwd)
			n += 1
	if n > 0:
		Sfx.play("shove", eye_pos() + fwd, -2.0)
		_shake = minf(1.0, _shake + 0.3 * Tune.g("hit_shake"))
		_rumble(0.4, 0.5, 0.12)
	return n

func throw_bottle() -> bool:
	if pockets.remove("bottle", 1) == 0 and backpack.remove("bottle", 1) == 0:
		return false
	var b := Bottle.new()
	get_parent().add_child(b)
	var dir := look_dir()
	b.global_position = eye_pos() + dir * 0.6
	b.linear_velocity = dir * 14.0 + Vector3.UP * 3.0 + velocity
	b.angular_velocity = Vector3(randf() * 10, randf() * 10, 0)
	return true

func _rumble(weak: float, strong: float, seconds: float) -> void:
	if pad_device >= 0:
		Input.start_joy_vibration(pad_device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)
	else:
		Controls.rumble(weak, strong, seconds)

func take_damage(amount: float) -> void:
	if not alive:
		return
	health -= amount
	damaged.emit(amount)
	using = {}
	_shake = minf(1.0, _shake + 0.5)
	_rumble(0.6, 0.9, 0.18)
	if health <= 0.0:
		health = 0.0
		alive = false
		died.emit()

func respawn() -> void:
	health = 100.0
	alive = true
	grabbed_timer = 0.0
	using = {}
	sick = 0.0
	hunger = maxf(hunger, 60.0)
	water = maxf(water, 60.0)
	set_crouch(false)
	global_transform = spawn_xf
	velocity = Vector3.ZERO
	_pitch = 0.0
	head.rotation.x = 0.0
	Engine.time_scale = 1.0

# ---------------------------------------------------------------- view model
func _build_pipe() -> void:
	# _pipe = the fist; the pipe grows out of it
	_pipe = Node3D.new()
	cam.add_child(_pipe)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.47, 0.5)
	m.metallic = 0.7
	m.roughness = 0.45
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.022
	cm.bottom_radius = 0.024
	cm.height = 0.7
	cm.material = m
	mi.mesh = cm
	mi.position = Vector3(0, 0.3, 0)
	_pipe.add_child(mi)
	var hand := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.085, 0.11, 0.085)
	var sk := StandardMaterial3D.new()
	sk.albedo_color = Color(0.42, 0.32, 0.26)
	hm.material = sk
	hand.mesh = hm
	_pipe.add_child(hand)
	_pipe.transform = _pose_rest()

# Key poses of the fist (local to the camera). Mirrored for left-to-right swings.
static func _pose(pos: Vector3, rot_deg: Vector3, side: float) -> Transform3D:
	var p := Vector3(pos.x * side, pos.y, pos.z)
	var r := Vector3(rot_deg.x, rot_deg.y * side, rot_deg.z * side)
	return Transform3D(Basis.from_euler(r * (PI / 180.0)), p)

func _pose_rest() -> Transform3D:
	return _pose(Vector3(0.36, -0.36, -0.5), Vector3(-35, 0, 18), 1.0)

## A fist pose given by where the fist is and which way the pipe points (camera space).
static func _aim_pose(pos: Vector3, pipe_dir: Vector3, side: float) -> Transform3D:
	var y := Vector3(pipe_dir.x * side, pipe_dir.y, pipe_dir.z).normalized()
	var x := y.cross(Vector3(0, 0, 1))
	if x.length() < 0.1:
		x = y.cross(Vector3(1, 0, 0))
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Transform3D(Basis(x, y, z), Vector3(pos.x * side, pos.y, pos.z))

func _swing_pose(t: float, s: float) -> Transform3D:
	# windup: pipe cocked up behind the shoulder · strike: pipe flat across the view,
	# tip leading · follow-through: low on the far side
	var windup := _aim_pose(Vector3(0.42, -0.14, -0.45), Vector3(0.45, 0.85, 0.3), s)
	var strike := _aim_pose(Vector3(0.22, -0.2, -0.5), Vector3(-1.0, 0.06, -0.45), s)
	var follow := _aim_pose(Vector3(-0.3, -0.4, -0.45), Vector3(-0.8, -0.5, 0.3), s)
	var rest := _pose_rest()
	if t < T_WINDUP:
		return rest.interpolate_with(windup, ease(t / T_WINDUP, 0.4))
	t -= T_WINDUP
	if t < T_STRIKE:
		return windup.interpolate_with(strike, ease(t / T_STRIKE, 1.3))
	t -= T_STRIKE
	if t < T_FOLLOW:
		return strike.interpolate_with(follow, ease(t / T_FOLLOW, 0.5))
	t -= T_FOLLOW
	return follow.interpolate_with(rest, smoothstep(0.0, 1.0, clampf(t / T_RECOVER, 0.0, 1.0)))

func _process(dt: float) -> void:
	if _pipe == null:
		return
	var rdt := dt / maxf(Engine.time_scale, 0.0001)   # view effects run in real time
	_pipe.visible = active and alive
	var xf := _pose_rest()
	if _swing_t >= 0.0:
		xf = _swing_pose(_swing_t, _swing_side)
	elif _shove_anim > 0.0:
		var push := _pose(Vector3(0.12, -0.3, -0.78), Vector3(-80, 0, 5), 1.0)
		xf = xf.interpolate_with(push, sin(_shove_anim * PI))
	elif _stomp_anim > 0.0:
		var low := _pose(Vector3(0.4, -0.55, -0.35), Vector3(-15, 0, 30), 1.0)
		xf = xf.interpolate_with(low, sin(_stomp_anim * PI))
	else:
		var hs := Vector2(velocity.x, velocity.z).length()
		if is_on_floor() and hs > 0.5:
			xf.origin.y += sin(Time.get_ticks_msec() * 0.012 * (hs / 3.4)) * 0.012
	_pipe.transform = xf
	_shove_anim = maxf(0.0, _shove_anim - rdt * 4.0)
	_stomp_anim = maxf(0.0, _stomp_anim - rdt * 3.0)

	# camera kick springs back; shake decays
	_kick = _kick.lerp(Vector3.ZERO, 1.0 - exp(-rdt * 10.0))
	_shake = maxf(0.0, _shake - rdt * 3.5)
	var tms := Time.get_ticks_msec() * 0.001
	var sh := _shake * _shake * 0.035
	cam.rotation = _kick + Vector3(sin(tms * 71.0) * sh, sin(tms * 53.0 + 1.0) * sh, sin(tms * 61.0 + 2.0) * sh * 0.6)
