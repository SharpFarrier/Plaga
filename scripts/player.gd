class_name PlayerFP
extends CharacterBody3D
## First-person survivor. Walk, sprint, crouch, jump; swing a pipe, shove, throw
## bottles. Every action makes noise at a known radius (see NoiseBus.RADIUS), which
## is what the infected listen for. Origin is at the feet; the camera looks along -Z.

signal died
signal damaged(amount: float)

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
const STRIDE := 1.35          # metres between footstep noises
const SWING_COOLDOWN := 0.6
const SWING_HIT_DELAY := 0.13
const SWING_REACH := 2.3
const SHOVE_COOLDOWN := 0.8
const SHOVE_REACH := 1.9
const MAX_BOTTLES := 5

var health := 100.0
var alive := true
var crouching := false
var sprinting := false
var bottles := MAX_BOTTLES
var active := true            # false while driving
var grabbed_timer := 0.0      # slowed while an infected has hold of you
var noise_level := 0.0        # radius of your latest noise, decays (HUD meter)

var head: Node3D
var cam: Camera3D
var _shape: CapsuleShape3D
var _col: CollisionShape3D
var _pitch := 0.0
var _stride_acc := 0.0
var _swing_cd := 0.0
var _swing_pending := -1.0
var _shove_cd := 0.0
var _fall_speed := 0.0
var _pipe: Node3D
var _swing_anim := 0.0
var spawn_xf: Transform3D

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
	spawn_xf = global_transform

func look_dir() -> Vector3:
	return -cam.global_transform.basis.z

func eye_pos() -> Vector3:
	return cam.global_position

# ---------------------------------------------------------------- per-tick control
func control(dt: float, inp: Dictionary) -> void:
	if not alive:
		velocity = Vector3.ZERO
		return
	# look
	rotate_y(inp.look.x)
	_pitch = clampf(_pitch + inp.look.y, deg_to_rad(-85), deg_to_rad(85))
	head.rotation.x = _pitch
	# crouch toggle (stand only if there is headroom)
	if inp.crouch_pressed:
		set_crouch(not crouching)
	sprinting = inp.sprint and inp.move.y > 0.3 and not crouching
	if sprinting and crouching:
		set_crouch(false)

	var speed := SPEED_CROUCH if crouching else (SPEED_SPRINT if sprinting else SPEED_WALK)
	if grabbed_timer > 0.0:
		speed *= 0.45
		grabbed_timer -= dt
	var basis_flat := Basis(Vector3.UP, rotation.y)
	var wish := basis_flat * Vector3(inp.move.x, 0, -inp.move.y) * speed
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

	# footsteps and landings make noise
	if is_on_floor():
		if was_air and _fall_speed > 6.0:
			make_noise("land")
		_fall_speed = 0.0
		_stride_acc += Vector2(velocity.x, velocity.z).length() * dt
		if _stride_acc >= STRIDE:
			_stride_acc = 0.0
			make_noise("step_crouch" if crouching else ("step_sprint" if sprinting else "step_walk"))

	# head height follows crouch
	var eye := EYE_CROUCH if crouching else EYE_STAND
	head.position.y = lerpf(head.position.y, eye, 1.0 - exp(-dt * 14.0))

	_tick_actions(dt, inp)
	noise_level = maxf(0.0, noise_level - dt * 12.0)

func _tick_actions(dt: float, inp: Dictionary) -> void:
	_swing_cd = maxf(0.0, _swing_cd - dt)
	_shove_cd = maxf(0.0, _shove_cd - dt)
	if inp.attack and _swing_cd <= 0.0:
		_swing_cd = SWING_COOLDOWN
		_swing_pending = SWING_HIT_DELAY
		_swing_anim = 1.0
	if _swing_pending >= 0.0:
		_swing_pending -= dt
		if _swing_pending < 0.0:
			swing_hit()
	if inp.shove and _shove_cd <= 0.0:
		_shove_cd = SHOVE_COOLDOWN
		shove()
	if inp.throw:
		throw_bottle()

func set_crouch(on: bool) -> void:
	if on == crouching:
		return
	if not on:
		# headroom check before standing up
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
## Find what the pipe connects with: a centre ray, then a small fan of rays around it
## (so a swing between the legs still catches a leg). A wall or prop in the way blocks
## that ray. Returns {infected, part, point} for the nearest hit, or {} for a miss.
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
			# a wall or a loose prop: the centre ray knocks props, nothing else counts
			if i == 0 and hit.collider is RigidBody3D:
				hit.collider.apply_impulse(dir * 120.0, hit.position - hit.collider.global_position)
			continue
		var r := _resolve_hit(hit.collider, hit.shape, hit.position)
		if r.is_empty():
			continue
		if i == 0:
			return r   # what you aim at is what you hit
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
			return {"infected": inf, "part": parts[shape_idx], "point": point}
	return {}

func swing_hit() -> Dictionary:
	var t := melee_target()
	if t.is_empty():
		make_noise("swing")
		return {}
	var dir := look_dir()
	t.infected.take_hit(t.part, Vector3(dir.x, 0, dir.z).normalized())
	make_noise("hit")
	Controls.rumble(0.5, 0.7, 0.12)
	return t

func shove() -> int:
	make_noise("shove")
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
		Controls.rumble(0.3, 0.4, 0.1)
	return n

func throw_bottle() -> bool:
	if bottles <= 0:
		return false
	bottles -= 1
	var b := Bottle.new()
	get_parent().add_child(b)
	var dir := look_dir()
	b.global_position = eye_pos() + dir * 0.6
	b.linear_velocity = dir * 14.0 + Vector3.UP * 3.0 + velocity
	b.angular_velocity = Vector3(randf() * 10, randf() * 10, 0)
	return true

func take_damage(amount: float) -> void:
	if not alive:
		return
	health -= amount
	damaged.emit(amount)
	Controls.rumble(0.6, 0.9, 0.18)
	if health <= 0.0:
		health = 0.0
		alive = false
		died.emit()

func respawn() -> void:
	health = 100.0
	alive = true
	bottles = MAX_BOTTLES
	grabbed_timer = 0.0
	set_crouch(false)
	global_transform = spawn_xf
	velocity = Vector3.ZERO
	_pitch = 0.0
	head.rotation.x = 0.0

# ---------------------------------------------------------------- view model
func _build_pipe() -> void:
	# _pipe = the fist; the pipe grows out of it, angled up, forward and slightly inward
	_pipe = Node3D.new()
	_pipe.position = Vector3(0.36, -0.36, -0.5)
	_pipe.rotation = Vector3(deg_to_rad(-35), 0, deg_to_rad(18))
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

func _process(dt: float) -> void:
	if _pipe == null:
		return
	_pipe.visible = active and alive
	_swing_anim = maxf(0.0, _swing_anim - dt * 3.2)
	var s := sin(_swing_anim * PI)
	_pipe.rotation = Vector3(deg_to_rad(-35) - s * 1.1, s * 0.6, deg_to_rad(18) - s * 0.9)
	# light head bob when moving on foot
	var hs := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and hs > 0.5:
		_pipe.position.y = -0.36 + sin(Time.get_ticks_msec() * 0.012 * (hs / 3.4)) * 0.012
