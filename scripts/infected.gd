class_name Infected
extends CharacterBody3D
## An infected. Three kinds with different senses:
##   shambler — slow, average sight and hearing, usually in groups
##   watcher  — slow, sees very far, screams to bring the others
##   runner   — blind and fast, hunts by sound; lure it with a thrown bottle
## Hit zones: head kills · legs make it crawl · arms stop it grabbing · torso knocks it back.
## Reactions (2.1): every hit flashes and flinches it; the hit arm drops; a leg hit
## makes it stumble and fall into a crawl; a shove knocks it flat for a moment, and a
## swing at a downed one stomps it. Grey-box body built from boxes; faces -Z.
## Night (3b): the cold wakes them. At night they see and hear further, move faster
## and wander more. A torch at night makes you easy to spot. As winter nears the cold
## keeps them awake even by day (Clock.wake()).
## Raiders (step 4) reuse this body and these senses, plus a job: somewhere to walk to
## (job_target) when they aren't chasing anyone.

enum State { WANDER, INVESTIGATE, CHASE, SCREAM, STAGGER, DOWN, DEAD }

const TYPES := {
	"shambler": {"wander": 0.7, "chase": 1.9, "sight": 18.0, "fov": 110.0, "hearing": 1.0, "hp": 100.0,
		"skin": Color(0.47, 0.52, 0.45), "cloth": Color(0.33, 0.31, 0.28), "height": 1.0},
	"watcher": {"wander": 0.5, "chase": 1.4, "sight": 45.0, "fov": 150.0, "hearing": 0.6, "hp": 90.0,
		"skin": Color(0.72, 0.72, 0.66), "cloth": Color(0.4, 0.42, 0.46), "height": 1.06},
	"runner": {"wander": 1.2, "chase": 6.8, "sight": 0.0, "fov": 0.0, "hearing": 1.9, "hp": 70.0,
		"skin": Color(0.45, 0.2, 0.18), "cloth": Color(0.15, 0.14, 0.14), "height": 0.96},
	# not infected: people who take what you have. Same hit zones, hit harder, never grab.
	"raider": {"wander": 1.1, "chase": 4.4, "sight": 30.0, "fov": 140.0, "hearing": 1.1, "hp": 130.0,
		"skin": Color(0.74, 0.57, 0.45), "cloth": Color(0.38, 0.3, 0.2), "height": 1.02},
}
const RAIDER_HIT := 16.0
const PART_NAMES := ["head", "torso", "arms", "arms", "legs", "legs"]
const GRAB_RANGE := 1.35
const GRAB_DAMAGE := 14.0
const BITE_DAMAGE := 7.0
const ATTACK_COOLDOWN := 1.2
const SENSE_RANGE := 2.2
const LOSE_AFTER := 4.0
const CAR_KILL_KMH := 28.0
# at full night (Clock.night() == 1)
const NIGHT_SIGHT := 0.35
const NIGHT_HEARING := 0.3
const NIGHT_SPEED := 0.25
const NIGHT_WANDER := 0.6
const TORCH_SIGHT := 1.6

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
var _down := 0.0
var _scream := 0.0
var _attack_cd := 0.0
var _wander_wait := 0.0
var _car_cd := 0.0
var _nav: NavigationAgent3D
var _nav_tick := 0.0
var _visual: Node3D
var _flinch: Node3D
var _body: Node3D
var _arms: Array = []
var _arm_target := [deg_to_rad(80), deg_to_rad(80)]
var _mats: Array = []
var _flash := 0.0
var _flinch_rot := Vector3.ZERO
var _flinch_vel := Vector3.ZERO
var _col: CollisionShape3D
var _shape: CapsuleShape3D
var player_ref: Node3D = null
## Raiders: where to walk when not chasing (Vector3.INF = no job), and how fast.
var job_target := Vector3.INF
var job_speed := 2.5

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

func is_down() -> bool:
	return state == State.DOWN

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
	var n := Clock.wake() if kind != "raider" else 0.0
	var range_m: float = t.sight * (0.6 if p.crouching else 1.0) * (1.0 + NIGHT_SIGHT * n)
	if Clock.night() > 0.5 and p.get("torch_on"):
		range_m *= TORCH_SIGHT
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

