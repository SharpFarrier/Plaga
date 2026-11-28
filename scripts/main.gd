extends Node3D
## Step 3 scene: the arena, a town block with infected, and the safe house by the start.
## A new game starts at 08:00 next to the Rig. Search cupboards, cars and bodies, keep fed
## and watered, keep the Rig fuelled, boil water at the stove, and get home before dark:
## the cold wakes the infected. Sleep in the safe house bed to skip the night and save.
## Die and your pockets drop as a bag where you fell; you wake up in the safe house.

const DRIVER_DOOR := Vector3(-1.35, 0.0, -0.3)   # car-local, driver side (left)
const ENTER_RANGE := 2.2
const INTERACT_RANGE := 2.6
const BOOT := Vector3(0.0, 0.0, 2.65)               # car-local, behind the Rig
const BOOT_RANGE := 1.7
const LOOT_RANGE := 2.3
const SEARCH_NOISE_EVERY := 0.7

var car: RaycastVehicle
var cam: ChaseCamera
var hud: Hud
var arena: Arena
var town: Town
var safe_house: SafeHouse
var env: Environment
var sky_mat: ProceduralSkyMaterial
var loaded_save := false
var _sleeping := false
var player: PlayerFP
var sun: DirectionalLight3D
var on_foot := true
var _engine_noise_t := 0.0
var _respawn_t := 0.0
var inv_ui: InventoryUI
var _ui_closed_frame := -10
var _search: Lootable = null
var _search_t := 0.0
var _search_noise_t := 0.0

func _ready() -> void:
	_build_environment()
	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)
	town = Town.new()
	town.name = "Town"
	add_child(town)
	town.bake_nav()
	safe_house = SafeHouse.new()
	safe_house.name = "SafeHouse"
	add_child(safe_house)

	car = RaycastVehicle.new()
	car.name = "Rig"
	car.add_to_group("vehicles")
	# parked at the start, facing the town (Godot cars face -Z)
	car.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.0, -15))
	car.uses_fuel = true
	add_child(car)

	player = PlayerFP.new()
	player.name = "Player"
	player.add_to_group("player")
	player.transform = Transform3D(Basis.IDENTITY, Vector3(-2.6, 0.05, -14))
	add_child(player)
	player.died.connect(_on_player_died)
	player.spawn_xf = safe_house.wake_transform()   # you wake up in the safe house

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
	inv_ui = InventoryUI.new()
	hud.get_child(0).add_child(inv_ui)
	hud.new_game_pressed.connect(new_game)
	inv_ui.closed.connect(func():
		_ui_closed_frame = Engine.get_process_frames()
		_update_mouse())
	_set_on_foot(true)
	Clock.reset()
	loaded_save = SaveGame.load_into(self)
	if loaded_save:
		hud.toast("Day %d, %s. Welcome back." % [Clock.day, Clock.time_text()])
	Clock.running = true
	_update_light()

func _exit_tree() -> void:
	Clock.running = false

func new_game() -> void:
	SaveGame.erase()
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()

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
	self.env = env
	sky_mat = sm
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
	car.engine_on = not foot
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
	var free := hud.panel_open() or (inv_ui != null and inv_ui.is_open())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if (on_foot and not free) else Input.MOUSE_MODE_VISIBLE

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

## Pockets drop as a bag where you died; the backpack and the Rig are untouched.
func _on_player_died() -> void:
	_respawn_t = 3.0
	inv_ui.close()
	Lootable.drop_bag(self, player.global_position + Vector3(0, 0.02, 0), player.pockets)

# ---------------------------------------------------------------- day and night
const DAY_SKY_TOP := Color(0.38, 0.6, 0.86)
const DAY_SKY_HOR := Color(0.8, 0.87, 0.93)
const NIGHT_SKY_TOP := Color(0.03, 0.05, 0.11)
const NIGHT_SKY_HOR := Color(0.1, 0.13, 0.2)
const DUSK := Color(1.0, 0.62, 0.38)

func _update_light() -> void:
	var n := Clock.night()
	var h := Clock.sun_height()
	# dusk and dawn glow: strongest when the sun is near the horizon and it's half dark
	var glow := clampf(1.0 - absf(n - 0.5) * 2.0, 0.0, 1.0)
	if n < 0.6:
		var elev := maxf(asin(clampf(h, -1.0, 1.0)), deg_to_rad(6.0))
		var az := (Clock.hour - 12.0) / 12.0 * PI
		sun.rotation = Vector3(-elev, -az - PI / 2.0, 0)
		sun.light_color = Color(1, 0.96, 0.88).lerp(DUSK, glow)
	else:
		sun.rotation = Vector3(deg_to_rad(-40), deg_to_rad(30), 0)   # the moon
		sun.light_color = Color(0.6, 0.7, 1.0)
	sun.light_energy = lerpf(1.0, 0.14, n)
	env.ambient_light_energy = lerpf(0.55, 0.14, n)
	env.ambient_light_color = Color(0.86, 0.88, 0.9).lerp(Color(0.4, 0.47, 0.66), n)
	sky_mat.sky_top_color = DAY_SKY_TOP.lerp(NIGHT_SKY_TOP, n)
	sky_mat.sky_horizon_color = DAY_SKY_HOR.lerp(DUSK, glow * 0.6).lerp(NIGHT_SKY_HOR, n)
	sky_mat.ground_horizon_color = Color(0.89, 0.94, 0.98).lerp(NIGHT_SKY_HOR, n)
	sky_mat.ground_bottom_color = Color(0.75, 0.78, 0.8).lerp(Color(0.05, 0.06, 0.09), n)
	sky_mat.sky_energy_multiplier = lerpf(0.8, 0.35, n)
	env.fog_light_color = sky_mat.sky_horizon_color

# ---------------------------------------------------------------- safe house
func _looking_at(node: Node3D, reach: float) -> bool:
	var to := node.global_position - player.eye_pos()
	if to.length() > reach:
		return false
	var flat := Vector3(to.x, 0, to.z)
	return flat.length() < 0.8 or player.look_dir().dot(to.normalized()) > 0.6

## Infected hunting you nearby: no sleeping with those around.
func threats_near(radius := 20.0) -> int:
	var n := 0
	for inf in get_tree().get_nodes_in_group("infected"):
		if inf.is_alive() and (inf.state == Infected.State.CHASE or inf.state == Infected.State.SCREAM) \
				and inf.global_position.distance_to(player.global_position) < radius:
			n += 1
	return n

## Sleep until 07:00 (at night) or just rest (by day). Either way the game saves.
## Sleeping costs food and water (at half the waking rate) and heals you if you're fed.
func sleep() -> String:
	if threats_near() > 0:
		return "You can't sleep with infected hunting you."
	var hours := 0.0
	if Clock.can_sleep():
		hours = Clock.sleep_to_morning()
		var day_h := 24.0
		player.hunger = maxf(0.0, player.hunger - 100.0 / (1.5 * day_h) * hours * 0.5 * Tune.g("drain"))
		player.water = maxf(0.0, player.water - 100.0 / (0.75 * day_h) * hours * 0.5 * Tune.g("drain"))
		if player.hunger > 0.0 and player.water > 0.0:
			player.health = minf(100.0, player.health + hours * 4.0)
		player.sick = 0.0
	var ok := SaveGame.save(self)
	_update_light()
	if hours > 0.0:
		return "Day %d, %s. You slept %d hours.%s" % [Clock.day, Clock.time_text(), int(round(hours)), " Saved." if ok else " (Couldn't save!)"]
	return "Rested. Saved." if ok else "Couldn't save!"

func _do_sleep() -> void:
	_sleeping = true
	var night := Clock.can_sleep()
	if night:
		await hud.fade(1.0, 0.6)
	var msg := sleep()
	if night:
		await get_tree().create_timer(0.5).timeout
		hud.fade(0.0, 0.8)
	hud.toast(msg, 4.0)
	_sleeping = false

## The searchable thing you're looking at and close to, or null.
func looked_at_loot() -> Lootable:
	var eye := player.eye_pos()
	var dir := player.look_dir()
	var best: Lootable = null
	var best_dot := 0.72
	for l in get_tree().get_nodes_in_group("lootable"):
		var to: Vector3 = l.global_position - eye
		if to.length() > LOOT_RANGE:
			continue
		var d := dir.dot(to.normalized())
		if d > best_dot:
			best_dot = d
			best = l
	return best

func near_boot() -> bool:
	var boot: Vector3 = car.global_transform * BOOT
	var p := player.global_position
	return Vector2(p.x - boot.x, p.z - boot.z).length() < BOOT_RANGE

func open_loot(l: Lootable) -> void:
	l.searched = true
	inv_ui.open(player, l.inv)
	_update_mouse()

func open_boot() -> void:
	inv_ui.open(player, car.storage, car)
	_update_mouse()

