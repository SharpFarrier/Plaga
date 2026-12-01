class_name SaveGame
## Saving and loading. The game saves when you sleep or rest in a safe house bed, and
## when you arrive in another city.
## What's kept: the day and time, which city you're in, the story so far and the tips
## Rafa has given, player 1 (health, hunger, water, sickness, pockets, backpack, where
## you stand), Rafa, every vehicle of yours wherever it's parked (fuel, storage, stolen
## or not, which one is the Rig), and for each city every place you've searched (and
## what's left), the bags you dropped, and the junk wreck's progress.
## Not kept: the infected and raiders (they come back when you load), bodies, and
## player 2 (drop-in).

const VERSION := 2
## Tests point this somewhere else so they never touch a real save.
static var path := "user://save_v2.json"

static func exists() -> bool:
	return FileAccess.file_exists(path)

static func erase() -> void:
	if exists():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

static func save(main: Node) -> bool:
	var p: PlayerFP = main.player
	var cities: Dictionary = main.city_states.duplicate(true)
	cities[main.city.id] = main.capture_city_state()
	var vehicles := []
	for r in main.vehicle_records:
		vehicles.append(r)
	for v in main.owned_vehicles():
		vehicles.append(main.vehicle_record(v, main.city.id))
	var comp := {}
	if main.companion:
		var c: Companion = main.companion
		comp = {"health": c.health, "down": c.is_down()}
	var data := {
		"version": VERSION,
		"day": Clock.day, "hour": Clock.hour,
		"city": main.city.id,
		"story": {"flags": main.story.flags, "tips": main.story.tips},
		"player": {
			"pos": _v3(p.global_position if main.on_foot else main.slots[0].pos() + Vector3(0, -0.5, 0)), "yaw": p.rotation.y,
			"health": p.health, "hunger": p.hunger, "water": p.water, "sick": p.sick,
			"pockets": _inv(p.pockets), "backpack": _inv(p.backpack),
		},
		"companion": comp,
		"vehicles": vehicles,
		"cities": cities,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  "))
	return true

## Load a save into a freshly built game scene. Returns false if there is none.
static func load_into(main: Node) -> bool:
	if not exists():
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != VERSION:
		return false
	Clock.day = int(data.day)
	Clock.hour = float(data.hour)
	main.story.flags = data.story.flags
	main.story.tips = data.story.tips
	main.city_states = data.cities.duplicate(true)
	# replace the fresh vehicles with the saved ones
	for v in main.owned_vehicles():
		main.vehicles_node.remove_child(v)
		v.queue_free()
	main.car = null
	main.outrider = null
	main.vehicle_records = data.vehicles.duplicate(true)
	var cid: String = data.city
	if main.city.id != cid:
		main._load_city(cid)
	else:
		main.city_states.erase(cid)
		if data.cities.has(cid):
			main.apply_city_state(data.cities[cid])
		var keep := []
		for r in main.vehicle_records:
			if r.city == cid:
				var v: RaycastVehicle = main._vehicle_from_record(r)
				if r.uid == "outrider_1":
					main.outrider = v
			else:
				keep.append(r)
		main.vehicle_records = keep
	main.city_states.erase(cid)
	if main.car == null:
		# the Rig is in another city (shouldn't happen): give a fresh one at the safe house
		main.car = main._make_vehicle("rig", "rig_1", main.city.safe_house.wake_transform().translated(Vector3(8, 1, 0)))
	for s in main.slots:
		s.cam.target = main.car
		s.hud.car = main.car
	var p: PlayerFP = main.player
	var pd: Dictionary = data.player
	p.global_position = _to_v3(pd.pos)
	p.rotation.y = float(pd.yaw)
	p.health = float(pd.health)
	p.hunger = float(pd.hunger)
	p.water = float(pd.water)
	p.sick = float(pd.sick)
	_fill(p.pockets, pd.pockets)
	_fill(p.backpack, pd.backpack)
	if main.companion and not data.companion.is_empty():
		main.companion.global_position = p.global_position + Vector3(1.5, 0.05, 1.0)
		main.companion.health = float(data.companion.health)
		if bool(data.companion.down):
			main.companion.revive()
	return true

static func _inv(inv: Inventory) -> Array:
	var out := []
	for s in inv.slots:
		out.append(null if s == null else {"id": s.id, "n": s.n})
	return out

static func _fill(inv: Inventory, slots: Array) -> void:
	for i in inv.size():
		var s = slots[i] if i < slots.size() else null
		inv.slots[i] = null if s == null else {"id": String(s.id), "n": int(s.n)}
	inv.changed.emit()

static func _v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func _to_v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

static func _basis(b: Basis) -> Array:
	return _v3(b.x) + _v3(b.y) + _v3(b.z)

static func _to_basis(a: Array) -> Basis:
	return Basis(_to_v3(a.slice(0, 3)), _to_v3(a.slice(3, 6)), _to_v3(a.slice(6, 9))).orthonormalized()
