extends Node3D
## The game. A new game starts in Larkfield at 08:00, next to the Rig, with Rafa.
##
## Step 3   search, eat and drink, boil water, sleep and save in the safe house; the
##          cold of the night wakes the infected.
## Step 4   leave the Rig alone and raiders may come for it (you'll see their truck).
##          Take it back from their camp, take their truck, or rebuild the junk wreck.
## Step 5   a second controller presses Options / Start to drop in: split screen. The
##          Outrider is theirs (or ride along in the Rig). Hold Options / Start to leave.
## Step 6   solo, Rafa (the local) follows you, fights with you and teaches the basics.
## Step 7   drive the Rig out of town to Marrow Bay (15 L of fuel, 2 hours). Each city
##          has its own safe house; what you leave behind stays where it was.
## Step 8   winter is coming (day 10). The radio in Marrow Bay's depot leads to Halvern,
##          where the prototype ends.
##
## Up to two local players live in `slots` (each: a player, a HUD, an inventory screen,
## a chase camera, an input source, and which vehicle seat they're in, if any).

const DRIVER_DOOR := Vector3(-1.35, 0.0, -0.3)      # vehicle-local
const PASSENGER_DOOR := Vector3(1.35, 0.0, -0.3)
const ENTER_RANGE := 2.2
const INTERACT_RANGE := 2.6
const BOOT := Vector3(0.0, 0.0, 2.65)
const BOOT_RANGE := 1.7
const LOOT_RANGE := 2.3
const SEARCH_NOISE_EVERY := 0.7
const TRAVEL_FUEL := 15.0
const TRAVEL_HOURS := 2.0
const TRAVEL_COUNTDOWN := 3.0
const REVIVE_TIME := 2.0
const CITIES := {"larkfield": "res://scripts/city_larkfield.gd", "marrow": "res://scripts/city_marrow.gd"}

class Slot:
	var idx := 0
	var player: PlayerFP
	var hud: Hud
	var inv_ui: InventoryUI
	var cam: ChaseCamera
	var inp: PlayerInput
	var vehicle: RaycastVehicle = null
	var seat := ""                    # "", "driver", "passenger"
	var search: Lootable = null
	var search_t := 0.0
	var search_noise_t := 0.0
	var hold_t := 0.0
	var hold_what := ""
	var respawn_t := 0.0
	var ui_closed_frame := -10
	var view: SubViewport = null
	var view_cam: Camera3D = null
	var snow: CPUParticles3D
	func on_foot() -> bool:
		return seat == ""
	func pos() -> Vector3:
		return vehicle.global_position if vehicle else player.global_position

var slots: Array = []
var city: City
var vehicles_node: Node3D
var car: RaycastVehicle                 # the Rig: the big truck you last drove
var outrider: RaycastVehicle
var companion: Companion
var story: Story
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var loaded_save := false
var city_states := {}                   # city id -> {loot, bags, junk}
var vehicle_records: Array = []         # your vehicles parked in other cities
var rng := RandomNumberGenerator.new()
var _sleeping := false
var _split: CanvasLayer = null
var _travel_t := 0.0
var _travel_to := ""
var _engine_noise_t := 0.0
var _start_prev := {}

# player 1 shortcuts (tests and older code use these)
var player: PlayerFP:
	get: return slots[0].player if slots.size() > 0 else null
var hud: Hud:
	get: return slots[0].hud if slots.size() > 0 else null
var inv_ui: InventoryUI:
	get: return slots[0].inv_ui if slots.size() > 0 else null
var cam: ChaseCamera:
	get: return slots[0].cam if slots.size() > 0 else null
var on_foot: bool:
	get: return slots[0].on_foot() if slots.size() > 0 else true
var safe_house: SafeHouse:
	get: return city.safe_house if city else null
var town: Town:
	get: return city.town if city else null
var arena: Arena:
	get: return city.arena if city else null
var raiders: Raiders:
	get: return city.raiders if city else null

func _ready() -> void:
	rng.randomize()
	_build_environment()
	vehicles_node = Node3D.new()
	vehicles_node.name = "Vehicles"
	add_child(vehicles_node)
	# player 2's controller unplugged: they leave
	Input.joy_connection_changed.connect(func(dev: int, connected: bool):
		if not connected and slots.size() == 2 and slots[1].inp.device == dev:
			remove_player2())
	story = Story.new()
	story.name = "Story"
	story.main = self
	add_child(story)
	_load_city("larkfield")
	car = _make_vehicle("rig", "rig_1", Transform3D(Basis.IDENTITY, Vector3(0, 1.0, -15)))
	outrider = _make_vehicle("outrider", "outrider_1", city.outrider_xf)
	outrider.fuel = 20.0
	var s := _add_slot(-1)
	s.player.transform = Transform3D(Basis.IDENTITY, Vector3(-2.6, 0.05, -14))
	if Companion.enabled:
		companion = Companion.new()
		companion.name = "Rafa"
		companion.leader = s.player
		add_child(companion)
		companion.global_position = Vector3(-3.8, 0.05, -11.5)
	Clock.reset()
	loaded_save = SaveGame.load_into(self)
	if loaded_save:
		toast_all("Day %d, %s, %s. Welcome back." % [Clock.day, Clock.time_text(), city.title])
	else:
		story.intro()
	Clock.running = true
	_update_light()

