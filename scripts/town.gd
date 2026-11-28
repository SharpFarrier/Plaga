class_name Town
extends Node3D
## A small grey-box town block south-west of the arena centre: one house with two
## rooms and doors you can open, a street with wrecks and a low wall for cover,
## a navigation mesh the infected walk on, and the infected spawn groups.

const CENTER := Vector3(-110, 0, -190)
const NAV_AABB := AABB(Vector3(-178, -2, -252), Vector3(136, 8, 124))

var nav: NavigationRegion3D
var doors: Array = []
var spawn_infected := true

func _ready() -> void:
	nav = NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Layers.WORLD
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"navsource"
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.25
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.filter_baking_aabb = NAV_AABB
	nav.navigation_mesh = nm
	add_child(nav)
	_build()
	if spawn_infected:
		_spawn_groups()

## Bake after the arena exists (the ground is part of the walkable source).
func bake_nav() -> void:
	nav.bake_navigation_mesh(false)

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m

func _wall(size: Vector3, pos: Vector3, color := Color(0.62, 0.6, 0.56)) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Layers.WORLD
	b.collision_mask = 0
	b.add_to_group("navsource")
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(color)
	mi.mesh = bm
	b.add_child(mi)
	b.position = pos
	add_child(b)
	return b

## A wall along X or Z with a door-sized gap. `axis` "x" = wall runs along X.
func _wall_with_gap(axis: String, start: float, end: float, fixed: float, gap_center: float, gap_w := 1.3, h := 3.0, th := 0.3) -> void:
	var a0 := start
	var a1 := gap_center - gap_w / 2.0
	var b0 := gap_center + gap_w / 2.0
	var b1 := end
	for seg in [[a0, a1], [b0, b1]]:
		var len_s: float = seg[1] - seg[0]
		if len_s <= 0.01:
			continue
		var mid: float = (seg[0] + seg[1]) / 2.0
		if axis == "x":
			_wall(Vector3(len_s, h, th), Vector3(mid, h / 2.0, fixed))
		else:
			_wall(Vector3(th, h, len_s), Vector3(fixed, h / 2.0, mid))
	# lintel above the door
	var lh := h - 2.2
	if axis == "x":
		_wall(Vector3(gap_w, lh, th), Vector3(gap_center, 2.2 + lh / 2.0, fixed))
	else:
		_wall(Vector3(th, lh, gap_w), Vector3(fixed, 2.2 + lh / 2.0, gap_center))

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
	doors.append(_door(Vector3(c.x - 2.0, 0, zf), "x"))
	doors.append(_door(Vector3(c.x + 1.0, 0, c.z + 1.5), "z"))
	doors.append(_door(Vector3(c.x + 3.5, 0, zb), "x"))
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

## A cupboard or fridge box with a lootable in front of it.
func _cupboard(at: Vector3, kind: String) -> void:
	var h := 1.8 if kind == "fridge" else 0.9
	var col := Color(0.86, 0.87, 0.86) if kind == "fridge" else Color(0.55, 0.42, 0.28)
	_wall(Vector3(0.9, h, 0.6), at + Vector3(0, h / 2.0, 0), col)
	_loot(at + Vector3(0, 0.9, 0), kind)

func _loot(at: Vector3, kind: String) -> Lootable:
	var l := Lootable.new()
	l.kind = kind
	l.position = at - global_position
	add_child(l)
	return l

func _door(hinge: Vector3, axis: String) -> Door:
	var d := Door.new()
	d.axis = axis
	d.position = hinge
	add_child(d)
	return d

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
	for p in plan:
		var inf := Infected.new()
		inf.kind = p[0]
		add_child(inf)
		inf.global_position = c + p[1] + Vector3(0, 0.1, 0)
