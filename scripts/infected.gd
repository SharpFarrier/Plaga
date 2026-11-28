class_name Infected
extends CharacterBody3D
## An infected. Three kinds with different senses:
##   shambler — slow, average sight and hearing, usually in groups
##   watcher  — slow, sees very far, screams to bring the others
##   runner   — blind and fast, hunts by sound; lure it with a thrown bottle
## Hit zones: head kills · legs make it crawl · arms stop it grabbing · torso knocks it back.
## Grey-box body built from boxes; the visual (and its hit zones) faces -Z.

enum State { WANDER, INVESTIGATE, CHASE, SCREAM, STAGGER, DEAD }

const TYPES := {
	"shambler": {"wander": 0.7, "chase": 1.9, "sight": 18.0, "fov": 110.0, "hearing": 1.0, "hp": 100.0,
		"skin": Color(0.47, 0.52, 0.45), "cloth": Color(0.33, 0.31, 0.28), "height": 1.0},
	"watcher": {"wander": 0.5, "chase": 1.4, "sight": 45.0, "fov": 150.0, "hearing": 0.6, "hp": 90.0,
		"skin": Color(0.72, 0.72, 0.66), "cloth": Color(0.4, 0.42, 0.46), "height": 1.06},
	"runner": {"wander": 1.2, "chase": 6.8, "sight": 0.0, "fov": 0.0, "hearing": 1.9, "hp": 70.0,
		"skin": Color(0.45, 0.2, 0.18), "cloth": Color(0.15, 0.14, 0.14), "height": 0.96},
}
const PART_NAMES := ["head", "torso", "arms", "arms", "legs", "legs"]
const GRAB_RANGE := 1.35
const GRAB_DAMAGE := 14.0
const BITE_DAMAGE := 7.0
const ATTACK_COOLDOWN := 1.2
const SENSE_RANGE := 2.2       # even blind ones notice you this close
const LOSE_AFTER := 4.0        # seconds without seeing or hearing you before they give up the chase
const CAR_KILL_KMH := 28.0

@export var kind := "shambler"
## Tests only: stand in place while wandering (no random walks).
@export var hold := false

var state := State.WANDER
var hp := 100.0
var legs_broken := false
var arms_broken := false
var home := Vector3.ZERO
var target_pos := Vector3.ZERO
var last_known := Vector3.ZERO
var t: Dictionary

var _think := 0.0
var _last_noise_seq := 0
var _lost := 0.0
var _seen := false
var _stagger := 0.0
var _scream := 0.0
var _attack_cd := 0.0
var _wander_wait := 0.0
var _car_cd := 0.0
var _nav: NavigationAgent3D
var _nav_tick := 0.0
var _visual: Node3D
var _arms: Array = []
var _col: CollisionShape3D
var _shape: CapsuleShape3D
var player_ref: Node3D = null   # set by the level; nearest player is used if null

func _ready() -> void:
	t = TYPES[kind]
	hp = t.hp
	home = global_position
	target_pos = home
	add_to_group("infected")
	collision_layer = Layers.INFECTED
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.INFECTED | Layers.PLAYER | Layers.CORPSE
	_shape = CapsuleShape3D.new()
	_shape.radius = 0.3
	_shape.height = 1.7 * t.height
	_col = CollisionShape3D.new()
	_col.shape = _shape
	_col.position.y = _shape.height / 2.0
	add_child(_col)
	_nav = NavigationAgent3D.new()
	_nav.path_desired_distance = 0.6
	_nav.target_desired_distance = 0.8
	_nav.radius = 0.3
	add_child(_nav)
	_build_body()
	_think = randf() * 0.15
	_last_noise_seq = NoiseBus.seq

func is_alive() -> bool:
	return state != State.DEAD

func _players() -> Array:
	if player_ref:
		return [player_ref]
	return get_tree().get_nodes_in_group("player")

func _target_player() -> Node3D:
	var best: Node3D = null
	var bd := INF
	for p in _players():
		if not p.alive or not p.active:
			continue
		var d := global_position.distance_to(p.global_position)
		if d < bd:
			bd = d
			best = p
	return best

