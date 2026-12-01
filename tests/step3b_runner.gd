extends Node
## Step 3b tests: the clock, night and the infected, the torch, the safe house (door,
## stove, bed, rain barrel), sleeping, saving and loading, waking up after death.
## Run:  godot --headless --path . res://tests/step3b_runner.tscn --fixed-fps 120

const DT := 1.0 / 120.0
const TEST_SAVE := "user://test_save_3b.json"
var results: Array = []

func _ready() -> void:
	Tune.values = Tune.DEFAULTS.duplicate()
	Companion.enabled = false   # these tests are about you alone
	Raiders.enabled = false
	SaveGame.path = TEST_SAVE
	SaveGame.erase()
	await _run_all()
	SaveGame.erase()
	var failed := results.filter(func(r): return not r.ok).size()
	print("\n%d/%d passed" % [results.size() - failed, results.size()])
	get_tree().quit(1 if failed > 0 else 0)

func check(name: String, ok: bool, info: String) -> void:
	results.append({"name": name, "ok": ok})
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", name, info])

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func idle() -> Dictionary:
	return {"move": Vector2.ZERO, "look": Vector2.ZERO, "sprint": false, "crouch_pressed": false,
		"jump": false, "attack": false, "shove": false, "throw": false}

func new_main() -> Node3D:
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(m)
	await ticks(8)
	m.set_physics_process(false)   # tests drive things by hand
	Clock.running = false
	return m

func look_at_point(p: PlayerFP, at: Vector3) -> void:
	var d := at - p.eye_pos()
	p.rotation.y = atan2(-d.x, -d.z)
	p.head.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	p.set("_pitch", p.head.rotation.x)

