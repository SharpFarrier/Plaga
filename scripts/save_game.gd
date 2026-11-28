class_name SaveGame
## Saving and loading. The game saves when you sleep or rest in the safe house bed.
## What's kept: the day and time, you (health, hunger, water, sickness, pockets,
## backpack, where you stand), the Rig (where it's parked, fuel, its storage), every
## place you've searched and what's left in it, and the bags you dropped.
## Not kept yet: the infected (the town fills up again when you load) and bodies.

const VERSION := 1
## Tests point this somewhere else so they never touch a real save.
static var path := "user://save_v1.json"

static func exists() -> bool:
	return FileAccess.file_exists(path)

static func erase() -> void:
	if exists():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

static func save(main: Node) -> bool:
	var p: PlayerFP = main.player
	var car: RaycastVehicle = main.car
	var loot := {}
	var bags := []
	for l in main.get_tree().get_nodes_in_group("lootable"):
		if l.kind == "body" or l.is_queued_for_deletion():
			continue
		if l.kind == "bag":
			bags.append({"pos": _v3(l.global_position), "slots": _inv(l.inv)})
		else:
			loot[l.key()] = {"searched": l.searched, "slots": _inv(l.inv)}
	var data := {
		"version": VERSION,
		"day": Clock.day, "hour": Clock.hour,
		"player": {
			"pos": _v3(p.global_position), "yaw": p.rotation.y,
			"health": p.health, "hunger": p.hunger, "water": p.water, "sick": p.sick,
			"pockets": _inv(p.pockets), "backpack": _inv(p.backpack),
		},
		"rig": {
			"pos": _v3(car.global_position), "basis": _basis(car.global_transform.basis),
			"fuel": car.fuel, "storage": _inv(car.storage),
		},
		"loot": loot,
		"bags": bags,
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
	var car: RaycastVehicle = main.car
	var rd: Dictionary = data.rig
	car.global_transform = Transform3D(_to_basis(rd.basis), _to_v3(rd.pos))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.fuel = float(rd.fuel)
	_fill(car.storage, rd.storage)
	var loot: Dictionary = data.loot
	for l in main.get_tree().get_nodes_in_group("lootable"):
		if loot.has(l.key()):
			l.searched = bool(loot[l.key()].searched)
			_fill(l.inv, loot[l.key()].slots)
	for b in data.bags:
		var tmp := Inventory.new(b.slots.size())
		_fill(tmp, b.slots)
		Lootable.drop_bag(main, _to_v3(b.pos), tmp)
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
