extends Node3D
## Step 1 test scene: one car in the grey arena. Builds everything in code.

var car: RaycastVehicle
var cam: ChaseCamera
var hud: Hud
var arena: Arena
var sun: DirectionalLight3D

func _ready() -> void:
	_build_environment()
	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)

	car = RaycastVehicle.new()
	car.name = "Rig"
	# browser spawn (0, 1, -15) facing +Z; Godot cars face -Z, so turn 180 degrees
	car.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.0, -15))
	add_child(car)

	cam = ChaseCamera.new()
	cam.target = car
	cam.far = 1500.0
	add_child(cam)
	cam.make_current()

	hud = Hud.new()
	hud.car = car
	add_child(hud)
	hud.reset_props_pressed.connect(arena.reset_props)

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

func _physics_process(dt: float) -> void:
	car.input = Controls.read_drive(dt)

func _process(_dt: float) -> void:
	if Input.is_action_just_pressed("reset"):
		car.reset_car()
		cam.snap()
	if Input.is_action_just_pressed("camera"):
		cam.cycle()
	if Input.is_action_just_pressed("menu"):
		hud.toggle_panel()
	if Input.is_action_just_pressed("reset_props"):
		arena.reset_props()
	if car.global_position.y < -20.0:
		car.reset_car(true)
		cam.snap()
	# crash feedback from the car's velocity jolt (km/h); calibrated in the prototype
	if car.jolt_kmh > 6.0:
		var s := minf(1.0, (car.jolt_kmh - 6.0) / 50.0)
		cam.bump(s * 1.2)
		Controls.rumble(s * 0.6, s, 0.08 + s * 0.2)
	elif car.grounded_count > 0 and car.total_slip > 0.3:
		var r := minf(1.0, car.total_slip / 2.5) * 0.5
		Controls.rumble(r, r * 0.6, 0.07)