func _run_all() -> void:
	# ---------------------------------------------------------------- the clock
	Clock.running = false
	Clock.reset()
	Clock.advance(Tune.g("day_minutes") * 60.0)
	check("a full day lasts 16 real minutes", Clock.day == 2 and absf(Clock.hour - 8.0) < 0.01, "day %d, %s" % [Clock.day, Clock.time_text()])
	var dusk := Clock.night_at(19.5)
	check("noon is light, 01:00 is dark, dusk is in between", Clock.night_at(12.0) == 0.0 and Clock.night_at(1.0) == 1.0 and dusk > 0.2 and dusk < 0.8,
		"night at 19:30 = %.2f" % dusk)
	var dawns := [0]
	var cb := func(): dawns[0] += 1
	Clock.dawn.connect(cb)
	Clock.hour = 5.0
	Clock.advance_hours(2.0)
	Clock.advance_hours(2.0)
	Clock.dawn.disconnect(cb)
	check("dawn comes once each morning", dawns[0] == 1, "%d" % dawns[0])

	# ---------------------------------------------------------------- the infected at night
	var p := PlayerFP.new()
	p.add_to_group("player")
	add_child(p)
	var floor := StaticBody3D.new()
	floor.collision_layer = Layers.WORLD
	var fs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(400, 1, 400)
	fs.shape = fb
	fs.position.y = -0.5
	floor.add_child(fs)
	add_child(floor)
	p.global_position = Vector3(0, 0.05, 0)
	var inf := Infected.new()
	inf.hold = true
	add_child(inf)
	inf.global_position = Vector3(0, 0.1, -22)
	await ticks(3)
	inf.get_node("Visual").rotation.y = PI   # facing the player (+Z)
	Clock.hour = 12.0
	var day_see := inf.can_see(p)
	Clock.hour = 1.0
	var night_see := inf.can_see(p)
	check("at night a shambler sees further (you at 22 m)", not day_see and night_see, "day %s, night %s" % [day_see, night_see])
	inf.global_position = Vector3(0, 0.1, -32)
	await ticks(2)
	var no_torch := inf.can_see(p)
	p.set_torch(true)
	var with_torch := inf.can_see(p)
	p.set_torch(false)
	check("a torch at night gets you seen from much further (32 m)", not no_torch and with_torch, "off %s, on %s" % [no_torch, with_torch])
	inf.global_position = Vector3(0, 0.1, -7)
	await ticks(2)
	Clock.hour = 12.0
	inf.hear()
	NoiseBus.emit_kind(Vector3(0, 0, 0), "step_walk")
	var day_hear := not inf.hear().is_empty()
	Clock.hour = 1.0
	NoiseBus.emit_kind(Vector3(0, 0, 0), "step_walk")
	var night_hear := not inf.hear().is_empty()
	check("at night they hear further (a footstep at 7 m)", not day_hear and night_hear, "day %s, night %s" % [day_hear, night_hear])
	Clock.hour = 1.0
	var k_night := inf.night_speed_k()
	Clock.hour = 12.0
	check("at night they move a quarter faster", is_equal_approx(k_night, 1.25) and is_equal_approx(inf.night_speed_k(), 1.0), "x%.2f" % k_night)
	inf.queue_free()
	p.queue_free()
	floor.queue_free()
	await ticks(2)

	# ---------------------------------------------------------------- the game scene
	var main := await new_main()
	var player: PlayerFP = main.player
	var sh: SafeHouse = main.safe_house
	check("the safe house has a door, a stove, a bed and a rain barrel", sh.door != null and sh.stove != null and sh.bed != null and sh.barrel != null, "")
	check("a new game starts at 08:00 next to the Rig", Clock.day == 1 and absf(Clock.hour - 8.0) < 0.05 and main.near_driver_door() and not main.loaded_save,
		"%s, near the Rig %s" % [Clock.time_text(), main.near_driver_door()])
	Clock.hour = 12.0
	main._update_light()
	var sun_day: float = main.sun.light_energy
	var amb_day: float = main.env.ambient_light_energy
	Clock.hour = 0.5
	main._update_light()
	check("night is dark", main.sun.light_energy < sun_day * 0.3 and main.env.ambient_light_energy < amb_day * 0.4,
		"sun %.2f -> %.2f, ambient %.2f -> %.2f" % [sun_day, main.sun.light_energy, amb_day, main.env.ambient_light_energy])
	Clock.hour = 12.0
	main._update_light()

	# the closed door keeps a chasing infected out
	main.set_physics_process(true)
	Clock.running = false
	var inside := SafeHouse.CENTER + Vector3(0, 0.05, 0)
	player.global_position = inside
	if sh.door.is_open:
		sh.door.toggle()
	var hunter := Infected.new()
	hunter.kind = "shambler"
	main.add_child(hunter)
	hunter.global_position = SafeHouse.CENTER + Vector3(7, 0.1, 0)
	await ticks(3)
	hunter.state = Infected.State.CHASE
	hunter.last_known = inside
	var closest := 99.0
	for i in 720:
		await get_tree().physics_frame
		if is_instance_valid(hunter):
			closest = minf(closest, hunter.global_position.distance_to(inside))
	check("a closed safe house door keeps them out", closest > 3.0 and player.health >= 99.0, "closest %.1f m" % closest)
	# no sleeping with one hunting you
	hunter.state = Infected.State.CHASE
	hunter.global_position = SafeHouse.CENTER + Vector3(6, 0.1, 0)
	Clock.hour = 22.0
	var refused: String = main.sleep()
	check("you can't sleep with infected hunting you", refused.begins_with("You can't") and is_equal_approx(Clock.hour, 22.0), refused)
	hunter.queue_free()
	main.set_physics_process(false)
	await ticks(2)

	# the stove boils dirty water
	player.pockets.clear()
	player.backpack.clear()
	player.backpack.add("dirty_water", 2)
	player.global_position = sh.stove.global_position + Vector3(1.4, -0.4, 0)
	player.global_position.y = 0.05
	look_at_point(player, sh.stove.global_position)
	await ticks(2)
	await frames(2)
	check("at the stove you're offered to boil dirty water", main.hud.prompt.begins_with("Boil dirty water (2)"), main.hud.prompt)
	var seq0 := NoiseBus.seq
	player.start_boil()
	for i in int(5.1 / DT):
		player.control(DT, idle())
	var stove_noise := false
	for e in NoiseBus.since(seq0):
		if e.kind == "stove":
			stove_noise = true
	check("boiling takes 5 s and turns dirty water into clean (and the stove is heard)", player.backpack.count("dirty_water") == 1 and player.dirty_water_count() + player.backpack.count("water") + player.pockets.count("water") == 2 and stove_noise,
		"dirty %d, clean %d, noise %s" % [player.dirty_water_count(), player.backpack.count("water") + player.pockets.count("water"), stove_noise])

	# the rain barrel refills every morning
	check("the rain barrel holds 2 dirty water", sh.barrel.inv.count("dirty_water") == 2, "")
	sh.barrel.inv.clear()
	Clock.hour = 23.0
	Clock.advance_hours(8.0)
	check("by morning the barrel has refilled", sh.barrel.inv.count("dirty_water") == 2, "%d" % sh.barrel.inv.count("dirty_water"))

	# sleeping
	Clock.day = 1
	Clock.hour = 12.0
	var msg: String = main.sleep()
	check("by day you can only rest: time doesn't skip, but it saves", is_equal_approx(Clock.hour, 12.0) and SaveGame.exists() and msg.begins_with("Rested"), msg)
	SaveGame.erase()
	Clock.hour = 22.0
	player.hunger = 80.0
	player.water = 80.0
	player.health = 60.0
	player.sick = 50.0
	msg = main.sleep()
	check("at night you sleep until 07:00 the next day and it saves", Clock.day == 2 and is_equal_approx(Clock.hour, 7.0) and SaveGame.exists(), msg)
	check("sleeping costs food and water, heals you and the sickness passes", player.hunger < 80.0 and player.water < player.hunger and player.health > 60.0 and player.sick == 0.0,
		"hunger %.0f, water %.0f, health %.0f" % [player.hunger, player.water, player.health])

	# ---------------------------------------------------------------- save and load
	Clock.day = 3
	Clock.hour = 21.5
	player.health = 73.0
	player.hunger = 41.0
	player.water = 22.0
	player.pockets.clear()
	player.pockets.add("bandage", 2)
	player.backpack.clear()
	player.backpack.add("scrap", 7)
	player.backpack.add("food", 1)
	player.global_position = SafeHouse.CENTER + Vector3(1, 0.05, 1)
	main.car.storage.clear()
	main.car.storage.add("fuel", 1)
	main.car.storage.add("water", 2)
	main.car.fuel = 12.5
	main.car.global_position = Vector3(30, 1.0, 20)
	var cup: Lootable = null
	for l in get_tree().get_nodes_in_group("lootable"):
		if l.kind == "cupboard":
			cup = l
			break
	cup.searched = true
	cup.inv.clear()
	cup.inv.add("bottle", 1)
	var cup_key := cup.key()
	var bag_src := Inventory.new(4)
	bag_src.add("food", 2)
	Lootable.drop_bag(main, Vector3(-40, 0.02, 10), bag_src)
	await frames(1)
	check("saving works", SaveGame.save(main), "")
	main.queue_free()
	await ticks(3)

	var main2 := await new_main()
	var p2: PlayerFP = main2.player
	var cup2: Lootable = null
	for l in get_tree().get_nodes_in_group("lootable"):
		if l.key() == cup_key:
			cup2 = l
	var bags := get_tree().get_nodes_in_group("bag")
	check("loading brings back the day and the time", main2.loaded_save and Clock.day == 3 and absf(Clock.hour - 21.5) < 0.05, "day %d, %s" % [Clock.day, Clock.time_text()])
	check("loading brings back you: health, hunger, water, pockets, backpack, position",
		absf(p2.health - 73.0) < 0.5 and absf(p2.hunger - 41.0) < 0.5 and absf(p2.water - 22.0) < 0.5
		and p2.pockets.count("bandage") == 2 and p2.backpack.count("scrap") == 7 and p2.backpack.count("food") == 1
		and p2.global_position.distance_to(SafeHouse.CENTER + Vector3(1, 0.05, 1)) < 0.3,
		"health %.1f, hunger %.1f, water %.1f, %.2f m from where you saved" % [p2.health, p2.hunger, p2.water, p2.global_position.distance_to(SafeHouse.CENTER + Vector3(1, 0.05, 1))])
	check("loading brings back the Rig: where it's parked, fuel, storage",
		main2.car.global_position.distance_to(Vector3(30, 1.0, 20)) < 0.6 and is_equal_approx(main2.car.fuel, 12.5)
		and main2.car.storage.count("fuel") == 1 and main2.car.storage.count("water") == 2, "fuel %.1f" % main2.car.fuel)
	check("loading brings back searched places and dropped bags",
		cup2 != null and cup2.searched and cup2.inv.count("bottle") == 1 and cup2.inv.stacks().size() == 1
		and bags.size() == 1 and bags[0].inv.count("food") == 2, "bags %d" % bags.size())

	# ---------------------------------------------------------------- waking up after death
	main2.set_physics_process(true)
	p2.global_position = Vector3(-60, 0.05, -80)
	await ticks(2)
	p2.take_damage(500.0)
	await get_tree().create_timer(3.4).timeout
	var bed_d := p2.global_position.distance_to(main2.safe_house.bed.global_position)
	check("after dying you wake up in the safe house", p2.alive and bed_d < 2.5, "%.1f m from the bed" % bed_d)
	main2.queue_free()
	await ticks(2)