func _exit_tree() -> void:
	Clock.running = false
	if Controls.p2_device >= 0:
		Controls.set_p2_device(-1)

func new_game() -> void:
	SaveGame.erase()
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()

func _build_environment() -> void:
	env = Environment.new()
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.38, 0.6, 0.86)
	sky_mat.sky_horizon_color = Color(0.8, 0.87, 0.93)
	sky_mat.sky_energy_multiplier = 0.8
	sky_mat.ground_horizon_color = Color(0.89, 0.94, 0.98)
	sky_mat.ground_bottom_color = Color(0.75, 0.78, 0.8)
	sky.sky_material = sky_mat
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

# ---------------------------------------------------------------- cities
func _load_city(id: String) -> void:
	if city:
		remove_child(city)
		city.queue_free()
	city = load(CITIES[id]).new()
	city.name = "City"
	add_child(city)
	city.build(self)
	city.bake()
	if city_states.has(id):
		apply_city_state(city_states[id])
	# your vehicles parked here
	var keep: Array = []
	for r in vehicle_records:
		if r.city == id:
			var v := _vehicle_from_record(r)
			if r.uid == "outrider_1":
				outrider = v
		else:
			keep.append(r)
	vehicle_records = keep
	for s in slots:
		s.player.spawn_xf = city.safe_house.wake_transform()

## Everything about the current city worth remembering when you leave it.
func capture_city_state() -> Dictionary:
	var loot := {}
	var bags := []
	for l in get_tree().get_nodes_in_group("lootable"):
		if l.is_queued_for_deletion() or (l.kind != "bag" and not city.is_ancestor_of(l)):
			continue
		if l.kind == "body" or l.kind == "raider":
			continue
		if l.kind == "bag":
			bags.append({"pos": SaveGame._v3(l.global_position), "slots": SaveGame._inv(l.inv)})
		else:
			loot[l.key()] = {"searched": l.searched, "slots": SaveGame._inv(l.inv)}
	var st := {"loot": loot, "bags": bags}
	if city.junk:
		st["junk"] = {"have": city.junk.have.duplicate(), "restored": city.junk.restored}
	return st

func apply_city_state(st: Dictionary) -> void:
	var loot: Dictionary = st.get("loot", {})
	for l in get_tree().get_nodes_in_group("lootable"):
		if city.is_ancestor_of(l) and loot.has(l.key()):
			l.searched = bool(loot[l.key()].searched)
			SaveGame._fill(l.inv, loot[l.key()].slots)
	for b in st.get("bags", []):
		var tmp := Inventory.new(b.slots.size())
		SaveGame._fill(tmp, b.slots)
		Lootable.drop_bag(city, SaveGame._to_v3(b.pos), tmp)
	if city.junk and st.has("junk"):
		for k in st.junk.have:
			city.junk.have[k] = int(st.junk.have[k])
		if bool(st.junk.restored):
			city.junk.restored = true
			city.junk.queue_free()
			city.junk = null

# ---------------------------------------------------------------- vehicles
func _make_vehicle(kind: String, uid: String, xf: Transform3D) -> RaycastVehicle:
	var v := RaycastVehicle.new()
	v.configure(kind)
	v.uid = uid
	v.name = uid
	v.add_to_group("vehicles")
	v.transform = xf
	v.uses_fuel = true
	v.engine_on = false
	v.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	vehicles_node.add_child(v)
	return v

func vehicle_record(v: RaycastVehicle, city_id: String) -> Dictionary:
	return {"uid": v.uid, "role": v.role, "city": city_id, "pos": SaveGame._v3(v.global_position),
		"basis": SaveGame._basis(v.global_transform.basis), "fuel": v.fuel, "storage": SaveGame._inv(v.storage),
		"stolen": v.stolen, "is_rig": v == car}

func _vehicle_from_record(r: Dictionary) -> RaycastVehicle:
	var v := _make_vehicle(r.role, r.uid, Transform3D(SaveGame._to_basis(r.basis), SaveGame._to_v3(r.pos)))
	v.owned = true
	v.fuel = float(r.fuel)
	v.stolen = bool(r.get("stolen", false))
	SaveGame._fill(v.storage, r.storage)
	if bool(r.get("is_rig", false)):
		car = v
	return v

func owned_vehicles() -> Array:
	var out := []
	for v in vehicles_node.get_children():
		if v is RaycastVehicle and not v.is_queued_for_deletion():
			out.append(v)
	return out

func someone_in(v: RaycastVehicle) -> bool:
	for s in slots:
		if s.vehicle == v:
			return true
	return false

func driver_of(v: RaycastVehicle) -> Slot:
	for s in slots:
		if s.vehicle == v and s.seat == "driver":
			return s
	return null

## Where each local player is (in a vehicle: where the vehicle is).
func player_positions() -> Array:
	var out := []
	for s in slots:
		out.append(s.pos())
	return out

func slot_on_foot(i: int) -> bool:
	return i < slots.size() and slots[i].on_foot()