# ---------------------------------------------------------------- senses
func can_see(p: Node3D) -> bool:
	if t.sight <= 0.0 or p == null:
		return false
	var range_m: float = t.sight * (0.6 if p.crouching else 1.0)
	var to: Vector3 = p.global_position - global_position
	if to.length() > range_m:
		return false
	var fwd := -_visual.global_transform.basis.z
	var flat := Vector3(to.x, 0, to.z).normalized()
	if rad_to_deg(Vector3(fwd.x, 0, fwd.z).normalized().angle_to(flat)) > t.fov / 2.0:
		return false
	var eye := global_position + Vector3(0, 1.55 * t.height, 0)
	var q := PhysicsRayQueryParameters3D.create(eye, p.global_position + Vector3(0, 1.3, 0), Layers.WORLD, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## Loudest noise this infected can hear since it last listened, or {}.
func hear() -> Dictionary:
	var best := {}
	var best_ratio := 1.0
	for e in NoiseBus.since(_last_noise_seq):
		var reach: float = e.radius * t.hearing
		var d := global_position.distance_to(e.pos)
		if d <= reach and d / reach < best_ratio:
			best_ratio = d / reach
			best = e
	_last_noise_seq = NoiseBus.seq
	return best

func _perceive() -> void:
	var p := _target_player()
	var saw := can_see(p)
	var close := p != null and global_position.distance_to(p.global_position) < SENSE_RANGE
	var heard := hear()
	if saw or close:
		if state != State.CHASE and state != State.SCREAM and kind == "watcher" and saw:
			state = State.SCREAM
			_scream = 1.2
			NoiseBus.emit_kind(global_position, "scream")
		elif state != State.SCREAM:
			state = State.CHASE
		last_known = p.global_position
		_lost = 0.0
		_seen = true
		return
	_seen = false
	if not heard.is_empty():
		# while chasing, any noise near where we think you are keeps the chase alive
		if state == State.CHASE and heard.kind != "scream":
			last_known = heard.pos
			_lost = 0.0
			return
		if state != State.CHASE:
			state = State.INVESTIGATE
			target_pos = heard.pos
			_wander_wait = 0.0

# ---------------------------------------------------------------- tick
func _physics_process(dt: float) -> void:
	if state == State.DEAD:
		return
	_attack_cd = maxf(0.0, _attack_cd - dt)
	_car_cd = maxf(0.0, _car_cd - dt)
	_check_vehicles()
	if state == State.DEAD:
		return

	_think -= dt
	if _think <= 0.0 and state != State.STAGGER:
		_think = 0.15
		_perceive()

	var move_to := Vector3.INF
	var speed: float = t.wander
	match state:
		State.STAGGER:
			_stagger -= dt
			if _stagger <= 0.0:
				state = State.CHASE if _target_player() else State.WANDER
		State.SCREAM:
			_scream -= dt
			_face(last_known, dt)
			if _scream <= 0.0:
				state = State.CHASE
		State.WANDER:
			if hold:
				pass
			elif global_position.distance_to(target_pos) < 1.0:
				_wander_wait -= dt
				if _wander_wait <= 0.0:
					var a := randf() * TAU
					target_pos = home + Vector3(cos(a), 0, sin(a)) * randf_range(2.0, 8.0)
					_wander_wait = randf_range(1.5, 4.0)
			else:
				move_to = target_pos
		State.INVESTIGATE:
			speed = lerpf(t.wander, t.chase, 0.6)
			if global_position.distance_to(target_pos) < 1.2:
				_wander_wait += dt
				if _wander_wait > 3.0:
					state = State.WANDER
					home = global_position
					target_pos = home
			else:
				move_to = target_pos
		State.CHASE:
			speed = t.chase
			if not _seen:
				_lost += dt
				if _lost > LOSE_AFTER:
					state = State.INVESTIGATE
					target_pos = last_known
					_wander_wait = 0.0
			var p := _target_player()
			if p and _seen:
				last_known = p.global_position
			move_to = last_known
			_try_attack(p)

	if legs_broken:
		speed *= 0.35
	var hv := Vector3(velocity.x, 0, velocity.z)
	if state == State.STAGGER:
		hv = hv.move_toward(Vector3.ZERO, 9.0 * dt)
	elif move_to != Vector3.INF:
		var dir := _steer_dir(move_to, dt)
		hv = hv.move_toward(dir * speed, 12.0 * dt)
		_face(global_position + dir, dt)
	else:
		hv = hv.move_toward(Vector3.ZERO, 10.0 * dt)
	velocity.x = hv.x
	velocity.z = hv.z
	if not is_on_floor():
		velocity.y -= 9.81 * 1.4 * dt
	else:
		velocity.y = -0.1
	move_and_slide()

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

func _face(point: Vector3, dt: float) -> void:
	var d := Vector3(point.x - global_position.x, 0, point.z - global_position.z)
	if d.length() < 0.05:
		return
	var want := atan2(-d.x, -d.z)
	_visual.rotation.y = lerp_angle(_visual.rotation.y, want, 1.0 - exp(-dt * 8.0))

func _try_attack(p: Node3D) -> void:
	if p == null or _attack_cd > 0.0:
		return
	var to := p.global_position - global_position
	var flat := Vector2(to.x, to.z).length()
	if absf(to.y) > 1.3:
		return
	if legs_broken:
		if flat < 1.0:
			_attack_cd = ATTACK_COOLDOWN
			p.take_damage(BITE_DAMAGE)
		return
	if flat < GRAB_RANGE:
		_attack_cd = ATTACK_COOLDOWN
		if arms_broken:
			p.take_damage(BITE_DAMAGE)   # can't hold you, can still bite
		else:
			p.take_damage(GRAB_DAMAGE)
			p.grabbed_timer = 0.8

# ---------------------------------------------------------------- damage
func take_hit(part: String, dir: Vector3) -> void:
	if state == State.DEAD:
		return
	match part:
		"head":
			die(dir * 3.0 + Vector3.UP)
			return
		"legs":
			hp -= 25.0
			if not legs_broken:
				legs_broken = true
				_set_crawl()
		"arms":
			hp -= 20.0
			if not arms_broken:
				arms_broken = true
				for a in _arms:
					a.rotation.x = 0.0   # arms drop to the sides
		_:
			hp -= 34.0
			velocity += dir * 4.0
			_stagger = 0.6
			state = State.STAGGER
	if hp <= 0.0:
		die(dir * 2.0)
		return
	_alert_from_hit()

func take_shove(dir: Vector3) -> void:
	if state == State.DEAD:
		return
	velocity += dir * (2.5 if legs_broken else 5.5)
	_stagger = 0.9
	state = State.STAGGER
	_alert_from_hit()

func _alert_from_hit() -> void:
	var p := _target_player()
	if p:
		last_known = p.global_position
		_lost = 0.0
		if state != State.STAGGER:
			state = State.CHASE

func _check_vehicles() -> void:
	if _car_cd > 0.0:
		return
	for car in get_tree().get_nodes_in_group("vehicles"):
		var local: Vector3 = car.global_transform.affine_inverse() * (global_position + Vector3(0, 0.9, 0))
		if absf(local.x) > 1.2 or absf(local.z) > 2.5 or absf(local.y) > 1.6:
			continue
		var rel: Vector3 = car.linear_velocity - velocity
		var hs := Vector2(rel.x, rel.z).length()
		if hs < 1.0:
			continue
		_car_cd = 0.5
		# the car feels the hit too (a 70 kg body)
		car.apply_central_impulse(-rel.normalized() * 70.0 * hs * 0.35)
		if hs * 3.6 >= CAR_KILL_KMH:
			NoiseBus.emit_kind(global_position, "hit")
			die(car.linear_velocity * 1.1 + Vector3.UP * hs * 0.3)
		else:
			var away: Vector3 = global_position - car.global_position
			away.y = 0
			velocity += away.normalized() * maxf(hs, 3.0)
			hp -= 10.0
			_stagger = 0.8
			state = State.STAGGER
		return

func die(impulse: Vector3) -> void:
	if state == State.DEAD:
		return
	state = State.DEAD
	remove_from_group("infected")
	var c := Corpse.new()
	c.kind = kind
	c.skin = t.skin
	c.cloth = t.cloth
	c.crawler = legs_broken
	get_parent().add_child(c)
	c.global_transform = _visual.global_transform
	c.linear_velocity = velocity * 0.5 + impulse
	c.angular_velocity = Vector3(randf_range(-2, 2), randf_range(-1, 1), randf_range(-2, 2))
	queue_free()

# ---------------------------------------------------------------- body
func _set_crawl() -> void:
	_shape.height = 0.6
	_shape.radius = 0.3
	_col.position.y = 0.3
	_visual.get_node("Body").rotation.x = -deg_to_rad(80)
	_visual.get_node("Body").position = Vector3(0, 0.28, 0.5)

func _build_body() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var body := Node3D.new()
	body.name = "Body"
	body.scale = Vector3.ONE * t.height
	_visual.add_child(body)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = t.skin
	skin.roughness = 0.9
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = t.cloth
	cloth.roughness = 0.95
	var hitbox := Area3D.new()
	hitbox.name = "Hitbox"
	hitbox.collision_layer = Layers.HITBOX
	hitbox.collision_mask = 0
	hitbox.monitoring = false
	hitbox.set_meta("infected", self)
	hitbox.set_meta("parts", PART_NAMES)
	body.add_child(hitbox)
	# parts: [name, mesh size or radius, position, rotation, material]; order matches PART_NAMES
	var head_sz := 0.16
	_part(body, hitbox, "sphere", Vector3(head_sz, 0, 0), Vector3(0, 1.6, 0), Vector3.ZERO, skin)
	_part(body, hitbox, "box", Vector3(0.44, 0.6, 0.26), Vector3(0, 1.17, 0), Vector3.ZERO, cloth)
	for sx in [-0.29, 0.29]:
		var arm := Node3D.new()
		arm.position = Vector3(sx, 1.42, 0)
		arm.rotation.x = deg_to_rad(80)   # zombie arms reach forward (toward -Z)
		body.add_child(arm)
		_arms.append(arm)
		_part(arm, hitbox, "box", Vector3(0.11, 0.6, 0.11), Vector3(0, -0.28, 0), Vector3.ZERO, skin)
	for sx in [-0.12, 0.12]:
		_part(body, hitbox, "box", Vector3(0.16, 0.86, 0.16), Vector3(sx, 0.43, 0), Vector3.ZERO, cloth)
	# kind-specific faces: watchers have big pale eyes, runners a dark blind band
	if kind == "watcher":
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(1, 1, 0.92)
		em.emission_enabled = true
		em.emission = Color(1, 1, 0.85)
		em.emission_energy_multiplier = 1.4
		for sx in [-0.06, 0.06]:
			_mesh(body, "sphere", Vector3(0.04, 0, 0), Vector3(sx, 1.63, -0.14), em)
	elif kind == "runner":
		var band := StandardMaterial3D.new()
		band.albedo_color = Color(0.05, 0.05, 0.05)
		_mesh(body, "box", Vector3(0.3, 0.07, 0.05), Vector3(0, 1.63, -0.14), band)

func _part(parent: Node3D, hitbox: Area3D, shape: String, size: Vector3, pos: Vector3, rot: Vector3, mat: Material) -> void:
	_mesh(parent, shape, size, pos, mat, rot)
	var cs := CollisionShape3D.new()
	if shape == "sphere":
		var s := SphereShape3D.new()
		s.radius = size.x * 1.15
		cs.shape = s
	else:
		var b := BoxShape3D.new()
		b.size = size * 1.1
		cs.shape = b
	# the shape lives under the hitbox but must follow the mesh's parent (arms swing)
	var holder := RemoteTransform3D.new()
	parent.add_child(holder)
	holder.position = pos
	holder.rotation = rot
	hitbox.add_child(cs)
	holder.remote_path = holder.get_path_to(cs)
	holder.update_rotation = true
	holder.update_position = true

func _mesh(parent: Node3D, shape: String, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if shape == "sphere":
		var sm := SphereMesh.new()
		sm.radius = size.x
		sm.height = size.x * 2.0
		sm.material = mat
		mi.mesh = sm
	else:
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = mat
		mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi
