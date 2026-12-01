extends Node
## Step 2 tests: on foot, the infected, noise, doors, the Rig vs infected, get in/out.
## Run:  godot --headless --path . res://tests/step2_runner.tscn --fixed-fps 120

const DT := 1.0 / 120.0
var results: Array = []
var _world: Node3D
var town: Town
var player: PlayerFP

func _ready() -> void:
	Tune.values = Tune.DEFAULTS.duplicate()
	Companion.enabled = false   # these tests are about you alone
	Raiders.enabled = false
	SaveGame.path = "user://test_no_save.json"   # never load a real save in tests
	SaveGame.erase()
	await _run_all()
	var failed := results.filter(func(r): return not r.ok).size()
	print("\n%d/%d passed" % [results.size() - failed, results.size()])
	get_tree().quit(1 if failed > 0 else 0)

func check(name: String, ok: bool, info: String) -> void:
	results.append({"name": name, "ok": ok})
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", name, info])

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func secs(s: float, each = null) -> void:
	for i in int(round(s / DT)):
		await get_tree().physics_frame
		if each != null:
			each.call()

# ---------------------------------------------------------------- world
func setup(with_player := true, player_pos := Vector3(-110, 0.05, -150)) -> void:
	if _world:
		_world.queue_free()
		await ticks(2)
	NoiseBus.clear()
	_world = Node3D.new()
	add_child(_world)
	_world.add_child(Arena.new())
	town = Town.new()
	town.spawn_infected = false
	_world.add_child(town)
	town.bake_nav()
	player = null
	if with_player:
		player = PlayerFP.new()
		player.add_to_group("player")
		player.position = player_pos
		_world.add_child(player)
	await ticks(3)

func spawn(kind: String, pos: Vector3, facing_yaw := 0.0) -> Infected:
	var inf := Infected.new()
	inf.kind = kind
	inf.hold = true
	inf.position = pos
	_world.add_child(inf)
	inf.get_node("Visual").rotation.y = facing_yaw
	return inf

func foot(move := Vector2.ZERO, sprint := false) -> Dictionary:
	return {"move": move, "look": Vector2.ZERO, "sprint": sprint, "crouch_pressed": false,
		"jump": false, "attack": false, "shove": false, "throw": false}

func drive_player(s: float, inp: Dictionary) -> void:
	await secs(s, func(): player.control(DT, inp))

func corpses() -> int:
	return get_tree().get_nodes_in_group("corpse").size()

## Point the player's view at a world point.
func aim_at(p: Vector3) -> void:
	var eye := player.eye_pos()
	var d := p - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var flat := Vector2(d.x, d.z).length()
	player.head.rotation.x = atan2(d.y, flat)
	player.set("_pitch", player.head.rotation.x)