# ---------------------------------------------------------------- players
func _add_slot(device: int) -> Slot:
	var s := Slot.new()
	s.idx = slots.size()
	slots.append(s)
	s.inp = PlayerInput.new(device)
	s.player = PlayerFP.new()
	s.player.name = "Player" if s.idx == 0 else "Player%d" % (s.idx + 1)
	s.player.pad_device = device
	s.player.add_to_group("player")
	add_child(s.player)
	s.player.spawn_xf = city.safe_house.wake_transform()
	s.player.died.connect(func(): _on_player_died(s))
	s.cam = ChaseCamera.new()
	s.cam.target = car
	s.cam.far = 1500.0
	add_child(s.cam)
	s.hud = Hud.new()
	s.hud.player = s.player
	s.hud.game = self
	s.hud.slot_index = s.idx
	s.hud.drive_cam = s.cam
	add_child(s.hud)
	if s.idx == 0:
		s.hud.reset_props_pressed.connect(func(): if arena: arena.reset_props())
		s.hud.new_game_pressed.connect(new_game)
		s.hud.p2_pressed.connect(func():
			if slots.size() == 1:
				var pads := Input.get_connected_joypads()
				if pads.size() > 0:
					add_player2(pads[-1])
				else:
					s.hud.toast("Connect a second controller first."))
	s.player.damaged.connect(s.hud.flash_damage)
	s.inv_ui = InventoryUI.new()
	s.inv_ui.pad_device = device
	s.inv_ui.keyboard = device < 0
	s.hud.get_child(0).add_child(s.inv_ui)
	s.inv_ui.closed.connect(func():
		s.ui_closed_frame = Engine.get_process_frames()
		_update_mouse())
	s.snow = _make_snow()
	add_child(s.snow)
	_set_seat(s, null, "")
	return s

func _make_snow() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 700
	p.lifetime = 4.0
	p.emitting = false
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(22, 1, 22)
	p.direction = Vector3(0.2, -1, 0.1)
	p.spread = 12.0
	p.gravity = Vector3(0, -1.2, 0)
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 3.5
	var qm := QuadMesh.new()
	qm.size = Vector2(0.11, 0.11)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.9)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.material = m
	p.mesh = qm
	return p

## Player 2 drops in on controller `pad`.
func add_player2(pad: int) -> void:
	if slots.size() >= 2:
		return
	Controls.set_p2_device(pad)
	slots[0].inv_ui.pad_device = Controls.pad_id() if Controls.pad_id() >= 0 else 99
	var s := _add_slot(pad)
	var p1: Slot = slots[0]
	s.player.global_position = p1.pos() + Vector3(1.5, 0.05, 1.5)
	if not p1.on_foot():
		s.player.global_position = p1.vehicle.global_position + Vector3(0, -0.5, 0)
		_set_seat(s, p1.vehicle, "passenger")
	if companion:
		companion.go_away(city.safe_house.wake_transform().origin + Vector3(1.5, 0, 1.0))
	_enter_split()
	toast_all("Player 2 joined. %sHold Options / Start to leave." % ("Rafa heads back to the safe house. " if companion else ""), 5.0)

func remove_player2() -> void:
	if slots.size() < 2:
		return
	var s: Slot = slots[1]
	if s.vehicle:
		exit_vehicle(s)
	# leave their things where they stood
	var all := Inventory.new(16)
	for inv in [s.player.pockets, s.player.backpack]:
		for st in inv.stacks():
			all.add(st.id, st.n)
	if not all.is_empty():
		Lootable.drop_bag(city, s.player.global_position + Vector3(0, 0.02, 0), all)
	_exit_split()
	slots.remove_at(1)
	s.inv_ui.close()
	s.hud.queue_free()
	s.cam.queue_free()
	s.snow.queue_free()
	s.player.queue_free()
	Controls.set_p2_device(-1)
	slots[0].inv_ui.pad_device = -1
	if companion:
		companion.come_back(slots[0].player.global_position + Vector3(1.5, 0.05, 1.5))
	toast_all("Player 2 left. Their things are in a bag where they stood.", 4.0)

func _on_player_died(s: Slot) -> void:
	s.respawn_t = 3.0
	s.inv_ui.close()
	Lootable.drop_bag(city, s.player.global_position + Vector3(0, 0.02, 0), s.player.pockets)

func toast_all(text: String, seconds := 3.0) -> void:
	for s in slots:
		s.hud.toast(text, seconds)

# ---------------------------------------------------------------- seats
func _set_seat(s: Slot, v: RaycastVehicle, seat: String) -> void:
	var old := s.vehicle
	s.vehicle = v
	s.seat = seat
	var foot := seat == ""
	var p := s.player
	p.active = foot
	p.visible = foot
	p.process_mode = Node.PROCESS_MODE_INHERIT if foot else Node.PROCESS_MODE_DISABLED
	p.get_child(0).disabled = not foot   # the capsule
	s.hud.on_foot = foot
	s.hud.seat = seat
	s.hud.car = v if v else car
	if v:
		s.cam.target = v
		s.cam.snap()
		if seat == "driver":
			v.engine_on = true
	if old and old != v and driver_of(old) == null and not old.ai:
		old.engine_on = false
		old.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	if s.idx == 0 and companion:
		if v and companion.state != Companion.State.AWAY and companion.state != Companion.State.DOWNED \
				and companion.global_position.distance_to(v.global_position) < 30.0:
			companion.board(v)
		elif not v and companion.state == Companion.State.RIDING and old:
			companion.unboard(old.global_transform * Vector3(1.6, -0.5, 0.8))
	_update_cameras()
	_update_mouse()

