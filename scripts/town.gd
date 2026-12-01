class_name Town
extends Builder
## A small grey-box town block south-west of the arena centre: one house with two
## rooms and doors you can open, a street with wrecks and a low wall for cover,
## a navigation mesh the infected walk on, and the infected spawn groups.

const CENTER := Vector3(-110, 0, -190)
const NAV_AABB := AABB(Vector3(-178, -2, -252), Vector3(136, 8, 124))
## A carport east of the house: a hiding spot for the Rig (see Raiders).
const CARPORT := Vector3(-72, 0, -165)

## Is this spot under the carport?
static func under_carport(p: Vector3) -> bool:
	return absf(p.x - CARPORT.x) < 3.2 and absf(p.z - CARPORT.z) < 4.2

var spawn_infected := true

func _ready() -> void:
	make_nav(NAV_AABB)
	_build()
	if spawn_infected:
		_spawn_groups()

func _build() -> void:
	var c := CENTER
	# street paint
	var road := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(110, 9)
	pm.material = _mat(Color(0.3, 0.31, 0.33))
	road.mesh = pm
	road.position = c + Vector3(0, 0.012, 22)
	add_child(road)

	# house: 12 x 10 m, front wall faces the street (north, +Z side toward the arena centre)
	var x0 := c.x - 6.0
	var x1 := c.x + 6.0
	var zf := c.z + 5.0    # front
	var zb := c.z - 5.0    # back
	_wall_with_gap("x", x0, x1, zf, c.x - 2.0)            # front wall, front door
	_wall_with_gap("x", x0, x1, zb, c.x + 3.5)            # back wall, back door
	_wall(Vector3(0.3, 3, 10.3), Vector3(x0, 1.5, c.z))   # side walls
	_wall(Vector3(0.3, 3, 10.3), Vector3(x1, 1.5, c.z))
	_wall_with_gap("z", zb, zf, c.x + 1.0, c.z + 1.5)     # inner wall, inner doorway
	var roof := _wall(Vector3(12.6, 0.25, 10.6), Vector3(c.x, 3.1, c.z), Color(0.42, 0.36, 0.32))
	roof.remove_from_group("navsource")
	_door(Vector3(c.x - 2.0, 0, zf), "x")
	_door(Vector3(c.x + 1.0, 0, c.z + 1.5), "z")
	_door(Vector3(c.x + 3.5, 0, zb), "x")
	# things to search: cupboards and a fridge in the house
	_cupboard(Vector3(c.x - 4.5, 0, c.z - 3.5), "cupboard")
	_cupboard(Vector3(c.x + 4.5, 0, c.z + 3.5), "cupboard")
	_cupboard(Vector3(c.x + 4.8, 0, c.z - 3.6), "fridge")
	_cupboard(Vector3(c.x - 4.8, 0, c.z + 3.2), "cupboard")
	# street cover: two wrecked cars and a low wall to crouch behind
	_wall(Vector3(1.9, 1.3, 4.4), c + Vector3(-12, 0.65, 20), Color(0.36, 0.33, 0.3))
	_wall(Vector3(4.4, 1.3, 1.9), c + Vector3(14, 0.65, 25), Color(0.3, 0.34, 0.36))
	_loot(c + Vector3(-12, 0.9, 22.6), "car")     # wreck boots
	_loot(c + Vector3(16.6, 0.9, 25), "car")
	_wall(Vector3(8.0, 1.0, 0.4), c + Vector3(-2, 0.5, 13), Color(0.55, 0.55, 0.52))
	# a garage block across the street for the watcher's view
	_wall(Vector3(8, 3.5, 6), c + Vector3(-30, 1.75, 10), Color(0.5, 0.48, 0.45))
	_wall(Vector3(2.4, 1.8, 0.5), c + Vector3(-30, 0.9, 13.3), Color(0.45, 0.4, 0.34))   # shelf on the garage front
	_loot(c + Vector3(-30, 1.0, 13.8), "shelf")
	# parts for rebuilding a junk wreck (step 4)
	_wall(Vector3(1.2, 0.8, 1.2), c + Vector3(20, 0.4, 30), Color(0.12, 0.12, 0.13))     # tyre pile
	_loot(c + Vector3(20, 0.9, 31.2), "tyres")
	_wall(Vector3(2.0, 0.9, 0.7), c + Vector3(-26.5, 0.45, 13.6), Color(0.4, 0.33, 0.25))  # workbench by the garage
	_loot(c + Vector3(-26.5, 0.9, 14.2), "workbench")
	_wall(Vector3(2.2, 0.7, 1.6), c + Vector3(-20, 0.35, 32), Color(0.5, 0.46, 0.4))      # scrap heaps
	_loot(c + Vector3(-20, 0.9, 33.3), "scrap_heap")
	_wall(Vector3(2.2, 0.7, 1.6), c + Vector3(28, 0.35, 12), Color(0.5, 0.46, 0.4))
	_loot(c + Vector3(28, 0.9, 13.3), "scrap_heap")
	# a carport: park the Rig under it and raiders are far less likely to find it
	for px in [-3.2, 3.2]:
		for pz in [-4.0, 4.0]:
			var post := _wall(Vector3(0.2, 2.6, 0.2), CARPORT + Vector3(px, 1.3, pz), Color(0.4, 0.4, 0.42))
			post.remove_from_group("navsource")
	var cover := _wall(Vector3(7.0, 0.12, 9.0), CARPORT + Vector3(0, 2.66, 0), Color(0.32, 0.4, 0.36))
	cover.remove_from_group("navsource")

func _spawn_groups() -> void:
	var c := CENTER
	var plan := [
		["shambler", Vector3(8, 0, 20)], ["shambler", Vector3(10, 0, 23)], ["shambler", Vector3(6, 0, 24)],
		["shambler", Vector3(12, 0, 19)], ["shambler", Vector3(9, 0, 27)],
		["watcher", Vector3(-30, 0, 15)],
		["runner", Vector3(3, 0, -2)],       # inside the house, back room
		["runner", Vector3(0, 0, -11)],      # alley behind the house
		["shambler", Vector3(35, 0, -12)], ["shambler", Vector3(38, 0, -9)], ["shambler", Vector3(33, 0, -7)],
	]
	spawn_plan(plan, c)
