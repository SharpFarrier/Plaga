class_name Companion
extends CharacterBody3D
## Step 6: Rafa, the local who found you. Your companion when you play solo.
## Follows you, fights anything that gets close to either of you (and stomps what's
## down), rides along in whatever you drive, and knows the basics: the Story node
## has Rafa say them at the right moments. If Rafa is knocked down, help them up
## (hold Interact). When a second player joins, Rafa heads back to the safe house.
##
## Duck-typed like a player for the infected: alive, active, crouching, grabbed_timer,
## take_damage(). In group "player" so the infected chase Rafa too.

enum State { FOLLOW, FIGHT, DOWNED, RIDING, AWAY }

const NAME := "Rafa"
const WALK := 3.4
const RUN := 6.0
const FOLLOW_DIST := 3.0
const REACH := 1.8
const SWING_EVERY := 0.9
const THREAT_RANGE := 9.0
const REVIVE_TIME := 2.0

## Tests switch the companion off.
static var enabled := true

var leader: PlayerFP
var state := State.FOLLOW
var health := 100.0
var alive := true
var active := true
var crouching := false
var grabbed_timer := 0.0
var riding: RaycastVehicle = null
var target: Infected = null
var _swing_cd := 0.0
var _nav: NavigationAgent3D
var _nav_tick := 0.0
var _visual: Node3D
var _arm: Node3D
var _swing_anim := 0.0
var _col: CollisionShape3D

func _ready() -> void:
	add_to_group("player")
	add_to_group("companion")
	collision_layer = Layers.PLAYER
	collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.78
	_col = CollisionShape3D.new()
	_col.shape = cap
	_col.position.y = 0.89
	add_child(_col)
	_nav = NavigationAgent3D.new()
	_nav.path_desired_distance = 0.6
	_nav.target_desired_distance = 0.8
	_nav.radius = 0.3
	add_child(_nav)
	_build_body()

func is_down() -> bool:
	return state == State.DOWNED

func take_damage(amount: float) -> void:
	if state == State.DOWNED or state == State.RIDING or state == State.AWAY:
		return
	health -= amount
	if health <= 0.0:
		health = 0.0
		state = State.DOWNED
		alive = false              # the infected lose interest in someone on the ground
		_visual.rotation.x = deg_to_rad(-85)
		_visual.position = Vector3(0, 0.25, 0.8)

func revive() -> void:
	health = 50.0
	alive = true
	state = State.FOLLOW
	_visual.rotation.x = 0.0
	_visual.position = Vector3.ZERO

## Hop in with the leader (hidden, carried along).
func board(v: RaycastVehicle) -> void:
	if state == State.DOWNED or state == State.AWAY:
		return
	riding = v
	state = State.RIDING
	active = false
	visible = false
	_col.disabled = true

## Get out next to the vehicle.
func unboard(at: Vector3) -> void:
	if state != State.RIDING:
		return
	riding = null
	state = State.FOLLOW
	active = true
	visible = true
	_col.disabled = false
	global_position = at
	velocity = Vector3.ZERO

## Co-op: Rafa waits at the safe house.
func go_away(at: Vector3) -> void:
	state = State.AWAY
	active = false
	alive = true
	health = 100.0
	riding = null
	visible = true
	_col.disabled = false
	_visual.rotation.x = 0.0
	_visual.position = Vector3.ZERO
	global_position = at

func come_back(at: Vector3) -> void:
	go_away(at)
	state = State.FOLLOW
	active = true

func _physics_process(dt: float) -> void:
	_swing_cd = maxf(0.0, _swing_cd - dt)
	match state:
		State.RIDING:
			if is_instance_valid(riding):
				global_position = riding.global_position
			return
		State.AWAY, State.DOWNED:
			velocity = Vector3.ZERO
			return
	if leader == null:
		return
	if leader.alive and global_position.distance_to(leader.global_position) > 70.0:
		# lost behind: catch up out of sight
		global_position = leader.global_position + (-leader.global_transform.basis.z * -3.0) + Vector3(0, 0.1, 0)
	_pick_target()
	var goal := Vector3.INF
	var speed := WALK
	if target:
		state = State.FIGHT
		goal = target.global_position
		speed = RUN
		var d := global_position.distance_to(target.global_position)
		if d < REACH:
			goal = Vector3.INF
			_face(target.global_position)
			if _swing_cd <= 0.0:
				_strike(target)
	else:
		state = State.FOLLOW
		var to := leader.global_position - global_position
		to.y = 0.0
		if to.length() > FOLLOW_DIST:
			goal = leader.global_position
			speed = RUN if to.length() > 8.0 else WALK
	var hv := Vector3(velocity.x, 0, velocity.z)
	if goal != Vector3.INF:
		var dir := _steer_dir(goal, dt)
		hv = hv.move_toward(dir * speed, 20.0 * dt)
		_face(global_position + dir)
	else:
		hv = hv.move_toward(Vector3.ZERO, 20.0 * dt)
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y = -0.1 if is_on_floor() else velocity.y - 9.81 * 1.5 * dt
	move_and_slide()

