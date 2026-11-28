extends Node3D
## Step 2 test scene: the arena + a town block with infected. You start on foot next
## to the Rig. Walk, fight, or get in (Square/X or E at the driver's door) and drive.

const DRIVER_DOOR := Vector3(-1.35, 0.0, -0.3)   # car-local, driver side (left)
const ENTER_RANGE := 2.2
const INTERACT_RANGE := 2.6

var car: RaycastVehicle
var cam: ChaseCamera
var hud: Hud
var arena: Arena
var town: Town
var player: PlayerFP
var sun: DirectionalLight3D
var on_foot := true
var _engine_noise_t := 0.0
var _respawn_t := 0.0

func _ready() -> void:
	_build_environment()
	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)
	town = Town.new()
	town.name = "Town"
	add_child(town)
	town.bake_nav()

	car = RaycastVehicle.new()
	car.name = "Rig"
	car.add_to_group("vehicles")
	# parked at the start, facing the town (Godot cars face -Z)
	car.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.0, -15))
	add_child(car)

	player = PlayerFP.new()
	player.name = "Player"
	player.add_to_group("player")
	player.transform = Transform3D(Basis.IDENTITY, Vector3(-2.6, 0.05, -14))
	add_child(player)
	player.died.connect(func(): _respawn_t = 3.0)

	cam = ChaseCamera.new()
	cam.target = car
	cam.far = 1500.0
	add_child(cam)

	hud = Hud.new()
	hud.car = car
	hud.player = player
	add_child(hud)
	hud.reset_props_pressed.connect(arena.reset_props)
	player.damaged.connect(hud.flash_damage)
	_set_on_foot(true)

func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.38, 0.6, 0.86)
	sm.sky_horizon_color = Color(0.8, 0.87, 0.93)
	sm.sky_energy_multiplier = 0.8
	sm.ground_horizon_color = Color(0.89, 0.94, 0.98)
	sm.ground_bottom_color = Color(0.75, 0.78, 0.8)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# neutral ambient + no sky reflections: honest greys for the grey-box stage
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.88, 0.9)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.8, 0.87, 0.93)
	env.fog_density = 0.0015
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.light_color = Color(1, 0.96, 0.88)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	sun.rotation_degrees = Vector3(-52, -35, 0)
	add_child(sun)

# ---------------------------------------------------------------- mode switching
func _set_on_foot(foot: bool) -> void:
	on_foot = foot
	hud.on_foot = foot
	player.active = foot
	player.visible = foot
	player.process_mode = Node.PROCESS_MODE_INHERIT if foot else Node.PROCESS_MODE_DISABLED
	player.get_child(0).disabled = not foot   # the capsule
	if foot:
		player.cam.make_current()
		car.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	else:
		cam.snap()
		cam.make_current()
	_update_mouse()

func _update_mouse() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if (on_foot and not hud.panel_open()) else Input.MOUSE_MODE_VISIBLE

## Get in: player within reach of the driver's door.
func near_driver_door() -> bool:
	var door_world: Vector3 = car.global_transform * DRIVER_DOOR
	return player.global_position.distance_to(door_world) < ENTER_RANGE

func enter_car() -> void:
	_set_on_foot(false)

## Get out on the driver side, or the passenger side if something is in the way.
func exit_car() -> bool:
	var xf := car.global_transform
	var yaw := atan2(-xf.basis.z.x, -xf.basis.z.z)
	for side in [-1.6, 1.6]:
		var p: Vector3 = xf * Vector3(side, 0.0, -0.3)
		p.y = car.global_position.y - 0.4
		var params := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		params.shape = cap
		params.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.95, 0))
		params.collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS
		if get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty():
			player.global_transform = Transform3D(Basis(Vector3.UP, yaw + PI), p)
			player.velocity = Vector3.ZERO
			_set_on_foot(true)
			return true
	return false

## What the player is looking at that can be used (a door), or null.
func looked_at_door() -> Door:
	var from := player.eye_pos()
	var q := PhysicsRayQueryParameters3D.create(from, from + player.look_dir() * INTERACT_RANGE, Layers.WORLD, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider is Door:
		return hit.collider
	return null

# ---------------------------------------------------------------- loop
func _physics_process(dt: float) -> void:
	Controls.update_triggers()
	if on_foot:
		var inp := Controls.read_foot(dt)
		if hud.panel_open():
			inp.look = Vector2.ZERO
			inp.attack = false
		player.control(dt, inp)
	else:
		car.input = Controls.read_drive(dt)
		# the engine is loud, and louder the harder it revs
		_engine_noise_t -= dt
		if _engine_noise_t <= 0.0:
			_engine_noise_t = 0.25
			NoiseBus.emit(car.global_position, NoiseBus.engine_radius(car.rpm, car.throttle_applied), "engine")
	if car.jolt_kmh > 20.0:
		NoiseBus.emit_kind(car.global_position, "crash")

func _process(dt: float) -> void:
	if Input.is_action_just_pressed("menu"):
		hud.toggle_panel()
		_update_mouse()
	if Input.is_action_just_pressed("reset_props"):
		arena.reset_props()
	if on_foot and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not hud.panel_open() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_update_mouse()

	# interaction
	hud.prompt = ""
	if on_foot and player.alive:
		var door := looked_at_door()
		if door:
			hud.prompt = ("Close door" if door.is_open else "Open door") + "   [ Square / E ]"
			if Input.is_action_just_pressed("interact"):
				door.toggle()
		elif near_driver_door():
			hud.prompt = "Get in the Rig   [ Square / E ]"
			if Input.is_action_just_pressed("interact"):
				enter_car()
	elif not on_foot:
		if Input.is_action_just_pressed("interact"):
			exit_car()
		if Input.is_action_just_pressed("reset"):
			car.reset_car()
			cam.snap()
		if Input.is_action_just_pressed("camera"):
			cam.cycle()

	if car.global_position.y < -20.0:
		car.reset_car(true)
		cam.snap()
	if on_foot and player.global_position.y < -20.0:
		player.respawn()

	# death and respawn
	if not player.alive:
		_respawn_t -= dt
		if _respawn_t <= 0.0:
			player.respawn()

	# crash feedback (car) from the velocity jolt, calibrated in the prototype
	if not on_foot:
		if car.jolt_kmh > 6.0:
			var s := minf(1.0, (car.jolt_kmh - 6.0) / 50.0)
			cam.bump(s * 1.2)
			Controls.rumble(s * 0.6, s, 0.08 + s * 0.2)
		elif car.grounded_count > 0 and car.total_slip > 0.3:
			var r := minf(1.0, car.total_slip / 2.5) * 0.5
			Controls.rumble(r, r * 0.6, 0.07)