## Get into a vehicle seat. Taking someone else's truck makes it yours; driving a big
## truck makes it your Rig.
func enter(s: Slot, v: RaycastVehicle, seat: String) -> void:
	if seat == "driver":
		v.ai = false
		if not v.owned:
			v.owned = true
			v.uses_fuel = true
			if v.get_parent() != vehicles_node:
				v.reparent(vehicles_node)
			if v.uid == "" or v.uid.begins_with("raider_"):
				v.uid = "raider_%d" % Time.get_ticks_usec()
			toast_all("You took the raiders' truck. It's yours now.", 4.0)
		if v.stolen:
			v.stolen = false
			toast_all("You took the Rig back!", 4.0)
		if v.is_rig_class() and v != car:
			car = v
			for o in slots:
				if o.on_foot():
					o.hud.car = car
	_set_seat(s, v, seat)

## Player 1 gets in the Rig (tests and the old API).
func enter_car() -> void:
	enter(slots[0], car, "driver")

func exit_car() -> bool:
	return exit_vehicle(slots[0])

## Get out on your side, or the other side if something is in the way.
func exit_vehicle(s: Slot) -> bool:
	var v := s.vehicle
	if v == null:
		return false
	var xf := v.global_transform
	var yaw := atan2(-xf.basis.z.x, -xf.basis.z.z)
	var sides := [-1.6, 1.6] if s.seat == "driver" else [1.6, -1.6]
	for side in sides:
		var p: Vector3 = xf * Vector3(side, 0.0, -0.3)
		p.y = v.global_position.y - 0.4
		var params := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		params.shape = cap
		params.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.95, 0))
		params.collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS
		if get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty():
			s.player.global_transform = Transform3D(Basis(Vector3.UP, yaw + PI), p)
			s.player.velocity = Vector3.ZERO
			_set_seat(s, null, "")
			return true
	return false

## Player 1 within reach of the Rig's driver door.
func near_driver_door() -> bool:
	return player.global_position.distance_to(car.global_transform * DRIVER_DOOR) < ENTER_RANGE

## The nearest door this player could use: {v, seat} or {}.
func door_for(s: Slot) -> Dictionary:
	var best := {}
	var bd := ENTER_RANGE
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v.ai or not v.is_inside_tree():
			continue
		var drv := driver_of(v)
		for seat in ["driver", "passenger"]:
			var at: Vector3 = v.global_transform * (DRIVER_DOOR if seat == "driver" else PASSENGER_DOOR)
			var d := s.player.global_position.distance_to(at)
			if d >= bd:
				continue
			if seat == "driver" and drv == null:
				best = {"v": v, "seat": "driver"}
				bd = d
			elif seat == "passenger" or drv != null:
				if v.owned:
					best = {"v": v, "seat": "passenger"}
					bd = d
	return best

## Player 1 near the boot of one of your vehicles (the Rig first).
func near_boot() -> bool:
	return boot_for(slots[0]) != null

func boot_for(s: Slot) -> RaycastVehicle:
	var cands := [car] + owned_vehicles()
	for v in cands:
		if v == null or not is_instance_valid(v) or not v.owned:
			continue
		var b: Vector3 = v.global_transform * BOOT
		var p := s.player.global_position
		if Vector2(p.x - b.x, p.z - b.z).length() < BOOT_RANGE:
			return v
	return null

func open_loot(l: Lootable, s: Slot = null) -> void:
	if s == null:
		s = slots[0]
	l.searched = true
	s.inv_ui.open(s.player, l.inv)
	_update_mouse()

func open_boot(v: RaycastVehicle = null, s: Slot = null) -> void:
	if s == null:
		s = slots[0]
	if v == null:
		v = boot_for(s) if boot_for(s) else car
	s.inv_ui.open(s.player, v.storage, v)
	_update_mouse()

func open_inventory(s: Slot = null) -> void:
	if s == null:
		s = slots[0]
	s.inv_ui.open(s.player)
	_update_mouse()

# ---------------------------------------------------------------- cameras + split screen
func _update_cameras() -> void:
	if _split:
		return
	if slots.is_empty():
		return
	var s: Slot = slots[0]
	if s.on_foot():
		s.player.cam.make_current()
	else:
		s.cam.snap()
		s.cam.make_current()

func _update_mouse() -> void:
	if DisplayServer.get_name() == "headless" or slots.is_empty():
		return
	var s: Slot = slots[0]
	var free := s.hud.panel_open() or s.inv_ui.is_open()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if (s.on_foot() and not free) else Input.MOUSE_MODE_VISIBLE

