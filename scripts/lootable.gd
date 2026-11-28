class_name Lootable
extends Node3D
## Something you can search: a cupboard, a fridge, a car boot, a body, or a bag you
## dropped when you died. The first time you search it you hold Interact for a
## moment (and make a little noise); after that it opens instantly.
## Loot is rolled from a table, seeded by position so a place always holds the same.

const TABLES := {
	# kind: [search seconds, slots, rolls min, rolls max, [[item, weight, max count], ...]]
	"cupboard": [1.4, 6, 2, 3, [["food", 5, 2], ["water", 3, 1], ["dirty_water", 3, 1], ["bandage", 3, 2], ["bottle", 4, 2], ["scrap", 2, 3]]],
	"fridge": [1.2, 6, 1, 3, [["food", 4, 2], ["water", 4, 2], ["dirty_water", 3, 2]]],
	"car": [2.0, 8, 1, 3, [["fuel", 5, 1], ["scrap", 6, 4], ["bottle", 3, 2], ["bandage", 2, 1], ["water", 2, 1]]],
	"shelf": [1.6, 8, 2, 4, [["scrap", 6, 5], ["fuel", 2, 1], ["bottle", 4, 2], ["bandage", 2, 1]]],
	"body": [1.2, 4, 0, 2, [["food", 3, 1], ["bandage", 3, 1], ["bottle", 3, 1], ["scrap", 3, 2], ["dirty_water", 2, 1]]],
	"bag": [0.0, 4, 0, 0, []],
	"barrel": [0.6, 2, 0, 0, []],
}
const NAMES := {"cupboard": "cupboard", "fridge": "fridge", "car": "car boot", "shelf": "shelf",
	"body": "body", "bag": "your dropped pockets", "barrel": "rain barrel"}

@export var kind := "cupboard"
var inv: Inventory
var searched := false
var search_time := 1.0
## Bags vanish when emptied.
var remove_when_empty := false

func _ready() -> void:
	add_to_group("lootable")
	var t: Array = TABLES[kind]
	search_time = t[0]
	if inv == null:
		inv = Inventory.new(t[1], title())
		_roll(t)
		if kind == "barrel":
			inv.add("dirty_water", 2)
	if kind == "bag":
		searched = true
		remove_when_empty = true
		add_to_group("bag")
		_build_bag()
	inv.changed.connect(_on_changed)

## A stable name for this place, for saving (kind + position to the decimetre).
func key() -> String:
	var p := global_position
	return "%s:%d,%d,%d" % [kind, roundi(p.x * 10), roundi(p.y * 10), roundi(p.z * 10)]

func title() -> String:
	return NAMES[kind].capitalize() if kind != "bag" else "Your dropped pockets"

func _roll(t: Array) -> void:
	var rng := RandomNumberGenerator.new()
	var p := global_position if is_inside_tree() else position
	rng.seed = hash(Vector3i(roundi(p.x * 10), roundi(p.y * 10), roundi(p.z * 10))) ^ hash(kind)
	var entries: Array = t[4]
	var total := 0
	for e in entries:
		total += e[1]
	for r in rng.randi_range(t[2], t[3]):
		var pick := rng.randi_range(1, total)
		for e in entries:
			pick -= e[1]
			if pick <= 0:
				inv.add(e[0], rng.randi_range(1, e[2]))
				break

func _on_changed() -> void:
	if remove_when_empty and inv.is_empty():
		queue_free()

func _build_bag() -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.45, 0.3, 0.3)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.45, 0.15)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.5, 0.15)
	m.emission_energy_multiplier = 0.6
	bm.material = m
	mi.mesh = bm
	mi.position.y = 0.15
	add_child(mi)

## Make a bag from what was in your pockets at `pos`. Returns null if pockets were empty.
static func drop_bag(parent: Node, pos: Vector3, from: Inventory) -> Lootable:
	if from.is_empty():
		return null
	var b := Lootable.new()
	b.kind = "bag"
	b.inv = Inventory.new(from.size(), "Your dropped pockets")
	for i in from.size():
		b.inv.slots[i] = from.slots[i]
	from.clear()
	parent.add_child(b)
	b.global_position = pos
	return b