func hear() -> Dictionary:
	var best := {}
	var best_ratio := 1.0
	for e in NoiseBus.since(_last_noise_seq):
		if kind == "raider" and (e.kind == "engine" or e.kind == "shout"):
			continue    # their own trucks and their own shouting
		var reach: float = e.radius * t.hearing * (1.0 + NIGHT_HEARING * (Clock.wake() if kind != "raider" else 0.0))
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
		if kind == "raider" and saw and state != State.CHASE:
			NoiseBus.emit_kind(global_position, "shout")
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
	if _think <= 0.0 and state != State.STAGGER and state != State.DOWN:
		_think = 0.15
		_perceive()

	var move_to := Vector3.INF
	var speed: float = t.wander
	match state:
		State.STAGGER:
			_stagger -= dt
			if _stagger <= 0.0:
				state = State.CHASE if _target_player() else State.WANDER
		State.DOWN:
			_down -= dt
			if _down <= 0.0:
				state = State.CHASE if _target_player() else State.WANDER
				_lost = 0.0
		State.SCREAM:
			_scream -= dt
			_face(last_known, dt)
			if _scream <= 0.0:
				state = State.CHASE
		State.WANDER:
			if job_target != Vector3.INF:
				if Vector2(job_target.x - global_position.x, job_target.z - global_position.z).length() > 0.8:
					move_to = job_target
					speed = job_speed
			elif hold:
				pass
			elif global_position.distance_to(target_pos) < 1.0:
				_wander_wait -= dt
				if _wander_wait <= 0.0:
					var a := randf() * TAU
					var roam := 1.0 + NIGHT_WANDER * 1.6 * _wake()
					target_pos = home + Vector3(cos(a), 0, sin(a)) * randf_range(2.0, 8.0) * roam
					_wander_wait = randf_range(1.5, 4.0) / roam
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

	if job_target == Vector3.INF:
		speed *= night_speed_k() if state != State.WANDER else (1.0 + NIGHT_WANDER * _wake())
	if legs_broken:
		speed *= 0.35
	var hv := Vector3(velocity.x, 0, velocity.z)
	if state == State.STAGGER or state == State.DOWN:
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

func night_speed_k() -> float:
	return 1.0 + NIGHT_SPEED * _wake()

## How awake the cold makes them (raiders don't care).
func _wake() -> float:
	return 0.0 if kind == "raider" else Clock.wake()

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
	if kind == "raider":
		if flat < 1.7 and not legs_broken:
			_attack_cd = 1.1
			p.take_damage(RAIDER_HIT if not arms_broken else RAIDER_HIT * 0.4)
			Sfx.play("thud", p.global_position + Vector3.UP, -4.0, 0.9)
		return
	if legs_broken:
		if flat < 1.0:
			_attack_cd = ATTACK_COOLDOWN
			p.take_damage(BITE_DAMAGE)
		return
	if flat < GRAB_RANGE:
		_attack_cd = ATTACK_COOLDOWN
		if arms_broken:
			p.take_damage(BITE_DAMAGE)
		else:
			p.take_damage(GRAB_DAMAGE)
			p.grabbed_timer = 0.8

# ---------------------------------------------------------------- damage
## Returns true if the hit killed it. `shape_idx` says which arm/leg (2,3 = arms).
func take_hit(part: String, dir: Vector3, shape_idx := -1) -> bool:
	if state == State.DEAD:
		return false
	_react(dir, 1.0 if part == "head" or part == "torso" else 0.6)
	match part:
		"head":
			die(dir * 6.0 + Vector3.UP * 1.5)
			return true
		"legs":
			hp -= 25.0
			if not legs_broken:
				legs_broken = true
				_set_crawl_collision()
				_stagger = 0.35            # stumble, then fall into the crawl
				state = State.STAGGER
		"arms":
			hp -= 20.0
			arms_broken = true
			var which := 0 if shape_idx == 2 else (1 if shape_idx == 3 else -1)
			if which >= 0:
				_arm_target[which] = 0.0
			else:
				_arm_target = [0.0, 0.0]
		_:
			hp -= 34.0
			velocity += dir * Tune.g("knockback")
			_stagger = 0.5
			state = State.STAGGER
	if hp <= 0.0:
		die(dir * 4.0 + Vector3.UP)
		return true
	_alert_from_hit()
	return false

