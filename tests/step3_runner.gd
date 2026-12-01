extends Node
## Step 3a tests: items and storage, searching, hunger and water, dirty water, fuel,
## and what happens to your things when you die.
## Run:  godot --headless --path . res://tests/step3_runner.tscn --fixed-fps 120

const DT := 1.0 / 120.0
var results: Array = []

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

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func idle() -> Dictionary:
	return {"move": Vector2.ZERO, "look": Vector2.ZERO, "sprint": false, "crouch_pressed": false,
		"jump": false, "attack": false, "shove": false, "throw": false}

func _run_all() -> void:
	# ---------------------------------------------------------------- storage rules
	var inv := Inventory.new(3)
	var left := inv.add("food", 7)        # stacks of 3: 3 + 3 + 1
	check("items stack and overflow is reported", left == 0 and inv.count("food") == 7 and inv.add("food", 3) == 1,
		"7 food in 3 slots, then 2 more fit and 1 is left over")
	var a := Inventory.new(2)
	var b := Inventory.new(2)
	a.add("water", 1)
	b.add("water", 1)
	b.slots[1] = {"id": "scrap", "n": 4}
	Inventory.move(a, 0, b, 0)
	var merged: bool = a.get_slot(0) == null and b.get_slot(0).n == 2
	a.add("food", 1)
	Inventory.move(a, 0, b, 1)
	var swapped: bool = a.get_slot(0).id == "scrap" and b.get_slot(1).id == "food"
	check("moving onto the same item merges, onto another swaps", merged and swapped, "merged %s, swapped %s" % [merged, swapped])

	var p := PlayerFP.new()
	add_child(p)
	await ticks(2)
	var floor := StaticBody3D.new()
	floor.collision_layer = Layers.WORLD
	var fs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(2000, 1, 2000)
	fs.shape = fb
	fs.position = Vector3(0, -0.5, 0)
	floor.add_child(fs)
	add_child(floor)
	var car := RaycastVehicle.new()
	add_child(car)
	car.global_position = Vector3(0, 1, 40)
	await ticks(2)
	check("pockets 4 slots, backpack 12, the Rig 24", p.pockets.size() == 4 and p.backpack.size() == 12 and car.storage.size() == 24,
		"%d / %d / %d" % [p.pockets.size(), p.backpack.size(), car.storage.size()])
	check("you start with 5 bottles, water, food and a bandage", p.bottles == 5 and p.pockets.count("water") == 1 and p.backpack.count("food") == 1 and p.backpack.count("bandage") == 1,
		"bottles %d" % p.bottles)
	p.throw_bottle()
	check("throwing uses a bottle from your pockets first", p.pockets.count("bottle") == 2 and p.backpack.count("bottle") == 2, "pockets %d, backpack %d" % [p.pockets.count("bottle"), p.backpack.count("bottle")])

	# ---------------------------------------------------------------- using items
	p.water = 30.0
	var started := p.quick_use("water")
	for i in int(0.5 / DT):
		p.control(DT, idle())
	var mid := p.water
	for i in int(0.6 / DT):
		p.control(DT, idle())
	check("drinking takes a second, then water goes up and the bottle is used", started and mid < 31.0 and p.water > 70.0 and p.pockets.count("water") == 0,
		"water %.0f at 0.5 s, %.0f after" % [mid, p.water])
	p.backpack.add("food", 1)
	p.quick_use("food")
	for i in int(0.5 / DT):
		p.control(DT, idle())
	var h0 := p.hunger
	p.take_damage(5.0)
	for i in int(1.5 / DT):
		p.control(DT, idle())
	check("getting hit stops you eating (the food is kept)", p.using.is_empty() and p.hunger <= h0 and p.backpack.count("food") == 2,
		"food left %d" % p.backpack.count("food"))
	var s0 := p.swings
	p.quick_use("food")
	var click := idle()
	click.attack = true
	p.control(DT, click)
	check("you can't swing while eating", p.swings == s0, "swings %d -> %d" % [s0, p.swings])
	p.cancel_use()

	# ---------------------------------------------------------------- hunger and water
	var q := PlayerFP.new()
	add_child(q)
	await ticks(2)
	q.active = false
	var day := Tune.g("day_minutes") * 60.0
	var t := 0.0
	while t < day * 0.375:
		q._tick_survival(0.1)
		t += 0.1
	check("water drains twice as fast as hunger", absf((100.0 - q.water) - 2.0 * (100.0 - q.hunger)) < 1.0,
		"after %.0f s: hunger %.0f, water %.0f" % [t, q.hunger, q.water])
	while t < day * 0.75:
		q._tick_survival(0.1)
		t += 0.1
	var hp_at_empty := q.health
	check("water runs out in 3/4 of a day (12 min), hunger is half gone", q.water < 1.0 and absf(q.hunger - 50.0) < 1.5,
		"hunger %.0f, water %.0f" % [q.hunger, q.water])
	for i in 200:
		q._tick_survival(0.1)
	check("with no water you lose health", q.health < hp_at_empty - 8.0, "health %.0f -> %.0f in 20 s" % [hp_at_empty, q.health])
	q.water = 100.0
	q.hunger = 100.0
	q.health = 50.0
	for i in 100:
		q._tick_survival(0.1)
	var healed := q.health > 51.0
	q.health = 50.0
	q.sick = 60.0
	for i in 100:
		q._tick_survival(0.1)
	check("fed and watered you heal slowly; sick you don't", healed and q.health <= 50.0, "sick health %.1f" % q.health)

	# ---------------------------------------------------------------- dirty water
	q.sick = 0.0
	q.rng.seed = 12345
	var sick_n := 0
	for i in 400:
		q.sick = 0.0
		q.apply_item("dirty_water")
		if q.sick > 0.0:
			sick_n += 1
	var rate := float(sick_n) / 400.0
	check("dirty water makes you sick about 40% of the time", rate > 0.33 and rate < 0.47, "%.0f%%" % (rate * 100.0))
	q.sick = 0.0
	q.water = 100.0
	q._tick_survival(10.0)
	var drop_well := 100.0 - q.water
	q.water = 100.0
	q.sick = 60.0
	q._tick_survival(10.0)
	check("sick, you get thirsty twice as fast", absf((100.0 - q.water) - 2.0 * drop_well) < 0.05, "%.2f vs %.2f" % [100.0 - q.water, drop_well])

	# ---------------------------------------------------------------- fuel
	car.uses_fuel = true
	car.engine_on = true
	car.fuel = 10.0
	car.input = {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false}
	await ticks(240)
	var used := 10.0 - car.fuel
	check("driving burns fuel, more on the throttle", used > 0.3 and used < 0.6, "%.2f L in 2 s at full throttle" % used)
	var v_fuel := Vector2(car.linear_velocity.x, car.linear_velocity.z).length()
	car.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	await ticks(720)
	var v_stop := Vector2(car.linear_velocity.x, car.linear_velocity.z).length()
	car.fuel = 0.0
	car.input = {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false}
	await ticks(240)
	var v_dry := Vector2(car.linear_velocity.x, car.linear_velocity.z).length()
	check("an empty tank won't pull away", v_fuel > 5.0 and v_dry < 0.5, "%.1f m/s after 2 s with fuel; stopped (%.1f), then %.1f m/s with an empty tank" % [v_fuel, v_stop, v_dry])
	p.backpack.add("fuel", 1)
	var slot := -1
	for i in p.backpack.size():
		if p.backpack.get_slot(i) != null and p.backpack.get_slot(i).id == "fuel":
			slot = i
	check("a fuel can can't be used away from the Rig", not p.start_use(p.backpack, slot), "")
	p.start_use(p.backpack, slot, car)
	for i in int(2.6 / DT):
		p.control(DT, idle())
	check("a fuel can puts 20 L in the Rig", is_equal_approx(car.fuel, 20.0) and p.backpack.count("fuel") == 0, "fuel %.1f L" % car.fuel)
	car.input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": true}
	p.queue_free()
	q.queue_free()
	car.queue_free()
	await ticks(2)

	# ---------------------------------------------------------------- loot
	var l1 := Lootable.new()
	l1.kind = "cupboard"
	l1.position = Vector3(5, 0.9, 5)
	add_child(l1)
	var l2 := Lootable.new()
	l2.kind = "cupboard"
	l2.position = Vector3(5, 0.9, 5)
	add_child(l2)
	await ticks(1)
	check("a place always holds the same loot", str(l1.inv.stacks()) == str(l2.inv.stacks()) and not l1.inv.is_empty(), str(l1.inv.stacks()))
	l1.queue_free()
	l2.queue_free()

	# ---------------------------------------------------------------- in the real game scene
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await ticks(10)
	var player: PlayerFP = main.player
	var loots := get_tree().get_nodes_in_group("lootable")
	var total := 0
	for l in loots:
		total += l.inv.stacks().size()
	check("the town has things to search", loots.size() >= 7 and total >= 8, "%d places, %d stacks" % [loots.size(), total])
	check("the Rig uses fuel in the game, starting at 35 L", main.car.uses_fuel and is_equal_approx(main.car.fuel, 35.0), "%.0f L" % main.car.fuel)

	# walk up to a cupboard and hold interact
	var cup: Lootable = null
	for l in loots:
		if l.kind == "cupboard":
			cup = l
			break
	var stand: Vector3 = cup.global_position + Vector3(0, -0.9, 1.6)
	player.global_position = stand
	player.velocity = Vector3.ZERO
	var d: Vector3 = cup.global_position - player.eye_pos()
	player.rotation.y = atan2(-d.x, -d.z)
	player.head.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
	player.set("_pitch", player.head.rotation.x)
	await ticks(3)
	check("looking at a cupboard offers a search", main.looked_at_loot() == cup and main.hud.prompt.begins_with("Search"), main.hud.prompt)
	var seq0 := NoiseBus.seq
	Input.action_press("interact")
	await frames(int(cup.search_time * 120.0) + 40)
	Input.action_release("interact")
	await frames(2)
	var heard := false
	for e in NoiseBus.since(seq0):
		if e.kind == "search":
			heard = true
	check("holding interact searches it (and makes a little noise), then opens it", cup.searched and main.inv_ui.is_open() and main.inv_ui.other == cup.inv and heard,
		"searched %s, open %s, noise %s" % [cup.searched, main.inv_ui.is_open(), heard])
	var before := player.pockets.count("bottle") + player.backpack.count("bottle") + player.pockets.stacks().size() + player.backpack.stacks().size()
	var ui: InventoryUI = main.inv_ui
	var first_full := -1
	for i in ui._cells.size():
		if ui._cells[i].inv == cup.inv and cup.inv.get_slot(ui._cells[i].idx) != null:
			first_full = i
			break
	ui._cursor = first_full
	var n_before := cup.inv.stacks().size()
	ui.send_across()
	check("sending a stack across takes it out of the cupboard", cup.inv.stacks().size() == n_before - 1 and player.pockets.stacks().size() + player.backpack.stacks().size() > 0,
		"cupboard %d -> %d stacks" % [n_before, cup.inv.stacks().size()])
	ui.close()
	await frames(3)

	# the Rig's boot opens the Rig's storage
	player.global_position = main.car.global_transform * Vector3(0, 0, 3.2)
	player.global_position.y = 0.05
	player.rotation.y = 0.0
	player.head.rotation.x = -0.6
	player.set("_pitch", -0.6)
	await ticks(3)
	check("standing behind the Rig opens its boot", main.near_boot() and main.hud.prompt.begins_with("Open the Rig"), main.hud.prompt)
	main.open_boot()
	ui._cursor = 0          # pockets slot 0
	while player.pockets.get_slot(0) == null:
		player.pockets.add("scrap", 1)
	var into_rig: String = player.pockets.get_slot(0).id
	ui.send_across()
	check("you can put things in the Rig", main.car.storage.count(into_rig) > 0, "Rig holds %s" % str(main.car.storage.stacks()))
	ui.close()
	await frames(3)

	# ---------------------------------------------------------------- death
	player.pockets.clear()
	player.pockets.add("food", 2)
	player.pockets.add("bandage", 1)
	var bp_before := str(player.backpack.stacks())
	var rig_before := str(main.car.storage.stacks())
	var death1 := Vector3(-20, 0.05, -40)
	player.global_position = death1
	await ticks(2)
	player.take_damage(500.0)
	await frames(2)
	var bags := get_tree().get_nodes_in_group("bag")
	check("dying drops your pockets as a bag where you fell", bags.size() == 1 and bags[0].global_position.distance_to(death1) < 0.5 and bags[0].inv.count("food") == 2 and player.pockets.is_empty(),
		"%d bag(s)" % bags.size())
	check("your backpack and the Rig are untouched", str(player.backpack.stacks()) == bp_before and str(main.car.storage.stacks()) == rig_before, "")
	await get_tree().create_timer(3.3).timeout
	check("you come back after a moment", player.alive, "alive %s" % player.alive)
	player.pockets.add("water", 1)
	player.global_position = Vector3(20, 0.05, -40)
	await ticks(2)
	player.take_damage(500.0)
	await frames(2)
	check("die again before picking it up: both bags stay", get_tree().get_nodes_in_group("bag").size() == 2, "%d bags" % get_tree().get_nodes_in_group("bag").size())
	var bag: Lootable = bags[0]
	bag.inv.clear()
	await frames(2)
	check("an emptied bag disappears", not is_instance_valid(bag) and get_tree().get_nodes_in_group("bag").size() == 1, "")

	# a dead infected can be searched
	var inf := Infected.new()
	inf.hold = true
	main.add_child(inf)
	inf.global_position = Vector3(30, 0.1, -60)
	await ticks(3)
	inf.take_hit("head", Vector3.FORWARD)
	await ticks(3)
	var bodies := get_tree().get_nodes_in_group("lootable").filter(func(l): return l.kind == "body")
	check("bodies can be searched", bodies.size() >= 1, "%d bodies" % bodies.size())
	main.queue_free()