func _pick_target() -> void:
	if target and (not is_instance_valid(target) or not target.is_alive()):
		target = null
	var best: Infected = null
	var bd := INF
	for e in get_tree().get_nodes_in_group("infected"):
		if not e.is_alive():
			continue
		var d_me: float = e.global_position.distance_to(global_position)
		var d_lead: float = e.global_position.distance_to(leader.global_position)
		var near: float = minf(d_me, d_lead)
		var hunting: bool = e.state == Infected.State.CHASE or e.state == Infected.State.DOWN or e.state == Infected.State.STAGGER
		if near < THREAT_RANGE and (hunting or near < 4.0) and d_me < bd:
			bd = d_me
			best = e
	target = best

func _strike(e: Infected) -> void:
	_swing_cd = SWING_EVERY
	_swing_anim = 1.0
	var dir := (e.global_position - global_position)
	dir.y = 0.0
	dir = dir.normalized()
	if e.is_down():
		e.stomped(dir)
		Sfx.play("stomp", e.global_position, 0.0)
	else:
		var part := "head" if randf() < 0.3 else "torso"
		e.take_hit(part, dir)
		Sfx.play("crack" if part == "head" else "thud", e.global_position + Vector3.UP, -3.0)
	NoiseBus.emit_kind(global_position, "hit")

func _face(p: Vector3) -> void:
	var d := Vector3(p.x - global_position.x, 0, p.z - global_position.z)
	if d.length() > 0.05:
		_visual.rotation.y = atan2(-d.x, -d.z)

func _steer_dir(goal: Vector3, dt: float) -> Vector3:
	var direct := Vector3(goal.x - global_position.x, 0, goal.z - global_position.z)
	var map := get_world_3d().navigation_map
	var on_mesh := NavigationServer3D.map_get_iteration_id(map) > 0 and \
		NavigationServer3D.map_get_closest_point(map, global_position).distance_to(global_position) < 1.2 and \
		NavigationServer3D.map_get_closest_point(map, goal).distance_to(goal) < 2.0
	if on_mesh:
		_nav_tick -= dt
		if _nav_tick <= 0.0 or _nav.target_position.distance_to(goal) > 1.5:
			_nav_tick = 0.25
			_nav.target_position = goal
		var nxt := _nav.get_next_path_position()
		var d := Vector3(nxt.x - global_position.x, 0, nxt.z - global_position.z)
		if d.length() > 0.05:
			return d.normalized()
	return direct.normalized() if direct.length() > 0.05 else Vector3.ZERO

func _process(dt: float) -> void:
	if _arm:
		_swing_anim = maxf(0.0, _swing_anim - dt * 4.0)
		_arm.rotation.x = deg_to_rad(20) + sin(_swing_anim * PI) * 1.6

func _build_body() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.62, 0.45, 0.34)
	var jacket := StandardMaterial3D.new()
	jacket.albedo_color = Color(0.22, 0.42, 0.32)
	var jeans := StandardMaterial3D.new()
	jeans.albedo_color = Color(0.2, 0.25, 0.38)
	var cap := StandardMaterial3D.new()
	cap.albedo_color = Color(0.85, 0.6, 0.15)
	_box(_visual, Vector3(0.3, 0.3, 0.3), Vector3(0, 1.62, 0), skin)
	_box(_visual, Vector3(0.34, 0.08, 0.36), Vector3(0, 1.8, -0.04), cap)
	_box(_visual, Vector3(0.46, 0.62, 0.28), Vector3(0, 1.17, 0), jacket)
	for sx in [-0.12, 0.12]:
		_box(_visual, Vector3(0.17, 0.86, 0.18), Vector3(sx, 0.43, 0), jeans)
	_box(_visual, Vector3(0.11, 0.6, 0.11), Vector3(-0.3, 1.15, 0), jacket)
	_arm = Node3D.new()
	_arm.position = Vector3(0.3, 1.42, 0)
	_visual.add_child(_arm)
	_box(_arm, Vector3(0.11, 0.6, 0.11), Vector3(0, -0.28, 0), jacket)
	var blade := StandardMaterial3D.new()
	blade.albedo_color = Color(0.7, 0.72, 0.75)
	blade.metallic = 0.8
	_box(_arm, Vector3(0.04, 0.55, 0.09), Vector3(0, -0.75, -0.12), blade)

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