# ---------------------------------------------------------------- tests
func _run_all() -> void:
	# 0. noise radii keep the loud-versus-quiet order
	var r := NoiseBus.RADIUS
	var idle_engine := NoiseBus.engine_radius(900, 0)
	check("noise order: crouch < walk < sprint < bottle < idle engine < crash",
		r.step_crouch < r.step_walk and r.step_walk < r.step_sprint and r.step_sprint < r.bottle and r.bottle < idle_engine and idle_engine < r.crash,
		"crouch %.1f, walk %.1f, sprint %.1f, bottle %.1f, idle engine %.1f, full revs %.1f, crash %.1f m" % [r.step_crouch, r.step_walk, r.step_sprint, r.bottle, idle_engine, NoiseBus.engine_radius(7200, 1), r.crash])

	# 1. hit zones, applied directly
	await setup(false)
	var a := spawn("shambler", Vector3(-110, 0.1, -150))
	await ticks(3)
	var c0 := corpses()
	a.take_hit("head", Vector3.FORWARD)
	await ticks(2)
	check("head hit kills (body becomes a corpse)", not is_instance_valid(a) and corpses() == c0 + 1, "corpses %d -> %d" % [c0, corpses()])
	var b := spawn("shambler", Vector3(-105, 0.1, -150))
	await ticks(3)
	b.take_hit("legs", Vector3.FORWARD)
	check("leg hit makes it crawl", b.legs_broken and b.is_alive(), "legs_broken %s, hp %.0f" % [b.legs_broken, b.hp])
	var c := spawn("shambler", Vector3(-100, 0.1, -150))
	await ticks(3)
	c.take_hit("arms", Vector3.FORWARD)
	check("arm hit stops grabbing", c.arms_broken and c.is_alive(), "arms_broken %s" % c.arms_broken)
	var d := spawn("shambler", Vector3(-95, 0.1, -150))
	await ticks(3)
	d.take_hit("torso", Vector3(1, 0, 0))
	await ticks(2)
	check("torso hit staggers and knocks back", d.state == Infected.State.STAGGER and d.velocity.x > 2.0, "state %d, knockback %.1f m/s" % [d.state, d.velocity.x])

	# 2. aiming the pipe at different heights hits the right zone (real raycasts)
	for case in [["head", 1.6], ["torso", 1.15], ["legs", 0.45]]:
		await setup(true, Vector3(-110, 0.05, -150))
		var inf := spawn("shambler", Vector3(-110, 0.1, -151.7), PI)
		await ticks(4)
		aim_at(inf.global_position + Vector3(0, case[1], 0))
		await ticks(1)
		var hit := player.swing_hit()
		var got: String = hit.get("part", "miss")
		check("aiming at the %s hits the %s" % [case[0], case[0]], got == case[0], "hit: %s" % got)

	# 3. hearing: crouching sneaks past, walking is heard (shambler 4 m behind, facing away)
	await setup(true, Vector3(-110, 0.05, -150))
	var s1 := spawn("shambler", Vector3(-110, 0.1, -146), PI)
	await ticks(3)
	player.set_crouch(true)
	await drive_player(2.0, foot(Vector2(1, 0)))
	check("crouch-walking near a shambler goes unheard", s1.state == Infected.State.WANDER, "state %d" % s1.state)
	await setup(true, Vector3(-110, 0.05, -150))
	var s1b := spawn("shambler", Vector3(-110, 0.1, -146), PI)
	await ticks(3)
	await drive_player(1.5, foot(Vector2(1, 0)))
	check("walking near a shambler is heard", s1b.state != Infected.State.WANDER, "state %d" % s1b.state)

	# walking 10 m away is unheard; sprinting there is heard
	await setup(true, Vector3(-110, 0.05, -150))
	var s2 := spawn("shambler", Vector3(-110, 0.1, -140), PI)
	await ticks(3)
	await drive_player(2.0, foot(Vector2(1, 0)))
	check("walking 10 m from a shambler is unheard", s2.state == Infected.State.WANDER, "state %d" % s2.state)
	await setup(true, Vector3(-110, 0.05, -150))
	player.rotation.y = PI / 2.0   # face along -X so sprinting runs past, not away
	var s2b := spawn("shambler", Vector3(-110, 0.1, -140), PI)
	await ticks(3)
	await drive_player(1.5, foot(Vector2(0, 1), true))
	check("sprinting 10 m from a shambler is heard", s2b.state != Infected.State.WANDER, "state %d" % s2b.state)

	await setup(true, Vector3(-110, 0.05, -150))
	var run1 := spawn("runner", Vector3(-110, 0.1, -140), 0.0)
	await ticks(3)
	await drive_player(2.0, foot(Vector2(1, 0)))
	check("a Blind Runner hears walking at 10 m", run1.state != Infected.State.WANDER, "state %d" % run1.state)

	# 4. sight
	await setup(true, Vector3(-110, 0.05, -150))
	var see1 := spawn("shambler", Vector3(-110, 0.1, -138), 0.0)   # facing -Z, player 12 m in front
	await ticks(30)
	check("shambler sees you 12 m in front", see1.state == Infected.State.CHASE, "state %d" % see1.state)
	await setup(true, Vector3(-110, 0.05, -150))
	var see2 := spawn("shambler", Vector3(-110, 0.1, -162), 0.0)   # facing away
	await ticks(30)
	check("shambler doesn't see you behind it", see2.state == Infected.State.WANDER, "state %d" % see2.state)
	await setup(true, Vector3(-110, 0.05, -150))
	player.set_crouch(true)
	var see3 := spawn("shambler", Vector3(-110, 0.1, -135), 0.0)  # 15 m, player crouched
	await ticks(30)
	check("crouching 15 m away isn't seen by a shambler", see3.state == Infected.State.WANDER, "state %d" % see3.state)
	await setup(true, Vector3(-150, 0.05, -150))
	var w := spawn("watcher", Vector3(-150, 0.1, -110), 0.0)        # 40 m in front
	await ticks(30)
	var screamed := NoiseBus.events.any(func(e): return e.kind == "scream")
	check("a Watcher spots you at 40 m and screams", (w.state == Infected.State.SCREAM or w.state == Infected.State.CHASE) and screamed, "state %d, scream heard: %s" % [w.state, screamed])
	await setup(true, Vector3(-110, 0.05, -150))
	var blind := spawn("runner", Vector3(-110, 0.1, -142), 0.0)     # 8 m in front, player still
	await ticks(60)
	check("a Blind Runner can't see you standing still 8 m away", blind.state == Infected.State.WANDER, "state %d" % blind.state)

	# 5. a bottle pulls a runner to where it breaks
	await setup(true, Vector3(-110, 0.05, -150))
	var lure := spawn("runner", Vector3(-80, 0.1, -150), 0.0)
	await ticks(3)
	NoiseBus.emit_kind(Vector3(-95, 0, -150), "bottle")
	await ticks(30)
	check("a bottle breaking pulls a Blind Runner toward it", lure.state == Infected.State.INVESTIGATE and lure.target_pos.distance_to(Vector3(-95, 0, -150)) < 1.0, "state %d, heading for %s" % [lure.state, str(lure.target_pos)])

	# 6. grab damage, and arm hits reduce it to a bite
	await setup(true, Vector3(-110, 0.05, -150))
	var g := spawn("shambler", Vector3(-110, 0.1, -144), 0.0)
	await ticks(3)
	g.take_hit("torso", Vector3.ZERO)   # make it aware
	await secs(6.0)
	var dmg := 100.0 - player.health
	check("a shambler closes in and grabs you", dmg >= Infected.GRAB_DAMAGE, "damage taken %.0f" % dmg)
	await setup(true, Vector3(-110, 0.05, -150))
	var g2 := spawn("shambler", Vector3(-110, 0.1, -148.9), 0.0)
	await ticks(3)
	g2.take_hit("arms", Vector3.ZERO)
	await secs(1.0)
	var bite := 100.0 - player.health
	check("with broken arms it can only bite", bite > 0.0 and fmod(bite, Infected.BITE_DAMAGE) < 0.01, "damage taken %.0f (bite = %.0f)" % [bite, Infected.BITE_DAMAGE])

	# 7. navigation: through an open door into the house; a closed door keeps them out
	var inside := Town.CENTER + Vector3(-4, 0.05, 1)        # west room
	for open in [true, false]:
		await setup(true, inside)
		town.doors[0].is_open = open
		town.doors[0].rotation.y = deg_to_rad(Door.OPEN_DEG) if open else 0.0
		await ticks(3)
		var n := spawn("shambler", Town.CENTER + Vector3(-2, 0.1, 14), 0.0)
		await ticks(3)
		n.take_hit("torso", Vector3.ZERO)
		var best := {"d": 999.0}
		await secs(16.0, func(): best.d = minf(best.d, n.global_position.distance_to(player.global_position)))
		if open:
			check("through the open front door to you inside", best.d < 2.0, "closest %.1f m" % best.d)
		else:
			check("a closed door keeps it out", best.d > 3.5, "closest %.1f m" % best.d)

	# 8. the Rig against the infected
	for case in [[60.0, true, -170.0], [12.0, false, -112.0]]:
		await setup(false)
		var car := RaycastVehicle.new()
		car.player_controlled = false
		car.add_to_group("vehicles")
		car.transform = Transform3D(Basis.IDENTITY, Vector3(-60, 1.0, -100))
		_world.add_child(car)
		var victim := spawn("shambler", Vector3(-60, 0.1, case[2]), 0.0)
		await ticks(3)
		var target_ms: float = case[0] / 3.6
		var c1 := corpses()
		await secs(10.0, func():
			var spd := car.speed
			car.input = {"throttle": 1.0 if spd < target_ms else 0.0, "brake": 0.0, "steer": 0.0, "handbrake": false})
		var killed := corpses() > c1
		if case[1]:
			check("hitting one at 60 km/h kills it and throws the body", killed, "corpse spawned: %s" % killed)
		else:
			check("bumping one at 12 km/h only shoves it", not killed and is_instance_valid(victim) and victim.hp < 100.0, "alive: %s, hp %.0f" % [is_instance_valid(victim), victim.hp if is_instance_valid(victim) else 0.0])
		car.queue_free()

	# 8b. combat feel (step 2.1)
	await setup(true, Vector3(-110, 0.05, -150))
	var tgt := spawn("shambler", Vector3(-110, 0.1, -151.7), PI)
	await ticks(4)
	aim_at(tgt.global_position + Vector3(0, 1.15, 0))
	var landed := []
	player.hit_landed.connect(func(k): landed.append(k))
	var click := foot()
	click.attack = true
	player.control(DT, click)
	var n := 0
	while landed.is_empty() and n < 60:
		player.control(DT, foot())
		n += 1
	check("a click lands within 0.1 s", not landed.is_empty() and n * DT <= 0.1, "hit after %.0f ms" % (n * DT * 1000.0))
	check("a hit freezes time for a moment", Engine.time_scale < 0.5, "time scale %.2f" % Engine.time_scale)
	await get_tree().create_timer(0.3, true, false, true).timeout
	check("time runs again after the freeze", is_equal_approx(Engine.time_scale, 1.0), "time scale %.2f" % Engine.time_scale)

	# clicking during a swing queues the next one (two clicks 0.2 s apart = two swings)
	await setup(true, Vector3(-110, 0.05, -150))
	var s0 := player.swings
	player.control(DT, click)
	for i in 24:
		player.control(DT, foot())
	player.control(DT, click)
	for i in 60:
		player.control(DT, foot())
	check("a click during a swing is queued, not lost", player.swings - s0 == 2, "%d swings from 2 clicks" % (player.swings - s0))

	# hitting one arm drops only that arm
	var arm := spawn("shambler", Vector3(-100, 0.1, -150))
	await ticks(3)
	arm.take_hit("arms", Vector3.FORWARD, 3)
	check("an arm hit drops only that arm", arm._arm_target[0] > 1.0 and arm._arm_target[1] == 0.0, "arm targets %.2f, %.2f" % [arm._arm_target[0], arm._arm_target[1]])

	# shove knocks it flat; it gets up after down_time
	await setup(true, Vector3(-110, 0.05, -150))
	var sv := spawn("shambler", Vector3(-110, 0.1, -151.3), PI)
	await ticks(4)
	aim_at(sv.global_position + Vector3(0, 1.15, 0))
	var pushed := player.shove()
	await ticks(2)
	check("a shove knocks it down", pushed == 1 and sv.state == Infected.State.DOWN, "shoved %d, state %d" % [pushed, sv.state])
	await secs(Tune.g("down_time") + 0.3)
	check("it gets back up after a moment", is_instance_valid(sv) and sv.is_alive() and sv.state != Infected.State.DOWN, "state %d" % sv.state)

	# a swing at a downed one stomps it
	player.global_position = sv.global_position + Vector3(0, -0.05, 1.3)
	aim_at(sv.global_position + Vector3(0, 1.15, 0))
	player.shove()
	await ticks(2)
	var cs0 := corpses()
	player.set("_since_swing", 99.0)
	player.control(DT, click)
	await ticks(2)
	check("swinging at a downed one stomps it dead", not is_instance_valid(sv) and corpses() == cs0 + 1, "corpses %d -> %d" % [cs0, corpses()])
	Engine.time_scale = 1.0

	# 9. getting in and out of the Rig (the real game scene)
	if _world:
		_world.queue_free()
		await ticks(2)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await ticks(10)
	var near: bool = main.near_driver_door()
	main.enter_car()
	await ticks(2)
	var in_car: bool = not main.on_foot
	await ticks(60)
	var out_ok: bool = main.exit_car()
	await ticks(30)
	var p: PlayerFP = main.player
	var beside := p.global_position.distance_to(main.car.global_position) < 3.0 and p.is_on_floor()
	check("get in at the driver's door, get out beside the Rig on the ground", near and in_car and out_ok and main.on_foot and beside,
		"near door %s, in car %s, out %s, %.1f m from the Rig, on floor %s" % [near, in_car, out_ok, p.global_position.distance_to(main.car.global_position), p.is_on_floor()])
	main.queue_free()
