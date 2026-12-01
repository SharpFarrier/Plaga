extends Node
## Steps 4–8 tests: raiders and the Rig at risk, the junk wreck, split-screen co-op
## and the Outrider, Rafa the companion, Marrow Bay and travel, winter and the story.
## Run:  godot --headless --path . res://tests/step4_8_runner.tscn --fixed-fps 120

const DT := 1.0 / 120.0
const TEST_SAVE := "user://test_save_4_8.json"
var results: Array = []

func _ready() -> void:
	Tune.values = Tune.DEFAULTS.duplicate()
	SaveGame.path = TEST_SAVE
	SaveGame.erase()
	Companion.enabled = false
	Raiders.enabled = false
	await _run_all()
	SaveGame.erase()
	Engine.time_scale = 1.0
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

func secs(t: float) -> void:
	await ticks(int(t / DT))

func new_main() -> Node3D:
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(m)
	await ticks(6)
	Clock.running = false
	return m

func free_main(m: Node) -> void:
	m.queue_free()
	await ticks(3)

func place(v: RaycastVehicle, at: Vector3, yaw := 0.0) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), at)
	PhysicsServer3D.body_set_state(v.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	v.global_transform = xf
	v.linear_velocity = Vector3.ZERO
	v.angular_velocity = Vector3.ZERO

func count(group: String) -> int:
	return get_tree().get_nodes_in_group(group).size()

func _run_all() -> void:
	await _step4()
	await _junk()
	await _step5()
	await _step6()
	await _step7()
	await _step8()

# ---------------------------------------------------------------- step 4
func _step4() -> void:
	Raiders.enabled = true
	var main := await new_main()
	var r: Raiders = main.raiders
	var rig: RaycastVehicle = main.car
	check("Larkfield has a raider camp with three guards and a truck", r != null and r.guards.size() == 3 and is_instance_valid(r.truck) and not r.truck.owned, "")
	check("while you're next to the Rig there's no risk", r.risk_here() == 0.0, "risk %.2f" % r.risk_here())
	main.player.global_position = Vector3(-60, 0.05, 60)
	place(rig, Vector3(110, 1.0, -160))
	await ticks(2)
	var open_risk := r.risk_here()
	place(rig, Town.CARPORT + Vector3(0, 1.0, 0))
	await ticks(2)
	var hidden_risk := r.risk_here()
	place(rig, SafeHouse.CENTER + Vector3(9, 1.0, 0))
	await ticks(2)
	var yard_risk := r.risk_here()
	check("left in the open 25%/hour, under the carport 5%, in the safe house yard never", is_equal_approx(open_risk, 0.25) and is_equal_approx(hidden_risk, 0.05) and yard_risk == 0.0,
		"open %.2f, carport %.2f, yard %.2f" % [open_risk, hidden_risk, yard_risk])

	# a raid comes: you can see the truck drive out
	place(rig, Vector3(110, 1.0, -160))
	rig.storage.clear()
	rig.storage.add("food", 3)
	await ticks(2)
	var started := [false]
	r.raid_started.connect(func(): started[0] = true)
	Tune.values["raid_chance"] = 4.0
	r.rng.seed = 7
	r._last_hour = -1.0
	await ticks(2)
	Clock.advance_hours(1.2)
	await ticks(2)
	check("left alone in the open, the raiders come (their truck drives out)", started[0] and r.phase == "drive_in" and r.truck.ai, "phase %s" % r.phase)
	Tune.values["raid_chance"] = 1.0
	var t := 0.0
	while r.phase == "drive_in" and t < 45.0:
		await ticks(60)
		t += 0.5
	check("the truck drives up to the Rig and two raiders get out", r.phase == "steal" and r.thieves.size() == 2 and r.truck.global_position.distance_to(rig.global_position) < 16.0,
		"phase %s after %.0f s, truck %.0f m from the Rig" % [r.phase, t, r.truck.global_position.distance_to(rig.global_position)])
	var stolen := [false]
	r.rig_stolen.connect(func(): stolen[0] = true)
	t = 0.0
	while not stolen[0] and t < 90.0:
		await ticks(60)
		t += 0.5
	check("one breaks in and drives the Rig back to the camp", stolen[0] and rig.stolen and rig.global_position.distance_to(Raiders.PARK) < 10.0,
		"stolen %s, %.0f m from the camp parking after %.0f s" % [stolen[0], rig.global_position.distance_to(Raiders.PARK), t])
	check("a stolen Rig keeps its storage", rig.storage.count("food") == 3, "")
	# take it back
	main.player.global_position = rig.global_transform * Vector3(-1.35, -0.5, -0.3)
	await ticks(2)
	main.enter(main.slots[0], rig, "driver")
	check("getting in takes the Rig back", not rig.stolen and main.car == rig and not main.on_foot, "")
	main.exit_car()
	await ticks(2)

	# fight them off, then take their truck
	t = 0.0
	while r.phase != "" and t < 60.0:
		await ticks(60)
		t += 0.5
	place(rig, Vector3(60, 1.0, -150))
	main.player.global_position = Vector3(-60, 0.05, 60)
	await ticks(2)
	r.start_raid()
	t = 0.0
	while r.phase != "steal" and t < 45.0:
		await ticks(60)
		t += 0.5
	for th in r.thieves.duplicate():
		th.take_hit("head", Vector3.FORWARD)
	var over := [""]
	r.raid_over.connect(func(why): over[0] = why)
	await ticks(10)
	check("kill the thieves and the raid is over", over[0] == "beaten" and r.phase == "", "reason '%s'" % over[0])
	var truck: RaycastVehicle = r.truck
	main.player.global_position = truck.global_transform * Vector3(-1.35, -0.5, -0.3)
	await ticks(2)
	main.enter(main.slots[0], truck, "driver")
	check("their truck is left behind: get in and it's yours, your new Rig", truck.owned and truck.get_parent() == main.vehicles_node and main.car == truck,
		"owned %s, Rig is %s" % [truck.owned, main.car.display_name])
	main.exit_car()
	Raiders.enabled = false
	await free_main(main)

func _junk() -> void:
	var main := await new_main()
	var j: JunkWreck = main.city.junk
	var have := {"scrap": 0, "battery": 0, "wheel": 0}
	for l in get_tree().get_nodes_in_group("lootable"):
		if main.city.is_ancestor_of(l) and not main.city.raiders.is_ancestor_of(l):
			for k in have:
				have[k] += l.inv.count(k)
	check("Larkfield holds the parts to rebuild the wreck (scrap, a battery, two wheels)", have.scrap >= 20 and have.battery >= 1 and have.wheel >= 2,
		"scrap %d, batteries %d, wheels %d" % [have.scrap, have.battery, have.wheel])
	var p: PlayerFP = main.player
	p.backpack.clear()
	p.backpack.add("scrap", 12)
	p.backpack.add("wheel", 1)
	var n1 := j.deposit(p)
	check("hand over what you carry; it keeps count", n1 == 13 and j.have.scrap == 12 and j.have.wheel == 1 and not j.complete(), j.status())
	p.backpack.add("scrap", 10)
	p.backpack.add("wheel", 1)
	p.backpack.add("battery", 1)
	j.deposit(p)
	check("it only takes what it still needs", j.complete() and p.backpack.count("scrap") == 2, j.status())
	var v: RaycastVehicle = main.rebuild_junk()
	await ticks(3)
	check("rebuilt: a truck with 24 slots and 3 L of fuel", v != null and v.role == "junk" and v.storage.size() == 24 and is_equal_approx(v.fuel, 3.0) and main.city.junk == null, "")
	main.player.global_position = v.global_transform * Vector3(-1.35, -0.5, -0.3)
	await ticks(2)
	main.enter(main.slots[0], v, "driver")
	check("drive it and it's your Rig", main.car == v, main.car.display_name)
	main.exit_car()
	await free_main(main)

# ---------------------------------------------------------------- step 5
func _step5() -> void:
	Companion.enabled = true
	var main := await new_main()
	check("the Outrider waits near the safe house", main.outrider != null and main.outrider.open_top and main.outrider.storage.size() == 6, "")
	main.add_player2(0)
	await frames(3)
	var s2 = main.slots[1]
	check("a second controller drops in: two players, split screen", main.slots.size() == 2 and main._split != null and s2.view != null and s2.hud.get_parent() == s2.view and get_viewport().disable_3d,
		"%d players" % main.slots.size())
	var isolated := true
	for e in InputMap.action_get_events("interact"):
		if e is InputEventJoypadButton and e.device == -1:
			isolated = false
	check("player 2's controller no longer moves player 1", isolated and Controls.p2_device == 0, "")
	check("Rafa heads back to the safe house when a friend joins", main.companion.state == Companion.State.AWAY, "")
	main.enter(main.slots[0], main.car, "driver")
	main.enter(s2, main.car, "passenger")
	check("player 2 can ride along in the Rig", main.slots[0].vehicle == main.car and s2.vehicle == main.car and main.driver_of(main.car) == main.slots[0], "")
	main.exit_vehicle(s2)
	main.exit_car()
	main.enter(s2, main.outrider, "driver")
	check("or take the Outrider", main.driver_of(main.outrider) == s2 and s2.cam.target == main.outrider, "")
	main.exit_vehicle(s2)
	s2.player.backpack.add("scrap", 3)
	var bags0 := count("bag")
	main.remove_player2()
	await frames(3)
	check("player 2 leaves: back to one screen, their things left in a bag, Rafa returns",
		main.slots.size() == 1 and main._split == null and not get_viewport().disable_3d and count("bag") == bags0 + 1
		and main.companion.state == Companion.State.FOLLOW and Controls.p2_device == -1, "")
	await free_main(main)
	# the Outrider is lighter and quicker off the line than the Rig
	var floor := StaticBody3D.new()
	floor.collision_layer = Layers.WORLD
	var fs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(800, 1, 800)
	fs.shape = fb
	fs.position.y = -0.5
	floor.add_child(fs)
	add_child(floor)
	var speeds := {}
	for kind in ["rig", "outrider"]:
		var v := RaycastVehicle.new()
		v.configure(kind)
		v.transform = Transform3D(Basis.IDENTITY, Vector3(0 if kind == "rig" else 20, 1.0, 0))
		add_child(v)
		await ticks(30)
		v.input = {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false}
		await secs(3.0)
		speeds[kind] = absf(v.speed) * 3.6
		v.queue_free()
	floor.queue_free()
	check("the Outrider is lighter and quicker than the Rig", speeds.outrider > speeds.rig + 3.0, "3 s from standstill: Rig %.0f km/h, Outrider %.0f km/h" % [speeds.rig, speeds.outrider])
	Companion.enabled = false

# ---------------------------------------------------------------- step 6
func _step6() -> void:
	Companion.enabled = true
	var main := await new_main()
	var c: Companion = main.companion
	var p: PlayerFP = main.player
	check("Rafa is with you at the start", c != null and c.state == Companion.State.FOLLOW and c.global_position.distance_to(p.global_position) < 5.0, "")
	p.global_position = Vector3(-2.6, 0.05, -34)
	await secs(6.0)
	check("Rafa follows you", c.global_position.distance_to(p.global_position) < 5.0, "%.1f m away" % c.global_position.distance_to(p.global_position))
	var inf := Infected.new()
	inf.kind = "shambler"
	main.city.add_child(inf)
	inf.global_position = p.global_position + Vector3(4, 0.1, -3)
	await ticks(3)
	inf.state = Infected.State.CHASE
	inf.last_known = p.global_position
	var t := 0.0
	while is_instance_valid(inf) and inf.is_alive() and t < 10.0:
		await ticks(30)
		t += 0.25
	check("Rafa fights what comes for you", not is_instance_valid(inf) or not inf.is_alive(), "dead after %.1f s" % t)
	check("and teaches you the basics the first time they matter", main.story.tips.has("first_infected"), str(main.story.tips.keys()))
	c.take_damage(500.0)
	check("Rafa can be knocked down (the infected lose interest)", c.is_down() and not c.alive, "")
	c.revive()
	check("help Rafa up and they carry on", c.state == Companion.State.FOLLOW and c.alive and is_equal_approx(c.health, 50.0), "")
	p.global_position = main.car.global_transform * Vector3(-1.35, -0.5, -0.3)
	c.global_position = p.global_position + Vector3(0, 0, 3)
	await ticks(2)
	main.enter_car()
	check("Rafa rides along when you drive", c.state == Companion.State.RIDING and not c.visible, "")
	main.exit_car()
	await ticks(2)
	check("and gets out with you", c.state == Companion.State.FOLLOW and c.visible and c.global_position.distance_to(main.car.global_position) < 4.0, "")
	await free_main(main)
	Companion.enabled = false

# ---------------------------------------------------------------- step 7
func _step7() -> void:
	var main := await new_main()
	var p: PlayerFP = main.player
	var rig: RaycastVehicle = main.car
	var exit: Dictionary = main.city.exits[0]
	check("Larkfield has a road out to Marrow Bay", exit.to == "marrow", "")
	# a searched cupboard and the Outrider are left behind
	var cup: Lootable = null
	for l in get_tree().get_nodes_in_group("lootable"):
		if l.kind == "cupboard":
			cup = l
			break
	cup.searched = true
	cup.inv.clear()
	cup.inv.add("bottle", 1)
	var cup_key := cup.key()
	var out_pos: Vector3 = main.outrider.global_position
	# on foot at the exit
	p.global_position = exit.pos + Vector3(0, 0.05, 0)
	await ticks(2)
	await frames(2)
	check("on foot the road is too far", main.hud.prompt.contains("too far to walk"), main.hud.prompt)
	# in the Rig with too little fuel
	place(rig, exit.pos + Vector3(0, 1.0, 0))
	main.enter_car()
	rig.fuel = 10.0
	await frames(3)
	check("not enough fuel, no trip", main.hud.prompt.begins_with("Not enough fuel"), main.hud.prompt)
	rig.fuel = 30.0
	var day0 := Clock.day
	var hour0 := Clock.hour
	await frames(3)
	check("in the Rig with fuel: a countdown to leave", main.hud.prompt.begins_with("Leaving for Marrow Bay"), main.hud.prompt)
	var t := 0.0
	while main.city.id == "larkfield" and t < 6.0:
		await frames(30)
		t += 0.25
	await ticks(3)
	var hours := (Clock.day - day0) * 24.0 + Clock.hour - hour0
	check("you drive to Marrow Bay: 15 L and 2 hours", main.city.id == "marrow" and absf(rig.fuel - 15.0) < 0.5 and absf(hours - 2.0) < 0.2,
		"city %s, fuel %.1f, %.2f h" % [main.city.id, rig.fuel, hours])
	check("you arrive in the Rig at the south road; the trip saves", main.slots[0].vehicle == rig and rig.global_position.distance_to(main.city.arrive.larkfield.origin) < 3.0 and SaveGame.exists(), "")
	var inf_n := 0
	for e in get_tree().get_nodes_in_group("infected"):
		inf_n += 1
	var loots := get_tree().get_nodes_in_group("lootable").filter(func(l): return main.city.is_ancestor_of(l))
	var kinds := {}
	for l in loots:
		kinds[l.kind] = kinds.get(l.kind, 0) + 1
	check("Marrow Bay: a safe house, houses, shops and the depot, and plenty of them", main.safe_house != null and inf_n >= 40 and loots.size() >= 30 and kinds.get("depot", 0) == 4 and kinds.get("strongbox", 0) == 1 and kinds.get("store", 0) >= 6,
		"%d infected, %d places to search %s" % [inf_n, loots.size(), str(kinds)])
	check("the Outrider stayed in Larkfield", main.outrider == null and main.vehicle_records.size() == 1 and main.vehicle_records[0].uid == "outrider_1", "")
	check("the road to Halvern is closed until you know to go there", main.city.exits[1].flag == "radio" and not main.story.has("radio"), "")
	# back to Larkfield: things are where you left them
	main.travel("larkfield")
	await ticks(4)
	var cup2: Lootable = null
	for l in get_tree().get_nodes_in_group("lootable"):
		if l.key() == cup_key:
			cup2 = l
	check("back in Larkfield what you left is where it was", main.city.id == "larkfield" and main.outrider != null and main.outrider.global_position.distance_to(out_pos) < 1.0 and cup2 != null and cup2.searched and cup2.inv.count("bottle") == 1,
		"outrider %s" % str(main.outrider != null))
	# save in Marrow Bay, load into a fresh game
	main.travel("marrow")
	await ticks(4)
	main.exit_car()
	await ticks(2)
	p.global_position = main.city.safe_house.center + Vector3(1, 0.05, 1)
	SaveGame.save(main)
	await free_main(main)
	var m2 := await new_main()
	check("loading puts you back in Marrow Bay with the Rig", m2.loaded_save and m2.city.id == "marrow" and m2.car.global_position.distance_to(m2.city.arrive.larkfield.origin) < 6.0
		and m2.player.global_position.distance_to(m2.city.safe_house.center) < 3.0 and m2.vehicle_records.size() == 1, "city %s" % m2.city.id)
	await free_main(m2)
	SaveGame.erase()

# ---------------------------------------------------------------- step 8
func _step8() -> void:
	Clock.running = false
	Clock.reset()
	check("winter comes on day 10; the countdown starts", Clock.winter_day() == 10 and Clock.days_to_winter() == 9 and Clock.cold() == 0.0, "")
	Clock.day = 8
	Clock.hour = 12.0
	var mid := Clock.cold()
	Clock.day = 10
	check("it gets colder over the last days, and winter arrives", mid > 0.3 and mid < 0.7 and Clock.cold() == 1.0 and Clock.is_winter(), "cold on day 8: %.2f" % mid)
	check("in winter the days are shorter", Clock.night_at(19.0, 1.0) > Clock.night_at(19.0, 0.0) + 0.3, "19:00 night %.2f vs %.2f" % [Clock.night_at(19.0, 1.0), Clock.night_at(19.0, 0.0)])
	check("in winter they're awake even at noon", Clock.wake() >= 0.55, "wake %.2f at noon" % Clock.wake())
	# more of them in winter
	Clock.reset()
	var a := CityMarrow.new()
	add_child(a)
	a.build(null)
	var before := 0
	for e in get_tree().get_nodes_in_group("infected"):
		if a.is_ancestor_of(e):
			before += 1
	a.queue_free()
	await ticks(2)
	Clock.day = 11
	var b := CityMarrow.new()
	add_child(b)
	b.build(null)
	var after := 0
	for e in get_tree().get_nodes_in_group("infected"):
		if b.is_ancestor_of(e):
			after += 1
	b.queue_free()
	await ticks(2)
	check("a city in winter holds half as many again", after >= int(before * 1.4), "%d -> %d" % [before, after])

	Clock.reset()
	var main := await new_main()
	check("a new game opens with the story card", main.story.has("intro") and main.hud.card_visible(), "")
	main.player.backpack.add("radio", 1)
	main.story._t = 0.0
	await frames(2)
	check("finding the radio opens the road to Halvern", main.story.has("radio"), "")
	var inf0 := count("infected")
	Clock.day = 10
	main.story._t = 0.0
	await frames(2)
	check("winter's first day brings the wave", main.story.has("winter") and count("infected") == inf0 + 10, "%d -> %d" % [inf0, count("infected")])
	# the ending: how ready you are tilts it, luck decides it
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	Clock.day = 4
	main.car.storage.clear()
	main.car.storage.add("food", 3)
	main.car.storage.add("water", 2)
	main.car.storage.add("water", 2)
	var ready := {"found": 0, "note": 0, "snow": 0}
	for i in 300:
		ready[main.story.ending(rng)] += 1
	main.car.storage.clear()
	Clock.day = 12
	var unready := {"found": 0, "note": 0, "snow": 0}
	for i in 300:
		unready[main.story.ending(rng)] += 1
	check("arrive ready, before winter, and you're likelier to find them", ready.found > unready.found * 2 and unready.snow > ready.snow * 2,
		"ready %s, unready %s" % [str(ready), str(unready)])
	check("the ending is remembered", main.story.has("ended") and main.story.flags.has("ending"), "")
	await free_main(main)