## Two players: the screen splits top and bottom. Each half has its own view and HUD.
func _enter_split() -> void:
	if _split:
		return
	_split = CanvasLayer.new()
	_split.name = "Split"
	_split.layer = 0
	add_child(_split)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 3)
	_split.add_child(box)
	for s in slots:
		var c := SubViewportContainer.new()
		c.stretch = true
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(c)
		var vp := SubViewport.new()
		vp.audio_listener_enable_3d = s.idx == 0
		c.add_child(vp)
		var pc := Camera3D.new()
		pc.near = 0.05
		pc.far = 1500.0
		vp.add_child(pc)
		pc.current = true
		s.view = vp
		s.view_cam = pc
		s.hud.reparent(vp)
		s.hud.view_cam = pc
	get_viewport().disable_3d = true

func _exit_split() -> void:
	if _split == null:
		return
	for s in slots:
		s.hud.reparent(self)
		s.hud.view_cam = null
		s.view = null
		s.view_cam = null
	_split.queue_free()
	_split = null
	get_viewport().disable_3d = false
	_update_cameras()

func _sync_split() -> void:
	if _split == null:
		return
	var root_aspect := get_viewport().get_visible_rect().size.aspect()
	for s in slots:
		if s.view_cam == null:
			continue
		var src: Camera3D = s.player.cam if s.on_foot() else s.cam
		s.view_cam.global_transform = src.global_transform
		var sz: Vector2 = s.view.size
		var aspect := sz.x / maxf(sz.y, 1.0)
		if s.on_foot():
			s.view_cam.fov = minf(src.fov, rad_to_deg(2.0 * atan(tan(deg_to_rad(50.0)) / aspect)))
		else:
			s.view_cam.fov = src.fov - ChaseCamera.base_fov(root_aspect) + ChaseCamera.base_fov(aspect)

func _check_join() -> void:
	if slots.size() == 1:
		for id in Input.get_connected_joypads():
			var down := Input.is_joy_button_pressed(id, JOY_BUTTON_START)
			var was: bool = _start_prev.get(id, false)
			_start_prev[id] = down
			if down and not was and id != Controls.pad_id():
				add_player2(id)
				return
	elif slots.size() == 2:
		var s: Slot = slots[1]
		if s.inp.start_held > 1.5:
			remove_player2()

# ---------------------------------------------------------------- day, night, winter
const DAY_SKY_TOP := Color(0.38, 0.6, 0.86)
const DAY_SKY_HOR := Color(0.8, 0.87, 0.93)
const NIGHT_SKY_TOP := Color(0.03, 0.05, 0.11)
const NIGHT_SKY_HOR := Color(0.1, 0.13, 0.2)
const DUSK := Color(1.0, 0.62, 0.38)
const SNOW_SKY := Color(0.78, 0.8, 0.84)

func _update_light() -> void:
	var n := Clock.night()
	var h := Clock.sun_height()
	var cold := Clock.cold()
	var glow := clampf(1.0 - absf(n - 0.5) * 2.0, 0.0, 1.0)
	if n < 0.6:
		var elev := maxf(asin(clampf(h, -1.0, 1.0)), deg_to_rad(6.0))
		var az := (Clock.hour - 12.0) / 12.0 * PI
		sun.rotation = Vector3(-elev, -az - PI / 2.0, 0)
		sun.light_color = Color(1, 0.96, 0.88).lerp(DUSK, glow).lerp(Color(0.85, 0.9, 1.0), cold * 0.6)
	else:
		sun.rotation = Vector3(deg_to_rad(-40), deg_to_rad(30), 0)   # the moon
		sun.light_color = Color(0.6, 0.7, 1.0)
	sun.light_energy = lerpf(1.0 - cold * 0.3, 0.14, n)
	env.ambient_light_energy = lerpf(0.55, 0.14, n)
	env.ambient_light_color = Color(0.86, 0.88, 0.9).lerp(Color(0.4, 0.47, 0.66), n)
	var top := DAY_SKY_TOP.lerp(SNOW_SKY, cold * 0.8)
	var hor := DAY_SKY_HOR.lerp(SNOW_SKY, cold * 0.6)
	sky_mat.sky_top_color = top.lerp(NIGHT_SKY_TOP, n)
	sky_mat.sky_horizon_color = hor.lerp(DUSK, glow * 0.6 * (1.0 - cold)).lerp(NIGHT_SKY_HOR, n)
	sky_mat.ground_horizon_color = Color(0.89, 0.94, 0.98).lerp(NIGHT_SKY_HOR, n)
	sky_mat.ground_bottom_color = Color(0.75, 0.78, 0.8).lerp(Color(0.05, 0.06, 0.09), n)
	sky_mat.sky_energy_multiplier = lerpf(0.8, 0.35, n)
	env.fog_light_color = sky_mat.sky_horizon_color
	env.fog_density = 0.0015 + cold * 0.006

func _update_snow() -> void:
	var cold := Clock.cold()
	for s in slots:
		s.snow.emitting = cold > 0.4
		s.snow.global_position = s.pos() + Vector3(0, 9, 0)

## Winter's first day: a wave of them comes out of the cold, around you.
func spawn_wave() -> void:
	var at: Vector3 = slots[0].pos()
	for i in 10:
		var a := rng.randf() * TAU
		var d := rng.randf_range(35.0, 60.0)
		var inf := Infected.new()
		inf.kind = "runner" if i % 3 == 0 else "shambler"
		city.add_child(inf)
		inf.global_position = at + Vector3(cos(a) * d, 0.1, sin(a) * d)
		inf.state = Infected.State.INVESTIGATE
		inf.target_pos = at