## Shove: knocked flat on its back for a moment (a crawler just gets pushed).
func take_shove(dir: Vector3) -> void:
	if state == State.DEAD:
		return
	_react(dir, 0.7)
	if legs_broken:
		velocity += dir * 2.5
		_stagger = 0.6
		state = State.STAGGER
	else:
		velocity += dir * 4.0
		_down = Tune.g("down_time")
		state = State.DOWN
	_alert_from_hit()

## Finisher on a downed infected.
func stomped(dir: Vector3) -> void:
	die(dir * 1.0 + Vector3.DOWN * 2.0)

func _react(dir: Vector3, strength: float) -> void:
	_flash = 1.0
	# lean away from the blow (in the body's own frame)
	var local := _visual.global_transform.basis.inverse() * dir
	_flinch_vel += Vector3(local.z * 9.0, 0, -local.x * 7.0) * strength

func _alert_from_hit() -> void:
	var p := _target_player()
	if p:
		last_known = p.global_position
		_lost = 0.0
		if state != State.STAGGER and state != State.DOWN:
			state = State.CHASE

func _check_vehicles() -> void:
	if _car_cd > 0.0:
		return
	for car in get_tree().get_nodes_in_group("vehicles"):
		var local: Vector3 = car.global_transform.affine_inverse() * (global_position + Vector3(0, 0.9, 0))
		if absf(local.x) > 1.2 or absf(local.z) > 2.5 or absf(local.y) > 1.6:
			continue
		if Vector2(car.linear_velocity.x, car.linear_velocity.z).length() < 1.5:
			continue      # walking into a parked car isn't being hit by one
		var rel: Vector3 = car.linear_velocity - velocity
		var hs := Vector2(rel.x, rel.z).length()
		if hs < 1.0:
			continue
		_car_cd = 0.5
		car.apply_central_impulse(-rel.normalized() * 70.0 * hs * 0.35)
		if hs * 3.6 >= CAR_KILL_KMH:
			NoiseBus.emit_kind(global_position, "hit")
			Sfx.play("thud", global_position + Vector3.UP, 4.0, 0.8)
			die(car.linear_velocity * 1.1 + Vector3.UP * hs * 0.3)
		else:
			var away: Vector3 = global_position - car.global_position
			away.y = 0
			velocity += away.normalized() * maxf(hs, 3.0)
			hp -= 10.0
			_react(away.normalized(), 1.0)
			_stagger = 0.8
			state = State.STAGGER
			Sfx.play("thud", global_position + Vector3.UP, -2.0)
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
	c.global_transform = _body.global_transform.orthonormalized()
	c.linear_velocity = velocity * 0.5 + impulse
	c.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-1.5, 1.5), randf_range(-3, 3)) + Vector3(impulse.z, 0, -impulse.x) * 0.6
	queue_free()

# ---------------------------------------------------------------- body + animation
func _set_crawl_collision() -> void:
	_shape.height = 0.6
	_shape.radius = 0.3
	_col.position.y = 0.3

func _process(dt: float) -> void:
	if _body == null:
		return
	# body pose: standing, crawling (face down, head forward) or knocked down (on its back)
	var rot_x := 0.0
	var pos := Vector3.ZERO
	if state == State.DOWN:
		rot_x = deg_to_rad(82)
		pos = Vector3(0, 0.22, -0.35)
	elif legs_broken and state != State.STAGGER:
		rot_x = -deg_to_rad(80)
		pos = Vector3(0, 0.28, 0.5)
	var k := 1.0 - exp(-dt * 12.0)
	_body.rotation.x = lerp_angle(_body.rotation.x, rot_x, k)
	_body.position = _body.position.lerp(pos, k)
	for i in _arms.size():
		_arms[i].rotation.x = lerp_angle(_arms[i].rotation.x, _arm_target[i], 1.0 - exp(-dt * 10.0))
	# flinch spring
	_flinch_vel += (-_flinch_rot * 160.0 - _flinch_vel * 13.0) * dt
	_flinch_rot += _flinch_vel * dt
	_flinch.rotation = _flinch_rot
	# hit flash
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - dt * 8.0)
		for m in _mats:
			m.emission_energy_multiplier = _flash * 2.5