func open_inventory() -> void:
	inv_ui.open(player)
	_update_mouse()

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
		if inv_ui.is_open():
			# frozen in place while rummaging; the world keeps going
			inp = {"move": Vector2.ZERO, "look": Vector2.ZERO, "sprint": false, "crouch_pressed": false,
				"jump": false, "attack": false, "shove": false, "throw": false}
		player.control(dt, inp)
	else:
		car.input = Controls.read_drive(dt)
		# the engine is loud, and louder the harder it revs
		_engine_noise_t -= dt
		if _engine_noise_t <= 0.0:
			_engine_noise_t = 0.25
			if car.fuel > 0.0:
				NoiseBus.emit(car.global_position, NoiseBus.engine_radius(car.rpm, car.throttle_applied), "engine")
	if car.jolt_kmh > 20.0:
		NoiseBus.emit_kind(car.global_position, "crash")

func _process(dt: float) -> void:
	var just_closed := Engine.get_process_frames() - _ui_closed_frame <= 1
	if Input.is_action_just_pressed("menu") and not inv_ui.is_open() and not just_closed:
		hud.toggle_panel()
		_update_mouse()
	if Input.is_action_just_pressed("reset_props"):
		arena.reset_props()
	if on_foot and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not hud.panel_open() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_update_mouse()

	# interaction
	var was_on_foot := on_foot
	hud.prompt = ""
	hud.progress = -1.0
	var searching := false
	if on_foot and player.alive and not inv_ui.is_open() and not just_closed:
		if Input.is_action_just_pressed("inventory"):
			open_inventory()
		elif Input.is_action_just_pressed("q_food"):
			player.quick_use("food")
		elif Input.is_action_just_pressed("q_water"):
			if not player.quick_use("water"):
				hud.toast("No clean water. Drink dirty water from the inventory (risky).")
		elif Input.is_action_just_pressed("q_bandage"):
			player.quick_use("bandage")
		if Input.is_action_just_pressed("torch"):
			player.set_torch(not player.torch_on)
		var door := looked_at_door()
		var loot := looked_at_loot() if door == null else null
		if door:
			hud.prompt = ("Close door" if door.is_open else "Open door") + "   [ Square / E ]"
			if Input.is_action_just_pressed("interact"):
				door.toggle()
		elif _looking_at(safe_house.stove, 2.0):
			var n := player.dirty_water_count()
			if n > 0:
				hud.prompt = "Boil dirty water (%d)   [ Square / E ]" % n
				if Input.is_action_just_pressed("interact"):
					player.start_boil()
			else:
				hud.prompt = "Stove: bring dirty water to boil"
		elif _looking_at(safe_house.bed, 2.2) and not _sleeping:
			hud.prompt = ("Sleep until morning (saves)" if Clock.can_sleep() else "Rest (saves). You can sleep from 19:00") + "   [ Square / E ]"
			if Input.is_action_just_pressed("interact"):
				_do_sleep()
		elif loot:
			if loot.searched:
				hud.prompt = "Open %s   [ Square / E ]" % loot.title().to_lower()
				if Input.is_action_just_pressed("interact"):
					open_loot(loot)
			else:
				hud.prompt = "Search %s   [ hold Square / E ]" % loot.title().to_lower()
				if Input.is_action_pressed("interact"):
					searching = true
					if _search != loot:
						_search = loot
						_search_t = 0.0
						_search_noise_t = 0.0
					_search_t += dt
					_search_noise_t -= dt
					if _search_noise_t <= 0.0:
						_search_noise_t = SEARCH_NOISE_EVERY
						player.make_noise("search")
					hud.progress = _search_t / loot.search_time
					if _search_t >= loot.search_time:
						open_loot(loot)
						searching = false
		elif near_driver_door():
			hud.prompt = "Get in the Rig   [ Square / E ]"
			if Input.is_action_just_pressed("interact"):
				enter_car()
		elif near_boot():
			hud.prompt = "Open the Rig's boot   [ Square / E ]"
			if Input.is_action_just_pressed("interact"):
				open_boot()
	if not searching:
		_search = null
		_search_t = 0.0
	if not player.using.is_empty():
		hud.progress = player.use_progress()
		hud.progress_label = "Boiling water" if player.using.get("action", "") == "boil" else "Using " + Items.info(player.using.id).name.to_lower()
	elif searching:
		hud.progress_label = "Searching"
	if not was_on_foot:
		if Input.is_action_just_pressed("interact"):
			exit_car()
		if Input.is_action_just_pressed("reset"):
			car.reset_car()
			cam.snap()
		if Input.is_action_just_pressed("camera"):
			cam.cycle()

	_update_light()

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