# ---------------------------------------------------------------- safe house
func _looking_at(s: Slot, node: Node3D, reach: float, offset := Vector3.ZERO) -> bool:
	var to := node.global_position + offset - s.player.eye_pos()
	if to.length() > reach:
		return false
	var flat := Vector3(to.x, 0, to.z)
	return flat.length() < 0.8 or s.player.look_dir().dot(to.normalized()) > 0.6

## Infected (or raiders) hunting anyone nearby: no sleeping with those around.
func threats_near(radius := 20.0) -> int:
	var n := 0
	for inf in get_tree().get_nodes_in_group("infected"):
		if not (inf.is_alive() and (inf.state == Infected.State.CHASE or inf.state == Infected.State.SCREAM)):
			continue
		for s in slots:
			if inf.global_position.distance_to(s.pos()) < radius:
				n += 1
				break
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
		for s in slots:
			var p: PlayerFP = s.player
			p.hunger = maxf(0.0, p.hunger - 100.0 / (1.5 * day_h) * hours * 0.5 * Tune.g("drain"))
			p.water = maxf(0.0, p.water - 100.0 / (0.75 * day_h) * hours * 0.5 * Tune.g("drain"))
			if p.hunger > 0.0 and p.water > 0.0:
				p.health = minf(100.0, p.health + hours * 4.0)
			p.sick = 0.0
		if companion and companion.state == Companion.State.DOWNED:
			companion.revive()
	var ok := SaveGame.save(self)
	_update_light()
	if hours > 0.0:
		return "Day %d, %s. You slept %d hours.%s" % [Clock.day, Clock.time_text(), int(round(hours)), " Saved." if ok else " (Couldn't save!)"]
	return "Rested. Saved." if ok else "Couldn't save!"

func _do_sleep() -> void:
	_sleeping = true
	var night := Clock.can_sleep()
	if night:
		for s in slots:
			s.hud.fade(1.0, 0.6)
		await get_tree().create_timer(0.6).timeout
	var msg := sleep()
	if night:
		await get_tree().create_timer(0.5).timeout
		for s in slots:
			s.hud.fade(0.0, 0.8)
	toast_all(msg, 4.0)
	_sleeping = false

## The searchable thing player 1 (or slot s) is looking at and close to, or null.
func looked_at_loot(s: Slot = null) -> Lootable:
	if s == null:
		s = slots[0]
	var eye := s.player.eye_pos()
	var dir := s.player.look_dir()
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