func _build_body() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_flinch = Node3D.new()
	_flinch.name = "Flinch"
	_visual.add_child(_flinch)
	_body = Node3D.new()
	_body.name = "Body"
	_body.scale = Vector3.ONE * t.height
	_flinch.add_child(_body)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = t.skin
	skin.roughness = 0.9
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = t.cloth
	cloth.roughness = 0.95
	for m in [skin, cloth]:
		m.emission_enabled = true
		m.emission = Color(1.0, 0.35, 0.3)
		m.emission_energy_multiplier = 0.0
		_mats.append(m)
	var hitbox := Area3D.new()
	hitbox.name = "Hitbox"
	hitbox.collision_layer = Layers.HITBOX
	hitbox.collision_mask = 0
	hitbox.monitoring = false
	hitbox.set_meta("infected", self)
	hitbox.set_meta("parts", PART_NAMES)
	_body.add_child(hitbox)
	# order matches PART_NAMES: head, torso, arm L, arm R, leg L, leg R
	_part(_body, hitbox, "sphere", Vector3(0.16, 0, 0), Vector3(0, 1.6, 0), Vector3.ZERO, skin)
	_part(_body, hitbox, "box", Vector3(0.44, 0.6, 0.26), Vector3(0, 1.17, 0), Vector3.ZERO, cloth)
	if kind == "raider":
		_arm_target = [deg_to_rad(12), deg_to_rad(35)]
	for sx in [-0.29, 0.29]:
		var arm := Node3D.new()
		arm.position = Vector3(sx, 1.42, 0)
		arm.rotation.x = _arm_target[0 if sx < 0 else 1]
		_body.add_child(arm)
		_arms.append(arm)
		_part(arm, hitbox, "box", Vector3(0.11, 0.6, 0.11), Vector3(0, -0.28, 0), Vector3.ZERO, skin)
	for sx in [-0.12, 0.12]:
		_part(_body, hitbox, "box", Vector3(0.16, 0.86, 0.16), Vector3(sx, 0.43, 0), Vector3.ZERO, cloth)
	if kind == "raider":
		# a bat in the right hand and a scarf over the face
		var wood := StandardMaterial3D.new()
		wood.albedo_color = Color(0.5, 0.36, 0.22)
		var bat := _mesh(_arms[1], "box", Vector3(0.07, 0.75, 0.07), Vector3(0, -0.75, -0.2), wood, Vector3(-1.2, 0, 0))
		bat.name = "Bat"
		var scarf := StandardMaterial3D.new()
		scarf.albedo_color = Color(0.62, 0.15, 0.12)
		_mesh(_body, "box", Vector3(0.3, 0.12, 0.06), Vector3(0, 1.53, -0.15), scarf)
	if kind == "watcher":
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(1, 1, 0.92)
		em.emission_enabled = true
		em.emission = Color(1, 1, 0.85)
		em.emission_energy_multiplier = 1.4
		for sx in [-0.06, 0.06]:
			_mesh(_body, "sphere", Vector3(0.04, 0, 0), Vector3(sx, 1.63, -0.14), em)
	elif kind == "runner":
		var band := StandardMaterial3D.new()
		band.albedo_color = Color(0.05, 0.05, 0.05)
		_mesh(_body, "box", Vector3(0.3, 0.07, 0.05), Vector3(0, 1.63, -0.14), band)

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
	var holder := RemoteTransform3D.new()
	parent.add_child(holder)
	holder.position = pos
	holder.rotation = rot
	hitbox.add_child(cs)
	holder.remote_path = holder.get_path_to(cs)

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