func looked_at_door(s: Slot = null) -> Door:
	if s == null:
		s = slots[0]
	var from := s.player.eye_pos()
	var q := PhysicsRayQueryParameters3D.create(from, from + s.player.look_dir() * INTERACT_RANGE, Layers.WORLD, [s.player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider is Door:
		return hit.collider
	return null

# ---------------------------------------------------------------- travel (step 7) and the ending (step 8)
func _check_exits(dt: float) -> void:
	var any := false
	for e in city.exits:
		if e.flag != "" and not story.has(e.flag):
			continue
		var at: Vector3 = e.pos
		for s in slots:
			var p: Vector3 = s.pos()
			if Vector2(p.x - at.x, p.z - at.z).length() > e.radius:
				continue
			if e.to == "halvern" and story.has("ended"):
				s.hud.prompt = "Halvern is behind you now."
				continue
			if s.on_foot():
				s.hud.prompt = "%s is too far to walk. You need the Rig." % e.label
				continue
			var v: RaycastVehicle = s.vehicle
			if not v.is_rig_class():
				s.hud.prompt = "The %s can't carry enough. Take the Rig." % v.display_name.trim_prefix("The ")
				continue
			if v.fuel < TRAVEL_FUEL:
				s.hud.prompt = "Not enough fuel to reach %s (need %d L)" % [e.label, int(TRAVEL_FUEL)]
				continue
			if s.seat != "driver":
				continue
			any = true
			if _travel_to != e.to:
				_travel_to = e.to
				_travel_t = TRAVEL_COUNTDOWN
			_travel_t -= dt
			for o in slots:
				o.hud.prompt = "Leaving for %s in %d…   (drive out of the zone to stay)" % [e.label, int(ceil(_travel_t))]
			if _travel_t <= 0.0:
				_travel_to = ""
				if e.to == "halvern":
					story.ending(rng)
				else:
					travel(e.to)
				return
	if not any:
		_travel_to = ""

## Drive to another city: everyone comes along in the vehicles you're in.
func travel(to: String) -> void:
	var movers: Array = []
	var lead: RaycastVehicle = null
	for s in slots:
		if s.vehicle and not movers.has(s.vehicle):
			movers.append(s.vehicle)
			if s.seat == "driver" and s.vehicle.is_rig_class() and lead == null:
				lead = s.vehicle
	if lead == null:
		return
	lead.fuel -= TRAVEL_FUEL
	for s in slots:
		if s.on_foot():
			s.player.global_position = lead.global_position
			_set_seat(s, lead, "passenger")
	var from := city.id
	city_states[from] = capture_city_state()
	for v in owned_vehicles():
		if not movers.has(v):
			vehicle_records.append(vehicle_record(v, from))
			if v == outrider:
				outrider = null
			vehicles_node.remove_child(v)
			v.queue_free()
	_load_city(to)
	var base: Transform3D = city.arrive.get(from, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	var i := 0
	for v in movers:
		var xf := base
		xf.origin += base.basis.x * (4.5 * i)
		PhysicsServer3D.body_set_state(v.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
		v.global_transform = xf
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
		v.spawn_transform = xf
		i += 1
	for s in slots:
		s.player.global_position = s.pos()
		s.cam.snap()
	if companion and companion.state != Companion.State.RIDING and companion.state != Companion.State.AWAY:
		companion.global_position = base.origin + base.basis.x * -3.0
	if companion and companion.state == Companion.State.AWAY:
		companion.go_away(city.safe_house.wake_transform().origin + Vector3(1.5, 0, 1.0))
	Clock.advance_hours(TRAVEL_HOURS)
	SaveGame.save(self)
	_update_light()
	toast_all("%s. Day %d, %s. Saved." % [city.title, Clock.day, Clock.time_text()], 5.0)

# ---------------------------------------------------------------- loop
func _physics_process(dt: float) -> void:
	Controls.update_triggers()
	for s in slots:
		if s.on_foot():
			var inp: Dictionary = s.inp.read_foot(dt)
			if s.hud.panel_open():
				inp.look = Vector2.ZERO
				inp.attack = false
			if s.inv_ui.is_open():
				# frozen in place while rummaging; the world keeps going
				inp = {"move": Vector2.ZERO, "look": Vector2.ZERO, "sprint": false, "crouch_pressed": false,
					"jump": false, "attack": false, "shove": false, "throw": false}
			s.player.control(dt, inp)
		elif s.seat == "driver" and not s.vehicle.ai:
			s.vehicle.input = s.inp.read_drive(dt)
	# engines are loud, and louder the harder they rev
	_engine_noise_t -= dt
	if _engine_noise_t <= 0.0:
		_engine_noise_t = 0.25
		for s in slots:
			if s.seat == "driver" and s.vehicle.fuel > 0.0:
				NoiseBus.emit(s.vehicle.global_position, NoiseBus.engine_radius(s.vehicle.rpm, s.vehicle.throttle_applied), "engine")
	for v in get_tree().get_nodes_in_group("vehicles"):
		if v.jolt_kmh > 20.0:
			NoiseBus.emit_kind(v.global_position, "crash")

func _process(dt: float) -> void:
	for s in slots:
		s.inp.poll(dt)
	var p1: Slot = slots[0]
	var just_closed := Engine.get_process_frames() - p1.ui_closed_frame <= 1
	if Input.is_action_just_pressed("menu") and not p1.inv_ui.is_open() and not just_closed:
		p1.hud.toggle_panel()
		_update_mouse()
	if Input.is_action_just_pressed("reset_props") and arena:
		arena.reset_props()
	if p1.on_foot() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not p1.hud.panel_open() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_update_mouse()
	_check_join()

	for s in slots:
		_interact(s, dt)
	_check_exits(dt)
	_update_light()
	_update_snow()

	for v in get_tree().get_nodes_in_group("vehicles"):
		if v.global_position.y < -20.0:
			v.reset_car(true)
	for s in slots:
		if s.on_foot() and s.player.global_position.y < -20.0:
			s.player.respawn()
		# death and waking up in the safe house
		if not s.player.alive:
			s.respawn_t -= dt
			if s.respawn_t <= 0.0:
				s.player.respawn()
				if s.idx == 0 and companion and companion.state != Companion.State.AWAY:
					companion.come_back(s.player.global_position + Vector3(1.5, 0.05, 1.0))
		# crash feedback from the velocity jolt (driver only)
		if s.seat == "driver":
			var v: RaycastVehicle = s.vehicle
			if v.jolt_kmh > 6.0:
				var k := minf(1.0, (v.jolt_kmh - 6.0) / 50.0)
				s.cam.bump(k * 1.2)
				s.inp.rumble(k * 0.6, k, 0.08 + k * 0.2)
			elif v.grounded_count > 0 and v.total_slip > 0.3:
				var r := minf(1.0, v.total_slip / 2.5) * 0.5
				s.inp.rumble(r, r * 0.6, 0.07)
	_sync_split()

func _interact(s: Slot, dt: float) -> void:
	var was_on_foot := s.on_foot()
	var p := s.player
	var h := s.hud
	var inp := s.inp
	var just_closed := Engine.get_process_frames() - s.ui_closed_frame <= 1
	h.prompt = ""
	h.progress = -1.0
	var searching := false
	var holding := ""
	if was_on_foot and p.alive and not s.inv_ui.is_open() and not just_closed:
		if inp.just("inventory"):
			open_inventory(s)
		elif inp.just("q_food"):
			p.quick_use("food")
		elif inp.just("q_water"):
			if not p.quick_use("water"):
				h.toast("No clean water. Drink dirty water from the inventory (risky).")
		elif inp.just("q_bandage"):
			p.quick_use("bandage")
		if inp.just("torch"):
			p.set_torch(not p.torch_on)
		var door := looked_at_door(s)
		var loot := looked_at_loot(s) if door == null else null
		var sh := city.safe_house
		var junk := city.junk
		var vd := door_for(s)
		var boot := boot_for(s)
		if door:
			h.prompt = ("Close door" if door.is_open else "Open door") + "   [ Square / E ]"
			if inp.just("interact"):
				door.toggle()
		elif companion and companion.is_down() and p.global_position.distance_to(companion.global_position) < 2.2:
			h.prompt = "Help Rafa up   [ hold Square / E ]"
			if inp.held("interact"):
				holding = "revive"
				if s.hold_what != holding:
					s.hold_what = holding
					s.hold_t = 0.0
				s.hold_t += dt
				h.progress = s.hold_t / REVIVE_TIME
				h.progress_label = "Helping Rafa up"
				if s.hold_t >= REVIVE_TIME:
					companion.revive()
					holding = ""
		elif sh and _looking_at(s, sh.stove, 2.0):
			var n := p.dirty_water_count()
			if n > 0:
				h.prompt = "Boil dirty water (%d)   [ Square / E ]" % n
				if inp.just("interact"):
					p.start_boil()
			else:
				h.prompt = "Stove: bring dirty water to boil"
		elif sh and _looking_at(s, sh.bed, 2.2) and not _sleeping:
			h.prompt = ("Sleep until morning (saves)" if Clock.can_sleep() else "Rest (saves). You can sleep from 19:00") + "   [ Square / E ]"
			if inp.just("interact"):
				_do_sleep()
		elif junk and _looking_at(s, junk, 3.2, Vector3(0, 0.7, 0)):
			if junk.complete():
				h.prompt = "Rebuild the wreck   [ hold Square / E ]"
				if inp.held("interact"):
					holding = "rebuild"
					if s.hold_what != holding:
						s.hold_what = holding
						s.hold_t = 0.0
					s.hold_t += dt
					h.progress = s.hold_t / JunkWreck.REBUILD_TIME
					h.progress_label = "Rebuilding"
					if s.hold_t >= JunkWreck.REBUILD_TIME:
						rebuild_junk()
						holding = ""
			else:
				h.prompt = "Junk wreck: %s   [ Square / E: hand over parts ]" % junk.status()
				if inp.just("interact"):
					var n := junk.deposit(p)
					h.toast(("Handed over %d part%s." % [n, "" if n == 1 else "s"]) if n > 0 else "You've nothing it needs. It wants scrap, a battery and two wheels.")
		elif loot:
			if loot.searched:
				h.prompt = "Open %s   [ Square / E ]" % loot.title().to_lower()
				if inp.just("interact"):
					open_loot(loot, s)
			else:
				h.prompt = "Search %s   [ hold Square / E ]" % loot.title().to_lower()
				if inp.held("interact"):
					searching = true
					if s.search != loot:
						s.search = loot
						s.search_t = 0.0
						s.search_noise_t = 0.0
					s.search_t += dt
					s.search_noise_t -= dt
					if s.search_noise_t <= 0.0:
						s.search_noise_t = SEARCH_NOISE_EVERY
						p.make_noise("search")
					h.progress = s.search_t / loot.search_time
					if s.search_t >= loot.search_time:
						open_loot(loot, s)
						searching = false
		elif not vd.is_empty():
			var v: RaycastVehicle = vd.v
			if vd.seat == "driver":
				h.prompt = ("Take the raiders' truck" if not v.owned else ("Take the Rig back" if v.stolen else "Get in " + the_name(v))) + "   [ Square / E ]"
			else:
				h.prompt = "Ride along   [ Square / E ]"
			if inp.just("interact"):
				enter(s, v, vd.seat)
		elif boot:
			h.prompt = "Open %s's boot   [ Square / E ]" % the_name(boot)
			if inp.just("interact"):
				open_boot(boot, s)
	if not searching:
		s.search = null
		s.search_t = 0.0
	if holding == "":
		s.hold_what = ""
		s.hold_t = 0.0
	if not p.using.is_empty():
		h.progress = p.use_progress()
		h.progress_label = "Boiling water" if p.using.get("action", "") == "boil" else "Using " + Items.info(p.using.id).name.to_lower()
	elif searching:
		h.progress_label = "Searching"
	if not was_on_foot:
		if inp.just("interact"):
			exit_vehicle(s)
		elif s.seat == "driver":
			if inp.just("reset"):
				s.vehicle.reset_car()
				s.cam.snap()
			if inp.just("camera"):
				s.cam.cycle()
		elif inp.just("camera"):
			s.cam.cycle()

## "the Rig", "the Outrider", "the raider truck".
static func the_name(v: RaycastVehicle) -> String:
	var n := v.display_name
	return ("the " + n.substr(4)) if n.begins_with("The ") else ("the " + n.to_lower())

## The junk wreck becomes a truck (yours).
func rebuild_junk() -> RaycastVehicle:
	var j := city.junk
	if j == null or not j.complete():
		return null
	var v := j.rebuild()
	v.uses_fuel = true
	v.engine_on = false
	v.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	vehicles_node.add_child(v)
	city.junk = null
	j.queue_free()
	toast_all("It runs! The rebuilt Rig is yours: 24 slots, and 3 L of fuel in the tank.", 5.0)
	return v
